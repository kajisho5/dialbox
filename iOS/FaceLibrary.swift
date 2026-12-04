import Foundation
import WatchConnectivity

enum SendStatus: String, Codable {
    case waiting, sent, failed
}

/// 取り込んだ文字盤 1 つぶんの、一覧に出す情報
struct LibraryItem: Identifiable, Codable, Equatable {
    var id: String
    var name: String
    var layerCount: Int
    var notes: [FaceNote]
    var needsHealth: Bool
    var status: SendStatus
    var addedAt: Date

    var unsupported: [String] { notes.filter { $0.kind != .missingFont }.map(\.detail) }
    var substitutedFonts: [String] { notes.filter { $0.kind == .missingFont }.map(\.detail) }
}

struct LibraryMessage: Identifiable {
    let id = UUID()
    let title: String
    let detail: String
}

enum WatchLink: Equatable {
    case checking
    /// この iPhone は Watch とのやりとりに対応していない
    case unsupported
    case noWatch
    case appNotInstalled
    case ready
}

/// iPhone 側の文字盤の置き場所。取り込み、Watch への送信、削除を受け持つ。
@MainActor
final class FaceLibrary: NSObject, ObservableObject {
    @Published private(set) var items: [LibraryItem] = []
    @Published var message: LibraryMessage?
    @Published private(set) var watchLink: WatchLink = .checking

    private let folder: URL
    private var loaded: [String: LoadedFace] = [:]

    override init() {
        folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("library", isDirectory: true)
        super.init()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: indexURL.path) {
                items = try JSONDecoder().decode([LibraryItem].self, from: try Data(contentsOf: indexURL))
            }
        } catch {
            message = LibraryMessage(title: "保存してある文字盤を読めません", detail: error.localizedDescription)
        }
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        } else {
            watchLink = .unsupported
        }
    }

    private var indexURL: URL { folder.appendingPathComponent("index.json") }
    private func packageURL(_ id: String) -> URL { folder.appendingPathComponent(id).appendingPathExtension(Wire.fileExtension) }

    private func saveIndex() {
        do {
            try JSONEncoder().encode(items).write(to: indexURL, options: .atomic)
        } catch {
            message = LibraryMessage(title: "一覧を保存できません", detail: error.localizedDescription)
        }
    }

    /// プレビュー用に、描く準備の済んだ文字盤を返す
    func face(for id: String) -> LoadedFace? {
        if let face = loaded[id] { return face }
        do {
            let face = LoadedFace(package: try FacePackage.decode(try Data(contentsOf: packageURL(id))))
            loaded[id] = face
            return face
        } catch {
            return nil
        }
    }

    // MARK: - 取り込み

    func importFile(at url: URL) {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let fileName = url.lastPathComponent
        do {
            let parsed = try Clock2Reader.read(try Data(contentsOf: url))
            let package = FacePackager.package(parsed)
            try package.encoded().write(to: packageURL(package.document.id), options: .atomic)
            let item = LibraryItem(id: package.document.id, name: package.document.name,
                                   layerCount: package.document.layers.count, notes: package.document.notes,
                                   needsHealth: package.document.needsHealth, status: .waiting, addedAt: Date())
            loaded[item.id] = nil
            if let index = items.firstIndex(where: { $0.id == item.id }) { items[index] = item } else { items.insert(item, at: 0) }
            saveIndex()
            send(item.id)
        } catch let error as Clock2Error {
            let detail: String
            switch error {
            case .notClock2: detail = "Clockology の .clock2 ファイルではありません。"
            case .broken(let reason): detail = "ファイルが壊れています（\(reason)）。"
            case .noFullScreenFace: detail = "全画面の文字盤が入っていません。ウィジェット用のファイルの可能性があります。"
            }
            message = LibraryMessage(title: "「\(fileName)」は読めませんでした", detail: detail)
        } catch {
            message = LibraryMessage(title: "「\(fileName)」は読めませんでした", detail: error.localizedDescription)
        }
    }

    // MARK: - Watch とのやりとり

    func send(_ id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        guard WCSession.isSupported(), WCSession.default.activationState == .activated else {
            // つながった時（activationDidComplete）に、送信待ちのものをまとめて送る
            setStatus(.waiting, for: id)
            return
        }
        // 同じ文字盤の送信がまだ残っていたら取り消して、新しい中身で送り直す
        for transfer in WCSession.default.outstandingFileTransfers where transfer.file.metadata?[Wire.idKey] as? String == id {
            transfer.cancel()
        }
        WCSession.default.transferFile(packageURL(id), metadata: [Wire.idKey: id])
        items[index].status = .waiting
        saveIndex()
    }

    func delete(_ id: String) {
        do {
            if FileManager.default.fileExists(atPath: packageURL(id).path) {
                try FileManager.default.removeItem(at: packageURL(id))
            }
        } catch {
            message = LibraryMessage(title: "文字盤を消せません", detail: error.localizedDescription)
            return
        }
        loaded[id] = nil
        items.removeAll { $0.id == id }
        saveIndex()
        if WCSession.isSupported(), WCSession.default.activationState == .activated {
            for transfer in WCSession.default.outstandingFileTransfers where transfer.file.metadata?[Wire.idKey] as? String == id {
                transfer.cancel()
            }
            // Watch が近くに無くても、つながった時に届く
            WCSession.default.transferUserInfo([Wire.removeKey: id])
        }
    }

    private func setStatus(_ status: SendStatus, for id: String) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].status != status else { return }
        items[index].status = status
        saveIndex()
    }

    private func refreshLink(_ session: WCSession) {
        if !session.isPaired { watchLink = .noWatch }
        else if !session.isWatchAppInstalled { watchLink = .appNotInstalled }
        else { watchLink = .ready }
    }

    /// 「送信待ち」のまま、送信の予約が残っていないものを送り直す（アプリを閉じている間に予約が消えた場合など）
    private func resendStranded(_ session: WCSession) {
        let queued = Set(session.outstandingFileTransfers.compactMap { $0.file.metadata?[Wire.idKey] as? String })
        for item in items where item.status != .sent && !queued.contains(item.id) {
            send(item.id)
        }
    }
}

extension FaceLibrary: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        let problem = error?.localizedDescription
        Task { @MainActor in
            if let problem { self.message = LibraryMessage(title: "Watch とつながりません", detail: problem) }
            self.refreshLink(session)
            if activationState == .activated, self.watchLink == .ready { self.resendStranded(session) }
        }
    }

    nonisolated func sessionDidBecomeInactive(_ session: WCSession) {}

    nonisolated func sessionDidDeactivate(_ session: WCSession) {
        // Watch を付け替えた時。新しい Watch とつなぎ直す
        session.activate()
    }

    nonisolated func sessionWatchStateDidChange(_ session: WCSession) {
        Task { @MainActor in
            self.refreshLink(session)
            if self.watchLink == .ready { self.resendStranded(session) }
        }
    }

    nonisolated func session(_ session: WCSession, didFinish fileTransfer: WCSessionFileTransfer, error: Error?) {
        guard let id = fileTransfer.file.metadata?[Wire.idKey] as? String else { return }
        let failed = error != nil
        Task { @MainActor in
            // 送り直しのために取り消したぶんも「失敗」で届く。新しい送信が残っていれば、そちらの結果を待つ
            let stillQueued = session.outstandingFileTransfers.contains { $0.file.metadata?[Wire.idKey] as? String == id }
            if failed && stillQueued { return }
            self.setStatus(failed ? .failed : .sent, for: id)
        }
    }
}
