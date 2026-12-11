import AppKit
import SwiftUI
import NaturalLanguage

#if canImport(Translation)
import Translation
#endif

#if canImport(_Translation_SwiftUI)
import _Translation_SwiftUI
#endif

private extension Color {
    static let translationPaper = adaptive(light: 0xF5F8FC, dark: 0x202838)
    static let translationToolbar = adaptive(light: 0xFFFFFF, dark: 0x273246)
    static let translationButton = adaptive(light: 0xE7EEF9, dark: 0x3A4860)

    static func adaptive(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let rgb = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((rgb >> 16) & 255) / 255,
                           green: CGFloat((rgb >> 8) & 255) / 255,
                           blue: CGFloat(rgb & 255) / 255, alpha: 1)
        })
    }
}

@available(macOS 15.0, *)
struct TranslationLanguageOption: Identifiable, Hashable {
    let id: String
    let language: Locale.Language
    let displayName: String

    init(language: Locale.Language) {
        let identifier = language.minimalIdentifier
        self.id = identifier
        self.language = language
        self.displayName = Locale.current.localizedString(forIdentifier: identifier) ?? identifier
    }
}

@available(macOS 15.0, *)
@MainActor
final class TranslationLanguageCatalog {
    static let shared = TranslationLanguageCatalog()
    private var cachedLanguages: [Locale.Language]?

    func supportedLanguages() async -> [Locale.Language] {
        if let cachedLanguages, !cachedLanguages.isEmpty {
            return cachedLanguages
        }
        let languages = await LanguageAvailability().supportedLanguages
        if !languages.isEmpty {
            cachedLanguages = languages
        }
        return languages
    }

    static func options(from languages: [Locale.Language], including target: Locale.Language) -> [TranslationLanguageOption] {
        var byIdentifier: [String: TranslationLanguageOption] = [:]
        byIdentifier.reserveCapacity(languages.count + 1)
        for language in languages {
            let option = TranslationLanguageOption(language: language)
            if byIdentifier[option.id] == nil {
                byIdentifier[option.id] = option
            }
        }
        let targetOption = TranslationLanguageOption(language: target)
        if byIdentifier[targetOption.id] == nil {
            byIdentifier[targetOption.id] = targetOption
        }
        return byIdentifier.values.sorted {
            $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending
        }
    }

    static func isSameLanguageAndScript(_ lhs: Locale.Language, _ rhs: Locale.Language) -> Bool {
        let left = Locale.Language(identifier: lhs.maximalIdentifier)
        let right = Locale.Language(identifier: rhs.maximalIdentifier)
        guard let leftCode = left.languageCode, let rightCode = right.languageCode,
              leftCode == rightCode else { return false }
        return left.script == right.script
    }
}

struct TranslationTypography: Equatable {
    let fontSize: CGFloat
    let lineSpacing: CGFloat
    let horizontalPadding: CGFloat
    let verticalPadding: CGFloat

    static let `default` = TranslationTypography(fontSize: 13, lineSpacing: 2, horizontalPadding: 8, verticalPadding: 6)

    static func fit(text: String, in surfaceSize: CGSize, toolbarInset: CGFloat) -> TranslationTypography {
        let horizontalPadding = min(8, max(4, floor(surfaceSize.width * 0.04)))
        let innerHeight = max(1, surfaceSize.height - toolbarInset)
        let verticalPadding: CGFloat = innerHeight < 34 ? 2 : (innerHeight < 52 ? 4 : 6)
        let contentWidth = max(1, surfaceSize.width - horizontalPadding * 2)
        let availableHeight = max(1, innerHeight - verticalPadding * 2)

        let minSize: CGFloat = 9
        let maxSize: CGFloat = 14
        var size = maxSize
        while size >= minSize {
            let spacing: CGFloat = size <= 11 ? 1 : 2
            let measured = measure(text, maxWidth: contentWidth, fontSize: size, lineSpacing: spacing)
            if measured.height <= availableHeight {
                return TranslationTypography(fontSize: size, lineSpacing: spacing,
                                             horizontalPadding: horizontalPadding, verticalPadding: verticalPadding)
            }
            size -= 0.5
        }
        return TranslationTypography(fontSize: minSize, lineSpacing: 1,
                                     horizontalPadding: horizontalPadding, verticalPadding: verticalPadding)
    }

