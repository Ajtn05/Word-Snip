// Run with scripts/test-translation.sh on a Mac with French/English/Spanish models installed.
import AppKit
import CoreImage.CIFilterBuiltins
import SwiftUI
import Translation

@main struct TranslationIntegration {
    @MainActor static func main() {
        NSApplication.shared.setActivationPolicy(.accessory)
        let delegate = IntegrationDelegate()
        NSApplication.shared.delegate = delegate
        withExtendedLifetime(delegate) { NSApplication.shared.run() }
    }
}

@MainActor final class IntegrationDelegate: NSObject, NSApplicationDelegate {
    private var window: NSWindow?
    func applicationDidFinishLaunching(_ notification: Notification) {
        Task { await verify() }
    }
    private func verify() async {
        guard let screen = NSScreen.main else { fail("No display available") }
        verifySelectionHint(on: screen)
        verifyCaptureRecognition()
        verifyCoordinateMappingAndMasking()
        verifyTextFormatting()
        await verifyLanguageCatalogAndScriptMatching()
        verifyShortcutSuspension()
        verifyCompactSizingAndExpansion()
        let visible = screen.visibleFrame
        for size in [CGSize(width: 28, height: 18), CGSize(width: 440, height: 180), CGSize(width: 200, height: 500)] {
            let selected = CGRect(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2,
                                  width: size.width, height: size.height)
            let controller = TranslationOverlayController()
            controller.show(originalText: "Bonjour, comment allez-vous aujourd’hui ?", selectionBounds: selected,
                screen: screen, targetLanguageIdentifier: "en", onTargetChange: { _ in })
            guard let window = controller.window, let container = window.contentView,
                  container.subviews.count == 2 else { fail("The toolbar and surface must share one panel") }
            container.layoutSubtreeIfNeeded()
            let surface = container.subviews[0]
            let toolbar = container.subviews[1]
            let surfaceOnScreen = window.convertToScreen(surface.convert(surface.bounds, to: nil))
            let toolbarOnScreen = window.convertToScreen(toolbar.convert(toolbar.bounds, to: nil))
            guard surfaceOnScreen == selected, visible.contains(toolbarOnScreen),
                  toolbarOnScreen.minY >= selected.maxY else { fail("Overlay changed the selection or controls overlap it") }
            guard let close = closeButton(in: toolbar), !close.isHiddenOrHasHiddenAncestor, close.isEnabled,
                  close.image?.isValid == true else { fail("The toolbar must have a visible X button") }
            let closeFrame = window.convertToScreen(close.convert(close.bounds, to: nil))
            guard toolbarOnScreen.contains(closeFrame), closeFrame.width >= 26,
                  closeFrame.height >= 26 else { fail("The language menu must leave room for the X button") }
            let closeCenter = container.convert(CGPoint(x: close.bounds.midX, y: close.bounds.midY), from: close)
            let closeHitPoint = container.superview.map { container.convert(closeCenter, to: $0) } ?? closeCenter
            guard container.hitTest(closeHitPoint) === close else {
                fail("Hit-testing the close button through the overlay container must return the close button")
            }
            let menuPoint = CGPoint(x: toolbar.frame.minX + 20, y: toolbar.frame.midY)
            let menuHitPoint = container.superview.map { container.convert(menuPoint, to: $0) } ?? menuPoint
            guard let menuHit = container.hitTest(menuHitPoint), menuHit.isDescendant(of: toolbar) else {
                fail("Hit-testing the toolbar language menu must hit inside the toolbar")
            }
            let gapPoint = CGPoint(x: toolbar.frame.midX, y: surface.frame.maxY + 3)
            let gapHitPoint = container.superview.map { container.convert(gapPoint, to: $0) } ?? gapPoint
            guard container.hitTest(gapHitPoint) == nil else {
                fail("Transparent gap between toolbar and translation surface must pass clicks through")
            }
            var dismissed = false
            controller.onDismiss = { dismissed = true }
            close.performClick(nil)
            await Task.yield()
            guard dismissed, controller.window == nil, !window.isVisible else { fail("The close button must dismiss the whole overlay and notify onDismiss") }
        }
        let externalScreen = CGRect(x: -1600, y: -200, width: 1600, height: 1000)
        for selection in [CGRect(x: -1500, y: 100, width: 40, height: 20),
                          CGRect(x: -1000, y: 740, width: 300, height: 60)] {
            let layout = TranslationOverlayLayout(selection: selection, visibleFrame: externalScreen)
            guard layout.contentFrame == selection, externalScreen.contains(layout.toolbarFrame),
                  !selection.intersects(layout.toolbarFrame) else { fail("Screen edge toolbar positioning failed") }
        }
        let fullScreen = TranslationOverlayLayout(selection: externalScreen, visibleFrame: externalScreen)
        guard externalScreen.contains(fullScreen.toolbarFrame), fullScreen.toolbarInset > 0,
              fullScreen.toolbarFrame.minY > externalScreen.maxY - fullScreen.toolbarInset else {
            fail("A selection that fills the screen must leave room for the toolbar")
        }
        print("PASS: exact selection frames, screen-edge positioning, and visible, working close button")
        let availability = LanguageAvailability()
        for target in ["en", "es"] {
            guard await availability.status(from: Locale.Language(identifier: "fr"),
                                            to: Locale.Language(identifier: target)) == .installed else {
                fail("Install French, English, and Spanish translation models before running this check.")
            }
        }
        let shortcuts = ShortcutManager()
        let modifiers: UInt32 = 256 | 2048 | 4096 // Command + Option + Control
        let first = CaptureShortcut(keyCode: 100, modifiers: modifiers, key: "F8")
        let second = CaptureShortcut(keyCode: 101, modifiers: modifiers, key: "F9")
        let third = CaptureShortcut(keyCode: 109, modifiers: modifiers, key: "F10")
        guard shortcuts.registerCapture(first), shortcuts.registerFreehand(second),
              shortcuts.registerTranslation(third),
              !shortcuts.registerTranslation(first), !shortcuts.registerTranslation(second),
              !shortcuts.registerCapture(third), !shortcuts.registerFreehand(third),
              shortcuts.registerTranslation(third) else { fail("Shortcut collision protection failed") }
        print("PASS: all three shortcuts register independently and reject collisions in both directions")
        let settings = SettingsModel()
        guard !settings.translationShortcut.matches(settings.shortcut),
              !settings.translationShortcut.matches(settings.freehandShortcut) else { fail("Default translation shortcut collision") }
        let image = NSImage(size: NSSize(width: 1400, height: 160))
        image.lockFocus()
        NSColor.white.setFill()
        NSRect(x: 0, y: 0, width: 1400, height: 160).fill()
        ("Bonjour, comment allez-vous aujourd’hui ?" as NSString).draw(at: NSPoint(x: 30, y: 60),
            withAttributes: [.font: NSFont.systemFont(ofSize: 48), .foregroundColor: NSColor.black])
        image.unlockFocus()
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else { fail("Missing OCR fixture") }
        let result: CaptureResult
        do { result = try TextCapture.recognize(image: cgImage, singleLine: false, skipQRCodeDetection: true) }
        catch { fail("OCR failed: \(error)") }
        guard case .text(let captured) = result, captured.contains("Bonjour") else { fail("French OCR failed") }
        print("PASS: captured French text from an image: \(captured)")
        let model = TranslationOverlayModel(originalText: captured,
            targetLanguage: Locale.Language(identifier: "en"), onTargetChange: { _ in })
        let view = TranslationOverlayView(model: model, onClose: {})
        let window = NSWindow(contentRect: NSRect(x: 200, y: 200, width: 400, height: 220),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.contentView = NSHostingView(rootView: view)
        window.isReleasedWhenClosed = false
        self.window = window
        window.orderFrontRegardless()
        await waitForResult(model, containing: "Hello")
        print("PASS: production overlay automatically detected French and translated to English: \(model.translatedText)")
        model.targetLanguage = Locale.Language(identifier: "es")
        // Allow onChange to clear the old result and begin the new session.
        await Task.yield()
        await waitForResult(model, containing: "Hola")
        print("PASS: production overlay target change retranslates to Spanish: \(model.translatedText)")
        model.targetLanguage = Locale.Language(identifier: "fr")
        await Task.yield()
        await waitForResult(model, containing: "Bonjour")
        print("PASS: same-language selection returns original text")
        window.orderOut(nil)
        NSApp.terminate(nil)
    }

    private func verifySelectionHint(on screen: NSScreen) {
        let existingWindows = NSApp.windows
        let overlay = SelectionOverlay(mode: .rectangle, translate: true)
        overlay.show()
        defer { overlay.close() }
        guard let window = NSApp.windows.first(where: { $0.screen == screen && !existingWindows.contains($0) }),
              let view = window.contentView,
              let moved = NSEvent.mouseEvent(with: .mouseMoved, location: CGPoint(x: 30, y: 80),
                                             modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                             context: nil, eventNumber: 0, clickCount: 0, pressure: 0),
              let exited = NSEvent.enterExitEvent(with: .mouseExited, location: .zero,
                                                  modifierFlags: [], timestamp: 0, windowNumber: window.windowNumber,
                                                  context: nil, eventNumber: 0, trackingNumber: 0, userData: nil) else {
            fail("Could not set up the translation selection overlay")
        }
        let nextToCursor = CGPoint(x: 56, y: 51)
        let nextToCenter = CGPoint(x: view.bounds.midX + 26, y: view.bounds.midY - 28)
        view.mouseMoved(with: moved)
        guard drawsHint(view, at: nextToCursor) else { fail("Translation hint did not appear next to the cursor") }
        view.mouseExited(with: exited)
        guard !drawsHint(view, at: nextToCursor), !drawsHint(view, at: nextToCenter) else {
            fail("Translation hint remained on a display after the cursor left it")
        }
        print("PASS: translation hint appears next to the cursor and disappears when it leaves the display")
    }

    private func drawsHint(_ view: NSView, at point: CGPoint) -> Bool {
        guard let bitmap = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 1, pixelsHigh: 1,
                                            bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                            colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let context = NSGraphicsContext(bitmapImageRep: bitmap) else { fail("Could not render the hint") }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = context
        context.cgContext.clear(CGRect(x: 0, y: 0, width: 1, height: 1))
        context.cgContext.translateBy(x: -point.x, y: -point.y)
        view.draw(CGRect(origin: point, size: CGSize(width: 1, height: 1)))
        NSGraphicsContext.restoreGraphicsState()
        return (bitmap.colorAt(x: 0, y: 0)?.alphaComponent ?? 0) > 0.5
    }

    private func verifyCaptureRecognition() {
        let url = "https://example.com/word-snip?capture=QR"
        let qrCode = CIFilter.qrCodeGenerator()
        qrCode.message = Data(url.utf8)
        let context = CIContext()
        guard let code = qrCode.outputImage?.transformed(by: CGAffineTransform(scaleX: 8, y: 8)),
              let image = context.createCGImage(code, from: code.extent) else { fail("Missing QR fixture") }
        do {
            guard case .qrCode(let payload) = try TextCapture.recognize(image: image, singleLine: true),
                  payload == url else { fail("QR capture changed the payload") }
        } catch {
            fail("QR capture failed: \(error)")
        }

        let size = CGSize(width: 1400, height: 160)
        let blank = NSImage(size: size)
        blank.lockFocus()
        NSColor.white.setFill()
        NSRect(origin: .zero, size: size).fill()
        blank.unlockFocus()
        guard let emptyImage = blank.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            fail("Missing blank OCR fixture")
        }
        for textOnly in [true, false] {
            do {
                _ = try TextCapture.recognize(image: emptyImage, singleLine: false, skipQRCodeDetection: textOnly)
                fail("Capture recognized content in a blank image")
            } catch CaptureError.nothingRecognized(let translationCapture) where translationCapture == textOnly {
                continue
            } catch {
                fail("Unexpected error for blank capture: \(error)")
            }
        }
        print("PASS: QR capture preserves the encoded URL and empty selections report the active capture mode")
    }

