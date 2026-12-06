import SwiftUI
#if canImport(CoreImage)
import CoreImage
import CoreImage.CIFilterBuiltins
#endif
#if canImport(Vision)
import Vision
#endif
#if canImport(ImageIO)
import ImageIO
#endif

/// Cross-platform QR code generation and image decoding.
public enum QRCodeCodec: Sendable {
    #if canImport(CoreImage)
    /// Renders `payload` into a crisp monochrome `CGImage`, or `nil` when encoding fails.
    public static func generateCGImage(from payload: String, scale: CGFloat = 10) -> CGImage? {
        guard !payload.isEmpty else { return nil }
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(payload.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        let context = CIContext(options: [.useSoftwareRenderer: false])
        return context.createCGImage(scaled, from: scaled.extent)
    }
    #endif

    #if canImport(Vision)
    /// Decodes all QR code payloads found inside `cgImage`.
    public static func decodePayloads(from cgImage: CGImage) -> [String] {
        let request = VNDetectBarcodesRequest()
        request.symbologies = [.qr]
        let handler = VNImageRequestHandler(cgImage: cgImage, options: [:])
        do {
            try handler.perform([request])
        } catch {
            return []
        }
        return (request.results ?? [])
            .compactMap(\.payloadStringValue)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }
    #endif

    #if canImport(ImageIO) && canImport(Vision)
    /// Decodes all QR code payloads found in raw image data (PNG/JPEG/HEIC/…).
    public static func decodePayloads(from data: Data) -> [String] {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let cgImage = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return [] }
        return decodePayloads(from: cgImage)
    }
    #endif
}

/// Crisp, non-blurred QR code view with a high-contrast white quiet zone.
public struct QRCodeImageView: View {
    public let payload: String
    public var size: CGFloat

    public init(payload: String, size: CGFloat = 220) {
        self.payload = payload
        self.size = size
    }

    public var body: some View {
        Group {
            #if canImport(CoreImage)
            if let cgImage = QRCodeCodec.generateCGImage(from: payload) {
                Image(decorative: cgImage, scale: 1)
                    .interpolation(.none)
                    .resizable()
                    .scaledToFit()
                    .frame(width: size, height: size)
                    .padding(14)
                    .background(Color.white, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            } else {
                fallback
            }
            #else
            fallback
            #endif
        }
    }

    private var fallback: some View {
        ContentUnavailableView(
            "QR Code Unavailable",
            systemImage: "qrcode",
            description: Text("Could not encode this node.")
        )
        .frame(width: size, height: size)
    }
}
