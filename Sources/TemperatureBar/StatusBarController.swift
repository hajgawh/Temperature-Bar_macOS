import AppKit
import ServiceManagement
import TempBarKit

final class StatusBarController: NSObject {
    private let monitor = BatteryMonitor()
    private var statusItem: NSStatusItem?
    private let barView = TempBarView(frame: NSRect(x: 0, y: 0, width: 64, height: 22))
    private var timer: Timer?

    private var b1InfoItem: NSMenuItem?
    private var b2InfoItem: NSMenuItem?
    private var labelToggleItem: NSMenuItem?
    private var loginItem: NSMenuItem?

    private var source: BatteryMonitor.Source {
        get {
            BatteryMonitor.Source(rawValue: UserDefaults.standard.string(forKey: "source") ?? "") ?? .max
        }
        set {
            UserDefaults.standard.set(newValue.rawValue, forKey: "source")
            refresh()
        }
    }

    private var showLabel: Bool {
        get { UserDefaults.standard.bool(forKey: "showLabel") }
        set {
            UserDefaults.standard.set(newValue, forKey: "showLabel")
            barView.showLabel = newValue
            statusItem?.length = newValue ? 106 : 64
        }
    }

    func start() {
        let initialLabel = UserDefaults.standard.object(forKey: "showLabel") as? Bool ?? false
        let item = NSStatusBar.system.statusItem(withLength: initialLabel ? 106 : 64)
        statusItem = item
        item.autosaveName = "TemperatureBar"

        guard let button = item.button else { return }
        button.image = nil
        barView.frame = NSRect(origin: .zero, size: button.bounds.size)
        barView.autoresizingMask = [.width, .height]
        button.addSubview(barView)
        DispatchQueue.main.async { [weak self] in
            guard let self, let button = self.statusItem?.button else { return }
            self.barView.frame = NSRect(origin: .zero, size: button.bounds.size)
        }

        item.menu = buildMenu()
        barView.showLabel = initialLabel

        refresh()
        let t = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in self?.refresh() }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }

    private func refresh() {
        let reading = monitor.readAll()
        barView.temperature = reading.value(for: source)
    }

    // MARK: - 菜单

    private func buildMenu() -> NSMenu {
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self

        let b1 = NSMenuItem(title: "Battery 1（TB1T）", action: nil, keyEquivalent: "")
        let b2 = NSMenuItem(title: "Battery 2（TB2T）", action: nil, keyEquivalent: "")
        b1.isEnabled = false
        b2.isEnabled = false
        b1InfoItem = b1
        b2InfoItem = b2
        menu.addItem(b1)
        menu.addItem(b2)
        menu.addItem(.separator())

        for src in BatteryMonitor.Source.allCases {
            let item = NSMenuItem(title: src.title, action: #selector(selectSource(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = src.rawValue
            menu.addItem(item)
        }
        menu.addItem(.separator())

        let label = NSMenuItem(title: "显示温度数值", action: #selector(toggleLabel(_:)), keyEquivalent: "")
        label.target = self
        menu.addItem(label)
        labelToggleItem = label

        let login = NSMenuItem(title: "登录时自动启动", action: #selector(toggleLogin(_:)), keyEquivalent: "")
        login.target = self
        menu.addItem(login)
        loginItem = login

        menu.addItem(.separator())
        let quit = NSMenuItem(title: "退出 Temperature Bar", action: #selector(quit), keyEquivalent: "q")
        quit.target = self
        menu.addItem(quit)

        return menu
    }

    @objc private func selectSource(_ sender: NSMenuItem) {
        guard let raw = sender.representedObject as? String,
              let src = BatteryMonitor.Source(rawValue: raw) else { return }
        source = src
    }

    @objc private func toggleLabel(_ sender: NSMenuItem) {
        showLabel.toggle()
    }

    @objc private func toggleLogin(_ sender: NSMenuItem) {
        let service = SMAppService.mainApp
        do {
            if sender.state == .on {
                try service.unregister()
            } else {
                try service.register()
            }
        } catch {
            NSLog("TemperatureBar login item error: \(error.localizedDescription)")
        }
    }

    @objc private func quit() {
        NSApp.terminate(nil)
    }
}

extension StatusBarController: NSMenuDelegate {
    func menuNeedsUpdate(_ menu: NSMenu) {
        let reading = monitor.readAll()
        func fmt(_ v: Double?) -> String { v.map { String(format: "%.1f °C", $0) } ?? "不可用" }

        b1InfoItem?.title = "Battery 1（TB1T）：\(fmt(reading.battery1))"
        b2InfoItem?.title = "Battery 2（TB2T）：\(fmt(reading.battery2))"

        for item in menu.items {
            if let raw = item.representedObject as? String,
               let src = BatteryMonitor.Source(rawValue: raw) {
                item.state = src == source ? .on : .off
            }
        }
        labelToggleItem?.state = showLabel ? .on : .off
        loginItem?.state = SMAppService.mainApp.status == .enabled ? .on : .off
    }
}
