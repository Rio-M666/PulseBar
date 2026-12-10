import Foundation
import AppKit

struct CacheCategory: Identifiable {
    let id: String
    let title: String
    let subtitle: String
    let icon: String
    let paths: [String]
    let isDuplicateExtensionScan: Bool
    var sizeBytes: Int64 = 0
    var isSelected: Bool = true
    var detectedTargets: [String] = []

    var formattedSize: String {
        if sizeBytes <= 0 {
            return "0 B"
        }
        return ByteCountFormatter.string(fromByteCount: sizeBytes, countStyle: .file)
    }
}

@MainActor
final class CacheCleaner: ObservableObject {
    @Published var categories: [CacheCategory] = []
    @Published var isScanning: Bool = false
    @Published var isCleaning: Bool = false
    @Published var lastCleanupMessage: String?

    private let bgQueue = DispatchQueue(label: "com.pulsebar.app.cleaner", qos: .userInitiated)
    private let home = FileManager.default.homeDirectoryForCurrentUser.path

    init() {
        categories = buildInitialCategories()
        scanAll()
    }

    var totalSelectedBytes: Int64 {
        categories.filter { $0.isSelected }.reduce(0) { $0 + $1.sizeBytes }
    }

    var totalReclaimableBytes: Int64 {
        categories.reduce(0) { $0 + $1.sizeBytes }
    }

    private func buildInitialCategories() -> [CacheCategory] {
        [
            CacheCategory(
                id: "vscode_shipit",
                title: "VS Code 更新 & 拡張キャッシュ",
                subtitle: "ShipIt 更新インストーラ・VSIX キャッシュ",
                icon: "chevron.left.forwardslash.chevron.right",
                paths: [
                    "\(home)/Library/Caches/com.microsoft.VSCode.ShipIt",
                    "\(home)/Library/Application Support/Code/CachedExtensionVSIXs",
                    "\(home)/Library/Application Support/Code/CachedData"
                ],
                isDuplicateExtensionScan: false
            ),
            CacheCategory(
                id: "vscode_old_exts",
                title: "VS Code 古い重複拡張機能",
                subtitle: "最新版を残して旧バージョンだけ削除",
                icon: "puzzlepiece.extension",
                paths: ["\(home)/.vscode/extensions"],
                isDuplicateExtensionScan: true
            ),
            CacheCategory(
                id: "chrome_cache",
                title: "Chrome / Google キャッシュ",
                subtitle: "ブラウザ一時キャッシュ（ログイン・履歴は保持）",
                icon: "globe",
                paths: [
                    "\(home)/Library/Caches/Google",
                    "\(home)/Library/Application Support/Google/GoogleUpdater/crx_cache",
                    "\(home)/Library/Application Support/Google/Chrome/extensions_crx_cache"
                ],
                isDuplicateExtensionScan: false
            ),
            CacheCategory(
                id: "go_cache",
                title: "Go ビルド & モジュールキャッシュ",
                subtitle: "go-build・pkg/mod（必要時に自動再取得）",
                icon: "hammer",
                paths: [
                    "\(home)/Library/Caches/go-build",
                    "\(home)/go/pkg/mod"
                ],
                isDuplicateExtensionScan: false
            ),
            CacheCategory(
                id: "pkg_managers",
                title: "Homebrew / npm / Python キャッシュ",
                subtitle: "ダウンロード済みパッケージキャッシュ",
                icon: "shippingbox",
                paths: [
                    "\(home)/Library/Caches/Homebrew",
                    "\(home)/.npm/_cacache",
                    "\(home)/Library/Caches/pip",
                    "\(home)/Library/Caches/uv"
                ],
                isDuplicateExtensionScan: false
            ),
            CacheCategory(
                id: "app_caches",
                title: "Spotify / Codex / アプリ一時キャッシュ",
                subtitle: "再生成される安全なアプリキャッシュ",
                icon: "sparkles",
                paths: [
                    "\(home)/Library/Caches/com.spotify.client",
                    "\(home)/Library/Caches/Codex",
                    "\(home)/Library/Caches/typescript"
                ],
                isDuplicateExtensionScan: false
            ),
            CacheCategory(
                id: "user_logs",
                title: "アプリ実行ログ",
                subtitle: "~/Library/Logs 配下の古いログファイル",
                icon: "doc.text",
                paths: ["\(home)/Library/Logs"],
                isDuplicateExtensionScan: false,
                isSelected: false
            )
        ]
    }

