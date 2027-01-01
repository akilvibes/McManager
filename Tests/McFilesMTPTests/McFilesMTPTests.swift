// SPDX-License-Identifier: MIT
import Foundation
import McFilesCore
import McFilesFileSystem
import McFilesMTP
import Testing

private actor MockMTPHelperTransport: MTPHelperTransport {
    var helperAvailable: Bool
    var devices: [MTPDeviceInfo] = []
    var entriesByPath: [String: [MTPDirectoryEntry]] = [:]
    var queuedErrors: [MTPError] = []
    private(set) var callCount: Int = 0
    private(set) var removedPaths: [String] = []
    private(set) var lastDownloaded: (deviceID: String, remotePath: String, localURL: URL)?
    private(set) var lastUploaded: (deviceID: String, localURL: URL, remotePath: String)?

    init(helperAvailable: Bool = true) {
        self.helperAvailable = helperAvailable
    }

    func setDevices(_ devices: [MTPDeviceInfo]) {
        self.devices = devices
    }

    func setEntries(_ entries: [MTPDirectoryEntry], for path: String) {
        entriesByPath[path] = entries
    }

    func setQueuedErrors(_ errors: [MTPError]) {
        queuedErrors = errors
    }

    func isHelperAvailable() async -> Bool {
        helperAvailable
    }

    private func recordCallAndThrowIfQueued() throws {
        callCount += 1
        if !queuedErrors.isEmpty {
            throw queuedErrors.removeFirst()
        }
    }

    func listDevices() async throws -> [MTPDeviceInfo] {
        try recordCallAndThrowIfQueued()
        return devices
    }

    func listDirectory(deviceID: String, path: String) async throws -> [MTPDirectoryEntry] {
        try recordCallAndThrowIfQueued()
        return entriesByPath[path] ?? []
    }

    func stat(deviceID: String, path: String) async throws -> MTPDirectoryEntry {
        try recordCallAndThrowIfQueued()
        for entries in entriesByPath.values {
            if let match = entries.first(where: { $0.path == path }) {
                return match
            }
        }
        throw MTPError.pathNotFound(path)
    }

    func createDirectory(deviceID: String, path: String) async throws {
        try recordCallAndThrowIfQueued()
    }

    func createFile(deviceID: String, path: String, contents: Data?) async throws {
        try recordCallAndThrowIfQueued()
    }

    func rename(deviceID: String, path: String, to newName: String) async throws -> String {
        try recordCallAndThrowIfQueued()
        return MTPURI.appendingPathComponent(newName, to: MTPURI.parentPath(of: path))
    }

    func remove(deviceID: String, path: String) async throws {
        try recordCallAndThrowIfQueued()
        removedPaths.append(path)
    }

    func downloadFile(deviceID: String, remotePath: String, to localURL: URL) async throws {
        try recordCallAndThrowIfQueued()
        lastDownloaded = (deviceID, remotePath, localURL)
    }

    func uploadFile(deviceID: String, localURL: URL, to remotePath: String) async throws {
        try recordCallAndThrowIfQueued()
        lastUploaded = (deviceID, localURL, remotePath)
    }
}

private actor MockADBCommandTransport: ADBCommandTransport {
    var available: Bool
    var nextOutput: MTPProcessOutput
    private(set) var recordedCommands: [[String]] = []

    init(
        available: Bool = true,
        nextOutput: MTPProcessOutput = MTPProcessOutput(exitCode: 0, stdout: "", stderr: "")
    ) {
        self.available = available
        self.nextOutput = nextOutput
    }

    func setOutput(_ output: MTPProcessOutput) {
        nextOutput = output
    }

    func isADBAvailable() async -> Bool {
        available
    }

    func execute(arguments: [String]) async throws -> MTPProcessOutput {
        recordedCommands.append(arguments)
        return nextOutput
    }
}

@Suite("McFilesMTP Unit Tests")
struct McFilesMTPTests {
    // MARK: - MTPConflictDoctor

