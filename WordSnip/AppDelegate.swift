import AppKit
import CoreGraphics
import SwiftUI

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    private let settingsModel = SettingsModel()
    private let shortcutManager = ShortcutManager()
    private var statusItem: NSStatusItem?
    private var settingsWindow: NSWindow?
    private var feedbackPanel: NSPanel?
    private var feedbackDismissTask: Task<Void, Never>?
    private var pendingCaptureTask: Task<Void, Never>?
    private lazy var qrLinkPreviewController: QRLinkPreviewController = {
        let controller = QRLinkPreviewController()
        controller.onOpen = { [weak self] url in self?.openScannedURL(url) }
        return controller
    }()
    private var overlay: SelectionOverlay?
    private var translationOverlayController: Any?
    private var isCapturing = false
    private var isShowingAlert = false
    private var isRecordingShortcut = false

    func applicationDidFinishLaunching(_ notification: Notification) {
        installMainMenu()
        shortcutManager.onCapture = { [weak self] in
            guard let self, !self.isRecordingShortcut else { return }
            self.startCapture(mode: .rectangle)
        }
        shortcutManager.onFreehandCapture = { [weak self] in
            guard let self, !self.isRecordingShortcut else { return }
            self.startCapture(mode: .freehand)
        }
        shortcutManager.onTranslation = { [weak self] in
            guard let self, !self.isRecordingShortcut else { return }
            self.startCapture(mode: .rectangle, translate: true)
        }
        settingsModel.onTranslationShortcutChange = { [weak self] shortcut in
            self?.shortcutManager.registerTranslation(shortcut) ?? false
        }
        shortcutManager.onSettings = { [weak self] in
            guard let self, !self.isRecordingShortcut else { return }
            self.showSettings()
        }
        settingsModel.onShortcutChange = { [weak self] shortcut in
            self?.shortcutManager.registerCapture(shortcut) ?? false
        }
        settingsModel.onFreehandShortcutChange = { [weak self] shortcut in
            self?.shortcutManager.registerFreehand(shortcut) ?? false
        }
        settingsModel.onMenuBarChange = { [weak self] visible in
            self?.configureStatusItem(visible: visible)
        }
        configureStatusItem(visible: settingsModel.showMenuBarIcon)
        let rectangleRegistered = shortcutManager.registerCapture(settingsModel.shortcut)
        let freehandRegistered = shortcutManager.registerFreehand(settingsModel.freehandShortcut)
        var translationRegistered = true
        if #available(macOS 15.0, *) {
            translationRegistered = shortcutManager.registerTranslation(settingsModel.translationShortcut)
        }
        if !rectangleRegistered || !freehandRegistered || !translationRegistered {
            settingsModel.message = "A capture shortcut is unavailable. Choose another combination."
            showSettings()
        } else if !UserDefaults.standard.bool(forKey: "hasLaunchedBefore") {
            UserDefaults.standard.set(true, forKey: "hasLaunchedBefore")
            showSettings()
        }
    }

    private func installMainMenu() {
        let mainMenu = NSMenu()

        let appItem = NSMenuItem()
        let appMenu = NSMenu()
        appMenu.addItem(withTitle: "Quit Word Snip", action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        appItem.submenu = appMenu
        mainMenu.addItem(appItem)

        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Undo", action: Selector(("undo:")), keyEquivalent: "z")
        let redoItem = NSMenuItem(title: "Redo", action: Selector(("redo:")), keyEquivalent: "Z")
        redoItem.keyEquivalentModifierMask = [.command, .shift]
        editMenu.addItem(redoItem)
        editMenu.addItem(.separator())
        editMenu.addItem(withTitle: "Cut", action: #selector(NSText.cut(_:)), keyEquivalent: "x")
        editMenu.addItem(withTitle: "Copy", action: #selector(NSText.copy(_:)), keyEquivalent: "c")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editMenu.addItem(withTitle: "Select All", action: #selector(NSText.selectAll(_:)), keyEquivalent: "a")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)

        let windowItem = NSMenuItem()
        let windowMenu = NSMenu(title: "Window")
        windowMenu.addItem(withTitle: "Close", action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        windowItem.submenu = windowMenu
        mainMenu.addItem(windowItem)

        NSApp.mainMenu = mainMenu
    }

    private func setRecordingShortcut(_ recording: Bool) {
        isRecordingShortcut = recording
        shortcutManager.setSuspended(recording)
    }

    private func configureStatusItem(visible: Bool) {
        if !visible {
            if let statusItem { NSStatusBar.system.removeStatusItem(statusItem) }
            statusItem = nil
            return
        }
        guard statusItem == nil else { return }
        let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        item.button?.image = NSImage(systemSymbolName: "text.viewfinder", accessibilityDescription: "Word Snip")
        item.button?.toolTip = "Word Snip"
        let menu = NSMenu()
        menu.addItem(withTitle: "Capture Rectangle", action: #selector(captureFromMenu), keyEquivalent: "")
        menu.addItem(withTitle: "Capture Freehand", action: #selector(freehandFromMenu), keyEquivalent: "")
        if #available(macOS 15.0, *) {
            menu.addItem(withTitle: "Translate Selection", action: #selector(translateFromMenu), keyEquivalent: "")
        }
        menu.addItem(withTitle: "Settings…", action: #selector(settingsFromMenu), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit Word Snip", action: #selector(quitFromMenu), keyEquivalent: "")
        menu.items.forEach { $0.target = self }
        item.menu = menu
        statusItem = item
    }

    @objc private func captureFromMenu() {
        setRecordingShortcut(false)
        scheduleCaptureFromUI(mode: .rectangle)
    }
    @objc private func freehandFromMenu() {
        setRecordingShortcut(false)
        scheduleCaptureFromUI(mode: .freehand)
    }
    @objc private func translateFromMenu() {
        setRecordingShortcut(false)
        scheduleCaptureFromUI(mode: .rectangle, translate: true)
    }
    @objc private func settingsFromMenu() { showSettings() }
    @objc private func quitFromMenu() { NSApp.terminate(nil) }

    private func showSettings() {
        pendingCaptureTask?.cancel()
        pendingCaptureTask = nil
        if let overlay {
            overlay.close()
            self.overlay = nil
            isCapturing = false
        }
        if #available(macOS 15.0, *) {
            (translationOverlayController as? TranslationOverlayController)?.close(notify: false)
            translationOverlayController = nil
        }
        settingsModel.refreshLaunchAtLogin()
        if settingsWindow == nil {
            let hosting = NSHostingView(rootView: SettingsView(model: settingsModel, onCapture: { [weak self] in
                self?.captureFromSettings(mode: .rectangle)
            }, onFreehandCapture: { [weak self] in
                self?.captureFromSettings(mode: .freehand)
            }, onTranslate: { [weak self] in
                self?.translateFromMenu()
            }, onRecordingChange: { [weak self] recording in
                self?.setRecordingShortcut(recording)
            }))
            let maxHeight = (NSScreen.main?.visibleFrame.height ?? SettingsView.windowSize.height) - 40
            let initialHeight = min(SettingsView.windowSize.height, max(520, maxHeight))
            let window = NSWindow(contentRect: CGRect(origin: .zero,
                                                      size: CGSize(width: SettingsView.windowSize.width, height: initialHeight)),
                                  styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
                                  backing: .buffered, defer: false)
            window.minSize = CGSize(width: 500, height: 520)
            window.maxSize = CGSize(width: SettingsView.windowSize.width, height: 960)
            window.title = "Word Snip Settings"
            window.titleVisibility = .hidden
            window.titlebarAppearsTransparent = true
            window.titlebarSeparatorStyle = .none
            window.backgroundColor = .windowBackgroundColor
            window.isMovableByWindowBackground = true
            window.contentView = hosting
            window.center()
            window.isReleasedWhenClosed = false
            settingsWindow = window
        }
        NSApp.activate(ignoringOtherApps: true)
        settingsWindow?.makeKeyAndOrderFront(nil)
    }

    private func captureFromSettings(mode: SelectionMode) {
        setRecordingShortcut(false)
        scheduleCaptureFromUI(mode: mode)
    }

    private func scheduleCaptureFromUI(mode: SelectionMode, translate: Bool = false) {
        pendingCaptureTask?.cancel()
        // Let the button or menu finish tracking its mouse click before opening a full-screen panel.
        pendingCaptureTask = Task { @MainActor [weak self] in
            try? await Task.sleep(for: .milliseconds(120))
            guard !Task.isCancelled else { return }
            self?.pendingCaptureTask = nil
            self?.startCapture(mode: mode, translate: translate)
        }
    }

    private func startCapture(mode: SelectionMode, translate: Bool = false) {
        pendingCaptureTask?.cancel()
        pendingCaptureTask = nil
        setRecordingShortcut(false)
        if let overlay {
            overlay.close()
            self.overlay = nil
            isCapturing = false
        }
        if #available(macOS 15.0, *) {
            (translationOverlayController as? TranslationOverlayController)?.close(notify: false)
            translationOverlayController = nil
        }
        guard !isCapturing, !isShowingAlert else { return }
        guard CGPreflightScreenCaptureAccess() || CGRequestScreenCaptureAccess() else {
            showPermissionAlert()
            return
        }
        isCapturing = true
        dismissFeedback()
        settingsWindow?.orderOut(nil)
        let overlay = SelectionOverlay(mode: mode, translate: translate)
        overlay.onCancel = { [weak self] in
            self?.overlay = nil
            self?.isCapturing = false
        }
        overlay.onSelection = { [weak self] screen, selection in
            guard let self else { return }
            self.overlay = nil
            guard let target = DisplayCaptureTarget(screen: screen) else {
                self.showError(CaptureError.displayUnavailable.localizedDescription)
                self.isCapturing = false
                return
            }
            let singleLine = self.settingsModel.singleLineText
            let collapseSpaces = self.settingsModel.collapseOCRSpaces
            let recognitionLanguage = translate ? nil : self.settingsModel.recognitionLanguage
            Task { [weak self] in
                guard let self else { return }
                do {
                    let result = try await TextCapture.recognize(
                        target: target, selection: selection, singleLine: singleLine,
                        collapseSpaces: collapseSpaces,
                        recognitionLanguage: recognitionLanguage,
                        skipQRCodeDetection: translate
                    )
                    if translate {
                        if case .text(let text) = result {
                            if #available(macOS 15.0, *) {
                                let controller = TranslationOverlayController()
                                controller.onDismiss = { [weak self, weak controller] in
                                    guard let self,
                                          let current = self.translationOverlayController as? TranslationOverlayController,
                                          current === controller else { return }
                                    self.translationOverlayController = nil
                                }
                                controller.show(
                                    originalText: text,
                                    selectionBounds: selection.bounds,
                                    screen: screen,
                                    targetLanguageIdentifier: self.settingsModel.translationTargetLanguage,
                                    onTargetChange: { [weak model = self.settingsModel] identifier in
                                        model?.setTranslationTargetLanguage(identifier)
                                    }
                                )
                                self.translationOverlayController = controller
                            } else {
                                NSPasteboard.general.clearContents()
                                guard NSPasteboard.general.setString(text, forType: .string) else {
                                    throw CaptureError.clipboardUnavailable
                                }
                                self.showFeedback("Text copied", on: screen)
                            }
                        } else {
                            NSPasteboard.general.clearContents()
                            guard NSPasteboard.general.setString(result.string, forType: .string) else {
                                throw CaptureError.clipboardUnavailable
                            }
                            self.showFeedback("Text copied", on: screen)
                        }
                    } else {
                        NSPasteboard.general.clearContents()
                        guard NSPasteboard.general.setString(result.string, forType: .string) else {
                            throw CaptureError.clipboardUnavailable
                        }
                        switch result {
                        case .text:
                            self.showFeedback("Text copied", on: screen)
                        case .qrCode(let payload):
                            self.showFeedback("QR code copied", on: screen)
                            if let url = self.scannedWebURL(from: payload) {
                                switch self.settingsModel.qrCodeBehavior {
                                case .copyOnly:
                                    break
                                case .preview:
                                    self.qrLinkPreviewController.show(url: url)
                                case .openBrowser:
                                    self.openScannedURL(url)
                                }
                            }
                        }
                    }
                } catch {
                    self.showError(error.localizedDescription)
                }
                self.isCapturing = false
            }
        }
        self.overlay = overlay
        overlay.show()
    }

    private func scannedWebURL(from payload: String) -> URL? {
        let trimmed = payload.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else {
            return nil
        }
        return url
    }

    private func openScannedURL(_ url: URL) {
        if !NSWorkspace.shared.open(url) {
            self.showError("Could not open \(url.absoluteString) in your default browser.")
        }
    }

    private func showPermissionAlert() {
        guard !isShowingAlert else { return }
        isShowingAlert = true
        defer { isShowingAlert = false }
        let alert = NSAlert()
        alert.messageText = "Screen Recording is not active for this copy"
        alert.informativeText = "Enable Screen & System Audio Recording for Word Snip, then quit and reopen the app."
        alert.addButton(withTitle: "Open System Settings")
        alert.addButton(withTitle: "Quit Word Snip")
        alert.addButton(withTitle: "Cancel")
        NSApp.activate(ignoringOtherApps: true)
        switch alert.runModal() {
        case .alertFirstButtonReturn:
            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture") {
                NSWorkspace.shared.open(url)
            }
        case .alertSecondButtonReturn:
            NSApp.terminate(nil)
        default:
            break
        }
    }

    private func showError(_ message: String) {
        guard !isShowingAlert else { return }
        isShowingAlert = true
        defer { isShowingAlert = false }
        let alert = NSAlert()
        alert.messageText = "Could not capture selection"
        alert.informativeText = message
        NSApp.activate(ignoringOtherApps: true)
        alert.runModal()
    }

    private func dismissFeedback() {
        feedbackDismissTask?.cancel()
        feedbackDismissTask = nil
        feedbackPanel?.orderOut(nil)
        feedbackPanel = nil
    }

    private func showFeedback(_ message: String, on screen: NSScreen) {
        dismissFeedback()
        let title = NSTextField(labelWithString: message)
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.textColor = .white

        let detail = NSTextField(labelWithString: "Ready to paste")
        detail.font = .systemFont(ofSize: 11)
        detail.textColor = NSColor.white.withAlphaComponent(0.72)

        let iconInset: CGFloat = 17
        let iconSize: CGFloat = 26
        let textX = iconInset + iconSize + 11
        let trailingInset: CGFloat = 24
        let textWidth = ceil(max(title.intrinsicContentSize.width, detail.intrinsicContentSize.width))
        let size = CGSize(width: textX + textWidth + trailingInset, height: 60)
        let panel = NSPanel(contentRect: CGRect(origin: .zero, size: size),
                            styleMask: [.borderless], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        let background = NSVisualEffectView(frame: CGRect(origin: .zero, size: size))
        background.material = .hudWindow
        background.blendingMode = .behindWindow
        background.state = .active
        background.maskImage = roundedMaskImage(size: size, radius: 16)
        background.wantsLayer = true
        background.layer?.cornerRadius = 16
        background.layer?.cornerCurve = .circular
        background.layer?.masksToBounds = true
        background.layer?.borderWidth = 1
        background.layer?.borderColor = NSColor.white.withAlphaComponent(0.16).cgColor

        if let image = NSImage(systemSymbolName: "checkmark.circle.fill", accessibilityDescription: "Copied") {
            let icon = NSImageView(image: image)
            icon.frame = CGRect(x: iconInset, y: 17, width: iconSize, height: iconSize)
            icon.contentTintColor = .systemGreen
            background.addSubview(icon)
        }

        title.frame = CGRect(x: textX, y: 30, width: textWidth, height: 19)
        background.addSubview(title)

        detail.frame = CGRect(x: textX, y: 14, width: textWidth, height: 15)
        background.addSubview(detail)

        panel.contentView = background
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        panel.invalidateShadow()
        panel.ignoresMouseEvents = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .transient]
        panel.setFrameOrigin(CGPoint(x: screen.visibleFrame.midX - size.width / 2,
                                   y: screen.visibleFrame.maxY - size.height - 24))
        feedbackPanel = panel
        panel.alphaValue = 0
        panel.orderFrontRegardless()
        NSAnimationContext.runAnimationGroup { context in
            context.duration = 0.18
            panel.animator().alphaValue = 1
        }
        feedbackDismissTask = Task { @MainActor [weak self, weak panel] in
            try? await Task.sleep(for: .seconds(1.6))
            guard !Task.isCancelled, let self, let panel, self.feedbackPanel === panel else { return }
            NSAnimationContext.runAnimationGroup { context in
                context.duration = 0.22
                panel.animator().alphaValue = 0
            } completionHandler: { [weak self, weak panel] in
                Task { @MainActor in
                    guard let panel else { return }
                    panel.orderOut(nil)
                    if self?.feedbackPanel === panel {
                        self?.feedbackPanel = nil
                    }
                }
            }
        }
    }

    private func roundedMaskImage(size: CGSize, radius: CGFloat) -> NSImage {
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.isTemplate = false
        return image
    }
}
