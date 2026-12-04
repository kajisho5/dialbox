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

/// 利用者が取り込んだフォント 1 つぶんの、一覧に出す情報
struct FontItem: Identifiable, Codable, Equatable {
    /// 保存したファイル名
    var id: String
    var displayName: String
    /// このフォントを指す名前（PostScript 名、ファミリー名など）
    var names: [String]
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
    @Published private(set) var fonts: [FontItem] = []
    /// いま出しているお知らせ。続けて起きたものは順番待ちに入れて、1 つずつ出す
    @Published var message: LibraryMessage?
    private var waitingMessages: [LibraryMessage] = []
    /// 取り込みの最中のファイルの数（画面に「取り込み中」を出すため）
    @Published private(set) var importing = 0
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
            try FileManager.default.createDirectory(at: fontsFolder, withIntermediateDirectories: true)
            if FileManager.default.fileExists(atPath: fontsIndexURL.path) {
                fonts = try JSONDecoder().decode([FontItem].self, from: try Data(contentsOf: fontsIndexURL))
            }
        } catch {
            post("保存してある文字盤を読めません", error.localizedDescription)
        }
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        } else {
            watchLink = .unsupported
        }
    }

    func post(_ title: String, _ detail: String) {
        let next = LibraryMessage(title: title, detail: detail)
        if message == nil { message = next } else { waitingMessages.append(next) }
    }

    /// お知らせを閉じたあとに呼ぶ。順番待ちがあれば次を出す
    func showNextMessage() {
        guard message == nil, !waitingMessages.isEmpty else { return }
        message = waitingMessages.removeFirst()
    }

    private var indexURL: URL { folder.appendingPathComponent("index.json") }
    private func packageURL(_ id: String) -> URL { folder.appendingPathComponent(id).appendingPathExtension(Wire.fileExtension) }

    private var fontsFolder: URL { folder.appendingPathComponent("fonts", isDirectory: true) }
    private var fontsIndexURL: URL { fontsFolder.appendingPathComponent("index.json") }

    private func saveIndex() {
        do {
            try JSONEncoder().encode(items).write(to: indexURL, options: .atomic)
        } catch {
            post("一覧を保存できません", error.localizedDescription)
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
        let fileName = url.lastPathComponent
        // ファイルを読む所までは、すぐに済ませる（選んだファイルを読める許可は、この関数の間しか続かない）
        let scoped = url.startAccessingSecurityScopedResource()
        let read = Result { try Data(contentsOf: url) }
        if scoped { url.stopAccessingSecurityScopedResource() }
        removeInboxCopy(url)
        let data: Data
        switch read {
        case .success(let value): data = value
        case .failure(let error):
            post("「\(fileName)」を開けませんでした", error.localizedDescription)
            return
        }
        if ["otf", "ttf"].contains(url.pathExtension.lowercased()) {
            importFont(data, fileName: fileName)
            return
        }
        let available: [UserFont]
        do { available = try userFonts() } catch {
            post("取り込んだフォントを読めません", error.localizedDescription)
            return
        }
        // 読み取りと画像の縮小は時間がかかるので、画面を止めないよう裏で行う
        importing += 1
        Task {
            let result = await Task.detached(priority: .userInitiated) {
                Result { () throws -> (FacePackage, Data) in
                    var package = FacePackager.package(try Clock2Reader.read(data))
                    // 文字盤ファイルに入っていないフォントを、取り込み済みのフォントから補う
                    package.apply(fonts: available)
                    return (package, try package.encoded())
                }
            }.value
            self.importing -= 1
            self.finishImport(result, fileName: fileName)
        }
    }

    private func finishImport(_ result: Result<(FacePackage, Data), Error>, fileName: String) {
        do {
            var (package, encoded) = try result.get()
            // 裏で読んでいる間にフォントが取り込まれた場合（文字盤とフォントを一緒に選んだ時など）に備えて、もう一度当てる
            if !package.apply(fonts: try userFonts()).isEmpty { encoded = try package.encoded() }
            try encoded.write(to: packageURL(package.document.id), options: .atomic)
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
            post("「\(fileName)」は読めませんでした", detail)
        } catch {
            post("「\(fileName)」は読めませんでした", error.localizedDescription)
        }
    }

    /// 「DIALBOX で開く」で届いたファイルは、アプリの受信箱（Documents/Inbox）に写しが作られる。
    /// 読み終えたら消す（消さないと、取り込むたびに写しがたまっていく）。利用者が選んだ元のファイルには触らない
    private func removeInboxCopy(_ url: URL) {
        let inbox = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Inbox", isDirectory: true).standardizedFileURL.path + "/"
        guard url.standardizedFileURL.path.hasPrefix(inbox) else { return }
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            post("取り込み用の写しを消せませんでした", error.localizedDescription)
        }
    }

    // MARK: - フォント

    /// 取り込み済みのフォントを、実データつきで読み出す
    private func userFonts() throws -> [UserFont] {
        try fonts.map { item in
            UserFont(names: item.names, fileExtension: (item.id as NSString).pathExtension,
                     data: try Data(contentsOf: fontsFolder.appendingPathComponent(item.id)))
        }
    }

    private func importFont(_ data: Data, fileName: String) {
        do {
            guard let ext = AssetKind.fontExtension(of: data), ext != "ttc", let info = FontInspector.names(of: data) else {
                post("「\(fileName)」は読めませんでした", "フォントとして読めません。.otf か .ttf のファイルに対応しています。")
                return
            }
            let item = FontItem(id: FontNames.normalize(info.display) + "." + ext, displayName: info.display, names: info.all)
            try data.write(to: fontsFolder.appendingPathComponent(item.id), options: .atomic)
            if let index = fonts.firstIndex(where: { $0.id == item.id }) { fonts[index] = item } else { fonts.append(item) }
            try JSONEncoder().encode(fonts).write(to: fontsIndexURL, options: .atomic)
            let updated = try reapplyFonts()
            post("フォント「\(item.displayName)」を取り込みました", updated.isEmpty
                    ? "このフォントを使う文字盤は、いまはありません。あとで取り込む文字盤にも自動で使います。"
                    : "\(updated.joined(separator: "、")) に反映して、Watch に送り直します。")
        } catch {
            post("「\(fileName)」を取り込めませんでした", error.localizedDescription)
        }
    }

    /// 取り込み済みの文字盤に、フォントを当て直す。変わった文字盤は Watch に送り直す
    /// - Returns: 変わった文字盤の名前
    private func reapplyFonts() throws -> [String] {
        let available = try userFonts()
        var updated: [String] = []
        for index in items.indices {
            let id = items[index].id
            var package = try FacePackage.decode(try Data(contentsOf: packageURL(id)))
            guard !package.apply(fonts: available).isEmpty else { continue }
            try package.encoded().write(to: packageURL(id), options: .atomic)
            items[index].notes = package.document.notes
            loaded[id] = nil
            updated.append(items[index].name)
            send(id)
        }
        saveIndex()
        return updated
    }

    /// 取り込んだフォントを消す。すでにそのフォントを当てた文字盤は、そのままの見た目で残る
    func deleteFont(_ id: String) {
        do {
            let file = fontsFolder.appendingPathComponent(id)
            if FileManager.default.fileExists(atPath: file.path) { try FileManager.default.removeItem(at: file) }
            fonts.removeAll { $0.id == id }
            try JSONEncoder().encode(fonts).write(to: fontsIndexURL, options: .atomic)
        } catch {
            post("フォントを消せません", error.localizedDescription)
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
            post("文字盤を消せません", error.localizedDescription)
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
            if let problem { self.post("Watch とつながりません", problem) }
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
