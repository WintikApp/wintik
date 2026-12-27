import Foundation

/// A small, bounds-checked reader for Windows executables: just enough to find
/// the program's name, its icon and which graphics API it links against.
public struct PEFile {
    public enum Machine: UInt16, Sendable { case x86 = 0x14c, x64 = 0x8664, arm64 = 0xaa64 }

    private struct Section { let va, vsize, raw, rawSize: Int }

    private let data: Data
    private let sections: [Section]
    private let directories: [(rva: Int, size: Int)]
    public let machine: Machine?

    public init?(url: URL) {
        guard let data = try? Data(contentsOf: url, options: .mappedIfSafe) else { return nil }
        self.init(data: data)
    }

    public init?(data: Data) {
        self.data = data
        func u16(_ o: Int) -> Int? { Self.u16(data, o) }
        func u32(_ o: Int) -> Int? { Self.u32(data, o) }
        guard u16(0) == 0x5A4D, let pe = u32(0x3C), u32(pe) == 0x4550,
              let mach = u16(pe + 4), let count = u16(pe + 6), let optSize = u16(pe + 20),
              let magic = u16(pe + 24) else { return nil }
        machine = Machine(rawValue: UInt16(mach))
        let opt = pe + 24
        let dirBase = opt + (magic == 0x20B ? 112 : 96)
        let dirCount = min(u32(dirBase - 4) ?? 0, 16)
        directories = (0..<dirCount).compactMap { i in
            guard let rva = u32(dirBase + i * 8), let size = u32(dirBase + i * 8 + 4) else { return nil }
            return (rva, size)
        }
        let table = opt + optSize
        sections = (0..<min(count, 96)).compactMap { i in
            let s = table + i * 40
            guard let vsize = u32(s + 8), let va = u32(s + 12),
                  let rawSize = u32(s + 16), let raw = u32(s + 20) else { return nil }
            return Section(va: va, vsize: vsize, raw: raw, rawSize: rawSize)
        }
    }

    // MARK: Imports

    /// Lower-cased names of the DLLs the program links against.
    public var imports: [String] {
        guard directories.count > 1, directories[1].rva != 0, var o = offset(rva: directories[1].rva) else { return [] }
        var names: [String] = []
        while names.count < 512, let nameRVA = Self.u32(data, o + 12), nameRVA != 0 {
            if let n = offset(rva: nameRVA), let s = cString(at: n) { names.append(s.lowercased()) }
            o += 20
        }
        return names
    }

    // MARK: Icon

    /// The best icon wrapped as an `.ico` file, ready for `NSImage(data:)`.
    public var icon: Data? {
        guard let group = resources(type: 14).first, group.count >= 6,
              let count = Self.u16(group, 4), count > 0 else { return nil }
        let images = Dictionary(resourcesByID(type: 3), uniquingKeysWith: { a, _ in a })
        var best: (score: Int, header: Data, body: Data)?
        for i in 0..<min(count, 64) {
            let e = 6 + i * 14
            guard e + 14 <= group.count, let id = Self.u16(group, e + 12), let body = images[id] else { continue }
            let w = group[group.startIndex + e] == 0 ? 256 : Int(group[group.startIndex + e])
            let score = w * 100 + (Self.u16(group, e + 6) ?? 0)
            if score > (best?.score ?? -1) {
                let s = group.startIndex + e
                best = (score, Data(group[s..<(s + 8)]), body)
            }
        }
        guard let best else { return nil }
        var ico = Data([0, 0, 1, 0, 1, 0])
        ico.append(best.header)
        ico.append(Self.le32(best.body.count))
        ico.append(Self.le32(22))
        ico.append(best.body)
        return ico
    }

    // MARK: Version strings

    public func versionString(_ key: String) -> String? {
        guard let info = resources(type: 16).first else { return nil }
        let needle = Data(key.utf16.flatMap { [UInt8($0 & 0xFF), UInt8($0 >> 8)] } + [0, 0])
        guard let hit = info.range(of: needle) else { return nil }
        // Values are aligned to 4 bytes from the start of the resource.
        var o = hit.upperBound - info.startIndex
        o = (o + 3) & ~3
        var units: [UInt16] = []
        while units.count < 256, let c = Self.u16(info, o), c != 0 { units.append(UInt16(c)); o += 2 }
        let s = String(decoding: units, as: UTF16.self).trimmingCharacters(in: .whitespacesAndNewlines)
        return s.isEmpty ? nil : s
    }

    /// True when a well-known installer builder left its mark in the manifest.
    public var looksLikeInstaller: Bool {
        for manifest in resources(type: 24) {
            let s = String(decoding: manifest.prefix(8192), as: UTF8.self)
            if ["Nullsoft", "Inno Setup", "InstallShield", "WiX Toolset", "7-Zip.7zSfx"].contains(where: s.contains) {
                return true
            }
        }
        return false
    }

    // MARK: Resource tree

    private func resources(type: Int) -> [Data] { resourcesByID(type: type).map(\.1) }

    private func resourcesByID(type: Int) -> [(Int, Data)] {
        guard directories.count > 2, directories[2].rva != 0, let base = offset(rva: directories[2].rva) else { return [] }
        var out: [(Int, Data)] = []
        for t in entries(base: base, at: 0) where t.id == type && t.isDir {
            for n in entries(base: base, at: t.offset) where n.isDir {
                guard let leaf = entries(base: base, at: n.offset).first, !leaf.isDir,
                      let rva = Self.u32(data, base + leaf.offset), let size = Self.u32(data, base + leaf.offset + 4),
                      let o = offset(rva: rva), size > 0, size < 64 << 20, o + size <= data.count else { continue }
                out.append((n.id, data.subdata(in: (data.startIndex + o)..<(data.startIndex + o + size))))
            }
        }
        return out
    }

    private func entries(base: Int, at rel: Int) -> [(id: Int, isDir: Bool, offset: Int)] {
        let d = base + rel
        guard let named = Self.u16(data, d + 12), let ids = Self.u16(data, d + 14) else { return [] }
        return (0..<min(named + ids, 4096)).compactMap { i in
            guard let id = Self.u32(data, d + 16 + i * 8), let off = Self.u32(data, d + 20 + i * 8) else { return nil }
            return (id, off & 0x8000_0000 != 0, off & 0x7FFF_FFFF)
        }
    }

    // MARK: Primitives

    private func offset(rva: Int) -> Int? {
        for s in sections where rva >= s.va && rva < s.va + max(s.vsize, s.rawSize) {
            let o = rva - s.va
            return o < s.rawSize ? s.raw + o : nil
        }
        return nil
    }

    private func cString(at o: Int) -> String? {
        guard o >= 0, o < data.count else { return nil }
        let start = data.startIndex + o
        let end = min(start + 260, data.endIndex)
        return String(decoding: data[start..<end].prefix { $0 != 0 }, as: UTF8.self)
    }

    private static func u16(_ d: Data, _ o: Int) -> Int? {
        guard o >= 0, o + 2 <= d.count else { return nil }
        let i = d.startIndex + o
        return Int(d[i]) | Int(d[i + 1]) << 8
    }

    private static func u32(_ d: Data, _ o: Int) -> Int? {
        guard let lo = u16(d, o), let hi = u16(d, o + 2) else { return nil }
        return lo | hi << 16
    }

    private static func le32(_ v: Int) -> Data { withUnsafeBytes(of: UInt32(v).littleEndian) { Data($0) } }
}