    static func measure(_ text: String, maxWidth: CGFloat, fontSize: CGFloat, lineSpacing: CGFloat) -> CGSize {
        guard !text.isEmpty else { return .zero }
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = lineSpacing
        paragraph.lineBreakMode = .byWordWrapping
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: fontSize),
            .paragraphStyle: paragraph
        ]
        let rect = (text as NSString).boundingRect(
            with: CGSize(width: max(1, maxWidth), height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: attributes
        )
        return CGSize(width: ceil(rect.width), height: ceil(rect.height))
    }

    static func singleLineWidth(_ text: String, fontSize: CGFloat) -> CGFloat {
        guard !text.isEmpty else { return 0 }
        let rect = (text as NSString).boundingRect(
            with: CGSize(width: CGFloat.greatestFiniteMagnitude, height: .greatestFiniteMagnitude),
            options: [.usesLineFragmentOrigin, .usesFontLeading],
            attributes: [.font: NSFont.systemFont(ofSize: fontSize)]
        )
        return ceil(rect.width)
    }
}

@available(macOS 15.0, *)
@MainActor
final class TranslationOverlayModel: ObservableObject {
    let originalText: String
    @Published var targetLanguage: Locale.Language
    @Published var translatedText = ""
    @Published var isLoading = true
    @Published var errorMessage: String?
    @Published var languageOptions: [TranslationLanguageOption]
    @Published var typography: TranslationTypography
    @Published var toolbarInset: CGFloat
    var onTargetChange: (String) -> Void
    var onTranslatedTextChange: ((String) -> Void)?

    init(originalText: String, targetLanguage: Locale.Language,
         typography: TranslationTypography = .default, toolbarInset: CGFloat = 0,
         onTargetChange: @escaping (String) -> Void) {
        self.originalText = originalText
        self.targetLanguage = targetLanguage
        self.languageOptions = [TranslationLanguageOption(language: targetLanguage)]
        self.typography = typography
        self.toolbarInset = toolbarInset
        self.onTargetChange = onTargetChange
    }
}

@available(macOS 15.0, *)
struct TranslationOverlayView: View {
    @ObservedObject var model: TranslationOverlayModel
    let onClose: () -> Void

    @State private var configuration: TranslationSession.Configuration?
    @State private var generation: Int = 0

    private var isCompact: Bool {
        model.typography.verticalPadding <= 4 || model.typography.fontSize <= 11.5
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: isCompact ? 4 : 6) {
                if model.isLoading && model.translatedText.isEmpty && model.errorMessage == nil {
                    HStack(spacing: 6) {
                        ProgressView()
                            .controlSize(.small)
                        Text("Translating…")
                            .font(.system(size: min(model.typography.fontSize, 12)))
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else if let errorMessage = model.errorMessage {
                    Text(errorMessage)
                        .font(.system(size: min(model.typography.fontSize, 12)))
                        .foregroundStyle(.red)
                        .textSelection(.enabled)
                    Button("Retry") {
                        retryTranslation()
                    }
                    .controlSize(isCompact ? .small : .regular)
                } else {
                    Text(model.translatedText.isEmpty ? model.originalText : model.translatedText)
                        .font(.system(size: model.typography.fontSize))
                        .lineSpacing(model.typography.lineSpacing)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, model.typography.horizontalPadding)
            .padding(.vertical, model.typography.verticalPadding)
        }
        .padding(.top, model.toolbarInset)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.translationPaper)
        .clipShape(RoundedRectangle(cornerRadius: isCompact ? 6 : 9))
        .overlay {
            RoundedRectangle(cornerRadius: isCompact ? 6 : 9)
                .strokeBorder(.primary.opacity(0.18))
                .allowsHitTesting(false)
        }
        .onExitCommand(perform: onClose)
        .task {
            if configuration == nil {
                configuration = TranslationSession.Configuration(source: nil, target: model.targetLanguage)
            }
            await loadSupportedLanguages()
        }
        .onChange(of: model.targetLanguage) { _, newValue in
            generation += 1
            configuration = TranslationSession.Configuration(source: nil, target: newValue)
            model.isLoading = true
            model.errorMessage = nil
            model.translatedText = ""
            model.onTranslatedTextChange?("")
            model.onTargetChange(newValue.minimalIdentifier)
        }
        .translationTask(configuration) { session in
            let (requestedTarget, originalText, currentGeneration) = await MainActor.run { () -> (Locale.Language, String, Int) in
                let next = generation + 1
                generation = next
                model.isLoading = true
                model.errorMessage = nil
                return (model.targetLanguage, model.originalText, next)
            }

            let recognizer = NLLanguageRecognizer()
            recognizer.processString(originalText)
            let detectedLanguage = recognizer.dominantLanguage.map { Locale.Language(identifier: $0.rawValue) }
            let detectedConfidence = recognizer.dominantLanguage.flatMap { recognizer.languageHypotheses(withMaximum: 1)[$0] } ?? 0
            let matchesTarget = detectedLanguage.map {
                TranslationLanguageCatalog.isSameLanguageAndScript($0, requestedTarget)
            } ?? false

            if matchesTarget && detectedConfidence >= 0.85 {
                await MainActor.run {
                    guard !Task.isCancelled, generation == currentGeneration,
                          model.targetLanguage == requestedTarget else { return }
                    model.translatedText = originalText
                    model.isLoading = false
                    model.errorMessage = nil
                    model.onTranslatedTextChange?(originalText)
                }
                return
            }

            do {
                // translate(_:) detects the source from text and handles download prompts.
                // prepareTranslation() cannot detect a nil source and always throws here.
                let response = try await session.translate(originalText)
                await MainActor.run {
                    guard !Task.isCancelled, generation == currentGeneration,
                          model.targetLanguage == requestedTarget else { return }
                    let output = TranslationLanguageCatalog.isSameLanguageAndScript(response.sourceLanguage, response.targetLanguage)
                        ? originalText
                        : response.targetText
                    model.translatedText = output
                    model.isLoading = false
                    model.errorMessage = nil
                    model.onTranslatedTextChange?(output)
                }
            } catch {
                await MainActor.run {
                    guard !Task.isCancelled, generation == currentGeneration,
                          model.targetLanguage == requestedTarget else { return }
                    if matchesTarget {
                        model.translatedText = originalText
                        model.errorMessage = nil
                        model.onTranslatedTextChange?(originalText)
                    } else {
                        model.errorMessage = error.localizedDescription
                    }
                    model.isLoading = false
                }
            }
        }
    }

