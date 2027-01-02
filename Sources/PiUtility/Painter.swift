import Metal
import QuartzCore
import simd
import SwiftUI

/// Draws the board from any side. The light that reaches each corner is already in the files, only what depends on the camera is calculated here.
final class Painter: @unchecked Sendable {
    /// Without a graphics chip there is no board.
    static let shared = Painter()
    static let format = MTLPixelFormat.bgra8Unorm, depthFormat = MTLPixelFormat.depth32Float, samples = 4

    let device: MTLDevice, nothing: MTLTexture
    private let queue: MTLCommandQueue, board: MTLRenderPipelineState, solid: MTLRenderPipelineState, soft: MTLRenderPipelineState, table: MTLRenderPipelineState, glow: MTLRenderPipelineState, foot: MTLRenderPipelineState, marks: MTLRenderPipelineState, dark: MTLRenderPipelineState, near: MTLDepthStencilState, same: MTLDepthStencilState, below: MTLDepthStencilState, over: MTLDepthStencilState

    private init?() {
        let options = MTLCompileOptions()
        options.preserveInvariance = true
        guard let device = MTLCreateSystemDefaultDevice(), let queue = device.makeCommandQueue(), let code = Bundle.main.url(forResource: "Board", withExtension: "metal").flatMap({ try? String(contentsOf: $0, encoding: .utf8) }), let library = try? device.makeLibrary(source: code, options: options) else { return nil }
        (self.device, self.queue) = (device, queue)
        let corner = MTLVertexDescriptor()
        for (index, (format, offset)) in [(MTLVertexFormat.ushort4, 0), (.short2Normalized, 8), (.uchar4Normalized, 12), (.uchar4Normalized, 16)].enumerated() { (corner.attributes[index].format, corner.attributes[index].offset) = (format, offset) }
        corner.layouts[0].stride = 20
        func pipeline(_ vertex: String, _ fragment: String, corner: MTLVertexDescriptor?, isSoft: Bool = true, isSeen: Bool = true, keepsShape: Bool = false) -> MTLRenderPipelineState? {
            let what = MTLRenderPipelineDescriptor(), color = what.colorAttachments[0]!
            (what.vertexFunction, what.fragmentFunction, what.vertexDescriptor) = (library.makeFunction(name: vertex), isSeen ? library.makeFunction(name: fragment) : nil, corner)
            (what.rasterSampleCount, what.depthAttachmentPixelFormat, color.pixelFormat) = (Self.samples, Self.depthFormat, Self.format)
            if !isSeen { color.writeMask = [] }
            if isSoft {
                color.isBlendingEnabled = true
                (color.destinationRGBBlendFactor, color.destinationAlphaBlendFactor) = (.oneMinusSourceAlpha, keepsShape ? .one : .oneMinusSourceAlpha)
                if keepsShape { color.sourceAlphaBlendFactor = .zero }
            }
            return try? device.makeRenderPipelineState(descriptor: what)
        }
        guard let board = pipeline("boardCorner", "boardPixel", corner: corner, isSoft: false), let solid = pipeline("boardCorner", "boardPixel", corner: corner, isSoft: false, isSeen: false), let soft = pipeline("boardCorner", "boardPixel", corner: corner), let table = pipeline("tableCorner", "tablePixel", corner: nil), let glow = pipeline("glowCorner", "glowPixel", corner: nil), let foot = pipeline("footCorner", "footPixel", corner: nil), let marks = pipeline("markCorner", "markPixel", corner: nil), let dark = pipeline("darkCorner", "darkPixel", corner: nil, keepsShape: true) else { return nil }
        (self.board, self.solid, self.soft, self.table, self.glow, self.foot, self.marks, self.dark) = (board, solid, soft, table, glow, foot, marks, dark)
        let depth = MTLDepthStencilDescriptor()
        (depth.depthCompareFunction, depth.isDepthWriteEnabled) = (.less, true)
        near = device.makeDepthStencilState(descriptor: depth)!
        depth.isDepthWriteEnabled = false
        below = device.makeDepthStencilState(descriptor: depth)!
        depth.depthCompareFunction = .lessEqual
        same = device.makeDepthStencilState(descriptor: depth)!
        depth.depthCompareFunction = .always
        over = device.makeDepthStencilState(descriptor: depth)!
        let empty = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .rgba8Unorm, width: 1, height: 1, mipmapped: false)
        nothing = device.makeTexture(descriptor: empty)!
        nothing.replace(region: MTLRegionMake2D(0, 0, 1, 1), mipmapLevel: 0, withBytes: [0, 0, 0, 0] as [UInt8], bytesPerRow: 4)
    }

    // MARK: Textures

    /// With smaller copies, so that it stays calm from far away.
    func texture(_ format: MTLPixelFormat, _ width: Int, _ height: Int, _ bytes: UnsafeRawPointer, _ size: Int) -> MTLTexture {
        let what = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: width, height: height, mipmapped: size == 4 && width > 1), texture = device.makeTexture(descriptor: what)!
        texture.replace(region: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0, withBytes: bytes, bytesPerRow: width * size)
        if texture.mipmapLevelCount > 1, let commands = queue.makeCommandBuffer(), let encoder = commands.makeBlitCommandEncoder() {
            encoder.generateMipmaps(for: texture)
            encoder.endEncoding()
            commands.commit()
        }
        return texture
    }

    func texture(_ image: CGImage) -> MTLTexture? {
        guard let context = CGContext(data: nil, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return texture(.rgba8Unorm_srgb, image.width, image.height, context.data!, 4)
    }

    // MARK: Light

    /// The same studio as in Board.metal.
    private static func studio(_ d: SIMD3<Float>) -> Float {
        func step(_ a: Float, _ b: Float, _ x: Float) -> Float { let t = max(0, min(1, (x - a) / (b - a))); return t * t * (3 - 2 * t) }
        let around = abs(atan2(d.x, -d.y)), away = (around - 1.5) / 0.3
        let top = step(0.75, 0.97, d.z), side: Float = 1.1 + 0.8 * exp(-away * away) * (1 - top), dark: Float = 1 - 0.8 * step(1.75, 2.45, around), high: Float = max(step(0.06, 0.46, d.z) * 0.96, top)
        return side * (dark * (1 - high) + high) + 0.38 * step(0.4, 0.85, d.z)
    }
    private static let directions = (0..<512).map { index in
        let z = 1 - 2 * (Float(index) + 0.5) / 512, r = (1 - z * z).squareRoot(), around = Float(index) * 2.39996323
        return SIMD3<Float>(r * cos(around), r * sin(around), z)
    }

    /// The board turns, the studio stays. This is the light as the board sees it: an even part, and one for each direction.
    /// From below, the studio is turned over with the board.
    private static func light(sin: Float, cos: Float, floats: Bool, height: Float = 1) -> SIMD4<Float> {
        var products = simd_float4x4(0), sum = SIMD4<Float>()
        for d in directions where floats || d.z > 0 {
            let x = SIMD4(1, d.x, d.y, d.z)
            sum += x * studio(SIMD3(d.x * cos + d.y * sin, d.y * cos - d.x * sin, d.z * height))
            products += simd_float4x4(x * x.x, x * x.y, x * x.z, x * x.w)
        }
        return products.inverse * sum
    }

    // MARK: Drawing

    private struct View { var right = SIMD4<Float>(), up = SIMD4<Float>(), toward = SIMD4<Float>(), center = SIMD4<Float>(), light = SIMD4<Float>(), turn = SIMD4<Float>(), edge = SIMD4<Float>() }
    private struct Values { var low = SIMD4<Float>(), size = SIMD4<Float>(), flat = SIMD4<Float>(), level = SIMD4<Float>(), offset = SIMD4<Float>(), fold = SIMD4<Float>(), port = SIMD4<Float>(), end = SIMD4<Float>() }

    private struct Pins {
        var first = SIMD4<Float>(), column = SIMD4<Float>(), out = SIMD4<Float>(), facing = SIMD4<Float>(), tint = SIMD4<Float>()
        var lit: (SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>, SIMD4<Float>) = (.zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero, .zero)

        init(_ header: Header40?, _ strengths: [Int: Double], _ tint: SIMD4<Float>) {
            guard let header, header.length > 0 else { return }
            func vector(_ place: Place) -> SIMD3<Float> { SIMD3(Float(place.x), Float(place.y), Float(place.z)) }
            let start = vector(header.place(1)), pitch = Float(header.pitch * header.pitch)
            // One step is 1.
            (column, out, facing) = (SIMD4((vector(header.place(3)) - start) / pitch, 0), SIMD4((vector(header.place(2)) - start) / pitch, 0), SIMD4(SIMD3<Float>(header.facing), 0))
            // Without a pin to light up, no corner has to look for one.
            guard !strengths.isEmpty else { return }
            (first, self.tint) = (SIMD4(start, Float(header.length)), tint)
            withUnsafeMutableBytes(of: &lit) { bytes in
                let values = bytes.bindMemory(to: Float.self)
                for (pin, strength) in strengths where (1...40).contains(pin) { values[pin - 1] = Float(strength) }
            }
        }
    }

    func draw(_ picture: Picture, into target: MTLTexture, _ smooth: MTLTexture, _ depth: MTLTexture) -> MTLCommandBuffer? {
        let pass = MTLRenderPassDescriptor(), color = pass.colorAttachments[0]!
        (color.texture, color.resolveTexture, color.loadAction, color.storeAction, color.clearColor) = (smooth, target, .clear, .multisampleResolve, MTLClearColor())
        (pass.depthAttachment.texture, pass.depthAttachment.loadAction, pass.depthAttachment.storeAction) = (depth, .clear, .dontCare)
        guard let commands = queue.makeCommandBuffer(), let encoder = commands.makeRenderCommandEncoder(descriptor: pass) else { return nil }
        let camera = picture.camera, yaw = Float(camera.direction.yaw * .pi / 180)
        var view = View()
        view.right = SIMD4(SIMD3(camera.right), Float(camera.area.width / camera.scale / 2))
        view.up = SIMD4(SIMD3(camera.up), Float(camera.area.height / camera.scale / 2))
        view.toward = SIMD4(SIMD3(camera.back), 0)
        view.center = SIMD4(Float(camera.center.x), Float(camera.center.y), Float(camera.center.z), Float(picture.exposure))
        // The studio is above the camera. When the board turns over, its underside gets the light.
        func step(_ a: Double, _ b: Double) -> Float { let t = max(0, min(1, (camera.direction.pitch - a) / (b - a))); return Float(t * t * (3 - 2 * t)) }
        let turnedOver = step(5, -25)
        let ground = Float(picture.ground)
        // Something that floats also gets light from below. The IO Board brings the table with it.
        let onTable = ground > 0 ? Self.light(sin: sin(yaw), cos: cos(yaw), floats: false) : .zero, floating = ground < 1 ? Self.light(sin: sin(yaw), cos: cos(yaw), floats: true) : .zero
        let above = onTable * ground + floating * (1 - ground)
        view.light = turnedOver == 0 ? above : above * (1 - turnedOver) + Self.light(sin: sin(yaw), cos: cos(yaw), floats: true, height: -1) * turnedOver
        view.turn = [sin(yaw), cos(yaw), turnedOver, step(0, 14)]
        let pixel = Double(target.height) / camera.area.height, height = picture.height
        view.edge = SIMD4(SIMD4(0, picture.top, 1 - picture.bottom, 1) * height * pixel)
        // Without a soft edge there is nothing to fade.
        if picture.top <= 0 { (view.edge.x, view.edge.y) = (-2, -1) }
        if picture.bottom <= 0 { (view.edge.z, view.edge.w) = (1e6, 2e6) }
        encoder.setVertexBytes(&view, length: MemoryLayout<View>.stride, index: 1)
        encoder.setFragmentBytes(&view, length: MemoryLayout<View>.stride, index: 0)
        let places = picture.items.map { item in
            let piece = item.piece, move = item.move, port = item.fade?.port ?? mm(0, 0)
            return Values(low: SIMD4(piece.low, Float(item.opacity)), size: SIMD4(piece.size, 0), flat: piece.flat, level: [piece.level, piece.margin, 0, 0],
                         offset: [Float(move.x), Float(move.y), Float(move.z), 0], fold: item.fold.map { [Float($0.y), Float($0.z), Float(cos($0.angle)), Float(sin($0.angle))] } ?? [0, 0, 1, 0],
                         port: [Float(port.x), Float(port.y), Float(port.z), Float(item.fade?.from ?? 1e6)], end: [Float(item.fade?.to ?? 2e6), Float(picture.table ?? 0), 0, 0])
        }
        var pins = Pins(picture.header, picture.pins, picture.tint)
        encoder.setVertexBytes(&pins, length: MemoryLayout<Pins>.stride, index: 4)
        encoder.setRenderPipelineState(board)
        encoder.setDepthStencilState(near)
        func draw(_ item: Picture.Item, _ place: Values) {
            var place = place
            encoder.setVertexBuffer(item.piece.corners, offset: 0, index: 0)
            encoder.setVertexBytes(&place, length: MemoryLayout<Values>.stride, index: 2)
            encoder.setVertexBuffer(item.piece.materials, offset: 0, index: 3)
            encoder.setFragmentTexture(item.piece.print, index: 0)
            encoder.setFragmentTexture(item.piece.light, index: 1)
            encoder.drawIndexedPrimitives(type: .triangle, indexCount: item.piece.count, indexType: .uint32, indexBuffer: item.piece.triangles, indexBufferOffset: 0)
        }
        for (item, place) in zip(picture.items, places) where item.opacity > 0 && item.fade == nil { draw(item, place) }
        // Behind the end of a cable there can be another plug, so only its front blends with what is behind it.
        for (item, place) in zip(picture.items, places) where item.opacity > 0 && item.fade != nil {
            encoder.setRenderPipelineState(solid)
            encoder.setDepthStencilState(near)
            draw(item, place)
            encoder.setRenderPipelineState(soft)
            encoder.setDepthStencilState(same)
            draw(item, place)
        }
        if picture.table != nil {
            encoder.setRenderPipelineState(table)
            encoder.setDepthStencilState(below)
            for (item, place) in zip(picture.items, places) where item.opacity > 0 {
                guard let shadow = item.piece.shadow else { continue }
                var place = place
                encoder.setVertexBytes(&place, length: MemoryLayout<Values>.stride, index: 2)
                encoder.setFragmentTexture(shadow, index: 0)
                encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
            }
        }
        let feet = picture.feet.filter { $0.color.w > 0 }
        if !feet.isEmpty {
            encoder.setRenderPipelineState(foot)
            encoder.setDepthStencilState(below)
            encoder.setVertexBytes(feet, length: MemoryLayout<Picture.Foot>.stride * feet.count, index: 2)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: feet.count)
        }
        if let light = picture.light, light.strength > 0 {
            var place = SIMD4(Float(light.place.x), Float(light.place.y), Float(light.place.z), Float(light.strength))
            encoder.setRenderPipelineState(glow)
            encoder.setDepthStencilState(over)
            encoder.setVertexBytes(&place, length: MemoryLayout<SIMD4<Float>>.stride, index: 2)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        if let strength = picture.found.map(\.strength).max(), strength > 0 {
            let spots = picture.found.map { pin in (SIMD4(Float(pin.tip.x), Float(pin.tip.y), Float(pin.end.x), Float(pin.end.y)) * Float(pixel), SIMD4(Float(pin.reach * pixel), Float(pin.strength), 0, 0)) }
            var amount = SIMD2(Float(strength) * 0.5, Float(spots.count))
            encoder.setRenderPipelineState(dark)
            encoder.setDepthStencilState(over)
            encoder.setFragmentBytes(&amount, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
            encoder.setFragmentBuffer(device.makeBuffer(bytes: spots, length: MemoryLayout<(SIMD4<Float>, SIMD4<Float>)>.stride * spots.count), offset: 0, index: 2)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }
        let list = picture.marks
        if !list.shapes.isEmpty, let shapes = device.makeBuffer(bytes: list.shapes, length: MemoryLayout<Marks.Shape>.stride * list.shapes.count) {
            var size = SIMD2(Float(target.width), Float(target.height))
            encoder.setRenderPipelineState(marks)
            encoder.setDepthStencilState(over)
            encoder.setVertexBuffer(shapes, offset: 0, index: 0)
            encoder.setVertexBytes(&size, length: MemoryLayout<SIMD2<Float>>.stride, index: 1)
            encoder.setFragmentBuffer(device.makeBuffer(bytes: list.points + [.zero], length: MemoryLayout<SIMD2<Float>>.stride * (list.points.count + 1)), offset: 0, index: 0)
            encoder.setFragmentTexture(list.words ?? nothing, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: list.shapes.count)
        }
        encoder.endEncoding()
        return commands
    }
}

/// Everything that is on the screen at one moment.
struct Picture {
    struct Item {
        let piece: Piece
        var move = mm(0, 0), opacity = 1.0
        /// Turns around an axis along the board.
        var fold: (y: Double, z: Double, angle: Double)?
        /// A cable gets lost in the distance.
        var fade: (port: Place, from: Double, to: Double)?
    }
    let camera: Camera, items: [Item], exposure: Double
    /// The header, how much each of its pins lights up, and in which color.
    var header: Header40?, pins: [Int: Double] = [:], tint = SIMD4<Float>()
    /// The height of the table, if there is one.
    let table: Double?
    /// 0 while everything floats, 1 on the table.
    var ground = 1.0
    /// The status light, if it is on.
    var light: (place: Place, strength: Double)?
    /// The colored circles around the feet of pins.
    var feet: [Foot] = []
    /// `place` has the radius at the end, `color` how visible it is.
    struct Foot {
        let place: SIMD4<Float>, color: SIMD4<Float>, edge: SIMD4<Float>
        init(place: SIMD4<Float>, color: SIMD4<Float>) {
            // Black needs an edge on the black plastic.
            (self.place, self.color, edge) = (place, color, max(color.x, color.y, color.z) < 0.2 ? [0.6, 0.6, 0.6, 1] : color)
        }
    }
    /// Around these pins it stays bright while the rest gets darker.
    var found: [FoundPin] = []
    var marks = Marks()
    /// How much of the area can be seen, and over which shares of that the picture runs out at the top and at the bottom.
    var height = Shot.tallest, top = 0.0, bottom = 0.0
}

/// Shows what `Motion` draws. SwiftUI only places it once.
struct Canvas3D: NSViewRepresentable {
    let motion: Motion
    func makeNSView(context _: Context) -> Surface { Surface(motion) }
    func updateNSView(_: Surface, context _: Context) {}

    final class Surface: NSView {
        private let surface = CAMetalLayer(), motion: Motion

        init(_ motion: Motion) {
            self.motion = motion
            super.init(frame: .zero)
            wantsLayer = true
            layerContentsRedrawPolicy = .never
        }
        @available(*, unavailable) required init?(coder _: NSCoder) { fatalError() }

        override func makeBackingLayer() -> CALayer {
            (surface.device, surface.pixelFormat, surface.isOpaque, surface.contentsGravity) = (Painter.shared?.device, Painter.format, false, .topLeft)
            surface.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
            return surface
        }
        override func hitTest(_: NSPoint) -> NSView? { nil }
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window else { return }
            motion.attach(surface)
            NotificationCenter.default.addObserver(self, selector: #selector(refresh), name: NSWindow.didChangeOcclusionStateNotification, object: window)
            fit()
            paint()
        }
        override func viewDidChangeBackingProperties() { super.viewDidChangeBackingProperties(); fit() }
        override func layout() { super.layout(); fit() }
        override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); paint() }

        @objc private func refresh() { motion.refresh() }
        private func paint() { motion.paint(Names.Colors.of(self)) }
        private func fit() {
            guard let window, bounds.width >= 1, bounds.height >= 1 else { return }
            let scale = window.backingScaleFactor, size = CGSize(width: (bounds.width * scale).rounded(), height: (bounds.height * scale).rounded())
            guard surface.drawableSize != size || surface.contentsScale != scale else { return }
            (surface.contentsScale, surface.drawableSize) = (scale, size)
            motion.resize(bounds.size, scale: scale)
        }
    }
}
