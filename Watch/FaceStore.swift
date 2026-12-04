import Foundation
import WatchConnectivity

/// Watch に届いた文字盤の置き場所と、いま選んでいる文字盤。
@MainActor
final class FaceStore: NSObject, ObservableObject {
    @Published private(set) var faces: [LoadedFace] = []
    @Published private(set) var selectedID: String?
    /// 受け取りや読み込みで起きた問題（文字盤えらびの画面に出す）
    @Published private(set) var problem: String?

    private let folder: URL
    private static let selectedKey = "selectedFace"

    override init() {
        folder = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0].appendingPathComponent("faces", isDirectory: true)
        super.init()
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        } catch {
            problem = "保存先を作れません：\(error.localizedDescription)"
        }
        selectedID = UserDefaults.standard.string(forKey: Self.selectedKey)
        reload()
        if WCSession.isSupported() {
            WCSession.default.delegate = self
            WCSession.default.activate()
        }
    }

    var current: LoadedFace? {
        faces.first { $0.id == selectedID } ?? faces.first
    }

    func select(_ id: String) {
        selectedID = id
        UserDefaults.standard.set(id, forKey: Self.selectedKey)
    }

    private func url(for id: String) -> URL {
        folder.appendingPathComponent(id).appendingPathExtension(Wire.fileExtension)
    }

    private func reload() {
        let files: [URL]
        do {
            files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
                .filter { $0.pathExtension == Wire.fileExtension }
        } catch {
            problem = "文字盤の一覧を読めません：\(error.localizedDescription)"
            return
        }
        var loaded: [LoadedFace] = []
        for file in files {
            do {
                loaded.append(LoadedFace(package: try FacePackage.decode(try Data(contentsOf: file))))
            } catch {
                problem = "読めない文字盤があります（\(file.lastPathComponent)）"
            }
        }
        faces = loaded.sorted { $0.document.name.localizedStandardCompare($1.document.name) == .orderedAscending }
    }

    private func install(_ data: Data) {
        do {
            let package = try FacePackage.decode(data)
            try data.write(to: url(for: package.document.id), options: .atomic)
            problem = nil
            reload()
            select(package.document.id)
        } catch FacePackage.PackageError.newerFormat {
            problem = "Watch 側のアプリが古く、この文字盤を開けません。アプリを更新してください。"
        } catch {
            problem = "受け取った文字盤を保存できません：\(error.localizedDescription)"
        }
    }

    private func remove(_ id: String) {
        let target = url(for: id)
        guard FileManager.default.fileExists(atPath: target.path) else { return }
        do {
            try FileManager.default.removeItem(at: target)
            reload()
        } catch {
            problem = "文字盤を消せません：\(error.localizedDescription)"
        }
    }
}

extension FaceStore: WCSessionDelegate {
    nonisolated func session(_ session: WCSession, activationDidCompleteWith activationState: WCSessionActivationState, error: Error?) {
        guard let error else { return }
        let message = "iPhone とつながりません：\(error.localizedDescription)"
        Task { @MainActor in self.problem = message }
    }

    nonisolated func session(_ session: WCSession, didReceive file: WCSessionFile) {
        // 受け取ったファイルはこの関数を抜けると消されるので、ここで読み切る
        let result = Result { try Data(contentsOf: file.fileURL) }
        Task { @MainActor in
            switch result {
            case .success(let data): self.install(data)
            case .failure(let error): self.problem = "受け取った文字盤を読めません：\(error.localizedDescription)"
            }
        }
    }

    nonisolated func session(_ session: WCSession, didReceiveUserInfo userInfo: [String: Any] = [:]) {
        guard let id = userInfo[Wire.removeKey] as? String else { return }
        Task { @MainActor in self.remove(id) }
    }
}
