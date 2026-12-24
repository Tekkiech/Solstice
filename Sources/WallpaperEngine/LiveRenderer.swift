import Foundation
import Metal
import QuartzCore
import ShaderSource
import WallpaperConfig
import os

/// Draws one family on a display again and again, as a picture that moves. One per display.
public final class LiveRenderer {
    /// What a family needs, compiled. That takes 30 ms or more, too long when a view has to show something at once,
    /// so it is kept for the next renderer of this process.
    private struct Kit {
        let device: MTLDevice, queue: MTLCommandQueue
        let picture: MTLComputePipelineState, grain: MTLComputePipelineState
        let tables: Tables?

        init(_ family: Family) throws {
            guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue() else { throw RenderError.noGPU }
            (self.device, self.queue) = (device, queue)
            let shaders = try Shaders(device)
            picture = try shaders.kernel("sol_\(family.rawValue)_live")
            grain = try shaders.kernel("sol_grain")
            tables = try Tables(family, shaders)
        }
    }
    private static let kits = OSAllocatedUnfairLock<[Family: Kit]>(uncheckedState: [:])

    private let kit: Kit
    /// The film grain stays the same from picture to picture, so it is worked out once per size.
    private var grained: MTLTexture?
    /// One per picture that may be on its way at the same time, so that none is overwritten while in use.
    private let scratch: [MTLBuffer]
    private var turn = 0

    public var device: MTLDevice { kit.device }

    /// Pictures a second. Horizon Light costs the most, and nothing in it moves fast.
    public static func rate(_ family: Family) -> Double {
        family == .horizon || ProcessInfo.processInfo.isLowPowerModeEnabled ? 30 : 60
    }

    public init(_ family: Family) throws {
        kit = try Self.kits.withLockUnchecked { kits in
            if let kit = kits[family] { return kit }
            let kit = try Kit(family)
            kits[family] = kit
            return kit
        }
        scratch = try kit.tables.map { tables in try (0..<3).map { _ in try tables.buffer() } } ?? []
    }

    /// Gets a layer ready to be drawn on. More than six million pixels would cost power without showing: the picture is
    /// soft, and it moves.
    public func set(up layer: CAMetalLayer, points: CGSize, scale: CGFloat) {
        let fit = scale * min(1, (6_000_000 / (points.width * points.height * scale * scale)).squareRoot())
        let size = CGSize(width: (points.width * fit).rounded(), height: (points.height * fit).rounded())
        guard layer.device == nil || layer.drawableSize != size else { return }
        layer.device = device
        layer.pixelFormat = .bgr10a2Unorm
        layer.colorspace = CGColorSpace(name: CGColorSpace.displayP3)
        layer.framebufferOnly = false  // the shaders write to it directly
        layer.isOpaque = true
        layer.drawableSize = size
    }

    /// Fills a texture and shows it if it belongs to a display's layer. Returns at once. `done` is called on another
    /// thread with the time the GPU spent, in seconds. No more than three pictures may be on their way.
    public func draw(_ moment: Moment, samples: Int, into texture: MTLTexture, show drawable: CAMetalDrawable? = nil,
                     done: @escaping @Sendable (Double) -> Void) throws {
        let commands = try encode(moment, samples, texture)
        if let drawable { commands.present(drawable) }
        commands.addCompletedHandler { done($0.gpuEndTime - $0.gpuStartTime) }
        commands.commit()
    }

    /// Puts a picture on a layer as part of the current screen update. A layer that is about to appear is never
    /// seen without it.
    public func drawFirst(_ moment: Moment, samples: Int, on layer: CAMetalLayer) throws {
        layer.presentsWithTransaction = true
        defer { layer.presentsWithTransaction = false }
        guard let drawable = layer.nextDrawable() else { throw RenderError.gpu("no picture to draw on") }
        let commands = try encode(moment, samples, drawable.texture)
        commands.commit()
        commands.waitUntilScheduled()
        drawable.present()
    }

