import Foundation

/// Reads the entitlements actually stamped into this process's Mach-O code
/// signature (`LC_CODE_SIGNATURE`) and `embedded.mobileprovision`.
/// Sideload resigners and App Store distribution alter or strip provisioning
/// files, so runtime checks must verify the live signed binary rather than
/// assuming source-tree `.entitlements` files.
public enum SignedEntitlements {
    private static let mhMagic64: UInt32 = 0xfeed_facf
    private static let fatMagic: UInt32 = 0xcafe_babe
    private static let fatMagic64: UInt32 = 0xcafe_babf
    private static let lcCodeSignature: UInt32 = 0x1d
    private static let csMagicEmbeddedSignature: UInt32 = 0xfade_0cc0
    private static let csMagicEmbeddedEntitlements: UInt32 = 0xfade_7171

    public static func values(for key: String) -> [String] {
        var merged: [String] = []
        for dict in [executableEntitlements(), provisioningProfileEntitlements()].compactMap({ $0 }) {
            for item in extractStrings(for: key, in: dict) where !merged.contains(item) {
                merged.append(item)
            }
        }
        return merged
    }

    public static func extractStrings(for key: String, in dictionary: [String: Any]) -> [String] {
        if let values = dictionary[key] as? [String] {
            return values
        }
        if let string = dictionary[key] as? String {
            return [string]
        }
        return []
    }

    /// Evaluates whether CloudKit is safe to initialize without triggering a `CKContainer` `SIGTRAP`.
    /// - The signed Mach-O binary MUST carry the required CloudKit entitlements.
    /// - When `embedded.mobileprovision` is present (Development / Ad-Hoc / sideload),
    ///   its allowlist MUST also permit the same CloudKit container and service.
    /// - When `embedded.mobileprovision` is absent (App Store / Simulator), the Mach-O
    ///   signature alone is authoritative.
    public static func allowsCloudKit(
        executable: [String: Any]?,
        provisioningProfile: [String: Any]?,
        validator: (_ containerIdentifiers: [String], _ services: [String]) -> Bool
    ) -> Bool {
        guard let executable,
              validator(
                extractStrings(for: "com.apple.developer.icloud-container-identifiers", in: executable),
                extractStrings(for: "com.apple.developer.icloud-services", in: executable)
              ) else {
            return false
        }
        if let provisioningProfile {
            return validator(
                extractStrings(for: "com.apple.developer.icloud-container-identifiers", in: provisioningProfile),
                extractStrings(for: "com.apple.developer.icloud-services", in: provisioningProfile)
            )
        }
        return true
    }

    public static func executableEntitlements() -> [String: Any]? {
        guard let url = Bundle.main.executableURL,
              let data = try? Data(contentsOf: url, options: .mappedIfSafe) else {
            return nil
        }
        return executableEntitlements(from: data)
    }

    public static func provisioningProfileEntitlements() -> [String: Any]? {
        let url = Bundle.main.bundleURL.appendingPathComponent("embedded.mobileprovision")
        guard FileManager.default.fileExists(atPath: url.path),
              let data = try? Data(contentsOf: url) else {
            return nil
        }
        return provisioningProfileEntitlements(from: data)
    }

    public static func provisioningProfileEntitlements(from data: Data) -> [String: Any]? {
        let startMarker = Data("<plist".utf8)
        let endMarker = Data("</plist>".utf8)
        guard let start = data.range(of: startMarker),
              let end = data.range(of: endMarker, in: start.lowerBound..<data.endIndex),
              let plist = try? PropertyListSerialization.propertyList(
                from: Data(data[start.lowerBound..<end.upperBound]),
                options: [],
                format: nil
              ) as? [String: Any] else {
            return nil
        }
        return plist["Entitlements"] as? [String: Any]
    }

