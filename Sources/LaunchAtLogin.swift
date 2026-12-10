import Foundation

final class AppSettings: ObservableObject {
    @Published var showDiskInMenuBar: Bool {
        didSet { UserDefaults.standard.set(showDiskInMenuBar, forKey: "showDiskInMenuBar") }
    }
    @Published var showMemoryInMenuBar: Bool {
        didSet { UserDefaults.standard.set(showMemoryInMenuBar, forKey: "showMemoryInMenuBar") }
    }
    @Published var showCPUInMenuBar: Bool {
        didSet { UserDefaults.standard.set(showCPUInMenuBar, forKey: "showCPUInMenuBar") }
    }
    @Published var lowDiskWarningGB: Double {
        didSet { UserDefaults.standard.set(lowDiskWarningGB, forKey: "lowDiskWarningGB") }
    }
    @Published var launchAtLogin: Bool {
        didSet {
            LaunchAtLoginManager.setEnabled(launchAtLogin)
        }
    }

    init() {
        let d = UserDefaults.standard
        self.showDiskInMenuBar = d.object(forKey: "showDiskInMenuBar") as? Bool ?? true
        self.showMemoryInMenuBar = d.object(forKey: "showMemoryInMenuBar") as? Bool ?? true
        self.showCPUInMenuBar = d.object(forKey: "showCPUInMenuBar") as? Bool ?? false
        self.lowDiskWarningGB = d.object(forKey: "lowDiskWarningGB") as? Double ?? 15.0
        self.launchAtLogin = LaunchAtLoginManager.isEnabled()
    }
}

enum LaunchAtLoginManager {
    private static let label = "com.pulsebar.app"
    private static var plistURL: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/LaunchAgents/\(label).plist")
    }

    static func isEnabled() -> Bool {
        FileManager.default.fileExists(atPath: plistURL.path)
    }

    static func setEnabled(_ enabled: Bool) {
        let fm = FileManager.default
        if enabled {
            let dir = plistURL.deletingLastPathComponent()
            try? fm.createDirectory(at: dir, withIntermediateDirectories: true)

            let execPath = Bundle.main.executablePath ?? "/Applications/PulseBar.app/Contents/MacOS/PulseBar"
            let plist: [String: Any] = [
                "Label": label,
                "ProgramArguments": [execPath],
                "RunAtLoad": true,
                "KeepAlive": false
            ]
            if let data = try? PropertyListSerialization.data(fromPropertyList: plist, format: .xml, options: 0) {
                try? data.write(to: plistURL, options: .atomic)
            }
        } else {
            try? fm.removeItem(at: plistURL)
        }
    }
}