    private func verifyCoordinateMappingAndMasking() {
        let externalFrame = CGRect(x: -1600, y: -200, width: 1600, height: 1000)
        let displaySize = CGSize(width: 1600, height: 1000)
        let selection = CGRect(x: -1400, y: 100, width: 200, height: 150)
        guard let source = TextCapture.sourceRect(for: selection, screenFrame: externalFrame, displaySize: displaySize),
              source == CGRect(x: 200, y: 550, width: 200, height: 150) else {
            fail("Secondary-display sourceRect mapping failed")
        }
        guard TextCapture.sourceRect(for: CGRect(x: 100, y: 100, width: 50, height: 50),
                                     screenFrame: externalFrame, displaySize: displaySize) == nil else {
            fail("Out-of-bounds selection must return nil sourceRect")
        }

        // Verify freehand masking preserves inside text and masks out outside text on a 2x Retina crop.
        let retinaWidth = 800
        let retinaHeight = 400
        guard let ctx = CGContext(data: nil, width: retinaWidth, height: retinaHeight,
                                  bitsPerComponent: 8, bytesPerRow: 0,
                                  space: CGColorSpaceCreateDeviceRGB(),
                                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            fail("Could not create mask fixture context")
        }
        ctx.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        ctx.fill(CGRect(x: 0, y: 0, width: retinaWidth, height: retinaHeight))
        guard let blackImage = ctx.makeImage() else { fail("Missing mask fixture image") }

        // Select a triangle in the upper-right quadrant of the external selection (400x200 logical -> 800x400 retina).
        let cropSelection = CGRect(x: -1400, y: 100, width: 400, height: 200)
        guard let maskSource = TextCapture.sourceRect(for: cropSelection, screenFrame: externalFrame, displaySize: displaySize) else {
            fail("Could not compute mask fixture sourceRect")
        }
        let polygon: [CGPoint] = [
            CGPoint(x: -1200, y: 200),
            CGPoint(x: -1000, y: 200),
            CGPoint(x: -1000, y: 300),
            CGPoint(x: -1200, y: 300)
        ]
        guard let masked = TextCapture.maskOutsideSelection(blackImage, points: polygon, screenFrame: externalFrame,
                                                            displaySize: displaySize, sourceRect: maskSource) else {
            fail("maskOutsideSelection returned nil")
        }
        let rep = NSBitmapImageRep(cgImage: masked)
        // Bottom-left pixel (outside polygon) should be masked to white; top-right pixel (inside polygon) should remain black.
        guard let outsideColor = rep.colorAt(x: 100, y: 300), outsideColor.redComponent > 0.9,
              let insideColor = rep.colorAt(x: 600, y: 100), insideColor.redComponent < 0.1 else {
            fail("Freehand mask coordinates did not align on 2x secondary display")
        }
        print("PASS: Retina sourceRect and secondary-display freehand masking align accurately")
    }

