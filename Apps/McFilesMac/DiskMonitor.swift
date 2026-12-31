// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit
import DiskArbitration
import Foundation
import McFilesCore
import Observation

/// Live macOS volume watcher combining `NSWorkspace` mount notifications with
/// read-only `DiskArbitration` metadata inspection.
@Observable
@MainActor
final class DiskMonitor {
    private(set) var volumes: [VolumeInfo] = []
    var onVolumesChanged: (([VolumeInfo]) -> Void)?

    private var observers: [NSObjectProtocol] = []
    private var isStarted = false

    func start() {
        guard !isStarted else { return }
        isStarted = true

        let center = NSWorkspace.shared.notificationCenter
        let names: [Notification.Name] = [
            NSWorkspace.didMountNotification,
            NSWorkspace.didUnmountNotification,
            NSWorkspace.didRenameVolumeNotification
        ]

        for name in names {
            let token = center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                Task { @MainActor [weak self] in
                    self?.refreshVolumes()
                }
            }
            observers.append(token)
        }

        refreshVolumes()
    }

    func stop() {
        let center = NSWorkspace.shared.notificationCenter
        for token in observers {
            center.removeObserver(token)
        }
        observers.removeAll()
        isStarted = false
    }

    func refreshVolumes() {
        let discovered = Self.scanMountedVolumes()
        volumes = discovered
        onVolumesChanged?(discovered)
    }

    func eject(volume: VolumeInfo, completion: @escaping @Sendable (Result<Void, Error>) -> Void) {
        guard let url = volume.mountURL else { return }
        Task {
            do {
                try await NSWorkspace.shared.unmountAndEjectDevice(at: url)
                self.refreshVolumes()
                completion(.success(()))
            } catch {
                completion(.failure(error))
            }
        }
    }

    private static func scanMountedVolumes() -> [VolumeInfo] {
        let fm = FileManager.default
        let resourceKeys: [URLResourceKey] = [
            .volumeNameKey,
            .volumeTotalCapacityKey,
            .volumeAvailableCapacityForImportantUsageKey,
            .volumeAvailableCapacityKey,
            .volumeIsEjectableKey,
            .volumeIsRemovableKey,
            .volumeIsInternalKey,
            .volumeIsReadOnlyKey,
            .volumeLocalizedFormatDescriptionKey
        ]

        let urls = fm.mountedVolumeURLs(
            includingResourceValuesForKeys: resourceKeys,
            options: [.skipHiddenVolumes]
        ) ?? []

        let session = DASessionCreate(kCFAllocatorDefault)

        return urls.map { url in
            let values = try? url.resourceValues(forKeys: Set(resourceKeys))
            let daDesc = copyDADescription(for: url, session: session)

            let volumeName = (values?.volumeName)
                ?? (daDesc?[kDADiskDescriptionVolumeNameKey as String] as? String)
                ?? (url.path == "/" ? "Macintosh HD" : url.lastPathComponent)

            let formatHint = (
                (daDesc?[kDADiskDescriptionVolumeKindKey as String] as? String)
                ?? (values?.volumeLocalizedFormatDescription ?? "")
            ).lowercased()

            let fsType = classifyFilesystem(from: formatHint)
            let isReadOnly = values?.volumeIsReadOnly ?? false
            let access = classifyAccess(fsType: fsType, isReadOnly: isReadOnly)

            let isInternal = (daDesc?[kDADiskDescriptionMediaInternalKey as String] as? Bool)
                ?? (values?.volumeIsInternal ?? (url.path == "/"))
            let isEjectable = (daDesc?[kDADiskDescriptionMediaEjectableKey as String] as? Bool)
                ?? (values?.volumeIsEjectable ?? false)
            let isRemovable = (daDesc?[kDADiskDescriptionMediaRemovableKey as String] as? Bool)
                ?? (values?.volumeIsRemovable ?? false)

            let bsdName = daDesc?[kDADiskDescriptionMediaBSDNameKey as String] as? String
            let busName = daDesc?[kDADiskDescriptionBusNameKey as String] as? String

            let mediaKind: VolumeMediaKind
            if isInternal {
                mediaKind = .internalSSD
            } else if (busName ?? "").localizedCaseInsensitiveContains("sd") {
                mediaKind = .sdCard
            } else if isRemovable {
                mediaKind = .flashDrive
            } else {
                mediaKind = .externalSSD
            }

            let totalBytes = Int64(values?.volumeTotalCapacity ?? 0)
            let freeBytes = Int64(values?.volumeAvailableCapacityForImportantUsage ?? Int64(values?.volumeAvailableCapacity ?? 0))

            return VolumeInfo(
                id: url.standardizedFileURL.path,
                name: volumeName.isEmpty ? "Untitled Volume" : volumeName,
                mountURL: url.standardizedFileURL,
                bsdIdentifier: bsdName,
                filesystemType: fsType,
                mountAccess: access,
                mediaKind: mediaKind,
                busDescription: busName,
                totalBytes: max(0, totalBytes),
                freeBytes: max(0, freeBytes),
                isEjectable: isEjectable || isRemovable
            )
        }
    }

    private static func copyDADescription(for url: URL, session: DASession?) -> [String: Any]? {
        guard let session,
              let disk = DADiskCreateFromVolumePath(kCFAllocatorDefault, session, url as CFURL),
              let dict = DADiskCopyDescription(disk) as? [String: Any] else {
            return nil
        }
        return dict
    }

    private static func classifyFilesystem(from formatHint: String) -> FilesystemType {
        if formatHint.contains("apfs") { return .apfs }
        if formatHint.contains("ntfs") { return .ntfs }
        if formatHint.contains("exfat") { return .exFAT }
        if formatHint.contains("msdos") || formatHint.contains("fat") { return .fat32 }
        if formatHint.contains("hfs") { return .hfsPlus }
        if formatHint.contains("ext4") { return .ext4 }
        if formatHint.contains("btrfs") { return .btrfs }
        if formatHint.contains("xfs") { return .xfs }
        return .unknown
    }

    private static func classifyAccess(fsType: FilesystemType, isReadOnly: Bool) -> VolumeMountAccess {
        if !isReadOnly {
            return .readWrite
        }
        switch fsType {
        case .ntfs:
            return .readOnlyNativeNTFS
        case .exFAT:
            return .readOnlyDirty
        default:
            return .readOnlyPermissions
        }
    }
}
#endif
