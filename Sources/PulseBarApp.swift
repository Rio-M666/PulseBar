import SwiftUI
import AppKit
import Combine

@main
struct PulseBarApp {
    static func main() {
        let app = NSApplication.shared
        app.setActivationPolicy(.accessory)
        let delegate = AppDelegate()
        app.delegate = delegate
        app.run()
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var popover: NSPopover!
    private var eventMonitor: Any?

    private let monitor = SystemMonitor()
    private let cleaner = CacheCleaner()
    private let focus = FocusManager()
    private let settings = AppSettings()
    private var cancellables = Set<AnyCancellable>()

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)

        if let button = statusItem.button {
            button.action = #selector(handleStatusBarClick(_:))
            button.target = self
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
        }

        let contentView = DashboardView(
            monitor: monitor,
            cleaner: cleaner,
            focus: focus,
            settings: settings
        )

        popover = NSPopover()
        popover.contentSize = NSSize(width: 390, height: 530)
        popover.behavior = .transient
        popover.animates = true
        popover.contentViewController = NSHostingController(rootView: contentView)

        bindMenuBarUpdates()
        updateStatusBarTitle()

        // Close popover when user clicks outside
        eventMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            guard let self, self.popover.isShown else { return }
            self.popover.performClose(nil)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        if let eventMonitor {
            NSEvent.removeMonitor(eventMonitor)
        }
    }

    private func bindMenuBarUpdates() {
        monitor.$disk
            .combineLatest(monitor.$memory, monitor.$cpuUsagePercent)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _, _ in
                self?.updateStatusBarTitle()
            }
            .store(in: &cancellables)

        focus.$remainingSeconds
            .combineLatest(focus.$isRunning, focus.$preventSleepEnabled)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _, _ in
                self?.updateStatusBarTitle()
            }
            .store(in: &cancellables)

        settings.$showDiskInMenuBar
            .combineLatest(settings.$showMemoryInMenuBar, settings.$showCPUInMenuBar, settings.$lowDiskWarningGB)
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _, _, _ in
                self?.updateStatusBarTitle()
            }
            .store(in: &cancellables)
    }

    private func updateStatusBarTitle() {
        guard let button = statusItem.button else { return }

        let isLowDisk = monitor.disk.availableGB > 0 && monitor.disk.availableGB < settings.lowDiskWarningGB

        // Choose crisp SF Symbol
        let symbolName: String
        if isLowDisk {
            symbolName = "exclamationmark.triangle.fill"
        } else if focus.isRunning {
            symbolName = focus.phase == .work ? "timer" : "cup.and.saucer.fill"
        } else if focus.preventSleepEnabled {
            symbolName = "cup.and.saucer.fill"
        } else {
            symbolName = "waveform.path.ecg"
        }

        let symbolConfig = NSImage.SymbolConfiguration(pointSize: 12.5, weight: .semibold)
        if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "PulseBar")?
            .withSymbolConfiguration(symbolConfig) {
            if isLowDisk {
                image.isTemplate = false
                button.image = image.tinted(with: .systemOrange)
            } else {
                image.isTemplate = true
                button.image = image
            }
        }

        // Compose compact tabular menu bar text
        var parts: [String] = []
        if let focusText = focus.menuBarLabel {
            parts.append(focusText)
        }
        if settings.showDiskInMenuBar && monitor.disk.totalBytes > 0 {
            parts.append(monitor.disk.shortAvailableLabel)
        }
        if settings.showMemoryInMenuBar && monitor.memory.totalBytes > 0 {
            parts.append("\(monitor.memory.usedPercentInt)%")
        }
        if settings.showCPUInMenuBar {
            parts.append(String(format: "CPU %.0f%%", monitor.cpuUsagePercent))
        }

        let titleText = parts.isEmpty ? "" : " " + parts.joined(separator: " · ")
        let font = NSFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
        var attrs: [NSAttributedString.Key: Any] = [.font: font]
        if isLowDisk {
            attrs[.foregroundColor] = NSColor.systemOrange
        }
        button.attributedTitle = NSAttributedString(string: titleText, attributes: attrs)
    }

    @objc private func handleStatusBarClick(_ sender: AnyObject?) {
        guard let event = NSApp.currentEvent else {
            togglePopover()
            return
        }

        if event.type == .rightMouseUp {
            showContextMenu()
        } else {
            togglePopover()
        }
    }

    private func togglePopover() {
        guard let button = statusItem.button else { return }
        if popover.isShown {
            popover.performClose(nil)
        } else {
            monitor.refreshAll()
            popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
            NSApp.activate(ignoringOtherApps: true)
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()
        let toggleSleepTitle = focus.preventSleepEnabled ? "スリープ防止を OFF にする" : "スリープ防止を ON にする"
        let sleepItem = NSMenuItem(title: toggleSleepTitle, action: #selector(menuToggleSleep), keyEquivalent: "")
        sleepItem.target = self
        menu.addItem(sleepItem)

        let refreshItem = NSMenuItem(title: "今すぐ情報を更新", action: #selector(menuRefresh), keyEquivalent: "r")
        refreshItem.target = self
        menu.addItem(refreshItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(title: "PulseBar を終了", action: #selector(menuQuit), keyEquivalent: "q")
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuToggleSleep() {
        focus.togglePreventSleep()
    }

    @objc private func menuRefresh() {
        monitor.refreshAll()
        cleaner.scanAll()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }
}

private extension NSImage {
    func tinted(with color: NSColor) -> NSImage {
        let image = self.copy() as! NSImage
        image.lockFocus()
        color.set()
        let rect = NSRect(origin: .zero, size: image.size)
        rect.fill(using: .sourceAtop)
        image.unlockFocus()
        image.isTemplate = false
        return image
    }
}