    private func verifyTextFormatting() {
        let sample = "  Hello    world\n  Second   line  \n"
        guard TextCapture.formatRecognizedText(sample, singleLine: true, collapseSpaces: false) == "Hello world Second line",
              TextCapture.formatRecognizedText(sample, singleLine: false, collapseSpaces: true) == "Hello world\n Second line",
              TextCapture.formatRecognizedText(sample, singleLine: false, collapseSpaces: false) == "Hello    world\n  Second   line" else {
            fail("Text formatting modes produced unexpected output")
        }
        print("PASS: OCR text formatting preserves single-line, collapsed-space, and verbatim modes")
    }

    private func verifyLanguageCatalogAndScriptMatching() async {
        let supported = await TranslationLanguageCatalog.shared.supportedLanguages()
        let options = TranslationLanguageCatalog.options(from: supported, including: Locale.Language(identifier: "en"))
        let ids = options.map(\.id)
        guard ids.count == Set(ids).count else { fail("Translation language options contained duplicate identifiers") }
        guard ids.filter({ $0 == "en" }).count == 1 else { fail("English appeared more than once in translation options") }
        guard TranslationLanguageCatalog.isSameLanguageAndScript(Locale.Language(identifier: "en"), Locale.Language(identifier: "en-US")),
              TranslationLanguageCatalog.isSameLanguageAndScript(Locale.Language(identifier: "fr"), Locale.Language(identifier: "fr-FR")),
              !TranslationLanguageCatalog.isSameLanguageAndScript(Locale.Language(identifier: "zh-Hans"), Locale.Language(identifier: "zh-TW")),
              !TranslationLanguageCatalog.isSameLanguageAndScript(Locale.Language(identifier: "zh-Hans"), Locale.Language(identifier: "zh-HK")),
              TranslationLanguageCatalog.isSameLanguageAndScript(Locale.Language(identifier: "zh-Hant"), Locale.Language(identifier: "zh-TW")) else {
            fail("Language and script matching failed")
        }
        print("PASS: translation language catalog deduplicates regional identifiers and distinguishes Chinese scripts")
    }

