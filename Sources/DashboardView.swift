import SwiftUI

enum DashboardTab: String, CaseIterable {
    case monitor = "モニター"
    case cleaner = "掃除"
    case focus = "集中"
    case settings = "設定"

    var icon: String {
        switch self {
        case .monitor: return "gauge.with.dots.needle.67percent"
        case .cleaner: return "sparkles"
        case .focus: return "timer"
        case .settings: return "slider.horizontal.3"
        }
    }
}

struct DashboardView: View {
    @ObservedObject var monitor: SystemMonitor
    @ObservedObject var cleaner: CacheCleaner
    @ObservedObject var focus: FocusManager
    @ObservedObject var settings: AppSettings

    @State private var activeTab: DashboardTab = .monitor
    @State private var confirmingPID: Int32?
    @State private var processFeedback: String?

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().opacity(0.4)
            tabPicker
                .padding(.horizontal, 12)
                .padding(.vertical, 8)

            Group {
                switch activeTab {
                case .monitor:
                    monitorTab
                case .cleaner:
                    cleanerTab
                case .focus:
                    focusTab
                case .settings:
                    settingsTab
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: 390, height: 530)
        .background(VisualEffectBackground())
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 8) {
            ZStack {
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [Color.cyan, Color.blue, Color.indigo],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 24, height: 24)
                Image(systemName: "waveform.path.ecg")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(.white)
            }

            VStack(alignment: .leading, spacing: 0) {
                Text("PulseBar")
                    .font(.system(size: 13, weight: .bold))
                Text(headerSubtitle)
                    .font(.system(size: 10))
                    .foregroundColor(.secondary)
            }

            Spacer()

