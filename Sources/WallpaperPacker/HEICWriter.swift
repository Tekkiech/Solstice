import CoreGraphics
import Foundation
import ImageIO
import WallpaperEngine

/// Writes several pictures into one HEIC file, drawing each one only when the encoder asks for it.
enum HEICWriter {
    typealias Draw = (_ index: Int, _ destination: UnsafeMutableRawPointer) throws -> Void

    /// One picture that does not exist until ImageIO wants its bytes.
    private final class Frame {
        let index: Int
        let length: Int
        let job: Job
        var mapping: MappedFrame?
        init(index: Int, length: Int, job: Job) { self.index = index; self.length = length; self.job = job }
    }

    private final class Job {
        let draw: Draw
        /// The first failure. ImageIO only learns that a picture has no bytes.
        var error: Error?
        init(draw: @escaping Draw) { self.draw = draw }
    }

    static func write(to url: URL, frames: Int, size: PixelSize, quality: Double, tag: DesktopTag, draw: @escaping Draw) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.heic" as CFString, frames, nil) else {
            throw PackError.encoder("this Mac has no HEIC encoder, or the file could not be created")
        }
        let job = Job(draw: draw)
        let options = [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary
        let metadata = try tag.metadata()
        for index in 0..<frames {
            let image = try image(Frame(index: index, length: size.pixels * WallpaperRenderer.bytesPerPixel, job: job), size)
            if index == 0 {
                CGImageDestinationAddImageAndMetadata(destination, image, metadata, options)
            } else {
                CGImageDestinationAddImage(destination, image, options)
            }
        }
        // All drawing and encoding happens in here.
        let finished = CGImageDestinationFinalize(destination)
        if let error = job.error { throw error }
        guard finished else { throw PackError.encoder("the encoder gave no reason") }
    }

    private static func image(_ frame: Frame, _ size: PixelSize) throws -> CGImage {
        var callbacks = CGDataProviderDirectCallbacks(version: 0, getBytePointer: { info in
            let frame = Unmanaged<Frame>.fromOpaque(info!).takeUnretainedValue()
            // ImageIO asks a second time when it gets nothing. Do not try again: the export is over.
            guard frame.job.error == nil else { return nil }
            if let mapping = frame.mapping { return UnsafeRawPointer(mapping.pointer) }
            // One pool per picture. Every callback runs inside a single call to Finalize, so without it
            // Metal's buffers for all of them would stay until the end.
            return autoreleasepool {
                do {
                    let mapping = try MappedFrame(length: frame.length)
                    try frame.job.draw(frame.index, mapping.pointer)
                    frame.mapping = mapping
                    return UnsafeRawPointer(mapping.pointer)
                } catch {
                    frame.job.error = error
                    return nil
                }
            }
        }, releaseBytePointer: { info, _ in
            Unmanaged<Frame>.fromOpaque(info!).takeUnretainedValue().mapping = nil
        }, getBytesAtPosition: nil, releaseInfo: { info in
            Unmanaged<Frame>.fromOpaque(info!).release()
        })
        let info = Unmanaged.passRetained(frame).toOpaque()
        guard let provider = CGDataProvider(directInfo: info, size: off_t(frame.length), callbacks: &callbacks) else {
            Unmanaged<Frame>.fromOpaque(info).release()
            throw PackError.encoder("no memory for picture \(frame.index + 1)")
        }
        guard let image = WallpaperRenderer.wrap(provider, size: size) else {
            throw PackError.encoder("picture \(frame.index + 1) has an unsupported format")
        }
        return image
    }
}