    @Test("MTPConflictDoctor detects all known macOS processes without false positives")
    func conflictDoctorDetection() {
        let running = [
            "/usr/libexec/ptpcamerad",
            "/System/Applications/Photos.app/Contents/MacOS/Photos",
            "/System/Applications/Image Capture.app/Contents/MacOS/Image Capture",
            "/System/Applications/Preview.app/Contents/MacOS/Preview",
            "/Applications/Dropbox.app/Contents/MacOS/Dropbox",
            "/Applications/Google Drive.app/Contents/MacOS/Google Drive",
            "Smart Switch",
            "Samsung Kies",
            "/Applications/Android File Transfer.app/Contents/MacOS/Android File Transfer",
            "/usr/bin/MyPhotosBackupDaemon",
            "/bin/zsh"
        ]

        let report = MTPConflictDoctor.diagnoseConflicts(runningProcessNames: running)
        #expect(report.hasConflicts)
        #expect(report.holderNames == MTPConflictDoctor.knownConflictingProcesses)
        #expect(report.optInCommands.count == 1)

        let pkill = report.optInCommands[0]
        #expect(pkill.executablePath == "/usr/bin/pkill")
        #expect(pkill.arguments == ["-x", "ptpcamerad"])
        #expect(pkill.displayCommand == "pkill -x ptpcamerad")
        #expect(pkill.requiresUserConsent)

        let cleanReport = MTPConflictDoctor.diagnoseConflicts(runningProcessNames: ["Finder", "Safari", "MyPhotosBackupDaemon"])
        #expect(!cleanReport.hasConflicts)
        #expect(cleanReport.optInCommands.isEmpty)
    }

    @Test("MTPConflictDoctor provides plain-English troubleshooting steps for every MTPError")
    func conflictDoctorTroubleshootingGuidance() {
        let allErrors: [MTPError] = [
            .deviceLocked,
            .transferModeNotSelected,
            .usbInterfaceBusy(holders: ["ptpcamerad", "Photos"]),
            .usbInterfaceBusy(holders: []),
            .chargeOnlyCableSuspected,
            .helperNotInstalled,
            .disconnectedMidTransfer,
            .unsupportedOperation,
            .invalidURL("ftp://bad"),
            .deviceNotFound("dev-1"),
            .pathNotFound("/DCIM/missing.jpg"),
            .helperFailed(exitCode: 2, message: "boom")
        ]

        for error in allErrors {
            let steps = MTPConflictDoctor.troubleshootingSteps(for: error)
            #expect(!steps.isEmpty)
        }

        let busySteps = MTPConflictDoctor.troubleshootingSteps(for: .usbInterfaceBusy(holders: ["ptpcamerad", "Photos"]))
        #expect(busySteps.joined(separator: " ").contains("ptpcamerad"))
        #expect(busySteps.joined(separator: " ").contains("pkill -x ptpcamerad"))
        #expect(busySteps.joined(separator: " ").contains("Photos"))

        let helperSteps = MTPConflictDoctor.troubleshootingSteps(for: .helperNotInstalled)
        #expect(helperSteps.joined(separator: " ").contains("$0"))
    }

    @Test("MTPConflictDoctor parses ps -axo comm= output cleanly")
    func conflictDoctorProcessListParsing() {
        let sample = """
          /usr/libexec/ptpcamerad  
        
        /System/Applications/Photos.app/Contents/MacOS/Photos
        /usr/sbin/syslogd
        """
        let parsed = MTPConflictDoctor.parseProcessList(sample)
        #expect(parsed.count == 3)
        let report = MTPConflictDoctor.diagnoseConflicts(runningProcessNames: parsed)
        #expect(report.holderNames == ["ptpcamerad", "Photos"])
    }

    // MARK: - MTPDeviceQuirkDB

    @Test("MTPDeviceQuirkDB built-in catalog covers all 7 major vendors with exact PID precedence")
    func quirkDBBuiltInLookup() {
        let db = MTPDeviceQuirkDB.builtIn
        let expectedVendors: [(UInt16, String)] = [
            (0x04E8, "Samsung"),
            (0x18D1, "Google"),
            (0x2A70, "OnePlus"),
            (0x2717, "Xiaomi"),
            (0x2DC8, "Nothing"),
            (0x054C, "Sony"),
            (0x2CA3, "DJI")
        ]

        for (vid, name) in expectedVendors {
            let fallback = db.lookup(vendorID: vid, productID: 0xFFFF)
            #expect(fallback != nil)
            #expect(fallback?.vendorName == name)
        }

        let samsungExact = db.lookup(vendorID: 0x04E8, productID: 0x6860)
        #expect(samsungExact?.modelName == "Galaxy (MTP)")
        #expect(samsungExact?.skipPartialRead == true)
        #expect(samsungExact?.screenLockDropsSession == true)

        let pixelADB = db.lookup(vendorID: 0x18D1, productID: 0x4EE2)
        #expect(pixelADB?.preferADBFallback == true)

        #expect(db.lookup(vendorID: 0xDEAD, productID: 0xBEEF) == nil)
    }

