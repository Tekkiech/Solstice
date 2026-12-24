import Foundation
import Metal
import QuartzCore
import ShaderSource
import WallpaperConfig

/// Draws one family on a display again and again, as a picture that moves. One per display.
public final class LiveRenderer {
    public let device: MTLDevice
    private let queue: MTLCommandQueue
    private let picture: MTLComputePipelineState
    private let grain: MTLComputePipelineState
    /// The film grain stays the same from picture to picture, so it is worked out once per size.
    private var grained: MTLTexture?
    private let tables: Tables?
    /// One per picture that may be on its way at the same time, so that none is overwritten while in use.
    private let scratch: [MTLBuffer]
    private var turn = 0

    /// Compiles the shaders of this family only.
    public init(_ family: Family, device: MTLDevice? = MTLCreateSystemDefaultDevice()) throws {
        guard let device, let queue = device.makeCommandQueue() else { throw RenderError.noGPU }
        self.device = device
        self.queue = queue
        let shaders = try Shaders(device)
        picture = try shaders.kernel("hg_\(family.rawValue)_live")
        grain = try shaders.kernel("hg_grain")
        tables = family == .crests ? try Tables(shaders) : nil
        scratch = try tables.map { tables in try (0..<3).map { _ in try tables.buffer() } } ?? []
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
        guard let commands = queue.makeCommandBuffer(), let encoder = commands.makeComputeCommandEncoder() else {
            throw RenderError.gpu("no command buffer")
        }
        let (whole, x, y) = Self.framing(texture.width, texture.height)
        var scene = moment.scene(size: whole, samples: samples)
        var part = HGTile(origin: SIMD2(UInt32(x), UInt32(y)), stride: 0, reserved: 0)
        encoder.setBytes(&scene, length: MemoryLayout<HGScene>.stride, index: 0)
        encoder.setBytes(&part, length: MemoryLayout<HGTile>.stride, index: 1)
        if let tables {
            turn = (turn + 1) % scratch.count
            encoder.setBuffer(scratch[turn], offset: 0, index: 3)
            tables.fill(encoder)
        }
        if grained?.width != texture.width || grained?.height != texture.height {
            let description = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .r8Snorm, width: texture.width, height: texture.height, mipmapped: false)
            (description.usage, description.storageMode) = ([.shaderWrite, .shaderRead], .private)
            guard let made = device.makeTexture(descriptor: description) else { throw RenderError.outOfMemory(texture.width * texture.height) }
            grained = made
            encoder.setComputePipelineState(grain)
            encoder.setTexture(made, index: 1)
            encoder.dispatch(texture.width, texture.height, grain)
        }
        encoder.setComputePipelineState(picture)
        encoder.setTexture(texture, index: 0)
        encoder.setTexture(grained, index: 1)
        encoder.dispatch(texture.width, texture.height, picture)
        encoder.endEncoding()
        if let drawable { commands.present(drawable) }
        commands.addCompletedHandler { done($0.gpuEndTime - $0.gpuStartTime) }
        commands.commit()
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
        do { library = try device.makeLibrary(source: String(cString: hg_shader_source()), options: nil) } catch {
            throw RenderError.shaders(error.localizedDescription)
        }
    }

    func kernel(_ name: String) throws -> MTLComputePipelineState {
        guard let function = library.makeFunction(name: name) else { throw RenderError.shaders("no kernel \(name)") }
        do { return try device.makeComputePipelineState(function: function) } catch { throw RenderError.shaders(error.localizedDescription) }
    }
}

/// What Glass Crests works out once per picture (see Crests.metal).
struct Tables {
    private let kernel: MTLComputePipelineState

    init(_ shaders: Shaders) throws { kernel = try shaders.kernel("hg_crests_tables") }

    func buffer() throws -> MTLBuffer {
        let length = Int(HG_TABLE) * MemoryLayout<SIMD2<Float>>.stride
        guard let buffer = kernel.device.makeBuffer(length: length, options: .storageModePrivate) else { throw RenderError.outOfMemory(length) }
        return buffer
    }

    /// The scene and the buffer are already set.
    func fill(_ encoder: MTLComputeCommandEncoder) {
        encoder.setComputePipelineState(kernel)
        encoder.dispatchThreads(MTLSize(width: Int(HG_TABLE), height: 1, depth: 1),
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
