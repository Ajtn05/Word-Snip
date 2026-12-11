import AppKit
import CoreGraphics
import ScreenCaptureKit
import Vision

enum CaptureError: LocalizedError {
    case displayUnavailable
    case invalidSelection
    case nothingRecognized(textOnly: Bool)
    case multipleQRCodes
    case clipboardUnavailable

    var errorDescription: String? {
        switch self {
        case .displayUnavailable: "The selected display is no longer available."
        case .invalidSelection: "The selected area could not be captured."
        case .nothingRecognized(let textOnly):
            textOnly ? "No text was found in the selected area." : "No text or readable QR code was found in the selected area."
        case .multipleQRCodes: "More than one QR code was found. Select one at a time."
        case .clipboardUnavailable: "The capture could not be copied to the clipboard."
        }
    }
}

enum CaptureResult {
    case text(String)
    case qrCode(String)

    var string: String {
        switch self {
        case .text(let string), .qrCode(let string): string
        }
    }
}

struct DisplayCaptureTarget: Sendable {
    let displayID: CGDirectDisplayID
    let screenFrame: CGRect
    let backingScaleFactor: CGFloat

    @MainActor
    init?(screen: NSScreen) {
        guard let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        displayID = screenNumber.uint32Value
        screenFrame = screen.frame
        backingScaleFactor = max(1, screen.backingScaleFactor)
    }
}

enum TextCapture {
    static let supportedRecognitionLanguages = (try? makeTextRequest().supportedRecognitionLanguages()) ?? []

    static func recognize(target: DisplayCaptureTarget, selection: SelectionArea, singleLine: Bool, collapseSpaces: Bool = false,
                          recognitionLanguage: String? = nil, skipQRCodeDetection: Bool = false) async throws -> CaptureResult {
        let content = try await SCShareableContent.excludingDesktopWindows(false, onScreenWindowsOnly: true)
        guard let display = content.displays.first(where: { $0.displayID == target.displayID }) else {
            throw CaptureError.displayUnavailable
        }

        let displaySize = CGSize(width: display.width, height: display.height)
        guard let sourceRect = sourceRect(for: selection.bounds, screenFrame: target.screenFrame, displaySize: displaySize) else {
            throw CaptureError.invalidSelection
        }

        let configuration = SCStreamConfiguration()
        configuration.sourceRect = sourceRect
        configuration.width = max(1, Int(round(sourceRect.width * target.backingScaleFactor)))
        configuration.height = max(1, Int(round(sourceRect.height * target.backingScaleFactor)))
        configuration.captureResolution = .best
        configuration.scalesToFit = true
        configuration.showsCursor = false
        let currentPID = ProcessInfo.processInfo.processIdentifier
        let ownWindows = content.windows.filter { $0.owningApplication?.processID == currentPID }
        let filter = SCContentFilter(display: display, excludingWindows: ownWindows)
        let screenshot = try await SCScreenshotManager.captureImage(contentFilter: filter, configuration: configuration)

        let image: CGImage
        switch selection {
        case .rectangle:
            image = screenshot
        case .freehand(let points):
            guard let maskedImage = maskOutsideSelection(screenshot, points: points, screenFrame: target.screenFrame,
                                                         displaySize: displaySize, sourceRect: sourceRect) else {
                throw CaptureError.invalidSelection
            }
            image = maskedImage
        }

        return try recognize(image: image, singleLine: singleLine, collapseSpaces: collapseSpaces,
                             recognitionLanguage: recognitionLanguage, skipQRCodeDetection: skipQRCodeDetection)
    }

    static func sourceRect(for selectionBounds: CGRect, screenFrame: CGRect, displaySize: CGSize) -> CGRect? {
        guard screenFrame.width > 0, screenFrame.height > 0,
              displaySize.width > 0, displaySize.height > 0 else { return nil }
        let local = selectionBounds.intersection(screenFrame)
        guard !local.isNull, !local.isEmpty else { return nil }
        let displayScaleX = displaySize.width / screenFrame.width
        let displayScaleY = displaySize.height / screenFrame.height
        let displayBounds = CGRect(origin: .zero, size: displaySize)
        let rect = CGRect(
            x: (local.minX - screenFrame.minX) * displayScaleX,
            y: (screenFrame.maxY - local.maxY) * displayScaleY,
            width: local.width * displayScaleX,
            height: local.height * displayScaleY
        ).integral.intersection(displayBounds)
        guard !rect.isNull, rect.width > 0, rect.height > 0 else { return nil }
        return rect
    }

