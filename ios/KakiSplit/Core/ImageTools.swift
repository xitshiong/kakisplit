import CoreImage.CIFilterBuiltins
import UIKit

/// Native replacement for the canvas resizing in App.jsx (receipts) and paymentQr.mjs (QR images).
enum ImageTools {
    static let maxQRLength = 80_000
    static let qrEdges: [CGFloat] = [1024, 768, 576, 400]

    static func resized(_ image: UIImage, maxSide: CGFloat) -> UIImage {
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: max(1, (image.size.width * scale).rounded()), height: max(1, (image.size.height * scale).rounded()))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        return UIGraphicsImageRenderer(size: size, format: format).image { context in
            UIColor.white.setFill()
            context.fill(CGRect(origin: .zero, size: size))
            image.draw(in: CGRect(origin: .zero, size: size))
        }
    }

    static func receiptDataURL(_ image: UIImage) -> String? {
        let maxSide: CGFloat = image.size.height > image.size.width * 2 ? 3200 : 2000
        return resized(image, maxSide: maxSide).jpegData(compressionQuality: 0.85).map { "data:image/jpeg;base64,\($0.base64EncodedString())" }
    }

    /// Shrinks a payment QR until its data URL fits the 80k limit, preferring PNG for crisp modules.
    static func qrDataURL(_ image: UIImage) -> String? {
        for edge in qrEdges {
            let small = resized(image, maxSide: edge)
            if let png = small.pngData().map({ "data:image/png;base64,\($0.base64EncodedString())" }), png.count <= maxQRLength { return png }
            if let jpeg = small.jpegData(compressionQuality: 0.9).map({ "data:image/jpeg;base64,\($0.base64EncodedString())" }), jpeg.count <= maxQRLength { return jpeg }
        }
        return resized(image, maxSide: qrEdges.last!).jpegData(compressionQuality: 0.8)
            .map { "data:image/jpeg;base64,\($0.base64EncodedString())" }
            .flatMap { $0.count <= maxQRLength ? $0 : nil }
    }

    static func image(fromDataURL string: String?) -> UIImage? {
        guard let string, let comma = string.firstIndex(of: ","), string.hasPrefix("data:") else { return nil }
        return Data(base64Encoded: String(string[string.index(after: comma)...])).flatMap(UIImage.init(data:))
    }

    static func qrCode(for text: String) -> UIImage? {
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(text.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage?.transformed(by: CGAffineTransform(scaleX: 10, y: 10)),
              let cg = CIContext().createCGImage(output, from: output.extent) else { return nil }
        return UIImage(cgImage: cg)
    }
}
