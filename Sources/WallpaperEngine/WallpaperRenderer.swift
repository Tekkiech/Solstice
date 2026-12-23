import CoreGraphics
import Foundation
import Metal
import ShaderSource
import WallpaperConfig

public enum RenderError: LocalizedError, Equatable {
    case noGPU
    case shaders(String)
    case outOfMemory(Int)
    case gpu(String)
    case cancelled

    public var errorDescription: String? {
        switch self {
        case .noGPU: "This Mac has no Metal graphics device."
        case .shaders(let message): "The shaders did not compile: \(message)"
        case .outOfMemory(let bytes): "Not enough memory for a \(bytes / 1_048_576) MB drawing buffer."
        case .gpu(let message): "The graphics processor reported an error: \(message)"
        case .cancelled: "Cancelled."
        }
    }
}

public struct RenderStats: Equatable, Sendable {
    public var tiles = 0
    /// Time the GPU was busy, and its longest single tile, in seconds.
    public var gpu = 0.0
    public var longestTile = 0.0
    public var seconds = 0.0
    public init() {}
}

/// Draws moments on the GPU, one tile at a time. A tile is a separate, short piece of GPU work, so a
/// 6K frame neither blocks the screen nor needs a frame-sized buffer: graphics memory is one tile
/// (4 MB), whatever the size of the picture. Safe to use from several threads; tiles interleave.
public final class WallpaperRenderer: @unchecked Sendable {
    public static let bytesPerPixel = 4
    public static let defaultTile = 1024
    /// Samples per pixel for previews and exports.
    public static let samples = 4

    public let deviceName: String
    /// Time taken to compile the shaders.
    public let setupSeconds: Double

    private let device: MTLDevice
    private let queue: MTLCommandQueue
    private let pipelines: [Family: MTLComputePipelineState]

    /// Compiles the shaders: takes a moment, so call it off the main thread.
    public init() throws {
        let start = ContinuousClock.now
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw RenderError.noGPU }
        self.device = device
        self.queue = queue
        deviceName = device.name
        do {
            let library = try device.makeLibrary(source: String(cString: hg_shader_source()), options: nil)
            var pipelines: [Family: MTLComputePipelineState] = [:]
            for family in Family.allCases {
                guard let function = library.makeFunction(name: "hg_\(family.rawValue)") else {
                    throw RenderError.shaders("no kernel for \(family.rawValue)")
                }
                pipelines[family] = try device.makeComputePipelineState(function: function)
            }
            self.pipelines = pipelines
        } catch let error as RenderError {
            throw error
        } catch {
            throw RenderError.shaders(error.localizedDescription)
        }
        setupSeconds = start.duration(to: .now).seconds
    }

    /// Draws a moment into `destination`, `size.height` rows of packed 10-bit pixels. `isCancelled` is
    /// asked before each tile.
    @discardableResult
    public func render(_ moment: Moment, size: PixelSize, into destination: UnsafeMutableRawPointer, bytesPerRow: Int,
                       tile: Int = defaultTile, samples: Int = samples, isCancelled: () -> Bool = { false }) throws -> RenderStats {
        let start = ContinuousClock.now
        let side = min(tile, max(size.width, size.height))
        let length = side * side * Self.bytesPerPixel
        guard let buffer = device.makeBuffer(length: length, options: .storageModeShared) else { throw RenderError.outOfMemory(length) }
        let pipeline = pipelines[moment.look.family]!
        var scene = moment.scene(size: size, samples: samples)
        var stats = RenderStats()
        for y in stride(from: 0, to: size.height, by: side) {
            for x in stride(from: 0, to: size.width, by: side) {
                if isCancelled() { throw RenderError.cancelled }
                let width = min(side, size.width - x), height = min(side, size.height - y)
                let seconds = try draw(&scene, pipeline, x, y, width, height, side, buffer)
                for row in 0..<height {
                    memcpy(destination + (y + row) * bytesPerRow + x * Self.bytesPerPixel,
                           buffer.contents() + row * side * Self.bytesPerPixel, width * Self.bytesPerPixel)
                }
                stats.tiles += 1
                stats.gpu += seconds
                stats.longestTile = max(stats.longestTile, seconds)
            }
        }
        stats.seconds = start.duration(to: .now).seconds
        return stats
    }

    /// One tile. Returns the time the GPU spent on it.
    private func draw(_ scene: inout HGScene, _ pipeline: MTLComputePipelineState, _ x: Int, _ y: Int,
                      _ width: Int, _ height: Int, _ stride: Int, _ buffer: MTLBuffer) throws -> Double {
        try autoreleasepool {
            guard let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else {
                throw RenderError.gpu("no command buffer")
            }
            var tile = HGTile(origin: SIMD2(UInt32(x), UInt32(y)), stride: UInt32(stride), reserved: 0)
            encoder.setComputePipelineState(pipeline)
            encoder.setBytes(&scene, length: MemoryLayout<HGScene>.stride, index: 0)
            encoder.setBytes(&tile, length: MemoryLayout<HGTile>.stride, index: 1)
            encoder.setBuffer(buffer, offset: 0, index: 2)
            let w = pipeline.threadExecutionWidth
            encoder.dispatchThreads(MTLSize(width: width, height: height, depth: 1),
                                    threadsPerThreadgroup: MTLSize(width: w, height: pipeline.maxTotalThreadsPerThreadgroup / w, depth: 1))
            encoder.endEncoding()
            commands.commit()
            commands.waitUntilCompleted()
            guard commands.status == .completed else {
                throw RenderError.gpu(commands.error?.localizedDescription ?? "unknown")
            }
            return commands.gpuEndTime - commands.gpuStartTime
        }
    }

    /// Draws a moment as an image in memory. For previews and stills.
    public func image(_ moment: Moment, size: PixelSize, samples: Int = samples) throws -> (image: CGImage, stats: RenderStats) {
        let bytesPerRow = size.width * Self.bytesPerPixel
        let length = bytesPerRow * size.height
        guard let data = malloc(length) else { throw RenderError.outOfMemory(length) }
        let stats: RenderStats
        do { stats = try render(moment, size: size, into: data, bytesPerRow: bytesPerRow, samples: samples) } catch { free(data); throw error }
        guard let provider = CGDataProvider(dataInfo: nil, data: data, size: length, releaseData: { _, data, _ in free(UnsafeMutableRawPointer(mutating: data)) }),
              let image = Self.wrap(provider, size: size) else { throw RenderError.outOfMemory(length) }
        return (image, stats)
    }

    /// An image over pixels in the format the shaders write: 10 bits per channel, Display P3.
    public static func wrap(_ provider: CGDataProvider, size: PixelSize) -> CGImage? {
        let info = CGBitmapInfo(rawValue: CGImageAlphaInfo.noneSkipFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue
                                | CGImagePixelFormatInfo.RGB101010.rawValue)
        return CGImage(width: size.width, height: size.height, bitsPerComponent: 10, bitsPerPixel: 32,
                       bytesPerRow: size.width * bytesPerPixel, space: CGColorSpace(name: CGColorSpace.displayP3)!, bitmapInfo: info,
                       provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
    }
}

extension Duration {
    public var seconds: Double { Double(components.seconds) + Double(components.attoseconds) / 1e18 }
}