    static func recognize(image: CGImage, singleLine: Bool, collapseSpaces: Bool = false,
                          recognitionLanguage: String? = nil, skipQRCodeDetection: Bool = false) throws -> CaptureResult {
        let handler = VNImageRequestHandler(cgImage: image)
        if !skipQRCodeDetection {
            let qrRequest = VNDetectBarcodesRequest()
            qrRequest.symbologies = [.qr]
            // Keep text capture available if Vision cannot scan the selection for QR codes.
            try? handler.perform([qrRequest])
            let payloads = (qrRequest.results ?? []).compactMap(\.payloadStringValue).filter { !$0.isEmpty }
            guard payloads.count <= 1 else { throw CaptureError.multipleQRCodes }
            if let payload = payloads.first { return .qrCode(payload) }
        }

        let request = makeTextRequest()
        if let recognitionLanguage, supportedRecognitionLanguages.contains(recognitionLanguage) {
            request.recognitionLanguages = [recognitionLanguage]
        } else {
            request.automaticallyDetectsLanguage = true
        }
        try handler.perform([request])
        let lines = (request.results ?? []).compactMap { $0.topCandidates(1).first?.string }
        let text = formatRecognizedText(lines.joined(separator: "\n"), singleLine: singleLine,
                                        collapseSpaces: collapseSpaces)
        guard !text.isEmpty else { throw CaptureError.nothingRecognized(textOnly: skipQRCodeDetection) }
        return .text(text)
    }

    static func formatRecognizedText(_ text: String, singleLine: Bool, collapseSpaces: Bool) -> String {
        if singleLine {
            return text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if collapseSpaces {
            var collapsed = String()
            collapsed.reserveCapacity(trimmed.count)
            var previousWasSpace = false
            for character in trimmed {
                if character == " " {
                    if !previousWasSpace { collapsed.append(character) }
                    previousWasSpace = true
                } else {
                    collapsed.append(character)
                    previousWasSpace = false
                }
            }
            return collapsed
        }
        return trimmed
    }

    private static func makeTextRequest() -> VNRecognizeTextRequest {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        return request
    }

    static func maskOutsideSelection(_ image: CGImage, points: [CGPoint], screenFrame: CGRect,
                                     displaySize: CGSize, sourceRect: CGRect) -> CGImage? {
        let colorSpace = (image.colorSpace?.model == .rgb ? image.colorSpace : nil) ?? CGColorSpaceCreateDeviceRGB()
        guard points.count >= 3,
              screenFrame.width > 0, screenFrame.height > 0,
              sourceRect.width > 0, sourceRect.height > 0,
              let context = CGContext(data: nil, width: image.width, height: image.height,
                                      bitsPerComponent: 8, bytesPerRow: 0,
                                      space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }

        let imageBounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        context.setFillColor(CGColor(gray: 1, alpha: 1))
        context.fill(imageBounds)

        let displayScaleX = displaySize.width / screenFrame.width
        let displayScaleY = displaySize.height / screenFrame.height
        let pixelScaleX = CGFloat(image.width) / sourceRect.width
        let pixelScaleY = CGFloat(image.height) / sourceRect.height
        let sourceBottomInDisplay = displaySize.height - sourceRect.maxY

        // sourceRect has a top-left display origin; CGContext path coordinates have a bottom-left origin.
        let path = CGMutablePath()
        for (index, point) in points.enumerated() {
            let displayX = (point.x - screenFrame.minX) * displayScaleX
            let displayY = (point.y - screenFrame.minY) * displayScaleY
            let pixel = CGPoint(x: (displayX - sourceRect.minX) * pixelScaleX,
                                y: (displayY - sourceBottomInDisplay) * pixelScaleY)
            if index == 0 { path.move(to: pixel) }
            else { path.addLine(to: pixel) }
        }
        path.closeSubpath()
        context.addPath(path)
        context.clip(using: .evenOdd)
        context.draw(image, in: imageBounds)
        return context.makeImage()
    }
}
