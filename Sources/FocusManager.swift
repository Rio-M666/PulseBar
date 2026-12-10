import Foundation
import AppKit
import IOKit.pwr_mgt

enum FocusPhase: String {
    case work = "集中モード"
    case shortBreak = "小休憩"
    case longBreak = "長休憩"
}

@MainActor
final class FocusManager: ObservableObject {
    @Published var phase: FocusPhase = .work
    @Published var totalSeconds: Int = 25 * 60
    @Published var remainingSeconds: Int = 25 * 60
    @Published var isRunning: Bool = false
    @Published var preventSleepEnabled: Bool = false {
        didSet {
            updateSleepAssertion()
        }
    }
    @Published var autoPreventSleepDuringFocus: Bool = true
    @Published var playSoundOnFinish: Bool = true
    @Published var completedSessionsToday: Int = 0
    @Published var completedMinutesToday: Int = 0
    @Published var statusBanner: String?

    private var timer: Timer?
    private var sleepAssertionID: IOPMAssertionID = 0
    private var hasActiveAssertion: Bool = false

    private let todayKeyPrefix = "PulseBar.FocusStats."

    init() {
        loadTodayStats()
    }

    deinit {
        timer?.invalidate()
        if hasActiveAssertion {
            IOPMAssertionRelease(sleepAssertionID)
        }
    }

    var progress: Double {
        guard totalSeconds > 0 else { return 0 }
        return Double(totalSeconds - remainingSeconds) / Double(totalSeconds)
    }

    var formattedRemaining: String {
        let mins = remainingSeconds / 60
        let secs = remainingSeconds % 60
        return String(format: "%02d:%02d", mins, secs)
    }

    var menuBarLabel: String? {
        guard isRunning else { return nil }
        let icon = phase == .work ? "●" : "☕"
        return "\(icon) \(formattedRemaining)"
    }

    func selectPreset(minutes: Int, phase: FocusPhase) {
        pause()
        self.phase = phase
        self.totalSeconds = minutes * 60
        self.remainingSeconds = minutes * 60
        self.statusBanner = nil
    }

    func toggleStartPause() {
        if isRunning {
            pause()
        } else {
            start()
        }
    }

    func start() {
        if remainingSeconds <= 0 {
            remainingSeconds = totalSeconds
        }
        isRunning = true
        statusBanner = nil
        if autoPreventSleepDuringFocus && phase == .work {
            preventSleepEnabled = true
        }
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
        if let timer {
            RunLoop.main.add(timer, forMode: .common)
        }
    }

    func pause() {
        isRunning = false
        timer?.invalidate()
        timer = nil
    }

    func reset() {
        pause()
        remainingSeconds = totalSeconds
        statusBanner = nil
    }

    func togglePreventSleep() {
        preventSleepEnabled.toggle()
    }

    private func tick() {
        if remainingSeconds > 1 {
            remainingSeconds -= 1
        } else {
            remainingSeconds = 0
            finishSession()
        }
    }

    private func finishSession() {
        pause()
        if phase == .work {
            completedSessionsToday += 1
            completedMinutesToday += max(totalSeconds / 60, 1)
            saveTodayStats()
            statusBanner = "お疲れさまでした！集中セッション完了です"
        } else {
            statusBanner = "休憩終了！次の集中に入りましょう"
        }

        if playSoundOnFinish {
            NSSound(named: NSSound.Name("Glass"))?.play()
        }

        if autoPreventSleepDuringFocus && phase == .work {
            preventSleepEnabled = false
        }

        sendLocalNotification(
            title: phase == .work ? "PulseBar — 集中完了！" : "PulseBar — 休憩終了",
            body: statusBanner ?? ""
        )
    }

    private func updateSleepAssertion() {
        if preventSleepEnabled {
            if !hasActiveAssertion {
                let reason = "PulseBar Sleep Prevention Active" as CFString
                let result = IOPMAssertionCreateWithName(
                    kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                    IOPMAssertionLevel(kIOPMAssertionLevelOn),
                    reason,
                    &sleepAssertionID
                )
                hasActiveAssertion = (result == kIOReturnSuccess)
            }
        } else {
            if hasActiveAssertion {
                IOPMAssertionRelease(sleepAssertionID)
                hasActiveAssertion = false
                sleepAssertionID = 0
            }
        }
    }

    private func sendLocalNotification(title: String, body: String) {
        let script = "display notification \"\(body.replacingOccurrences(of: "\"", with: "\\\""))\" with title \"\(title.replacingOccurrences(of: "\"", with: "\\\""))\""
        DispatchQueue.global(qos: .utility).async {
            let proc = Process()
            proc.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
            proc.arguments = ["-e", script]
            proc.standardOutput = FileHandle.nullDevice
            proc.standardError = FileHandle.nullDevice
            try? proc.run()
        }
    }

    private func todayString() -> String {
        let fmt = DateFormatter()
        fmt.dateFormat = "yyyy-MM-dd"
        return fmt.string(from: Date())
    }

    private func loadTodayStats() {
        let key = todayKeyPrefix + todayString()
        let defaults = UserDefaults.standard
        completedSessionsToday = defaults.integer(forKey: key + ".sessions")
        completedMinutesToday = defaults.integer(forKey: key + ".minutes")
    }

    private func saveTodayStats() {
        let key = todayKeyPrefix + todayString()
        let defaults = UserDefaults.standard
        defaults.set(completedSessionsToday, forKey: key + ".sessions")
        defaults.set(completedMinutesToday, forKey: key + ".minutes")
    }
}
