import CryptoKit
import Foundation

/// What is on the chip: its software and its settings, in one piece of 2 MB. It consists of sections, one after another, each with a kind and a length.
struct EEPROMImage: Equatable, Sendable {
    enum Problem: Error { case damaged, tooLong, missing(String) }
    private struct Section: Equatable { let kind: UInt32, start: Int, length: Int, name: String }
    private enum Kind { static let all: UInt32 = 0x55AA_F00F, mask: UInt32 = 0xFFFF_F00F, file: UInt32 = 0x55AA_F11F, filler: UInt32 = 0x55AA_FEEF }

    static let settings = "bootconf.txt", certificate = "cacert.der"
    private static let size = 2 << 20, block = 4096
    /// The chip has room for two versions. A new one always uses the first place.
    private static let place = 64 << 10 ..< (64 + 988) << 10
    /// The kind and the length, and for files a name.
    private static let header = 8, fileHeader = 24
    /// The longest text that fits into one block.
    static let longest = block - 20

    private var bytes: [UInt8]
    private var sections: [Section] = []
    var data: Data { Data(bytes) }

    init(_ data: Data) throws(Problem) {
        bytes = Array(data)
        guard bytes.count == Self.size else { throw .damaged }
        var start = 0
        while start + Self.header <= bytes.count {
            let kind = number(at: start), length = Int(number(at: start + 4)), end = start + Self.header + length
            if kind == 0 || kind == .max { break }
            guard kind & Kind.mask == Kind.all, end <= bytes.count, kind != Kind.file || length >= 16 else { throw .damaged }
            let name = kind == Kind.file ? String(decoding: bytes[start + 8 ..< start + 20].prefix { $0 != 0 }, as: UTF8.self) : ""
            sections.append(Section(kind: kind, start: start, length: length, name: name))
            start = (end + 7) & ~7
        }
        guard sections.contains(where: { $0.name == Self.settings && Self.place.contains($0.start) }) else { throw .damaged }
    }

    /// As much as the chip has room for in the package of Raspberry Pi.
    static let longestCertificate = 2048

    /// What a file contains.
    subscript(name: String) -> Data? { index(of: name).map { let file = sections[$0]; return Data(bytes[file.start + Self.fileHeader ..< file.start + Self.header + file.length]) } }
    private func index(of name: String) -> Int? { sections.firstIndex { $0.kind == Kind.file && $0.name == name && Self.place.contains($0.start) } }

    /// Everything behind the file stays where it is.
    mutating func replace(_ name: String, with new: Data) throws(Problem) {
        guard let index = index(of: name) else { throw .missing(name) }
        let start = sections[index].start, next = sections[(index + 1)...].first { $0.kind != Kind.filler }
        // The chip uses the last block for itself.
        let limit = next?.start ?? min(Self.place.upperBound, bytes.count - Self.block)
        var end = start + Self.fileHeader + new.count
        guard new.count <= Self.longest, end <= limit else { throw .tooLong }
        write(UInt32(new.count + 16), at: start + 4)
        bytes.replaceSubrange(start + Self.fileHeader ..< end, with: new)
        while end % 8 != 0 { bytes[end] = 0xFF; end += 1 }
        if next != nil || index < sections.count - 1, limit - end >= Self.header {
            write(Kind.filler, at: end)
            write(UInt32(limit - end - Self.header), at: end + 4)
            end += Self.header
        }
        if end < limit { bytes.replaceSubrange(end ..< limit, with: repeatElement(0xFF, count: limit - end)) }
        self = try Self(data)
    }

    // MARK: Version

    /// When it was made, which also tells versions apart.
    var date: Date? { text(after: "BUILD_TIMESTAMP=").flatMap { TimeInterval($0.prefix(while: \.isNumber)) }.map(Date.init(timeIntervalSince1970:)) }
    /// The first digits of the version in the source code.
    var version: String? { text(after: "VERSION:").map { String($0.prefix(8)) } }
    private func text(after mark: String) -> String? { data.firstRange(of: Data(mark.utf8)).map { String(decoding: bytes[$0.upperBound ..< min($0.upperBound + 40, bytes.count)], as: UTF8.self) } }

    // MARK: Files for the boot volume

    /// The chip only takes files with the right checksum, and only if they are newer than its last change.
    static func signature(of data: Data, at date: Date) -> Data { Data("\(checksum(of: data))\nts: \(Int(date.timeIntervalSince1970))\ntarget-soc: 2712\n".utf8) }
    static func checksum(of data: Data) -> String { SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined() }

    private func number(at place: Int) -> UInt32 { bytes[place ..< place + 4].reduce(0) { $0 << 8 | UInt32($1) } }
    private mutating func write(_ number: UInt32, at place: Int) { for index in 0..<4 { bytes[place + index] = UInt8(truncatingIfNeeded: number >> (24 - 8 * index)) } }
}
