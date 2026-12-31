import AppKit
import Metal

/// One thing that can be drawn: a board, a cable, or a part that moves.
final class Piece: @unchecked Sendable {
    let corners: MTLBuffer, triangles: MTLBuffer, materials: MTLBuffer, count: Int
    let print: MTLTexture, light: MTLTexture, shadow: MTLTexture?
    let low: SIMD3<Float>, size: SIMD3<Float>, flat: SIMD4<Float>, level: Float, margin: Float

    /// Reads a piece, or gives back the one that is already in use.
    static func named(_ name: String) async -> Piece? {
        if let piece = await Shelf.shared.pieces[name]?.piece { return piece }
        let piece = await Task.detached { Piece(name) }.value
        await Shelf.shared.keep(piece, name)
        return piece
    }

    /// The cable for each port of a page, and how it moves.
    static func cables(_ name: String) async -> Cables? {
        guard let port = Moves.all.cables[name], let first = await named(name) else { return nil }
        guard let other = Moves.all.cables[name + "-1"], let second = await named(name + "-1") else { return Cables(first: (first, port)) }
        return Cables(first: (first, port), second: (second, other))
    }

    /// How close its middle is to the camera. The closest cable has to come last, because others are visible through its end.
    func front(at place: Place, _ camera: Camera) -> Double {
        let middle = low + size / 2
        return ((SIMD3(Double(middle.x), Double(middle.y), Double(middle.z)) + SIMD3(place.x, place.y, place.z)) * camera.back).sum()
    }

    private actor Shelf {
        struct Entry { weak var piece: Piece? }
        static let shared = Shelf()
        var pieces: [String: Entry] = [:]
        func keep(_ piece: Piece?, _ name: String) { pieces[name] = Entry(piece: piece) }
    }

    private init?(_ name: String) {
        let folder = Bundle.main.resourceURL!.appending(path: "Boards")
        guard let painter = Painter.shared, let data = try? Data(contentsOf: folder.appending(path: name + ".board"), options: .mappedIfSafe) else { return nil }
        let numbers = data.withUnsafeBytes { bytes in (0..<8).map { Int(bytes.loadUnaligned(fromByteOffset: 4 + $0 * 4, as: UInt32.self)) } }
        let box = data.withUnsafeBytes { bytes in (0..<12).map { bytes.loadUnaligned(fromByteOffset: 36 + $0 * 4, as: Float.self) } }
        low = [box[0], box[1], box[2]]
        size = SIMD3(box[3], box[4], box[5]) - low
        (level, flat, margin, count) = (box[6], [box[7], box[8], box[9], box[10]], box[11], numbers[1] * 3)
        var offset = 84
        func next<T>(_ length: Int, _ use: (UnsafeRawPointer) -> T) -> T {
            defer { offset += length }
            return data.withUnsafeBytes { use($0.baseAddress! + offset) }
        }
        func buffer(_ length: Int) -> MTLBuffer { next(length) { painter.device.makeBuffer(bytes: $0, length: length)! } }
        corners = buffer(numbers[0] * 20)
        triangles = buffer(numbers[1] * 12)
        materials = buffer(numbers[2] * 32)
        light = next(numbers[3] * numbers[4] * 4) { painter.texture(.rgba8Unorm, numbers[3], numbers[4], $0, 4) }
        shadow = numbers[5] == 1 ? nil : next(numbers[5] * numbers[6]) { painter.texture(.r8Unorm, numbers[5], numbers[6], $0, 1) }
        print = (try? Data(contentsOf: folder.appending(path: name + ".png"))).flatMap { NSBitmapImageRep(data: $0)?.cgImage }.flatMap(painter.texture) ?? painter.nothing
    }
}

/// The cables of a page.
struct Cables: Sendable {
    typealias Cable = (piece: Piece, port: Moves.Cable)
    let first: Cable
    var second: Cable?
    /// If there are fewer than ports, the first one is for all others.
    subscript(socket: Int) -> Cable { socket == 1 ? second ?? first : first }
}
