import SwiftUI
import ImageIO

/// One bounded, cookie-free image for the playing song, shared by the
/// compact players and Control Center. No identifier or artwork is persisted.
@MainActor @Observable
final class PlayerArtwork {
    private(set) var url: URL?
    private(set) var image: NSImage?
    private(set) var tint = Color.indigo
    @ObservationIgnored private var task: Task<Void, Never>?

    private final class ArtworkPolicy: NSObject, URLSessionTaskDelegate {
        func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                        newRequest request: URLRequest) async -> URLRequest? { nil }
    }

    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.urlCredentialStorage = nil
        config.timeoutIntervalForResource = 12
        return URLSession(configuration: config, delegate: ArtworkPolicy(), delegateQueue: nil)
    }()

    func update(_ requested: URL?, completion: @escaping @MainActor () -> Void) {
        let link = requested.flatMap { MusicSite.cover($0.absoluteString) }
        guard link != url else { return }
        task?.cancel()
        image = nil
        url = link
        tint = .indigo
        guard let link else { return }
        task = Task { [weak self] in
            guard let cg = try? await Self.thumbnail(link), !Task.isCancelled, let self, self.url == link else { return }
            self.image = NSImage(cgImage: cg, size: NSSize(width: cg.width, height: cg.height))
            self.tint = Self.color(cg)
            completion()
        }
    }

    nonisolated static func thumbnail(_ url: URL, maxPixels: Int = 480) async throws -> CGImage? {
        guard MusicSite.cover(url.absoluteString) != nil, (1...960).contains(maxPixels) else { return nil }
        let (bytes, response) = try await session.bytes(from: url)
        defer { bytes.task.cancel() }
        guard (response as? HTTPURLResponse)?.statusCode == 200, response.mimeType?.hasPrefix("image/") == true,
              response.expectedContentLength <= 3_000_000 else { return nil }
        var data = Data()
        for try await byte in bytes {
            guard data.count < 3_000_000 else { return nil }
            data.append(byte)
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                         kCGImageSourceThumbnailMaxPixelSize: maxPixels,
                                         kCGImageSourceCreateThumbnailWithTransform: true]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }

    private static func color(_ image: CGImage) -> Color {
        var pixel = [UInt8](repeating: 0, count: 4)
        let rendered = pixel.withUnsafeMutableBytes { raw -> Bool in
            guard let context = CGContext(data: raw.baseAddress, width: 1, height: 1, bitsPerComponent: 8,
                bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
                else { return false }
            context.interpolationQuality = .high
            context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
            return true
        }
        guard rendered else { return .indigo }
        let rgb = NSColor(calibratedRed: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255,
                          blue: CGFloat(pixel[2]) / 255, alpha: 1)
        guard rgb.saturationComponent > 0.08 else { return .indigo }
        return Color(hue: rgb.hueComponent, saturation: max(0.55, rgb.saturationComponent), brightness: 0.8)
    }
}