    private func loadSupportedLanguages() async {
        let languages = await TranslationLanguageCatalog.shared.supportedLanguages()
        await MainActor.run {
            model.languageOptions = TranslationLanguageCatalog.options(from: languages, including: model.targetLanguage)
        }
    }

    private func retryTranslation() {
        generation += 1
        model.isLoading = true
        model.errorMessage = nil
        if configuration == nil {
            configuration = TranslationSession.Configuration(source: nil, target: model.targetLanguage)
        } else {
            configuration?.invalidate()
        }
    }
}

@available(macOS 15.0, *)
struct TranslationToolbarView: View {
    @ObservedObject var model: TranslationOverlayModel
    let onClose: () -> Void

    private var currentDisplayName: String {
        let targetID = model.targetLanguage.minimalIdentifier
        return model.languageOptions.first(where: { $0.id == targetID })?.displayName
            ?? Locale.current.localizedString(forIdentifier: targetID)
            ?? targetID
    }

    var body: some View {
        HStack(spacing: 4) {
            Menu {
                ForEach(model.languageOptions) { option in
                    Button {
                        if option.id != model.targetLanguage.minimalIdentifier {
                            model.targetLanguage = option.language
                        }
                    } label: {
                        if option.id == model.targetLanguage.minimalIdentifier {
                            Label(option.displayName, systemImage: "checkmark")
                        } else {
                            Text(option.displayName)
                        }
                    }
                }
            } label: {
                Label(currentDisplayName, systemImage: "globe")
                    .font(.system(size: 12, weight: .medium))
                    .lineLimit(1)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.visible)
            .frame(maxWidth: .infinity)
            .clipped()
            .accessibilityLabel("Target language")
            .accessibilityValue(currentDisplayName)
            .help("Change target language")

            TranslationCloseButton(onClose: onClose)
                .frame(width: 26, height: 26)
                .background(Color.translationButton, in: Circle())
                .layoutPriority(1)
        }
        .padding(.horizontal, 5)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.translationToolbar, in: Capsule())
        .overlay {
            Capsule()
                .strokeBorder(.primary.opacity(0.2))
                .allowsHitTesting(false)
        }
        .onExitCommand(perform: onClose)
    }
}

private struct TranslationCloseButton: NSViewRepresentable {
    let onClose: () -> Void

    func makeNSView(context: Context) -> NSButton {
        let button = FirstMouseButton(frame: .zero)
        button.image = NSImage(systemSymbolName: "xmark", accessibilityDescription: nil)?
            .withSymbolConfiguration(.init(pointSize: 11, weight: .bold))
        button.imagePosition = .imageOnly
        button.isBordered = false
        button.contentTintColor = .labelColor
        button.toolTip = "Close translation"
        button.setAccessibilityLabel("Close translation")
        button.target = context.coordinator
        button.action = #selector(Coordinator.close)
        return button
    }