            Button(action: { focus.togglePreventSleep() }) {
                HStack(spacing: 4) {
                    Image(systemName: focus.preventSleepEnabled ? "cup.and.saucer.fill" : "cup.and.saucer")
                        .font(.system(size: 11))
                    Text(focus.preventSleepEnabled ? "スリープ防止中" : "スリープ防止")
                        .font(.system(size: 10.5, weight: .medium))
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(
                    Capsule()
                        .fill(focus.preventSleepEnabled ? Color.orange.opacity(0.22) : Color.primary.opacity(0.07))
                )
                .overlay(
                    Capsule()
                        .stroke(focus.preventSleepEnabled ? Color.orange.opacity(0.6) : Color.clear, lineWidth: 1)
                )
                .foregroundColor(focus.preventSleepEnabled ? .orange : .primary)
            }
            .buttonStyle(.plain)
            .help("Mac のディスプレイ・システムスリープを防止します")

            Button(action: {
                monitor.refreshAll()
                if activeTab == .cleaner {
                    cleaner.scanAll()
                }
            }) {
                Image(systemName: "arrow.clockwise")
                    .font(.system(size: 12, weight: .medium))
                    .foregroundColor(.secondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Color.primary.opacity(0.06)))
            }
            .buttonStyle(.plain)
            .help("最新情報に更新")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
    }

    private var headerSubtitle: String {
        if focus.isRunning {
            return "\(focus.phase.rawValue) 残り \(focus.formattedRemaining)"
        }
        return "空き \(monitor.disk.shortAvailableLabel) ・ メモリ \(monitor.memory.usedPercentInt)%"
    }

    // MARK: - Tab Picker

    private var tabPicker: some View {
        HStack(spacing: 4) {
            ForEach(DashboardTab.allCases, id: \.self) { tab in
                let isSelected = (activeTab == tab)
                Button(action: {
                    withAnimation(.easeInOut(duration: 0.15)) {
                        activeTab = tab
                    }
                    if tab == .cleaner && cleaner.totalReclaimableBytes == 0 && !cleaner.isScanning {
                        cleaner.scanAll()
                    }
                }) {
                    HStack(spacing: 4) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 11))
                        Text(tab.rawValue)
                            .font(.system(size: 11.5, weight: isSelected ? .semibold : .regular))
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 6)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isSelected ? Color.accentColor.opacity(0.18) : Color.clear)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .stroke(isSelected ? Color.accentColor.opacity(0.45) : Color.clear, lineWidth: 1)
                    )
                    .foregroundColor(isSelected ? .accentColor : .secondary)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }

    // MARK: - Tab 1: Monitor

    private var monitorTab: some View {
        ScrollView {
            VStack(spacing: 10) {
                // Disk card
                diskCard

                // Memory + CPU row
                HStack(spacing: 10) {
                    memoryCard
                    cpuCard
                }

                // Network mini bar
                networkBar

                // Heavy processes card
                processesCard
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
    }

    private var isLowDisk: Bool {
        monitor.disk.availableGB > 0 && monitor.disk.availableGB < settings.lowDiskWarningGB
    }

    private var diskCard: some View {
        let barColor: Color = isLowDisk ? .red : (monitor.disk.usedFraction > 0.85 ? .orange : .cyan)
        return VStack(alignment: .leading, spacing: 7) {
            HStack {
                Label("ストレージ (Macintosh HD)", systemImage: "internaldrive")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                if isLowDisk {
                    Text("空き少なめ")
                        .font(.system(size: 10, weight: .bold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.red.opacity(0.18)))
                        .foregroundColor(.red)
                }
                Text("空き \(formatBytes(monitor.disk.availableBytes))")
                    .font(.system(size: 12, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(isLowDisk ? .red : .primary)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    Capsule()
                        .fill(
                            LinearGradient(
                                colors: [barColor.opacity(0.8), barColor],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .frame(width: max(6, geo.size.width * monitor.disk.usedFraction))
                }
            }
            .frame(height: 8)

            HStack {
                Text("使用中 \(formatBytes(monitor.disk.usedBytes)) / \(formatBytes(monitor.disk.totalBytes))")
                    .font(.system(size: 10.5))
                    .foregroundColor(.secondary)
                    .monospacedDigit()
                Spacer()
                if cleaner.totalReclaimableBytes > 10_000_000 {
                    Button(action: { activeTab = .cleaner }) {
                        Text("掃除可能 \(formatBytes(cleaner.totalReclaimableBytes)) →")
                            .font(.system(size: 10.5, weight: .semibold))
                            .foregroundColor(.accentColor)
                    }
                    .buttonStyle(.plain)
                }
            }
        }
        .padding(11)
        .cardStyle()
    }

    private var memoryCard: some View {
        let pct = monitor.memory.usedPercentInt
        let color: Color = pct >= 85 ? .red : (pct >= 72 ? .orange : .green)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "memorychip")
                    .font(.system(size: 11))
                    .foregroundColor(color)
                Text("メモリ")
                    .font(.system(size: 11.5, weight: .semibold))
                Spacer()
                Text("\(pct)%")
                    .font(.system(size: 13, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(color)
            }

            GeometryReader { geo in
                ZStack(alignment: .leading) {
                    Capsule().fill(Color.primary.opacity(0.1))
                    Capsule()
                        .fill(color)
                        .frame(width: max(4, geo.size.width * monitor.memory.usedFraction))
                }
            }
            .frame(height: 6)

            Text("\(formatMemoryBytes(monitor.memory.usedBytes)) / \(formatMemoryBytes(monitor.memory.totalBytes))")
                .font(.system(size: 10))
                .foregroundColor(.secondary)
                .monospacedDigit()

            HStack(spacing: 6) {
                Text("確保 \(formatMemoryBytes(monitor.memory.wiredBytes))")
                Text("圧縮 \(formatMemoryBytes(monitor.memory.compressedBytes))")
            }
            .font(.system(size: 9.5))
            .foregroundColor(.secondary.opacity(0.85))
            .monospacedDigit()
            .lineLimit(1)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private var cpuCard: some View {
        let pct = monitor.cpuUsagePercent
        let color: Color = pct >= 80 ? .red : (pct >= 55 ? .orange : .blue)
        return VStack(alignment: .leading, spacing: 6) {
            HStack {
                Image(systemName: "cpu")
                    .font(.system(size: 11))
                    .foregroundColor(color)
                Text("CPU")
                    .font(.system(size: 11.5, weight: .semibold))
                Spacer()
                Text(String(format: "%.0f%%", pct))
                    .font(.system(size: 13, weight: .bold))
                    .monospacedDigit()
                    .foregroundColor(color)
            }

            SparklineView(values: monitor.cpuHistory, color: color)
                .frame(height: 36)
        }
        .padding(10)
        .frame(maxWidth: .infinity, alignment: .leading)
        .cardStyle()
    }

    private var networkBar: some View {
        HStack(spacing: 12) {
            Label("ネットワーク", systemImage: "network")
                .font(.system(size: 11, weight: .medium))
                .foregroundColor(.secondary)
            Spacer()
            HStack(spacing: 3) {
                Image(systemName: "arrow.down")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundColor(.cyan)
                Text(formatSpeed(monitor.network.downloadBytesPerSec))
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
            }
            HStack(spacing: 3) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 9.5, weight: .bold))
                    .foregroundColor(.purple)
                Text(formatSpeed(monitor.network.uploadBytesPerSec))
                    .font(.system(size: 11, weight: .medium))
                    .monospacedDigit()
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 7)
        .cardStyle()
    }

    private var processesCard: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Label("重いプロセス Top 6", systemImage: "flame")
                    .font(.system(size: 12, weight: .semibold))
                Spacer()
                HStack(spacing: 2) {
                    ForEach(ProcessSortMode.allCases, id: \.self) { mode in
                        Button(action: { monitor.sortMode = mode }) {
                            Text(mode.rawValue)
                                .font(.system(size: 10, weight: monitor.sortMode == mode ? .semibold : .regular))
                                .padding(.horizontal, 7)
                                .padding(.vertical, 3)
                                .background(
                                    RoundedRectangle(cornerRadius: 5, style: .continuous)
                                        .fill(monitor.sortMode == mode ? Color.accentColor.opacity(0.2) : Color.clear)
                                )
                                .foregroundColor(monitor.sortMode == mode ? .accentColor : .secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(2)
                .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.06)))
            }

            if let msg = processFeedback {
                Text(msg)
                    .font(.system(size: 10.5))
                    .foregroundColor(.orange)
            }

            VStack(spacing: 4) {
                ForEach(monitor.topProcesses) { proc in
                    HStack(spacing: 8) {
                        Text(proc.name)
                            .font(.system(size: 11.5, weight: .medium))
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text(proc.formattedMemory)
                            .font(.system(size: 10.5))
                            .monospacedDigit()
                            .foregroundColor(monitor.sortMode == .memory ? .primary : .secondary)
                            .frame(width: 60, alignment: .trailing)
                        Text(String(format: "%.1f%%", proc.cpuPercent))
                            .font(.system(size: 10.5))
                            .monospacedDigit()
                            .foregroundColor(monitor.sortMode == .cpu ? .primary : .secondary)
                            .frame(width: 44, alignment: .trailing)

                        if confirmingPID == proc.id {
                            Button(action: {
                                let ok = monitor.terminateProcess(proc, force: false)
                                processFeedback = ok ? "\(proc.name) に終了シグナルを送りました" : "\(proc.name) を終了できませんでした（権限不足）"
                                confirmingPID = nil
                                DispatchQueue.main.asyncAfter(deadline: .now() + 3) {
                                    processFeedback = nil
                                }
                            }) {
                                Text("終了")
                                    .font(.system(size: 10, weight: .bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Capsule().fill(Color.red))
                                    .foregroundColor(.white)
                            }
                            .buttonStyle(.plain)
                        } else {
                            Button(action: {
                                confirmingPID = proc.id
                                DispatchQueue.main.asyncAfter(deadline: .now() + 3.5) {
                                    if confirmingPID == proc.id {
                                        confirmingPID = nil
                                    }
                                }
                            }) {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 12))
                                    .foregroundColor(.secondary.opacity(0.6))
                            }
                            .buttonStyle(.plain)
                            .help("クリックして終了確認")
                        }
                    }
                    .padding(.vertical, 3)
                    .padding(.horizontal, 6)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.03)))
                }
            }
        }
        .padding(11)
        .cardStyle()
    }

    // MARK: - Tab 2: Cache Cleaner

    private var cleanerTab: some View {
        VStack(spacing: 10) {
            // Summary banner
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("安全に掃除できるキャッシュ")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(.secondary)
                    if cleaner.isScanning {
                        HStack(spacing: 6) {
                            ProgressView().controlSize(.small)
                            Text("スキャン中...")
                                .font(.system(size: 14, weight: .bold))
                        }
                    } else {
                        Text(formatBytes(cleaner.totalReclaimableBytes))
                            .font(.system(size: 20, weight: .bold))
                            .monospacedDigit()
                            .foregroundColor(cleaner.totalReclaimableBytes > 0 ? .cyan : .secondary)
                    }
                }
                Spacer()
                Button(action: { cleaner.scanAll() }) {
                    Label("再スキャン", systemImage: "magnifyingglass")
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 5)
                        .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.08)))
                }
                .buttonStyle(.plain)
                .disabled(cleaner.isScanning || cleaner.isCleaning)
            }
            .padding(11)
            .cardStyle()
            .padding(.horizontal, 12)

            if let msg = cleaner.lastCleanupMessage {
                HStack(spacing: 6) {
                    Image(systemName: "checkmark.circle.fill")
                        .foregroundColor(.green)
                    Text(msg)
                        .font(.system(size: 11.5, weight: .semibold))
                    Spacer()
                }
                .padding(.horizontal, 11)
                .padding(.vertical, 7)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color.green.opacity(0.15)))
                .padding(.horizontal, 12)
            }

            // Categories list
            ScrollView {
                VStack(spacing: 6) {
                    ForEach(cleaner.categories) { cat in
                        Button(action: { cleaner.toggleSelection(for: cat.id) }) {
                            HStack(spacing: 10) {
                                Image(systemName: cat.isSelected ? "checkmark.square.fill" : "square")
                                    .font(.system(size: 15))
                                    .foregroundColor(cat.isSelected ? .accentColor : .secondary)

                                Image(systemName: cat.icon)
                                    .font(.system(size: 13))
                                    .foregroundColor(.secondary)
                                    .frame(width: 18)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(cat.title)
                                        .font(.system(size: 12, weight: .medium))
                                        .foregroundColor(.primary)
                                        .lineLimit(1)
                                    Text(cat.subtitle)
                                        .font(.system(size: 10))
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                }

                                Spacer()

                                Text(cat.formattedSize)
                                    .font(.system(size: 11.5, weight: .semibold))
                                    .monospacedDigit()
                                    .foregroundColor(cat.sizeBytes > 0 ? .primary : .secondary.opacity(0.6))
                            }
                            .padding(.horizontal, 10)
                            .padding(.vertical, 8)
                            .cardStyle()
                        }
                        .buttonStyle(.plain)
                    }
                }
                .padding(.horizontal, 12)
            }

            // Bottom Action Buttons
            VStack(spacing: 8) {
                Button(action: {
                    cleaner.cleanSelected { _ in
                        monitor.updateDisk()
                    }
                }) {
                    HStack {
                        if cleaner.isCleaning {
                            ProgressView().controlSize(.small)
                            Text("掃除中...")
                        } else {
                            Image(systemName: "trash.fill")
                            Text("選択したキャッシュを削除 (\(formatBytes(cleaner.totalSelectedBytes)))")
                        }
                    }
                    .font(.system(size: 12.5, weight: .bold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .background(
                        RoundedRectangle(cornerRadius: 9, style: .continuous)
                            .fill(cleaner.totalSelectedBytes > 0 && !cleaner.isCleaning ? Color.accentColor : Color.gray.opacity(0.35))
                    )
                    .foregroundColor(.white)
                }
                .buttonStyle(.plain)
                .disabled(cleaner.totalSelectedBytes <= 0 || cleaner.isCleaning || cleaner.isScanning)

                HStack(spacing: 8) {
                    Button(action: { cleaner.openTrashInFinder() }) {
                        Label("ゴミ箱を開く", systemImage: "trash")
                            .font(.system(size: 11))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.07)))
                    }
                    .buttonStyle(.plain)

                    Button(action: { cleaner.openSystemStorageSettings() }) {
                        Label("macOS ストレージ設定", systemImage: "externaldrive")
                            .font(.system(size: 11))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 6)
                            .background(RoundedRectangle(cornerRadius: 7).fill(Color.primary.opacity(0.07)))
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
    }

    // MARK: - Tab 3: Focus Timer

    private var focusTab: some View {
        ScrollView {
            VStack(spacing: 14) {
                // Circular Timer
                ZStack {
                    Circle()
                        .stroke(Color.primary.opacity(0.1), lineWidth: 10)
                    Circle()
                        .trim(from: 0, to: CGFloat(focus.progress))
                        .stroke(
                            AngularGradient(
                                colors: focus.phase == .work ? [.cyan, .blue, .indigo] : [.green, .mint, .teal],
                                center: .center
                            ),
                            style: StrokeStyle(lineWidth: 10, lineCap: .round)
                        )
                        .rotationEffect(.degrees(-90))
                        .animation(.linear(duration: 0.3), value: focus.progress)

                    VStack(spacing: 4) {
                        Text(focus.phase.rawValue)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundColor(focus.phase == .work ? .accentColor : .green)
                        Text(focus.formattedRemaining)
                            .font(.system(size: 36, weight: .bold, design: .rounded))
                            .monospacedDigit()
                        Text(focus.isRunning ? "実行中" : "待機中")
                            .font(.system(size: 10.5))
                            .foregroundColor(.secondary)
                    }
                }
                .frame(width: 170, height: 170)
                .padding(.top, 8)

                if let banner = focus.statusBanner {
                    Text(banner)
                        .font(.system(size: 11.5, weight: .semibold))
                        .foregroundColor(.green)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(Capsule().fill(Color.green.opacity(0.15)))
                }

                // Preset buttons
                HStack(spacing: 6) {
                    presetButton("25分 集中", minutes: 25, phase: .work)
                    presetButton("50分 集中", minutes: 50, phase: .work)
                    presetButton("5分 休憩", minutes: 5, phase: .shortBreak)
                    presetButton("15分 休憩", minutes: 15, phase: .longBreak)
                }

                // Controls
                HStack(spacing: 10) {
                    Button(action: { focus.toggleStartPause() }) {
                        HStack(spacing: 6) {
                            Image(systemName: focus.isRunning ? "pause.fill" : "play.fill")
                            Text(focus.isRunning ? "一時停止" : "スタート")
                        }
                        .font(.system(size: 13, weight: .bold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(focus.isRunning ? Color.orange : Color.accentColor)
                        )
                        .foregroundColor(.white)
                    }
                    .buttonStyle(.plain)

                    Button(action: { focus.reset() }) {
                        Image(systemName: "arrow.counterclockwise")
                            .font(.system(size: 13, weight: .semibold))
                            .frame(width: 40, height: 36)
                            .background(RoundedRectangle(cornerRadius: 9).fill(Color.primary.opacity(0.08)))
                    }
                    .buttonStyle(.plain)
                    .help("リセット")
                }

                // Options card
                VStack(spacing: 8) {
                    Toggle("集中中はスリープ防止を自動 ON", isOn: $focus.autoPreventSleepDuringFocus)
                        .font(.system(size: 12))
                    Toggle("完了時にサウンドと通知でお知らせ", isOn: $focus.playSoundOnFinish)
                        .font(.system(size: 12))
                }
                .padding(11)
                .cardStyle()

                // Today's summary
                HStack {
                    Label("今日の集中記録", systemImage: "flame.fill")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundColor(.orange)
                    Spacer()
                    Text("\(focus.completedSessionsToday) セッション / \(focus.completedMinutesToday) 分")
                        .font(.system(size: 12, weight: .bold))
                        .monospacedDigit()
                }
                .padding(11)
                .cardStyle()
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
    }

    private func presetButton(_ label: String, minutes: Int, phase: FocusPhase) -> some View {
        let isActive = (focus.totalSeconds == minutes * 60 && focus.phase == phase)
        return Button(action: { focus.selectPreset(minutes: minutes, phase: phase) }) {
            Text(label)
                .font(.system(size: 10.5, weight: isActive ? .bold : .medium))
                .frame(maxWidth: .infinity)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(isActive ? Color.accentColor.opacity(0.2) : Color.primary.opacity(0.06))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .stroke(isActive ? Color.accentColor.opacity(0.5) : Color.clear, lineWidth: 1)
                )
                .foregroundColor(isActive ? .accentColor : .primary)
        }
        .buttonStyle(.plain)
    }

    // MARK: - Tab 4: Settings

    private var settingsTab: some View {
        ScrollView {
            VStack(spacing: 10) {
                VStack(alignment: .leading, spacing: 10) {
                    Text("メニューバー表示")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.secondary)

                    Toggle("ディスク空き容量を表示", isOn: $settings.showDiskInMenuBar)
                        .font(.system(size: 12.5))
                    Toggle("メモリ使用率 (%) を表示", isOn: $settings.showMemoryInMenuBar)
                        .font(.system(size: 12.5))
                    Toggle("CPU 使用率 (%) を表示", isOn: $settings.showCPUInMenuBar)
                        .font(.system(size: 12.5))

                    Divider().opacity(0.4)

                    HStack {
                        Text("空き容量の警告しきい値")
                            .font(.system(size: 12.5))
                        Spacer()
                        Picker("", selection: $settings.lowDiskWarningGB) {
                            Text("10 GB").tag(10.0)
                            Text("15 GB").tag(15.0)
                            Text("20 GB").tag(20.0)
                            Text("30 GB").tag(30.0)
                        }
                        .pickerStyle(.menu)
                        .frame(width: 90)
                    }
                }
                .padding(12)
                .cardStyle()

                VStack(alignment: .leading, spacing: 10) {
                    Text("システム設定")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundColor(.secondary)

                    Toggle("Mac ログイン時に PulseBar を自動起動", isOn: $settings.launchAtLogin)
                        .font(.system(size: 12.5))
                }
                .padding(12)
                .cardStyle()

                VStack(spacing: 8) {
                    HStack {
                        Text("PulseBar v1.0 (Native SwiftUI)")
                            .font(.system(size: 11))
                            .foregroundColor(.secondary)
                        Spacer()
                    }
                    Button(action: { NSApp.terminate(nil) }) {
                        Label("PulseBar を終了", systemImage: "power")
                            .font(.system(size: 12, weight: .semibold))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 8)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Color.red.opacity(0.15)))
                            .foregroundColor(.red)
                    }
                    .buttonStyle(.plain)
                }
                .padding(12)
                .cardStyle()
            }
            .padding(.horizontal, 12)
            .padding(.bottom, 12)
        }
    }
}

