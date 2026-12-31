// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import SwiftUI
#if canImport(CoreImage)
import CoreImage
#endif

/// Renders a real, camera-scannable QR code using `CoreImage.CIQRCodeGenerator`
/// with crisp nearest-neighbor scaling and a guaranteed white quiet zone.
public struct RealQRCodeView: View {
    public let payload: String
    public var size: CGFloat
    public var correctionLevel: String
    public var quietZonePadding: CGFloat
    public var cornerRadius: CGFloat
    public var accessibilityLabelText: String

    #if canImport(CoreImage)
    @State private var renderedImage: CGImage?
    #endif

    public init(
        payload: String,
        size: CGFloat = 180,
        correctionLevel: String = "M",
        quietZonePadding: CGFloat = 12,
        cornerRadius: CGFloat = ExplorerTokens.cardRadius,
        accessibilityLabel: String = "Pairing QR code"
    ) {
        self.payload = payload
        self.size = size
        self.correctionLevel = correctionLevel
        self.quietZonePadding = quietZonePadding
        self.cornerRadius = cornerRadius
        self.accessibilityLabelText = accessibilityLabel
    }

    public var body: some View {
        Group {
            #if canImport(CoreImage)
            if let renderedImage {
                Image(decorative: renderedImage, scale: 1.0)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .padding(quietZonePadding)
                    .background(Color.white)
                    .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    .overlay(
                        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                            .stroke(ExplorerSurface.subtleBorder, lineWidth: 1)
                    )
                    .accessibilityLabel(accessibilityLabelText)
            } else {
                fallbackView(message: payload.isEmpty ? "Start sharing to generate a QR code." : "Unable to encode QR code.")
            }
            #else
            fallbackView(message: "QR generation requires CoreImage on this platform.")
            #endif
        }
        .task(id: renderKey) {
            #if canImport(CoreImage)
            let targetPixels = max(256, ceil(size * 3))
            renderedImage = Self.makeQRCodeCGImage(
                for: payload,
                pixelSize: targetPixels,
                correctionLevel: correctionLevel
            )
            #endif
        }
    }

    private var renderKey: String {
        "\(payload)|\(Int(size))|\(correctionLevel)"
    }

    private func fallbackView(message: String) -> some View {
        VStack(spacing: ExplorerTokens.spaceSM) {
            Image(systemName: "qrcode")
                .font(.system(size: min(44, size * 0.28), weight: .regular))
                .foregroundStyle(.secondary)
            Text(message)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, ExplorerTokens.spaceSM)
            if !payload.isEmpty {
                Text(payload)
                    .font(.caption2.monospaced())
                    .foregroundStyle(.secondary)
                    .lineLimit(3)
                    .truncationMode(.middle)
                    .textSelection(.enabled)
                    .padding(.horizontal, ExplorerTokens.spaceSM)
            }
        }
        .frame(width: size + quietZonePadding * 2, height: size + quietZonePadding * 2)
        .background(ExplorerSurface.elevatedCard)
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .stroke(ExplorerSurface.subtleBorder, lineWidth: 1)
        )
        .accessibilityLabel(message)
    }

    #if canImport(CoreImage)
    /// Generates a crisp, non-blurry `CGImage` QR code matrix using nearest-neighbor scaling.
    public static func makeQRCodeCGImage(
        for payload: String,
        pixelSize: CGFloat = 512,
        correctionLevel: String = "M"
    ) -> CGImage? {
        guard !payload.isEmpty,
              let messageData = payload.data(using: .utf8),
              let filter = CIFilter(name: "CIQRCodeGenerator") else {
            return nil
        }

        filter.setValue(messageData, forKey: "inputMessage")
        filter.setValue(correctionLevel, forKey: "inputCorrectionLevel")

        guard let outputImage = filter.outputImage else {
            return nil
        }

        let extentWidth = max(1, outputImage.extent.width)
        let extentHeight = max(1, outputImage.extent.height)
        let integerScale = max(1, floor(pixelSize / max(extentWidth, extentHeight)))
        let scaledImage = outputImage.transformed(
            by: CGAffineTransform(scaleX: integerScale, y: integerScale)
        )

        let context = CIContext()
        return context.createCGImage(scaledImage, from: scaledImage.extent)
    }
    #endif
}
#endif
