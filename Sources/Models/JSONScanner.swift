import Foundation

/// Reads JSON bytes forward and finds where values lie without building them. A design
/// system's version (`get-file-snapshot`) is hundreds of MB of JSON: parsed whole, it took
/// ten times that in memory. ``FileVersion`` walks it once with this and parses a page
/// only when it is shown.
///
/// Only for well-formed JSON from the server: it checks what it reads, not everything it
/// skips.
struct JSONScanner {
    private let bytes: UnsafeRawBufferPointer
    /// The offset of the next byte to read.
    private(set) var offset: Int

    init(_ bytes: UnsafeRawBufferPointer, offset: Int = 0) {
        self.bytes = bytes
        self.offset = offset
    }

    struct Malformed: Error {}

    private static let quote = UInt8(ascii: "\""), backslash = UInt8(ascii: "\\")
    private static let openBrace = UInt8(ascii: "{"), closeBrace = UInt8(ascii: "}")
    private static let openBracket = UInt8(ascii: "["), closeBracket = UInt8(ascii: "]")
    private static let comma = UInt8(ascii: ","), colon = UInt8(ascii: ":")

    /// The next byte that isn't white space, without reading it; nil at the end.
    mutating func peek() -> UInt8? {
        while offset < bytes.count {
            switch bytes[offset] {
            case 0x20, 0x09, 0x0A, 0x0D: offset += 1
            default: return bytes[offset]
            }
        }
        return nil
    }

    private mutating func expect(_ byte: UInt8) throws {
        guard peek() == byte else { throw Malformed() }
        offset += 1
    }

    /// Enters the object at the scanner; read its entries with ``nextKey()``.
    mutating func enterObject() throws {
        try expect(Self.openBrace)
    }

    /// The next key of the object entered, the scanner then on its value, which the caller
    /// reads or skips; nil after the object's last entry (the scanner then past it).
    mutating func nextKey() throws -> String? {
        switch peek() {
        case Self.closeBrace:
            offset += 1
            return nil
        case Self.comma:
            offset += 1
        default:
            break
        }
        let key = try string()
        try expect(Self.colon)
        return key
    }

    /// Enters the array at the scanner; step through it with ``nextElement()``.
    mutating func enterArray() throws {
        try expect(Self.openBracket)
    }

    /// Whether the array entered has another element, the scanner then on it; false after
    /// the last one (the scanner then past the array).
    mutating func nextElement() throws -> Bool {
        switch peek() {
        case Self.closeBracket:
            offset += 1
            return false
        case Self.comma:
            offset += 1
            return true
        case nil:
            throw Malformed()
        default:
            return true
        }
    }

    /// The string at the scanner.
    mutating func string() throws -> String {
        try expect(Self.quote)
        let start = offset
        var escaped = false
        while offset < bytes.count {
            switch bytes[offset] {
            case Self.backslash:
                escaped = true
                offset += 2
            case Self.quote:
                let end = offset
                offset += 1
                let raw = UnsafeRawBufferPointer(rebasing: bytes[start..<end])
                if !escaped { return String(decoding: raw, as: UTF8.self) }
                // Escapes are rare in keys and names: Foundation decodes them.
                let literal = Data(UnsafeRawBufferPointer(rebasing: bytes[(start - 1)...end]))
                guard let decoded = try JSONSerialization.jsonObject(with: literal, options: .fragmentsAllowed)
                        as? String else { throw Malformed() }
                return decoded
            default:
                offset += 1
            }
        }
        throw Malformed()
    }

    /// Steps over the value at the scanner, whatever it is; returns where it lay.
    @discardableResult
    mutating func skipValue() throws -> Range<Int> {
        guard let first = peek() else { throw Malformed() }
        let start = offset
        switch first {
        case Self.quote:
            _ = try skipString()
        case Self.openBrace, Self.openBracket:
            var depth = 0
            while offset < bytes.count {
                let byte = bytes[offset]
                switch byte {
                case Self.quote:
                    _ = try skipString()
                    continue
                case Self.openBrace, Self.openBracket:
                    depth += 1
                case Self.closeBrace, Self.closeBracket:
                    depth -= 1
                    if depth == 0 {
                        offset += 1
                        return start..<offset
                    }
                default:
                    break
                }
                offset += 1
            }
            throw Malformed()
        default:
            // A number, true, false or null: up to the next delimiter.
            while offset < bytes.count {
                switch bytes[offset] {
                case Self.comma, Self.closeBrace, Self.closeBracket, 0x20, 0x09, 0x0A, 0x0D:
                    return start..<offset
                default:
                    offset += 1
                }
            }
        }
        return start..<offset
    }

    private mutating func skipString() throws -> Range<Int> {
        let start = offset
        offset += 1
        while offset < bytes.count {
            switch bytes[offset] {
            case Self.backslash:
                offset += 2
            case Self.quote:
                offset += 1
                return start..<offset
            default:
                offset += 1
            }
        }
        throw Malformed()
    }
}