    private func encode(_ moment: Moment, _ samples: Int, _ texture: MTLTexture) throws -> MTLCommandBuffer {
        guard let commands = kit.queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else {
            throw RenderError.gpu("no command buffer")
        }
        let (whole, x, y) = Self.framing(texture.width, texture.height)
        var scene = moment.scene(size: whole, samples: samples)
        var part = SolTile(origin: SIMD2(UInt32(x), UInt32(y)), stride: 0, reserved: 0)
        encoder.setBytes(&scene, length: MemoryLayout<SolScene>.stride, index: 0)
        encoder.setBytes(&part, length: MemoryLayout<SolTile>.stride, index: 1)
        if let tables = kit.tables {
            turn = (turn + 1) % scratch.count
            encoder.setBuffer(scratch[turn], offset: 0, index: 3)
            tables.fill(encoder)
        }
        if grained?.width != texture.width || grained?.height != texture.height {
            let description = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Snorm, width: texture.width, height: texture.height, mipmapped: false)
            (description.usage, description.storageMode) = ([.shaderWrite, .shaderRead], .private)
            guard let made = device.makeTexture(descriptor: description) else { throw RenderError.outOfMemory(texture.width * texture.height) }
            grained = made
            encoder.setComputePipelineState(kit.grain)
            encoder.setTexture(made, index: 1)
            encoder.dispatch(texture.width, texture.height, kit.grain)
        }
        encoder.setComputePipelineState(kit.picture)
        encoder.setTexture(texture, index: 0)
        encoder.setTexture(grained, index: 1)
        encoder.dispatch(texture.width, texture.height, kit.picture)
        encoder.endEncoding()
        return commands
    }

    /// What macOS shows of a wallpaper on a display that is not 16:9: it fills the display and cuts the rest off
    /// evenly at two sides. The moving picture does the same, so its shapes stand where the desktop's are.
    static func framing(_ width: Int, _ height: Int) -> (whole: PixelSize, x: Int, y: Int) {
        let shape = Double(PixelSize.fiveK.width) / Double(PixelSize.fiveK.height)
        let whole = Double(width) < Double(height) * shape ? PixelSize(Int((Double(height) * shape).rounded()), height)
                                                           : PixelSize(width, Int((Double(width) / shape).rounded()))
        return (whole, (whole.width - width) / 2, (whole.height - height) / 2)
    }
}

/// The embedded shaders, compiled for a device.
struct Shaders {
    let device: MTLDevice
    private let library: MTLLibrary

    init(_ device: MTLDevice) throws {
        self.device = device
        do { library = try device.makeLibrary(source: String(cString: sol_shader_source()), options: nil) } catch {
            throw RenderError.shaders(error.localizedDescription)
        }
    }

    func kernel(_ name: String) throws -> MTLComputePipelineState {
        guard let function = library.makeFunction(name: name) else { throw RenderError.shaders("no kernel \(name)") }
        do { return try device.makeComputePipelineState(function: function) } catch { throw RenderError.shaders(error.localizedDescription) }
    }
}

/// What a family works out once per picture (see Tables.metal). Depth Gradient has nothing of the kind.
struct Tables {
    private let kernel: MTLComputePipelineState
    private let count: Int

    init?(_ family: Family, _ shaders: Shaders) throws {
        guard family != .depth else { return nil }
        kernel = try shaders.kernel("sol_\(family.rawValue)_tables")
        count = Int(family == .ridges ? SOL_TABLE_OUTLINES : SOL_TABLE)
    }

    func buffer() throws -> MTLBuffer {
        let length = count * MemoryLayout<SIMD2<Float>>.stride
        guard let buffer = kernel.device.makeBuffer(length: length, options: .storageModePrivate) else { throw RenderError.outOfMemory(length) }
        return buffer
    }

    /// The scene and the buffer are already set.
    func fill(_ encoder: MTLComputeCommandEncoder) {
        encoder.setComputePipelineState(kernel)
        encoder.dispatchThreads(MTLSize(width: count, height: 1, depth: 1),
                                threadsPerThreadgroup: MTLSize(width: kernel.maxTotalThreadsPerThreadgroup, height: 1, depth: 1))
    }
}

extension MTLComputeCommandEncoder {
    func dispatch(_ width: Int, _ height: Int, _ pipeline: MTLComputePipelineState) {
        let w = pipeline.threadExecutionWidth
        dispatchThreads(MTLSize(width: width, height: height, depth: 1),
                        threadsPerThreadgroup: MTLSize(width: w, height: pipeline.maxTotalThreadsPerThreadgroup / w, depth: 1))
    }
}