// MARK: - Helper Views

struct SparklineView: View {
    let values: [Double]
    let color: Color

    var body: some View {
        GeometryReader { geo in
            let maxVal: Double = 100.0
            let w = geo.size.width
            let h = geo.size.height
            let count = max(values.count, 2)
            let stepX = w / CGFloat(count - 1)

            ZStack {
                Path { path in
                    for (idx, v) in values.enumerated() {
                        let x = CGFloat(idx) * stepX
                        let y = h - (CGFloat(min(max(v, 0), maxVal) / maxVal) * (h - 4)) - 2
                        if idx == 0 {
                            path.move(to: CGPoint(x: x, y: h))
                            path.addLine(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                    path.addLine(to: CGPoint(x: w, y: h))
                    path.closeSubpath()
                }
                .fill(
                    LinearGradient(
                        colors: [color.opacity(0.32), color.opacity(0.02)],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                )

                Path { path in
                    for (idx, v) in values.enumerated() {
                        let x = CGFloat(idx) * stepX
                        let y = h - (CGFloat(min(max(v, 0), maxVal) / maxVal) * (h - 4)) - 2
                        if idx == 0 {
                            path.move(to: CGPoint(x: x, y: y))
                        } else {
                            path.addLine(to: CGPoint(x: x, y: y))
                        }
                    }
                }
                .stroke(color, style: StrokeStyle(lineWidth: 1.8, lineCap: .round, lineJoin: .round))
            }
        }
    }
}

struct VisualEffectBackground: NSViewRepresentable {
    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = .popover
        view.blendingMode = .behindWindow
        view.state = .active
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {}
}

private extension View {
    func cardStyle() -> some View {
        self
            .background(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .fill(Color.primary.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 11, style: .continuous)
                    .stroke(Color.primary.opacity(0.08), lineWidth: 0.7)
            )
    }
}