    func updateNSView(_ button: NSButton, context: Context) {
        context.coordinator.onClose = onClose
    }

    func makeCoordinator() -> Coordinator { Coordinator(onClose: onClose) }

    final class Coordinator: NSObject {
        var onClose: () -> Void

        init(onClose: @escaping () -> Void) {
            self.onClose = onClose
        }

        @objc func close() { onClose() }
    }
}

private final class FirstMouseButton: NSButton {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class FirstMouseHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

private final class TranslationContainerView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        let localPoint = superview.map { convert(point, from: $0) } ?? point
        for subview in subviews.reversed() {
            if let hit = subview.hitTest(localPoint) {
                return hit
            }
        }
        return nil
    }
}

struct TranslationOverlayLayout {
    let contentFrame: CGRect
    let toolbarFrame: CGRect
    let toolbarInset: CGFloat

    var panelFrame: CGRect { contentFrame.union(toolbarFrame) }

    init(selection: CGRect, visibleFrame: CGRect) {
        // Keep the translation surface at the exact captured screen coordinates.
        contentFrame = selection
        let width = min(168, visibleFrame.width)
        let height: CGFloat = 36
        let gap: CGFloat = 6
        let x = min(max(selection.maxX - width, visibleFrame.minX), visibleFrame.maxX - width)
        let above = selection.maxY + gap
        let below = selection.minY - gap - height
        let y: CGFloat
        if above + height <= visibleFrame.maxY {
            y = above
            toolbarInset = 0
        } else if below >= visibleFrame.minY {
            y = below
            toolbarInset = 0
        } else {
            y = min(selection.maxY, visibleFrame.maxY) - gap - height
            toolbarInset = selection.maxY - y + gap
        }
        toolbarFrame = CGRect(x: x, y: y, width: width, height: height)
    }

    static func fitting(selection: CGRect, visibleFrame: CGRect, originalText: String,
                        translatedText: String, typography: TranslationTypography) -> TranslationOverlayLayout {
        let base = TranslationOverlayLayout(selection: selection, visibleFrame: visibleFrame)
        guard !translatedText.isEmpty else { return base }

        let baseContentWidth = max(1, selection.width - typography.horizontalPadding * 2)
        let baseAvailableHeight = max(1, selection.height - base.toolbarInset - typography.verticalPadding * 2)

        let inputMeasured = TranslationTypography.measure(originalText, maxWidth: baseContentWidth,
                                                          fontSize: typography.fontSize, lineSpacing: typography.lineSpacing)
        let outputMeasured = TranslationTypography.measure(translatedText, maxWidth: baseContentWidth,
                                                           fontSize: typography.fontSize, lineSpacing: typography.lineSpacing)
        let inputSingleWidth = TranslationTypography.singleLineWidth(originalText, fontSize: typography.fontSize)
        let outputSingleWidth = TranslationTypography.singleLineWidth(translatedText, fontSize: typography.fontSize)

        let outputOverflows = outputMeasured.height > baseAvailableHeight + 1
        let outputLongerThanInput = outputMeasured.height > inputMeasured.height + 1
            || outputSingleWidth > inputSingleWidth + 2

        guard outputOverflows, outputLongerThanInput else { return base }

        var targetWidth = selection.width
        var targetX = selection.minX
        if selection.width < 140, outputSingleWidth > baseContentWidth + 1 {
            let preferredWidth = min(min(240, visibleFrame.width),
                                     ceil(outputSingleWidth + typography.horizontalPadding * 2 + 4))
            targetWidth = max(selection.width, preferredWidth)
            targetX = min(max(selection.minX, visibleFrame.minX), visibleFrame.maxX - targetWidth)
        }

        let targetContentWidth = max(1, targetWidth - typography.horizontalPadding * 2)
        let fittedOutput = TranslationTypography.measure(translatedText, maxWidth: targetContentWidth,
                                                         fontSize: typography.fontSize, lineSpacing: typography.lineSpacing)

        func makeExpanded(toolbarInset: CGFloat) -> CGRect {
            let neededHeight = ceil(fittedOutput.height + typography.verticalPadding * 2 + toolbarInset + 4)
            let height = min(visibleFrame.height, max(selection.height, neededHeight))
            var minY = selection.maxY - height
            if minY < visibleFrame.minY {
                minY = visibleFrame.minY
            }
            if minY + height > visibleFrame.maxY {
                minY = max(visibleFrame.minY, visibleFrame.maxY - height)
            }
            return CGRect(x: targetX, y: minY, width: targetWidth, height: min(height, visibleFrame.height))
        }

        var candidate = makeExpanded(toolbarInset: 0)
        var layout = TranslationOverlayLayout(selection: candidate, visibleFrame: visibleFrame)
        if layout.toolbarInset > 0 {
            candidate = makeExpanded(toolbarInset: layout.toolbarInset)
            layout = TranslationOverlayLayout(selection: candidate, visibleFrame: visibleFrame)
        }
        return layout
    }
}

