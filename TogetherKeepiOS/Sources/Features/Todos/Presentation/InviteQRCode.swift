import CoreImage
import Foundation

enum InviteQRCode {
    private static let prefix = "togetherkeep://invite/"
    private static let context = CIContext(options: [.useSoftwareRenderer: true])

    static func code(from payload: String) -> String? {
        guard payload.hasPrefix(prefix) else { return nil }
        return normalizedCode(payload.dropFirst(prefix.count))
    }

    static func image(for code: String) -> CGImage? {
        guard let code = normalizedCode(code[...]),
              let matrix = CIFilter(name: "CIQRCodeGenerator", parameters: [
                "inputMessage": Data((prefix + code).utf8),
                "inputCorrectionLevel": "M"
              ])?.outputImage else { return nil }
        let paper = CIImage(color: .white).cropped(to: matrix.extent.insetBy(dx: -4, dy: -4))
        let image = matrix.composited(over: paper)
            .samplingNearest().transformed(by: CGAffineTransform(scaleX: 8, y: 8))
        return context.createCGImage(image, from: image.extent)
    }

    private static func normalizedCode(_ code: Substring) -> String? {
        guard code.utf8.count == 16, code.allSatisfy({ $0.isASCII && $0.isHexDigit }) else { return nil }
        return code.uppercased()
    }
}