    @Test("MTPDeviceQuirkDB loads and merges crowdsourced JSON with hex and decimal IDs")
    func quirkDBJSONMerge() throws {
        let envelopeJSON = """
        {
          "version": 1,
          "profiles": [
            {
              "vendorID": "0x2DC8",
              "productID": "0x1234",
              "vendorName": "Nothing",
              "modelName": "Phone (2a)",
              "requiresShortTimeout": true,
              "skipPartialRead": false,
              "preferADBFallback": true,
              "screenLockDropsSession": true,
              "notes": "Community verified quirk"
            },
            {
              "vendorID": 1256,
              "productID": "*",
              "vendorName": "Samsung",
              "requiresShortTimeout": true,
              "skipPartialRead": true,
              "preferADBFallback": true,
              "screenLockDropsSession": true,
              "notes": "Overridden vendor fallback"
            }
          ]
        }
        """

        let merged = try MTPDeviceQuirkDB.builtIn.mergingJSON(Data(envelopeJSON.utf8))
        let nothingPhone = merged.lookup(vendorID: 0x2DC8, productID: 0x1234)
        #expect(nothingPhone?.modelName == "Phone (2a)")
        #expect(nothingPhone?.requiresShortTimeout == true)
        #expect(nothingPhone?.preferADBFallback == true)

        // Vendor-wide Samsung override (1256 == 0x04E8) replaces fallback without wiping unrelated vendors.
        let samsungFallback = merged.lookup(vendorID: 0x04E8, productID: 0x9999)
        #expect(samsungFallback?.notes == "Overridden vendor fallback")
        #expect(samsungFallback?.preferADBFallback == true)
        #expect(merged.lookup(vendorID: 0x2CA3, productID: 0x0001)?.vendorName == "DJI")

        // Round-trip top-level JSON array encoding/decoding.
        let requiredNothingPhone = try #require(nothingPhone)
        let encoded = try JSONEncoder().encode([requiredNothingPhone])
        let decoded = try MTPDeviceQuirkDB.loadProfiles(from: encoded)
        #expect(decoded == [requiredNothingPhone])
    }

    // MARK: - MTPModels & MTPURI

    @Test("MTPDeviceInfo redacts serials and formats VID:PID keys")
    func deviceInfoFormatting() {
        #expect(MTPDeviceInfo.redactSerial("R5CR1234ABCD") == "••••ABCD")
        #expect(MTPDeviceInfo.redactSerial("1234") == "••••")
        #expect(MTPDeviceInfo.redactSerial("") == "••••")
        #expect(MTPDeviceInfo.formatVIDPID(vendorID: 0x04E8, productID: 0x6860) == "04E8:6860")

        let device = MTPDeviceInfo(
            id: "dev1",
            vendorID: 0x18D1,
            productID: 0x4EE1,
            manufacturer: "Google",
            model: "Google Pixel 9",
            serialRedacted: MTPDeviceInfo.redactSerial("ABCDE1234"),
            storageTotalBytes: 256_000_000_000,
            storageFreeBytes: 64_000_000_000
        )
        #expect(device.displayName == "Google Pixel 9")
        #expect(device.storageUsedBytes == 192_000_000_000)
        #expect(device.vendorProductKey == "18D1:4EE1")
    }