    /// Extracts the `0xfade7171` XML entitlements plist from a 64-bit or Universal Mach-O binary.
    public static func executableEntitlements(from data: Data) -> [String: Any]? {
        guard data.count >= 32 else { return nil }
        let magicBE = readUInt32BE(data, at: 0)
        if magicBE == fatMagic || magicBE == fatMagic64 {
            let nfatArch = Int(readUInt32BE(data, at: 4))
            let stride = (magicBE == fatMagic64) ? 32 : 20
            guard nfatArch > 0, data.count >= 8 + nfatArch * stride else { return nil }
            for i in 0..<nfatArch {
                let entryOffset = 8 + i * stride
                let sliceOffset: Int
                let sliceSize: Int
                if magicBE == fatMagic64 {
                    sliceOffset = Int(readUInt64BE(data, at: entryOffset + 8))
                    sliceSize = Int(readUInt64BE(data, at: entryOffset + 16))
                } else {
                    sliceOffset = Int(readUInt32BE(data, at: entryOffset + 8))
                    sliceSize = Int(readUInt32BE(data, at: entryOffset + 12))
                }
                guard sliceOffset >= 0, sliceSize > 32, sliceOffset + sliceSize <= data.count else { continue }
                let slice = Data(data[sliceOffset..<(sliceOffset + sliceSize)])
                if let parsed = thinMachOEntitlements(from: slice) {
                    return parsed
                }
            }
            return nil
        }
        return thinMachOEntitlements(from: data)
    }

    private static func thinMachOEntitlements(from data: Data) -> [String: Any]? {
        guard data.count >= 32, readUInt32LE(data, at: 0) == mhMagic64 else { return nil }
        let ncmds = Int(readUInt32LE(data, at: 16))
        let sizeofcmds = Int(readUInt32LE(data, at: 20))
        guard ncmds > 0, sizeofcmds >= 0, 32 + sizeofcmds <= data.count else { return nil }

        var offset = 32
        let limit = 32 + sizeofcmds
        for _ in 0..<ncmds {
            guard offset + 8 <= limit else { return nil }
            let cmd = readUInt32LE(data, at: offset)
            let cmdsize = Int(readUInt32LE(data, at: offset + 4))
            guard cmdsize >= 8, offset + cmdsize <= limit else { return nil }
            if cmd == lcCodeSignature {
                guard cmdsize >= 16 else { return nil }
                let dataoff = Int(readUInt32LE(data, at: offset + 8))
                let datasize = Int(readUInt32LE(data, at: offset + 12))
                guard dataoff >= 0, datasize >= 12, dataoff + datasize <= data.count else { return nil }
                return superBlobEntitlements(from: Data(data[dataoff..<(dataoff + datasize)]))
            }
            offset += cmdsize
        }
        return nil
    }

    private static func superBlobEntitlements(from blob: Data) -> [String: Any]? {
        guard blob.count >= 12, readUInt32BE(blob, at: 0) == csMagicEmbeddedSignature else { return nil }
        let count = Int(readUInt32BE(blob, at: 8))
        guard count >= 0, 12 + count * 8 <= blob.count else { return nil }

        for i in 0..<count {
            let subOffset = Int(readUInt32BE(blob, at: 12 + i * 8 + 4))
            guard subOffset >= 0, subOffset + 8 <= blob.count else { continue }
            let subMagic = readUInt32BE(blob, at: subOffset)
            let subLength = Int(readUInt32BE(blob, at: subOffset + 4))
            guard subMagic == csMagicEmbeddedEntitlements,
                  subLength > 8,
                  subOffset + subLength <= blob.count else {
                continue
            }
            let xmlData = Data(blob[(subOffset + 8)..<(subOffset + subLength)])
            return (try? PropertyListSerialization.propertyList(
                from: xmlData,
                options: [],
                format: nil
            )) as? [String: Any]
        }
        return nil
    }

    private static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        let b0 = UInt32(data[data.startIndex + offset])
        let b1 = UInt32(data[data.startIndex + offset + 1]) << 8
        let b2 = UInt32(data[data.startIndex + offset + 2]) << 16
        let b3 = UInt32(data[data.startIndex + offset + 3]) << 24
        return b0 | b1 | b2 | b3
    }

    private static func readUInt32BE(_ data: Data, at offset: Int) -> UInt32 {
        let b0 = UInt32(data[data.startIndex + offset]) << 24
        let b1 = UInt32(data[data.startIndex + offset + 1]) << 16
        let b2 = UInt32(data[data.startIndex + offset + 2]) << 8
        let b3 = UInt32(data[data.startIndex + offset + 3])
        return b0 | b1 | b2 | b3
    }

    private static func readUInt64BE(_ data: Data, at offset: Int) -> UInt64 {
        let hi = UInt64(readUInt32BE(data, at: offset)) << 32
        let lo = UInt64(readUInt32BE(data, at: offset + 4))
        return hi | lo
    }
}
