import AppKit
import Combine
import SwiftUI

final class StatusController: NSObject {
    private let recorder: UsageRecorder
    private let state = PanelState()
    private let network: NetworkMonitor
    private let statusItem: NSStatusItem
    private let panel: NSPanel
    private var clickMonitor: Any?
    private var keyMonitor: Any?
    private var cancellables = Set<AnyCancellable>()
    private(set) var isOpen = false

    override init() {
        let net = NetworkMonitor()
        network = net
        recorder = UsageRecorder(isMetered: { net.metered })
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 368, height: 560),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true
        )
        super.init()
        configureStatusItem()
        configurePanel()

        state.$showSettings
            .dropFirst()
            .receive(on: RunLoop.main)
            .sink { [weak self] showSettings in
                self?.resizePanelKeepingTop(showSettings: showSettings)
            }
            .store(in: &cancellables)
    }

    private func resizePanelKeepingTop(showSettings: Bool) {
        let newHeight = PanelView.panelHeight(
            rowCount: recorder.model.apps.count,
            showSettings: showSettings,
            hasCustomExcluded: !recorder.customExcluded.isEmpty
        )
        var frame = panel.frame
        let topY = frame.maxY
        frame.size = NSSize(width: 368, height: newHeight)
        frame.origin.y = topY - newHeight
        if let visible = (panel.screen ?? NSScreen.main)?.visibleFrame {
            frame.origin.y = max(visible.minY + 8, frame.origin.y)
        }
        panel.setFrame(frame, display: true)
    }

    private func configureStatusItem() {
        guard let button = statusItem.button else { return }
        button.image = menuBarIcon()
        button.imagePosition = .imageOnly
        button.target = self
        button.action = #selector(toggle)
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
    }

    private func configurePanel() {
        let host = NSHostingView(rootView: PanelView(recorder: recorder, state: state, network: network))
        let size = NSSize(
            width: 368,
            height: PanelView.panelHeight(
                rowCount: recorder.model.apps.count,
                showSettings: state.showSettings,
                hasCustomExcluded: !recorder.customExcluded.isEmpty
            )
        )
        if ProcessInfo.processInfo.environment["METERED_DEBUG"] != nil {
            FileHandle.standardError.write(Data("panel size: \(size)\n".utf8))
        }

        panel.contentView = host
        panel.setContentSize(size)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.level = .popUpMenu
        panel.isMovable = false
        panel.hidesOnDeactivate = false
        panel.becomesKeyOnlyIfNeeded = true
        panel.animationBehavior = .utilityWindow
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.appearance = NSAppearance(named: .darkAqua)
    }

    @objc private func toggle() {
        if NSApp.currentEvent?.type == .rightMouseUp {
            showContextMenu()
            return
        }
        isOpen ? hide(reason: "toggle") : show()
    }

    /// Right-click the menu bar icon to quit; the app has no Dock icon or menu bar.
    private func showContextMenu() {
        hide(reason: "context menu")
        let menu = NSMenu()
        menu.addItem(withTitle: "Quit metered", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    func show(retry: Int = 0) {
        if isOpen { return }
        guard let button = statusItem.button, let window = button.window else { return }
        let anchor = window.convertToScreen(button.convert(button.bounds, to: nil))
        // pick up apps that launched or quit since last open, then fit the panel
        recorder.refreshApps()
        if let focus = state.focus, recorder.model.app(focus) == nil {
            state.focus = nil
        }
        panel.setContentSize(
            NSSize(
                width: 368,
                height: PanelView.panelHeight(
                    rowCount: recorder.model.apps.count,
                    showSettings: state.showSettings,
                    hasCustomExcluded: !recorder.customExcluded.isEmpty
                )
            )
        )
        let size = panel.frame.size

        // At launch the status item has no window yet; wait for layout.
        guard anchor.width > 1, window.frame.width > 1, window.frame.height > 1 else {
            if retry < 10 {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { [weak self] in
                    self?.show(retry: retry + 1)
                }
            }
            return
        }

        var x = anchor.maxX - size.width + 4
        if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
            x = min(max(visible.minX + 8, x), visible.maxX - size.width - 8)
        }
        var y = anchor.minY - size.height - 6
        if let visible = (window.screen ?? NSScreen.main)?.visibleFrame {
            y = max(visible.minY + 8, y)
        }

        if ProcessInfo.processInfo.environment["METERED_DEBUG"] != nil {
            let screens = NSScreen.screens.map { "\($0.frame) visible=\($0.visibleFrame)" }
            let msg = "screens=\(screens)\nstatusWindow=\(window.frame) button=\(button.frame) anchor=\(anchor)\norigin=\(x),\(y) size=\(size)\n"
            FileHandle.standardError.write(Data(msg.utf8))
        }
        panel.setFrameOrigin(NSPoint(x: x, y: y))
        panel.makeKeyAndOrderFront(nil)
        isOpen = true

        clickMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            self?.hide()
        }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                guard let self else { return nil }
                if self.state.showSettings {
                    self.state.showSettings = false
                } else {
                    self.hide(reason: "key")
                }
                return nil
            }
            return event
        }
    }

    func saveNow() {
        recorder.saveNow()
    }

    func hide(reason: String = "explicit") {
        guard isOpen else { return }
        if ProcessInfo.processInfo.environment["METERED_DEBUG"] != nil {
            FileHandle.standardError.write(Data("hide: \(reason)\n".utf8))
        }
        panel.orderOut(nil)
        isOpen = false

        if let monitor = clickMonitor {
            NSEvent.removeMonitor(monitor)
            clickMonitor = nil
        }
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
    }
}