    @Test("MTPURI round-trips mtp:// and adb:// URLs including spaces and wireless ports")
    func uriRoundTrip() throws {
        let mtpURL = MTPURI.makeURL(scheme: "mtp", deviceID: "04e8-6860", path: "/Internal shared storage/DCIM/Camera")
        #expect(mtpURL.scheme == "mtp")
        let parsedMTP = try MTPURI.parse(mtpURL, expectedScheme: "mtp")
        #expect(parsedMTP.deviceID == "04e8-6860")
        #expect(parsedMTP.path == "/Internal shared storage/DCIM/Camera")

        let adbURL = MTPURI.makeURL(scheme: "adb", deviceID: "192.168.1.42:5555", path: "/sdcard/Movies")
        let parsedADB = try MTPURI.parse(adbURL, expectedScheme: "adb")
        #expect(parsedADB.deviceID == "192.168.1.42:5555")
        #expect(parsedADB.path == "/sdcard/Movies")

        let rootURL = MTPURI.makeURL(scheme: "mtp", deviceID: "pixel", path: "")
        #expect(try MTPURI.parse(rootURL, expectedScheme: "mtp").path == "/")

        #expect(throws: MTPError.self) {
            _ = try MTPURI.parse(adbURL, expectedScheme: "mtp")
        }
        #expect(throws: MTPError.self) {
            _ = try MTPURI.validateSingleFilename("../escape")
        }
        #expect(throws: MTPError.self) {
            _ = try MTPURI.validateSingleFilename("nested/name")
        }
    }

    // MARK: - ADBProvider

    @Test("ADBProvider parses adb devices -l across USB, wireless, and unauthorized states")
    func adbDevicesParsing() {
        let sample = """
        * daemon not running; starting now at tcp:5037
        * daemon started successfully
        List of devices attached
        R5CR1234ABCD           device usb:336592896X product:dm1qxxx model:SM_S911B device:dm1q transport_id:1
        192.168.1.42:5555      device product:husky model:Pixel_8_Pro device:husky transport_id:2
        adb-R5CR123-xyz._adb-tls-connect._tcp unauthorized transport_id:3
        emulator-5554          offline transport_id:4
        USB999                 no permissions usb:1-2
        """

        let records = ADBProvider.parseDeviceRecords(sample)
        #expect(records.count == 5)

        #expect(records[0].serial == "R5CR1234ABCD")
        #expect(records[0].state == .device)
        #expect(records[0].connectionMode == .adbUSB)
        #expect(records[0].toDeviceInfo().serialRedacted == "••••ABCD")
        #expect(records[0].toDeviceInfo().displayName == "SM S911B")

        #expect(records[1].serial == "192.168.1.42:5555")
        #expect(records[1].connectionMode == .adbWiFi)
        #expect(records[1].toDeviceInfo().displayName == "Pixel 8 Pro")

        #expect(records[2].state == .unauthorized)
        #expect(records[2].connectionMode == .adbWiFi)
        #expect(records[2].toDeviceInfo().needsUnlockOrFileTransferPrompt)

        #expect(records[3].state == .offline)
        #expect(records[4].state == .noPermissions)
    }

    @Test("ADBProvider parses ls -la including >4GB files, spaces, dotfiles, symlinks, and legacy format")
    func adbDirectoryListingParsing() {
        let sample = """
        total 48
        drwxrwx--x 4 root everybody 4096 2026-03-15 14:22 .
        drwxrwx--x 4 root everybody 4096 2026-03-15 14:22 ..
        drwxrwx--x 2 root everybody 4096 2026-03-15 14:22 DCIM
        -rw-rw---- 1 root everybody 5368709120 2026-03-15 14:25 4K  Holiday Video.mp4
        -rw-rw---- 1 root everybody 128 2026-03-15 14:26 .nomedia
        lrw-r--r-- 1 root root 11 2026-01-01 00:00 sdcard -> /storage/self/primary
        -rw-rw---- 1 root everybody 1234 Mar 15 2025 legacy_note.txt
        """

        let entries = ADBProvider.parseDirectoryListing(sample, parentPath: "/sdcard")
        #expect(entries.count == 5)

        let dcim = entries[0]
        #expect(dcim.name == "DCIM")
        #expect(dcim.path == "/sdcard/DCIM")
        #expect(dcim.isDirectory)
        #expect(dcim.permissions == 0o771)

        let hugeVideo = entries[1]
        #expect(hugeVideo.name == "4K  Holiday Video.mp4")
        #expect(hugeVideo.sizeBytes == 5_368_709_120)
        #expect(!hugeVideo.isDirectory)
        #expect(hugeVideo.permissions == 0o660)
        #expect(hugeVideo.modifiedAt != nil)

        let hidden = entries[2]
        #expect(hidden.name == ".nomedia")
        #expect(hidden.isHidden)

        let symlink = entries[3]
        #expect(symlink.name == "sdcard")
        #expect(!symlink.isDirectory)
        #expect(symlink.permissions == 0o644)

        let legacy = entries[4]
        #expect(legacy.name == "legacy_note.txt")
        #expect(legacy.sizeBytes == 1234)
        #expect(legacy.modifiedAt != nil)

        let statEntry = ADBProvider.parseStatOutput(
            "-rw-rw---- 1 root everybody 5368709120 2026-03-15 14:25 /sdcard/4K  Holiday Video.mp4",
            path: "/sdcard/4K  Holiday Video.mp4"
        )
        #expect(statEntry?.name == "4K  Holiday Video.mp4")
        #expect(statEntry?.sizeBytes == 5_368_709_120)
    }

    @Test("ADBProvider escapes remote POSIX shell arguments and uses strict argument arrays")
    func adbShellEscapingAndCommands() async throws {
        #expect(ADBProvider.shellEscapeRemoteArgument("/sdcard/My Photos/a'b.jpg") == "'/sdcard/My Photos/a'\\''b.jpg'")
        #expect(ADBProvider.shellEscapeRemoteArgument("/sdcard/$(rm -rf /)") == "'/sdcard/$(rm -rf /)'")

        let mock = MockADBCommandTransport(
            nextOutput: MTPProcessOutput(
                exitCode: 0,
                stdout: "-rw-rw---- 1 root everybody 42 2026-03-15 14:22 hello.txt\n",
                stderr: ""
            )
        )
        let provider = ADBProvider(transport: mock)

        let folderURL = MTPURI.makeURL(scheme: "adb", deviceID: "192.168.1.42:5555", path: "/sdcard/My Folder")
        var collected: [FileItem] = []
        for try await batch in provider.listDirectory(at: folderURL, includeHidden: false) {
            collected.append(contentsOf: batch)
        }
        #expect(collected.count == 1)
        #expect(collected[0].name == "hello.txt")

        await mock.setOutput(MTPProcessOutput(exitCode: 0, stdout: "", stderr: ""))
        let fileURL = MTPURI.makeURL(scheme: "adb", deviceID: "192.168.1.42:5555", path: "/sdcard/My Folder/hello.txt")
        let renamedURL = try await provider.rename(at: fileURL, to: "renamed.txt")
        #expect(try MTPURI.parse(renamedURL, expectedScheme: "adb").path == "/sdcard/My Folder/renamed.txt")

        let localURL = URL(fileURLWithPath: "/tmp/test.bin")
        try await provider.downloadFile(at: renamedURL, to: localURL)
        try await provider.uploadFile(from: localURL, to: renamedURL)

        let commands = await mock.recordedCommands
        #expect(commands[0] == ["-s", "192.168.1.42:5555", "shell", "ls", "-la", "'/sdcard/My Folder'"])
        #expect(commands[1] == ["-s", "192.168.1.42:5555", "shell", "mv", "'/sdcard/My Folder/hello.txt'", "'/sdcard/My Folder/renamed.txt'"])
        #expect(commands[2] == ["-s", "192.168.1.42:5555", "pull", "/sdcard/My Folder/renamed.txt", "/tmp/test.bin"])
        #expect(commands[3] == ["-s", "192.168.1.42:5555", "push", "/tmp/test.bin", "/sdcard/My Folder/renamed.txt"])

        await #expect(throws: MTPError.unsupportedOperation) {
            try await provider.remove(at: fileURL, moveToTrash: true)
        }
    }

    // MARK: - MTPProvider

    @Test("MTPProvider handles hidden filtering, >4GB sizes, and mtp:// URLs")
    func mtpProviderDirectoryListing() async throws {
        let transport = MockMTPHelperTransport()
        let hugeSize: Int64 = 5_368_709_120
        await transport.setEntries([
            MTPDirectoryEntry(name: "DCIM", path: "/Internal/DCIM", isDirectory: true),
            MTPDirectoryEntry(name: "clip.mp4", path: "/Internal/clip.mp4", isDirectory: false, sizeBytes: hugeSize),
            MTPDirectoryEntry(name: ".hidden", path: "/Internal/.hidden", isDirectory: false, sizeBytes: 16)
        ], for: "/Internal")

        let provider = MTPProvider(transport: transport, retryPolicy: .immediate)
        let url = MTPURI.makeURL(scheme: "mtp", deviceID: "pixel-9", path: "/Internal")

        var visibleItems: [FileItem] = []
        for try await batch in provider.listDirectory(at: url, includeHidden: false) {
            visibleItems.append(contentsOf: batch)
        }
        #expect(visibleItems.map(\.name) == ["DCIM", "clip.mp4"])
        #expect(visibleItems[1].sizeBytes == hugeSize)
        #expect(visibleItems[1].url.scheme == "mtp")

        var allItems: [FileItem] = []
        for try await batch in provider.listDirectory(at: url, includeHidden: true) {
            allItems.append(contentsOf: batch)
        }
        #expect(allItems.count == 3)

        await #expect(throws: MTPError.unsupportedOperation) {
            try await provider.remove(at: url, moveToTrash: true)
        }
    }

    @Test("MTPProvider enriches usbInterfaceBusy errors with detected holders")
    func mtpProviderConflictEnrichment() async throws {
        let transport = MockMTPHelperTransport()
        await transport.setQueuedErrors([.usbInterfaceBusy(holders: [])])

        let provider = MTPProvider(
            transport: transport,
            retryPolicy: .immediate,
            conflictDetector: { ["ptpcamerad", "Photos"] }
        )

        await #expect(throws: MTPError.usbInterfaceBusy(holders: ["ptpcamerad", "Photos"])) {
            _ = try await provider.listDevices()
        }
    }

    @Test("MTPProvider retries transient screen-lock and disconnect errors up to maxAttempts")
    func mtpProviderRetryBehavior() async throws {
        let transport = MockMTPHelperTransport()
        let device = MTPDeviceInfo(
            id: "s24",
            vendorID: 0x04E8,
            productID: 0x6860,
            manufacturer: "Samsung",
            model: "Galaxy S24",
            serialRedacted: "••••1234"
        )
        await transport.setDevices([device])
        await transport.setQueuedErrors([.deviceLocked, .disconnectedMidTransfer])

        let provider = MTPProvider(transport: transport, retryPolicy: .immediate)
        let devices = try await provider.listDevices()
        #expect(devices == [device])
        #expect(await transport.callCount == 3)

        // Exhausting maxAttempts rethrows the transient error.
        let failingTransport = MockMTPHelperTransport()
        await failingTransport.setQueuedErrors([.deviceLocked, .deviceLocked, .deviceLocked])
        let failingProvider = MTPProvider(transport: failingTransport, retryPolicy: .immediate)

        await #expect(throws: MTPError.deviceLocked) {
            _ = try await failingProvider.listDevices()
        }
        #expect(await failingTransport.callCount == 3)
    }

    @Test("MTPProvider reports helperNotInstalled gracefully when helper is absent")
    func mtpProviderHelperNotInstalled() async {
        let transport = MockMTPHelperTransport(helperAvailable: false)
        let provider = MTPProvider(transport: transport, retryPolicy: .immediate)

        await #expect(throws: MTPError.helperNotInstalled) {
            _ = try await provider.listDevices()
        }
        #expect(ProcessMTPHelperTransport.helperInstallInstructions.contains("go-mtpx"))
        #expect(ProcessMTPHelperTransport.helperInstallInstructions.contains("$0"))
    }

    @Test("Helper stderr mappers produce typed MTPError values")
    func helperErrorMapping() {
        #expect(
            ProcessMTPHelperTransport.mapHelperError(
                exitCode: 1,
                stderr: "LIBUSB_ERROR_BUSY: could not claim interface",
                detectedHolders: ["ptpcamerad"]
            ) == .usbInterfaceBusy(holders: ["ptpcamerad"])
        )
        #expect(
            ProcessMTPHelperTransport.mapHelperError(
                exitCode: 1,
                stderr: "device is locked, please unlock"
            ) == .deviceLocked
        )
        #expect(
            ProcessMTPHelperTransport.mapHelperError(
                exitCode: 1,
                stderr: "no storage found (charging only)"
            ) == .transferModeNotSelected
        )
        #expect(
            ADBProvider.mapADBError(exitCode: 1, stderr: "error: device unauthorized.") == .deviceLocked
        )
        #expect(
            ADBProvider.mapADBError(exitCode: 1, stderr: "ls: /sdcard/nope: No such file or directory") == .pathNotFound("ls: /sdcard/nope: No such file or directory")
        )
    }

    @Test("MTPConflictDoctor and MTPError use McManager branding consistently")
    func mcmManagerBrandingConsistency() {
        let helperErrorText = MTPError.helperNotInstalled.localizedDescription
        #expect(helperErrorText.contains("McManager"))
        #expect(!helperErrorText.contains("McFiles"))

        let cmdDescription = MTPConflictDoctor.ptpCameradRestartCommand.description
        #expect(cmdDescription.contains("McManager"))
        #expect(!cmdDescription.contains("McFiles"))

        let lockedSteps = MTPConflictDoctor.troubleshootingSteps(for: .deviceLocked).joined(separator: " ")
        #expect(lockedSteps.contains("McManager"))
        #expect(!lockedSteps.contains("McFiles"))
    }
}
