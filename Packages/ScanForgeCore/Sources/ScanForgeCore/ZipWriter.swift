import Foundation

/// Store-only (uncompressed) ZIP, enough for a 3MF package.
struct ZipWriter {
    private var body = Data()
    private var directory = Data()
    private var count: UInt16 = 0

    mutating func add(_ path: String, _ content: Data) {
        let name = Data(path.utf8)
        let crc = CRC32.checksum(content)
        let offset = UInt32(body.count)

        body.append(littleEndian: UInt32(0x0403_4b50))
        appendCommonHeader(to: &body, name: name, crc: crc, size: UInt32(content.count))
        body.append(name)
        body.append(content)

        directory.append(littleEndian: UInt32(0x0201_4b50))
        directory.append(littleEndian: UInt16(20))  // version made by
        appendCommonHeader(to: &directory, name: name, crc: crc, size: UInt32(content.count))
        directory.append(littleEndian: UInt16(0))  // comment length
        directory.append(littleEndian: UInt16(0))  // disk number
        directory.append(littleEndian: UInt16(0))  // internal attributes
        directory.append(littleEndian: UInt32(0))  // external attributes
        directory.append(littleEndian: offset)
        directory.append(name)
        count += 1
    }

    func finish() -> Data {
        var out = body
        out.append(directory)
        out.append(littleEndian: UInt32(0x0605_4b50))
        out.append(littleEndian: UInt16(0))
        out.append(littleEndian: UInt16(0))
        out.append(littleEndian: count)
        out.append(littleEndian: count)
        out.append(littleEndian: UInt32(directory.count))
        out.append(littleEndian: UInt32(body.count))
        out.append(littleEndian: UInt16(0))
        return out
    }

    private func appendCommonHeader(to data: inout Data, name: Data, crc: UInt32, size: UInt32) {
        data.append(littleEndian: UInt16(20))  // version needed
        data.append(littleEndian: UInt16(0x0800))  // flags: UTF-8 names
        data.append(littleEndian: UInt16(0))  // method: store
        data.append(littleEndian: UInt16(0))  // mod time
        data.append(littleEndian: UInt16(0x21))  // mod date: 1980-01-01
        data.append(littleEndian: crc)
        data.append(littleEndian: size)
        data.append(littleEndian: size)
        data.append(littleEndian: UInt16(name.count))
        data.append(littleEndian: UInt16(0))  // extra length
    }
}

enum CRC32 {
    private static let table: [UInt32] = (0..<256).map { n in
        (0..<8).reduce(UInt32(n)) { c, _ in c & 1 == 1 ? 0xEDB8_8320 ^ (c >> 1) : c >> 1 }
    }

    static func checksum(_ data: Data) -> UInt32 {
        ~data.reduce(~UInt32(0)) { table[Int(($0 ^ UInt32($1)) & 0xFF)] ^ ($0 >> 8) }
    }
}
