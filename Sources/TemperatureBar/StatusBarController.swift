import AppKit
import Combine
import ServiceManagement
import SwiftUI
import UniformTypeIdentifiers
import TempBarKit

final class StatusBarController: NSObject {
    private let monitor = BatteryMonitor()
    private let prefs: Preferences
    private var statusItem: NSStatusItem?
    private let barView = TempBarView(frame: NSRect(x: 0, y: 0, width: TempBarView.compactWidth, height: 22))

    private var timer: Timer?
    private var isPaused = false
    private var isMenuOpen = false
    private var lastRefresh: Date?
    private var lastReading = BatteryMonitor.Reading()
    private var smoother = TemperatureSmoother()
    private var history = SensorHistory()
    private let historyModel = HistoryModel()
    private var cancellables: Set<AnyCancellable> = []
    private var settingsWindow: SettingsWindowController?

    private var b1InfoItem: NSMenuItem?
    private var b2InfoItem: NSMenuItem?
    private var packInfoItem: NSMenuItem?
    private var sourceItems: [NSMenuItem] = []
    private var labelToggleItem: NSMenuItem?
    private var loginItem: NSMenuItem?
    private var exportItem: NSMenuItem?
    private var recordItem: NSMenuItem?
    private var recorder: SensorRecorder?

    init(prefs: Preferences) {
        self.prefs = prefs
        super.init()
    }

    func start() {
        let item = NSStatusBar.system.statusItem(withLength: TempBarView.preferredWidth(showLabel: prefs.showLabel))
        statusItem = item
        item.autosaveName = "TemperatureBar"

        guard let button = item.button else { return }
        button.image = nil
        barView.translatesAutoresizingMaskIntoConstraints = false
        button.addSubview(barView)
        NSLayoutConstraint.activate([
            barView.leadingAnchor.constraint(equalTo: button.leadingAnchor),
            barView.trailingAnchor.constraint(equalTo: button.trailingAnchor),
            barView.topAnchor.constraint(equalTo: button.topAnchor),
            barView.bottomAnchor.constraint(equalTo: button.bottomAnchor),
        ])

        item.menu = buildMenu()
        applyPreferences()
        observePreferences()
        observeSystemSleep()

        refresh()
        startTimer()
    }

    // MARK: - 偏好

    private func observePreferences() {
        // receive(on:) 保证在 @Published 的新值写入之后再读取
        prefs.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.applyPreferences() }
            .store(in: &cancellables)