@available(macOS 15.0, *)
@MainActor
final class TranslationOverlayController {
    private(set) var window: NSPanel?
    private weak var containerView: TranslationContainerView?
    private weak var surfaceView: NSView?
    private weak var toolbarView: NSView?
    private weak var activeModel: TranslationOverlayModel?
    private var originalSelection: CGRect = .zero
    private var visibleFrame: CGRect = .zero
    private var baseTypography: TranslationTypography = .default
    var onDismiss: (() -> Void)?

    func show(originalText: String, selectionBounds: CGRect, screen: NSScreen, targetLanguageIdentifier: String, onTargetChange: @escaping (String) -> Void) {
        close(notify: false)

        let targetLanguage = Locale.Language(identifier: targetLanguageIdentifier.isEmpty ? "en" : targetLanguageIdentifier)
        let layout = TranslationOverlayLayout(selection: selectionBounds, visibleFrame: screen.visibleFrame)
        let typography = TranslationTypography.fit(text: originalText, in: layout.contentFrame.size, toolbarInset: layout.toolbarInset)
        let model = TranslationOverlayModel(originalText: originalText, targetLanguage: targetLanguage,
                                            typography: typography, toolbarInset: layout.toolbarInset,
                                            onTargetChange: onTargetChange)
        let onClose: () -> Void = { [weak self] in self?.close() }

        self.originalSelection = selectionBounds
        self.visibleFrame = screen.visibleFrame
        self.baseTypography = typography
        self.activeModel = model

        model.onTranslatedTextChange = { [weak self] translatedText in
            self?.updateLayout(for: translatedText)
        }

        let frame = layout.panelFrame
        let panel = TranslationPanel(contentRect: frame,
                            styleMask: [.borderless], backing: .buffered, defer: false)
        panel.isReleasedWhenClosed = false
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = false
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = false
        panel.onClose = onClose

        let container = TranslationContainerView(frame: CGRect(origin: .zero, size: frame.size))
        let surface = NSHostingView(rootView: TranslationOverlayView(model: model, onClose: onClose))
        surface.sizingOptions = []
        surface.frame = layout.contentFrame.offsetBy(dx: -frame.minX, dy: -frame.minY)
        container.addSubview(surface)

        let toolbar = FirstMouseHostingView(rootView: TranslationToolbarView(model: model, onClose: onClose))
        toolbar.sizingOptions = []
        toolbar.frame = layout.toolbarFrame.offsetBy(dx: -frame.minX, dy: -frame.minY)
        container.addSubview(toolbar)
        panel.contentView = container
        panel.setFrame(frame, display: false)

        self.window = panel
        self.containerView = container
        self.surfaceView = surface
        self.toolbarView = toolbar
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
    }

    private func updateLayout(for translatedText: String) {
        guard let panel = window, let container = containerView,
              let surface = surfaceView, let toolbar = toolbarView,
              let model = activeModel else { return }
        let layout = TranslationOverlayLayout.fitting(
            selection: originalSelection,
            visibleFrame: visibleFrame,
            originalText: model.originalText,
            translatedText: translatedText,
            typography: baseTypography
        )
        let frame = layout.panelFrame
        model.toolbarInset = layout.toolbarInset
        panel.setFrame(frame, display: true)
        container.frame = CGRect(origin: .zero, size: frame.size)
        surface.frame = layout.contentFrame.offsetBy(dx: -frame.minX, dy: -frame.minY)
        toolbar.frame = layout.toolbarFrame.offsetBy(dx: -frame.minX, dy: -frame.minY)
    }

    func close(notify: Bool = true) {
        guard window != nil else { return }
        activeModel?.onTranslatedTextChange = nil
        window?.contentView = nil
        window?.orderOut(nil)
        window = nil
        containerView = nil
        surfaceView = nil
        toolbarView = nil
        activeModel = nil
        if notify { onDismiss?() }
    }
}

final class TranslationPanel: NSPanel {
    var onClose: (() -> Void)?
    override func cancelOperation(_ sender: Any?) { onClose?() }
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