    func scanAll() {
        guard !isScanning else { return }
        isScanning = true
        let current = categories

        bgQueue.async {
            var updated = current
            for idx in updated.indices {
                if updated[idx].isDuplicateExtensionScan {
                    let oldDirs = Self.findDuplicateVSCodeExtensions(in: updated[idx].paths[0])
                    var total: Int64 = 0
                    for dir in oldDirs {
                        total += Self.directorySize(atPath: dir)
                    }
                    updated[idx].detectedTargets = oldDirs
                    updated[idx].sizeBytes = total
                } else {
                    var total: Int64 = 0
                    var existing: [String] = []
                    for path in updated[idx].paths {
                        if FileManager.default.fileExists(atPath: path) {
                            let sz = Self.directorySize(atPath: path)
                            if sz > 0 {
                                total += sz
                                existing.append(path)
                            }
                        }
                    }
                    updated[idx].detectedTargets = existing
                    updated[idx].sizeBytes = total
                }
            }

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.categories = updated
                self.isScanning = false
            }
        }
    }

    func toggleSelection(for id: String) {
        if let idx = categories.firstIndex(where: { $0.id == id }) {
            categories[idx].isSelected.toggle()
        }
    }

    func cleanSelected(completion: @escaping (Int64) -> Void) {
        guard !isCleaning else { return }
        let selected = categories.filter { $0.isSelected && $0.sizeBytes > 0 }
        guard !selected.isEmpty else {
            lastCleanupMessage = "削除対象のキャッシュはありません"
            completion(0)
            return
        }

        isCleaning = true
        lastCleanupMessage = nil

        bgQueue.async {
            var reclaimed: Int64 = 0

            for cat in selected {
                let targets = cat.detectedTargets
                for path in targets {
                    let before = Self.directorySize(atPath: path)
                    Self.safeDeleteContentsOrPath(path: path, keepRootFolder: cat.id == "user_logs")
                    let after = Self.directorySize(atPath: path)
                    reclaimed += max(before - after, 0)
                }
            }

            Task { @MainActor [weak self] in
                guard let self else { return }
                self.isCleaning = false
                if reclaimed > 0 {
                    let formatted = ByteCountFormatter.string(fromByteCount: reclaimed, countStyle: .file)
                    self.lastCleanupMessage = "\(formatted) を解放しました！"
                } else {
                    self.lastCleanupMessage = "一部のファイルは使用中のためスキップされました"
                }
                self.scanAll()
                completion(reclaimed)
            }
        }
    }

    func openTrashInFinder() {
        let trashURL = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".Trash")
        NSWorkspace.shared.open(trashURL)
    }

    func openSystemStorageSettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.settings.Storage") {
            NSWorkspace.shared.open(url)
        }
    }

    // MARK: - Helpers (nonisolated)

    nonisolated private static func directorySize(atPath path: String) -> Int64 {
        let fm = FileManager.default
        var isDir: ObjCBool = false
        guard fm.fileExists(atPath: path, isDirectory: &isDir) else { return 0 }

        if !isDir.boolValue {
            let attrs = try? fm.attributesOfItem(atPath: path)
            return (attrs?[.size] as? Int64) ?? 0
        }

        let url = URL(fileURLWithPath: path)
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey, .fileSizeKey]
        guard let enumerator = fm.enumerator(
            at: url,
            includingPropertiesForKeys: keys,
            options: [.skipsPackageDescendants],
            errorHandler: { _, _ in true }
        ) else { return 0 }

        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            guard let values = try? fileURL.resourceValues(forKeys: Set(keys)),
                  values.isRegularFile == true else { continue }
            if let allocated = values.totalFileAllocatedSize ?? values.fileAllocatedSize {
                total += Int64(allocated)
            } else if let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    nonisolated private static func safeDeleteContentsOrPath(path: String, keepRootFolder: Bool) {
        let fm = FileManager.default
        guard fm.fileExists(atPath: path) else { return }

        // Ensure writable permissions first (e.g. Go module cache uses 0444)
        makeWritable(atPath: path)

        if keepRootFolder {
            guard let items = try? fm.contentsOfDirectory(atPath: path) else { return }
            for item in items {
                let full = (path as NSString).appendingPathComponent(item)
                try? fm.removeItem(atPath: full)
            }
        } else {
            do {
                try fm.removeItem(atPath: path)
            } catch {
                // If directory is partially in use (e.g., Chrome open), delete children individually
                if let items = try? fm.contentsOfDirectory(atPath: path) {
                    for item in items {
                        let full = (path as NSString).appendingPathComponent(item)
                        try? fm.removeItem(atPath: full)
                    }
                }
            }
        }
    }

    nonisolated private static func makeWritable(atPath path: String) {
        let fm = FileManager.default
        try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: path)
        guard let enumerator = fm.enumerator(atPath: path) else { return }
        for case let rel as String in enumerator {
            let full = (path as NSString).appendingPathComponent(rel)
            var isDir: ObjCBool = false
            if fm.fileExists(atPath: full, isDirectory: &isDir) {
                let perms = isDir.boolValue ? 0o755 : 0o644
                try? fm.setAttributes([.posixPermissions: perms], ofItemAtPath: full)
            }
        }
    }

    nonisolated private static func findDuplicateVSCodeExtensions(in extensionsDir: String) -> [String] {
        let fm = FileManager.default
        guard let entries = try? fm.contentsOfDirectory(atPath: extensionsDir) else { return [] }

        // Group extension folders by publisher.name (e.g., openai.chatgpt-26.51120.50957-darwin-arm64)
        var groups: [String: [(path: String, modDate: Date)]] = [:]

        for entry in entries {
            if entry.hasPrefix(".") || entry == "extensions.json" { continue }
            let fullPath = (extensionsDir as NSString).appendingPathComponent(entry)
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: fullPath, isDirectory: &isDir), isDir.boolValue else { continue }

            // Match pattern: <publisher.name>-<version>...
            guard let dashIdx = entry.firstIndex(of: "-") else { continue }
            let baseID = String(entry[..<dashIdx])
            guard baseID.contains(".") else { continue }

            let attrs = try? fm.attributesOfItem(atPath: fullPath)
            let modDate = (attrs?[.modificationDate] as? Date) ?? Date.distantPast
            groups[baseID, default: []].append((fullPath, modDate))
        }

        var oldPaths: [String] = []
        for (_, versions) in groups where versions.count > 1 {
            // Keep the newest by modificationDate (and lexicographically as tie-breaker)
            let sorted = versions.sorted {
                if $0.modDate != $1.modDate {
                    return $0.modDate > $1.modDate
                }
                return $0.path > $1.path
            }
            for older in sorted.dropFirst() {
                oldPaths.append(older.path)
            }
        }
        return oldPaths
    }
}
