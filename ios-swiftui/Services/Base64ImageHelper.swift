import UIKit

// MARK: - Base64 图片解码与内存缓存（避免主线程反复解码导致掉帧）

enum Base64ImageHelper {
    private static let cache = NSCache<NSString, UIImage>()

    static func decode(_ raw: String) -> UIImage? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let key = trimmed as NSString
        if let hit = cache.object(forKey: key) {
            return hit
        }
        let base64String: String
        if let comma = trimmed.firstIndex(of: ","), trimmed.hasPrefix("data:image") {
            base64String = String(trimmed[trimmed.index(after: comma)...])
        } else {
            base64String = trimmed
        }
        guard let data = Data(base64Encoded: base64String),
              let image = UIImage(data: data) else {
            return nil
        }
        cache.setObject(image, forKey: key)
        return image
    }

    static func decodeAsync(_ raw: String) async -> UIImage? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let hit = cache.object(forKey: trimmed as NSString) {
            return hit
        }
        return await Task.detached(priority: .userInitiated) {
            decode(trimmed)
        }.value
    }

    static func averageLuminance(_ image: UIImage) -> Double {
        let size = CGSize(width: 16, height: 16)
        let bytesPerRow = 16 * 4
        var buffer = [UInt8](repeating: 0, count: 16 * 16 * 4)
        guard let ctx = CGContext(
            data: &buffer,
            width: 16,
            height: 16,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let cgImage = image.cgImage else {
            return 0.5
        }
        ctx.draw(cgImage, in: CGRect(origin: .zero, size: size))
        var sum = 0.0
        for i in stride(from: 0, to: buffer.count, by: 4) {
            sum += (0.2126 * Double(buffer[i]) + 0.7152 * Double(buffer[i + 1]) + 0.0722 * Double(buffer[i + 2])) / 255.0
        }
        return sum / 256.0
    }

    static func topRegionLuminance(_ image: UIImage) -> Double {
        guard let cgImage = image.cgImage else { return averageLuminance(image) }
        let stripHeight = max(1, Int(Double(cgImage.height) * 0.16))
        let cropRect = CGRect(x: 0, y: 0, width: cgImage.width, height: stripHeight)
        guard let topCg = cgImage.cropping(to: cropRect) else { return averageLuminance(image) }
        let size = CGSize(width: 16, height: 8)
        let bytesPerRow = 16 * 4
        var buffer = [UInt8](repeating: 0, count: 16 * 8 * 4)
        guard let ctx = CGContext(
            data: &buffer,
            width: 16,
            height: 8,
            bitsPerComponent: 8,
            bytesPerRow: bytesPerRow,
            space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else {
            return averageLuminance(image)
        }
        ctx.draw(topCg, in: CGRect(origin: .zero, size: size))
        var sum = 0.0
        for i in stride(from: 0, to: buffer.count, by: 4) {
            sum += (0.2126 * Double(buffer[i]) + 0.7152 * Double(buffer[i + 1]) + 0.0722 * Double(buffer[i + 2])) / 255.0
        }
        return sum / 128.0
    }

    static func compressToDataURL(_ imageData: Data, maxSide: CGFloat, quality: CGFloat) -> String? {
        guard let uiImage = UIImage(data: imageData) else { return nil }
        let maxDim = max(uiImage.size.width, uiImage.size.height)
        guard maxDim > 0 else { return nil }
        let scale = min(1.0, maxSide / maxDim)
        let newSize = CGSize(width: uiImage.size.width * scale, height: uiImage.size.height * scale)
        let format = UIGraphicsImageRendererFormat.default()
        format.scale = 1.0
        let renderer = UIGraphicsImageRenderer(size: newSize, format: format)
        let resized = renderer.image { _ in
            uiImage.draw(in: CGRect(origin: .zero, size: newSize))
        }
        guard let jpeg = resized.jpegData(compressionQuality: quality) else { return nil }
        return "data:image/jpeg;base64," + jpeg.base64EncodedString()
    }
}
