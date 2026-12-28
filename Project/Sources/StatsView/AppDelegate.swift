import AppKit
import SwiftUI
import Combine

final class AppDelegate: NSObject, NSApplicationDelegate {
    private var statusItem: NSStatusItem!
    private var menuBarView: MenuBarMetricsView!
    private var panel: DropdownPanel?
    private var hostingController: NSHostingController<DropdownContainerView>?
    private let monitor = SystemMonitor()
    private var cancellables = Set<AnyCancellable>()
    private var keyMonitor: Any?
    private var outsideClickMonitor: Any?
    private var workspaceObserver: NSObjectProtocol?
    private var resignObserver: NSObjectProtocol?
    private var sleepObservers: [NSObjectProtocol] = []
    private var lastMenuBarMetrics: [MenuBarMetric]?
    private var lastMenuBarAccessibility: String?

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.accessory)
        setupStatusItem()
        bindMonitor()
        monitor.start()

        workspaceObserver = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                    as? NSRunningApplication,
                  app.processIdentifier != ProcessInfo.processInfo.processIdentifier else {
                return
            }
            self?.hidePanel(sample: false)
        }

        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.screensDidSleepNotification, NSWorkspace.willSleepNotification] {
            sleepObservers.append(
                center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    self?.hidePanel(sample: false)
                }
            )
        }

        resignObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didResignActiveNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.hidePanel(sample: false)
        }
    }

    func applicationWillTerminate(_ notification: Notification) {
        monitor.persistState()
    }

    deinit {
        let center = NSWorkspace.shared.notificationCenter
        for observer in sleepObservers {
            center.removeObserver(observer)
        }
        if let workspaceObserver {
            center.removeObserver(workspaceObserver)
        }
        if let resignObserver {
            NotificationCenter.default.removeObserver(resignObserver)
        }
    }

    private func setupStatusItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: 122)
        guard let button = statusItem.button else { return }
        button.target = self
        button.action = #selector(togglePanel(_:))
        button.title = ""
        button.image = nil

        menuBarView = MenuBarMetricsView(frame: NSRect(x: 0, y: 0, width: 122, height: 22))
        menuBarView.autoresizingMask = [.height]
        button.addSubview(menuBarView)
        refreshMenuBar()
    }

    private func bindMonitor() {
        Publishers.CombineLatest3(
            monitor.$snapshot,
            monitor.$topBarElements,
            monitor.$highlightMenuBarValues
        )
            .receive(on: RunLoop.main)
            .sink { [weak self] _, _, _ in
                guard let self else { return }
                self.refreshMenuBar()
                if self.panel?.isVisible == true {
                    self.resizePanel()
                }
            }
            .store(in: &cancellables)
    }

    private func refreshMenuBar() {
        guard let button = statusItem?.button, let view = menuBarView else { return }
        let metrics = monitor.menuBarMetrics
        guard metrics != lastMenuBarMetrics else { return }
        lastMenuBarMetrics = metrics
        view.update(metrics: metrics)

        let width = view.requiredWidth
        if abs(statusItem.length - width) > 0.5 {
            statusItem.length = width
            view.frame = NSRect(x: 0, y: 0, width: width, height: button.bounds.height)
        }

        let description = metrics
            .map { "\($0.accessibilityLabel) \($0.value)" }
            .joined(separator: ", ")
        if description != lastMenuBarAccessibility {
            lastMenuBarAccessibility = description
            button.setAccessibilityLabel(L10n.format("accessibility.menuBar", description))
        }
    }

    @objc private func togglePanel(_ sender: Any?) {
        if panel?.isVisible == true {
            hidePanel()
        } else {
            showPanel()
        }
    }

    private func showPanel() {
        guard let button = statusItem.button, let window = button.window else { return }
        monitor.setPanelVisible(true)

        let controller: NSHostingController<DropdownContainerView>
        if let hostingController {
            controller = hostingController
        } else {
            let root = DropdownContainerView(monitor: monitor) { [weak self] in
                self?.resizePanel()
            }
            let created = NSHostingController(rootView: root)
            hostingController = created
            controller = created
        }

        controller.view.layoutSubtreeIfNeeded()
        let fitting = controller.view.fittingSize
        guard fitting.width > 0, fitting.height > 0 else { return }
        let size = NSSize(width: max(340, fitting.width), height: fitting.height)

        let panel = self.panel ?? makePanel(controller: controller)
        self.panel = panel
        panel.setContentSize(size)
        controller.view.frame = NSRect(origin: .zero, size: size)
        positionPanel(panel, size: size, button: button, window: window)
        NSApp.activate()
        panel.makeKeyAndOrderFront(nil)
        panel.makeKey()
        installEventMonitors()

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self, self.panel?.isVisible == true, NSApp.isActive else { return }
            self.panel?.makeKey()
        }
    }

    private func installEventMonitors() {
        removeEventMonitors()

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53, self?.panel?.isVisible == true {
                self?.hidePanel()
                return nil
            }
            return event
        }

        outsideClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        ) { [weak self] _ in
            DispatchQueue.main.async {
                self?.handleOutsideClick()
            }
        }
    }

    private func removeEventMonitors() {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let outsideClickMonitor {
            NSEvent.removeMonitor(outsideClickMonitor)
            self.outsideClickMonitor = nil
        }
    }

    private func handleOutsideClick() {
        guard let panel, panel.isVisible else { return }

        let point = NSEvent.mouseLocation
        if panel.frame.contains(point) {
            return
        }

        if let button = statusItem?.button, let window = button.window {
            let buttonFrame = window.convertToScreen(button.convert(button.bounds, to: nil))
            if buttonFrame.contains(point) {
                return
            }
        }

        hidePanel()
    }

    private func makePanel(controller: NSHostingController<DropdownContainerView>) -> DropdownPanel {
        let panel = DropdownPanel(
            contentRect: NSRect(x: 0, y: 0, width: 340, height: 300),
            styleMask: [.borderless],
            backing: .buffered,
            defer: false
        )
        panel.contentViewController = controller
        controller.view.wantsLayer = true
        controller.view.layer?.backgroundColor = NSColor.clear.cgColor
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.isMovable = false
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.hidesOnDeactivate = false
        panel.isReleasedWhenClosed = false
        panel.animationBehavior = .none
        panel.onCancel = { [weak self] in
            self?.hidePanel()
        }
        return panel
    }

    private func positionPanel(
        _ panel: DropdownPanel,
        size: NSSize,
        button: NSStatusBarButton,
        window: NSWindow
    ) {
        let buttonScreen = window.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = window.screen ?? NSScreen.main
        let screenFrame = screen?.frame ?? buttonScreen

        // The dropdown surface has 18 pt of transparent shadow padding on its
        // trailing edge, so aligning the window 26 pt past the status item's
        // right edge places the glass panel 8 pt beyond it. The fixed offset
        // keeps the panel from jumping when metrics are added or removed.
        let rightEdge = min(buttonScreen.maxX + 26, screenFrame.maxX - 8)
        let x = max(rightEdge - size.width, screenFrame.minX + 8)
        // The container adds 10 pt of transparent shadow padding above the
        // glass panel, leaving a small gap below the menu bar.
        let top = buttonScreen.minY
        panel.setFrame(
            NSRect(x: x, y: top - size.height, width: size.width, height: size.height),
            display: true
        )
    }

    private func resizePanel() {
        guard let panel, panel.isVisible, let controller = hostingController else { return }
        controller.view.layoutSubtreeIfNeeded()
        let fitting = controller.view.fittingSize
        guard fitting.width > 0, fitting.height > 0 else { return }
        let size = NSSize(width: max(340, fitting.width), height: fitting.height)

        let rightEdge = panel.frame.maxX
        let top = panel.frame.maxY
        panel.setContentSize(size)
        controller.view.frame = NSRect(origin: .zero, size: size)
        panel.setFrame(
            NSRect(
                x: rightEdge - size.width,
                y: top - size.height,
                width: size.width,
                height: size.height
            ),
            display: true
        )
    }

    private func hidePanel(sample: Bool = true) {
        removeEventMonitors()
        panel?.orderOut(nil)
        panel?.contentViewController = nil
        panel = nil
        hostingController = nil
        monitor.setPanelVisible(false, sampleImmediately: sample)
    }
}