        prefs.$source
            .dropFirst()
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in
                self?.smoother.reset()
                self?.updateBar(interval: 0)
                self?.updateDescriptions()
            }
            .store(in: &cancellables)

        prefs.$pollInterval
            .dropFirst()
            .removeDuplicates()
            .receive(on: DispatchQueue.main)
            .sink { [weak self] _ in self?.startTimer() }
            .store(in: &cancellables)
    }

    private func applyPreferences() {
        barView.showLabel = prefs.showLabel
        barView.unit = prefs.unit
        barView.palette = prefs.palette
        barView.scale = prefs.scale
        statusItem?.length = TempBarView.preferredWidth(showLabel: prefs.showLabel)

        historyModel.source = prefs.source
        historyModel.unit = prefs.unit
        historyModel.scale = prefs.scale
        historyModel.palette = prefs.palette
        updateDescriptions()
    }

    // MARK: - 轮询

    private func startTimer() {
        timer?.invalidate()
        timer = nil
        guard !isPaused else { return }
        let interval = prefs.pollInterval
        let t = Timer(timeInterval: interval, repeats: true) { [weak self] _ in self?.refresh() }
        // 允许系统合并唤醒，降低能耗
        t.tolerance = max(0.2, interval * 0.25)
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    /// 息屏 / 睡眠时停止轮询，唤醒后立即刷新
    private func observeSystemSleep() {
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] {
            center.addObserver(self, selector: #selector(pausePolling), name: name, object: nil)
        }
        for name in [NSWorkspace.screensDidWakeNotification, NSWorkspace.didWakeNotification] {
            center.addObserver(self, selector: #selector(resumePolling), name: name, object: nil)
        }
    }

    @objc private func pausePolling() {
        isPaused = true
        history.interrupt()
        timer?.invalidate()
        timer = nil
    }

    @objc private func resumePolling() {
        guard isPaused else { return }
        isPaused = false
        smoother.reset()
        refresh()
        startTimer()
    }

    private func refresh() {
        let now = Date()
        let interval = lastRefresh.map { now.timeIntervalSince($0) } ?? prefs.pollInterval
        lastRefresh = now

        lastReading = monitor.readAll(includeRegistry: isMenuOpen)
        history.append(lastReading, at: now, pollInterval: prefs.pollInterval)
        if let recorder, let sample = history.samples.last {
            do {
                try recorder.append(sample)
            } catch {
                self.recorder = nil
                try? recorder.close()
                showRecordingError(error)
            }
        }
        updateBar(interval: interval)
        updateDescriptions()
        if isMenuOpen {
            historyModel.samples = history.samples
            updateMenuInfo()
        }
    }

    private func updateBar(interval: TimeInterval) {
        let raw = lastReading.value(for: prefs.source)

        let display: Double?
        if prefs.smoothing {
            display = smoother.add(raw, interval: interval)
        } else {
            smoother.reset()
            display = raw
        }
        barView.temperature = display
    }

    // MARK: - Tooltip / 无障碍

    private func formatted(_ value: Double?) -> String {
        value.map { prefs.unit.format($0) } ?? String(localized: "不可用")
    }

    private func updateDescriptions() {
        guard let button = statusItem?.button else { return }
        let reading = lastReading
        var lines = [
            String(localized: "Battery 1（TB1T）：\(formatted(reading.battery1))"),
            String(localized: "Battery 2（TB2T）：\(formatted(reading.battery2))"),
        ]
        if reading.isUsingFallback(for: prefs.source) {
            lines.append(String(localized: "电池包（IORegistry）：\(formatted(reading.pack))"))
            lines.append(String(localized: "（SMC 不可用，使用 IORegistry 数据）"))
        }
        button.setAccessibilityLabel(String(localized: "电池温度：\(formatted(barView.temperature))"))
        button.setAccessibilityHelp(lines.joined(separator: "，"))
    }

    // MARK: - 菜单

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self

        let b1 = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        let b2 = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        let pack = NSMenuItem(title: "", action: nil, keyEquivalent: "")
        for info in [b1, b2, pack] {
            info.isEnabled = false
            menu.addItem(info)
        }
        b1InfoItem = b1
        b2InfoItem = b2
        packInfoItem = pack

        let chartItem = NSMenuItem()
        let hosting = NSHostingView(rootView: HistoryChartView(model: historyModel))
        hosting.frame = NSRect(origin: .zero, size: HistoryChartView.size)
        chartItem.view = hosting
        menu.addItem(chartItem)
        menu.addItem(.separator())

        sourceItems = BatteryMonitor.Source.allCases.map { src in
            let item = NSMenuItem(title: src.localizedTitle, action: #selector(selectSource(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = src.rawValue
            menu.addItem(item)
            return item
        }
        menu.addItem(.separator())

        let label = NSMenuItem(title: String(localized: "显示温度数值"), action: #selector(toggleLabel(_:)), keyEquivalent: "")
        label.target = self
        menu.addItem(label)
        labelToggleItem = label

        let login = NSMenuItem(title: String(localized: "登录时自动启动"), action: #selector(toggleLogin(_:)), keyEquivalent: "")
        login.target = self
        menu.addItem(login)
        loginItem = login

        let export = NSMenuItem(title: String(localized: "导出最近 30 分钟…"),
                                action: #selector(exportHistory), keyEquivalent: "")
        export.target = self
        exportItem = export
        menu.addItem(export)

        let record = NSMenuItem(title: "", action: #selector(toggleRecording), keyEquivalent: "")
        record.target = self
        recordItem = record
        menu.addItem(record)
        menu.addItem(.separator())

        let settings = NSMenuItem(title: String(localized: "设置…"), action: #selector(openSettings), keyEquivalent: ",")
        settings.target = self
        menu.addItem(settings)

        menu.addItem(.separator())
        let quit = NSMenuItem(title: String(localized: "退出 Temperature Bar"), action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        return menu
    }

    private func updateMenuInfo() {
        let reading = lastReading
        historyModel.latest = reading
        b1InfoItem?.title = String(localized: "Battery 1（TB1T）：\(formatted(reading.battery1))")
        b2InfoItem?.title = String(localized: "Battery 2（TB2T）：\(formatted(reading.battery2))")
        packInfoItem?.title = String(localized: "电池包（IORegistry）：\(formatted(reading.pack))")

        for item in sourceItems {
            guard let raw = item.representedObject as? String,
                  let src = BatteryMonitor.Source(rawValue: raw) else { continue }
            item.state = src == prefs.source ? .on : .off
            // 本机没有该传感器时置灰（当前选中项保持可见可点，便于切走）
            item.isEnabled = reading.isAvailable(src) || src == prefs.source
        }
        labelToggleItem?.state = prefs.showLabel ? .on : .off
        exportItem?.isEnabled = !history.samples.isEmpty
        recordItem?.title = recorder == nil ? String(localized: "开始连续记录…") : String(localized: "停止连续记录")
        recordItem?.state = recorder == nil ? .off : .on
        updateLoginItem()
    }

    private func updateLoginItem() {
        switch SMAppService.mainApp.status {
        case .enabled:
            loginItem?.state = .on
            loginItem?.title = String(localized: "登录时自动启动")
        case .requiresApproval:
            loginItem?.state = .mixed
            loginItem?.title = String(localized: "登录时自动启动（待批准）")
        default:
            loginItem?.state = .off
            loginItem?.title = String(localized: "登录时自动启动")
        }
    }

    @objc private func selectSource(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let src = BatteryMonitor.Source(rawValue: raw) else { return }
        prefs.source = src
    }

    @objc private func toggleLabel(_ sender: NSMenuItem) {
        prefs.showLabel.toggle()
    }

    @objc private func openSettings() {
        if settingsWindow == nil {
            settingsWindow = SettingsWindowController(prefs: prefs)
        }
        settingsWindow?.present()
    }

    // MARK: - CSV

    private func csvDestination(prefix: String) -> URL? {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [.commaSeparatedText]
        panel.canCreateDirectories = true
        let timestamp = Date().ISO8601Format().replacingOccurrences(of: ":", with: "-")
        panel.nameFieldStringValue = "TemperatureBar-\(prefix)-\(timestamp).csv"
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }

    @objc private func exportHistory() {
        history.prune()
        let snapshot = history.samples
        guard !snapshot.isEmpty, let url = csvDestination(prefix: "30min") else { return }
        if let recorder, recorder.isRecording(to: url) {
            let alert = NSAlert()
            alert.messageText = String(localized: "此文件正在记录中，请选择其他文件名。")
            alert.runModal()
            return
        }
        do {
            try SensorCSV.export(snapshot, to: url)
        } catch {
            showRecordingError(error)
        }
    }

    @objc private func toggleRecording() {
        do {
            if let recorder {
                self.recorder = nil
                try recorder.close()
            } else if let url = csvDestination(prefix: "session") {
                recorder = try SensorRecorder(url: url)
            }
        } catch {
            showRecordingError(error)
        }
    }

    private func showRecordingError(_ error: Error) {
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "无法写入 CSV 文件")
        alert.informativeText = error.localizedDescription
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    // MARK: - 登录项

    @objc private func toggleLogin(_ sender: NSMenuItem) {
        let service = SMAppService.mainApp
        do {
            switch service.status {
            case .enabled:
                try service.unregister()
            case .requiresApproval:
                // 已注册但等待用户批准：直接带用户去系统设置
                promptForLoginApproval()
                return
            default:
                try service.register()
            }
        } catch {
            showLoginError(error)
            return
        }
        if service.status == .requiresApproval {
            promptForLoginApproval()
        }
    }

    private func promptForLoginApproval() {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = String(localized: "需要在系统设置中批准")
        alert.informativeText = String(localized: "请在「系统设置 › 通用 › 登录项」中允许 Temperature Bar 在登录时启动。")
        alert.addButton(withTitle: String(localized: "打开系统设置"))
        alert.addButton(withTitle: String(localized: "取消"))
        if alert.runModal() == .alertFirstButtonReturn {
            SMAppService.openSystemSettingsLoginItems()
        }
    }

    private func showLoginError(_ error: Error) {
        NSLog("TemperatureBar login item error: \(error.localizedDescription)")
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = String(localized: "无法更改登录项")
        alert.informativeText = error.localizedDescription
        alert.addButton(withTitle: String(localized: "好"))
        alert.runModal()
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

extension StatusBarController: NSMenuDelegate {
    func menuWillOpen(_ menu: NSMenu) {
        isMenuOpen = true
        lastReading = monitor.readAll(includeRegistry: true)
        history.prune()
        historyModel.samples = history.samples
        updateMenuInfo()
    }

    func menuDidClose(_ menu: NSMenu) {
        isMenuOpen = false
    }
}
