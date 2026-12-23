import Foundation
import ImageIO

/// The XMP tag on a file's first image that makes macOS treat it as a dynamic wallpaper. Apple does not
/// document it and no SDK header names it: docs/dynamic-tags.md says how each part was confirmed.
public enum DesktopTag: Equatable, Sendable {
    /// One picture for Light mode, one for Dark mode.
    case appearance(light: Int, dark: Int)
    /// Pictures by the position of the sun, and the two shown to people who choose a still.
    case solar(light: Int, dark: Int, entries: [Entry])

    public struct Entry: Equatable, Sendable {
        public var altitude: Double
        public var azimuth: Double
        public var image: Int
        public init(altitude: Double, azimuth: Double, image: Int) {
            self.altitude = altitude
            self.azimuth = azimuth
            self.image = image
        }
    }

    static let namespace = "http://ns.apple.com/namespace/1.0/"
    static let prefix = "apple_desktop"

    public var name: String {
        switch self {
        case .appearance: "apr"
        case .solar: "solar"
        }
    }

    private var propertyList: [String: Any] {
        switch self {
        case .appearance(let light, let dark):
            ["l": light, "d": dark]
        case .solar(let light, let dark, let entries):
            ["ap": ["l": light, "d": dark], "si": entries.map { ["a": $0.altitude, "z": $0.azimuth, "i": $0.image] }]
        }
    }

    /// The metadata to attach to image 0.
    func metadata() throws -> CGImageMetadata {
        let value = try PropertyListSerialization.data(fromPropertyList: propertyList, format: .binary, options: 0).base64EncodedString()
        let metadata = CGImageMetadataCreateMutable()
        guard CGImageMetadataRegisterNamespaceForPrefix(metadata, Self.namespace as CFString, Self.prefix as CFString, nil),
              let tag = CGImageMetadataTagCreate(Self.namespace as CFString, Self.prefix as CFString, name as CFString, .string, value as CFString),
              CGImageMetadataSetTagWithPath(metadata, nil, "\(Self.prefix):\(name)" as CFString, tag)
        else { throw PackError.encoder("the dynamic wallpaper tag could not be made") }
        return metadata
    }

    /// Reads the tag of a file. nil if it has none, or one of a kind this app does not know.
    public init?(_ source: CGImageSource) {
        guard let metadata = CGImageSourceCopyMetadataAtIndex(source, 0, nil) else { return nil }
        func list(_ name: String) -> [String: Any]? {
            guard let text = CGImageMetadataCopyStringValueWithPath(metadata, nil, "\(Self.prefix):\(name)" as CFString) as String?,
                  let data = Data(base64Encoded: text) else { return nil }
            return (try? PropertyListSerialization.propertyList(from: data, format: nil)) as? [String: Any]
        }
        if let solar = list("solar"), let entries = solar["si"] as? [[String: Any]] {
            let stills = solar["ap"] as? [String: Int] ?? [:]
            self = .solar(light: stills["l"] ?? 0, dark: stills["d"] ?? 0, entries: entries.compactMap {
                guard let a = ($0["a"] as? NSNumber)?.doubleValue, let z = ($0["z"] as? NSNumber)?.doubleValue,
                      let i = ($0["i"] as? NSNumber)?.intValue else { return nil }
                return Entry(altitude: a, azimuth: z, image: i)
            })
        } else if let stills = list("apr") as? [String: Int], let light = stills["l"], let dark = stills["d"] {
            self = .appearance(light: light, dark: dark)
        } else {
            return nil
        }
    }
}
