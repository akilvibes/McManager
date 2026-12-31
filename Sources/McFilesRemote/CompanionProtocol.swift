// SPDX-License-Identifier: MIT
import Foundation

/// Constants defining the zero-config LAN/USB-tether McFiles Mac Companion protocol.
/// Allows iPhone & iPad users to browse and edit NTFS HDDs and ext4 SSDs plugged into their Mac.
public enum CompanionProtocol {
    public static let bonjourServiceType = "_mcfiles._tcp"
    public static let protocolVersion = 1
    public static let keychainServiceName = "io.mcfiles.companion"
}

/// Advertised summary of a paired or discoverable Mac host.
public struct CompanionHostInfo: Identifiable, Hashable, Sendable, Codable {
    public let id: String
    public let displayName: String
    public let protocolVersion: Int
    public let sharedVolumeNames: [String]
    public let isPaired: Bool

    public init(
        id: String,
        displayName: String,
        protocolVersion: Int = CompanionProtocol.protocolVersion,
        sharedVolumeNames: [String] = [],
        isPaired: Bool = false
    ) {
        self.id = id
        self.displayName = displayName
        self.protocolVersion = protocolVersion
        self.sharedVolumeNames = sharedVolumeNames
        self.isPaired = isPaired
    }
}
