import Foundation

/// Just enough protobuf to read Spotify's watch-feed responses without a schema: fields by
/// number, nested messages found by trying to parse a length-delimited field as one.
struct ProtoMessage {
    struct Field {
        let number: Int
        let varint: UInt64?
        let bytes: [UInt8]?
    }

    let fields: [Field]

    /// nil unless every byte parses (no field 0, wire types 0, 1, 2, 5 only). A plain string is
    /// occasionally also valid protobuf; anchored lookups below are specific enough that it doesn't matter.
    init?(_ bytes: [UInt8]) {
        var out: [Field] = []
        var i = 0
        func varint() -> UInt64? {
            var result: UInt64 = 0, shift: UInt64 = 0
            while i < bytes.count, shift < 64 {
                let b = bytes[i]; i += 1
                result |= UInt64(b & 0x7f) << shift
                if b < 0x80 { return result }
                shift += 7
            }
            return nil
        }
        while i < bytes.count {
            guard let key = varint(), key >> 3 > 0 else { return nil }
            let number = Int(key >> 3)
            switch key & 7 {
            case 0:
                guard let v = varint() else { return nil }
                out.append(Field(number: number, varint: v, bytes: nil))
            case 1, 5:
                let n = key & 7 == 1 ? 8 : 4
                guard i + n <= bytes.count else { return nil }
                out.append(Field(number: number, varint: nil, bytes: Array(bytes[i ..< i + n])))
                i += n
            case 2:
                guard let n = varint(), n <= UInt64(bytes.count - i) else { return nil }
                out.append(Field(number: number, varint: nil, bytes: Array(bytes[i ..< i + Int(n)])))
                i += Int(n)
            default:
                return nil
            }
        }
        fields = out
    }

    func messages(_ number: Int) -> [ProtoMessage] {
        fields.compactMap { $0.number == number ? $0.bytes.flatMap(ProtoMessage.init) : nil }
    }

    func message(_ number: Int) -> ProtoMessage? { messages(number).first }

    func string(_ number: Int) -> String? {
        for f in fields where f.number == number {
            if let b = f.bytes, !b.isEmpty, let s = String(bytes: b, encoding: .utf8), s.unicodeScalars.allSatisfy({ !$0.properties.isDefaultIgnorableCodePoint && ($0.value >= 32 || $0.value == 10) }) {
                return s
            }
        }
        return nil
    }

    func varint(_ number: Int) -> UInt64? { fields.first { $0.number == number }?.varint }

    /// This message and every message nested inside it, in document order.
    func walk(depth: Int = 0) -> [ProtoMessage] {
        var all = [self]
        guard depth < 14 else { return all }
        for f in fields {
            if let b = f.bytes, b.count > 1, let m = ProtoMessage(b) { all += m.walk(depth: depth + 1) }
        }
        return all
    }
}

/// Encoder for the one request the feed needs.
enum ProtoWriter {
    static func varint(_ value: Int) -> [UInt8] {
        var v = UInt64(value), out: [UInt8] = []
        repeat {
            var b = UInt8(v & 0x7f); v >>= 7
            if v != 0 { b |= 0x80 }
            out.append(b)
        } while v != 0
        return out
    }

    static func field(_ number: Int, _ payload: [UInt8]) -> [UInt8] {
        varint(number << 3 | 2) + varint(payload.count) + payload
    }

    static func string(_ number: Int, _ value: String) -> [UInt8] { field(number, Array(value.utf8)) }
}