    private func verifyShortcutSuspension() {
        let manager = ShortcutManager()
        let modifiers: UInt32 = 256 | 2048 | 4096
        let a = CaptureShortcut(keyCode: 100, modifiers: modifiers, key: "F8")
        let b = CaptureShortcut(keyCode: 101, modifiers: modifiers, key: "F9")
        guard manager.registerCapture(a), manager.registerFreehand(b) else {
            fail("Could not register initial shortcuts for suspension check")
        }
        manager.setSuspended(true)
        // Re-confirming own shortcut succeeds while suspended; colliding with freehand still fails.
        guard manager.registerCapture(a), !manager.registerCapture(b) else {
            fail("Shortcut validation while suspended failed")
        }
        manager.setSuspended(false)
        guard manager.registerCapture(a), manager.registerFreehand(b) else {
            fail("Resuming suspended shortcuts failed")
        }
        print("PASS: shortcut manager suspends cleanly during recording and preserves collision checks")
    }

    private func verifyCompactSizingAndExpansion() {
        let visible = CGRect(x: 0, y: 0, width: 1440, height: 900)
        let selection = CGRect(x: 200, y: 400, width: 220, height: 34)
        let input = "Bonjour, comment allez-vous aujourd’hui ?"
        let typography = TranslationTypography.fit(text: input, in: selection.size, toolbarInset: 0)
        guard typography.fontSize < 14, typography.fontSize >= 9 else {
            fail("Compact selection should scale font size down cleanly to fit input text (got \(typography.fontSize))")
        }

        // Shorter translation must stay strictly inside the original selection without extending.
        let shorterOutput = "Hello, how are you today?"
        let unchanged = TranslationOverlayLayout.fitting(
            selection: selection, visibleFrame: visible, originalText: input,
            translatedText: shorterOutput, typography: typography
        )
        guard unchanged.contentFrame == selection else {
            fail("Shorter translation must not extend past the selected area")
        }

        // Longer translation that overflows must extend downward while keeping top edge anchored and toolbar visible.
        let longerOutput = "Hello there, I hope you are having a wonderful afternoon today and everything is going smoothly for you right now!"
        let expanded = TranslationOverlayLayout.fitting(
            selection: selection, visibleFrame: visible, originalText: input,
            translatedText: longerOutput, typography: typography
        )
        guard expanded.contentFrame.height > selection.height,
              expanded.contentFrame.maxY == selection.maxY,
              expanded.contentFrame.width == selection.width,
              visible.contains(expanded.contentFrame),
              visible.contains(expanded.toolbarFrame),
              !expanded.contentFrame.intersects(expanded.toolbarFrame) else {
            fail("Longer translation did not extend downward cleanly within the visible screen")
        }

        // Narrow single-word selection translating into a longer phrase widens modestly within bounds.
        let narrowSelection = CGRect(x: 200, y: 400, width: 32, height: 22)
        let narrowTypo = TranslationTypography.fit(text: "猫", in: narrowSelection.size, toolbarInset: 0)
        let widened = TranslationOverlayLayout.fitting(
            selection: narrowSelection, visibleFrame: visible, originalText: "猫",
            translatedText: "Domestic house cat", typography: narrowTypo
        )
        guard widened.contentFrame.width > narrowSelection.width,
              visible.contains(widened.contentFrame),
              visible.contains(widened.toolbarFrame) else {
            fail("Narrow single-word selection did not widen cleanly for a longer translation")
        }
        print("PASS: compact translation typography fits inside the selection and extends only when output exceeds input")
    }

    private func closeButton(in view: NSView) -> NSButton? {
        if let button = view as? NSButton, button.accessibilityLabel() == "Close translation" {
            return button
        }
        return view.subviews.lazy.compactMap { self.closeButton(in: $0) }.first
    }

    private func waitForResult(_ model: TranslationOverlayModel, containing expected: String) async {
        for _ in 0..<300 {
            if let error = model.errorMessage { fail("Translation error: \(error)") }
            if !model.isLoading && model.translatedText.contains(expected) { return }
            try? await Task.sleep(for: .milliseconds(100))
        }
        fail("Timed out waiting for \(expected); last text: \(model.translatedText)")
    }
    private func fail(_ message: String) -> Never {
        fputs("FAIL: \(message)\n", stderr)
        exit(1)
    }
}
