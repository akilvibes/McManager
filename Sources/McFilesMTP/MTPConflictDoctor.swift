// SPDX-License-Identifier: MIT
import Foundation

/// Structured, opt-in command descriptor containing an executable path and argument array.
/// Never contains a shell string and is never executed silently by McFiles.
public struct MTPCommandDescriptor: Sendable, Equatable, Codable, Identifiable {
    public var id: String { displayCommand }
    public let executablePath: String
    public let arguments: [String]
    public let description: String
    public let requiresUserConsent: Bool

    /// Read-only display string for showing users what command will run if they opt in.
    public var displayCommand: String {
        let baseName = executablePath.split(separator: "/").last.map(String.init) ?? executablePath
        if arguments.isEmpty {
            return baseName
        }
        return ([baseName] + arguments).joined(separator: " ")
    }

    public init(
        executablePath: String,
        arguments: [String],
        description: String,
        requiresUserConsent: Bool = true
    ) {
        self.executablePath = executablePath
        self.arguments = arguments
        self.description = description
        self.requiresUserConsent = requiresUserConsent
    }
}

/// A single running macOS process known to claim Android/camera USB MTP interfaces.
public struct MTPConflictProcess: Identifiable, Sendable, Equatable, Codable {
    public var id: String { processName }
    public let processName: String
    public let displayName: String
    public let reason: String
    public let suggestedAction: String
    public let optInCommand: MTPCommandDescriptor?

    public init(
        processName: String,
        displayName: String,
        reason: String,
        suggestedAction: String,
        optInCommand: MTPCommandDescriptor? = nil
    ) {
        self.processName = processName
        self.displayName = displayName
        self.reason = reason
        self.suggestedAction = suggestedAction
        self.optInCommand = optInCommand
    }
}

/// Diagnostic summary returned by `MTPConflictDoctor`.
public struct MTPConflictReport: Sendable, Equatable, Codable {
    public let conflicts: [MTPConflictProcess]
    public let summary: String
    public let steps: [String]
    public let optInCommands: [MTPCommandDescriptor]

    public var hasConflicts: Bool {
        !conflicts.isEmpty
    }

    public var holderNames: [String] {
        conflicts.map(\.processName)
    }

    public init(
        conflicts: [MTPConflictProcess],
        summary: String,
        steps: [String],
        optInCommands: [MTPCommandDescriptor]
    ) {
        self.conflicts = conflicts
        self.summary = summary
        self.steps = steps
        self.optInCommands = optInCommands
    }
}

/// Diagnoses macOS USB interface conflicts (the #1 failure of OpenMTP & Android File Transfer)
/// and provides plain-English troubleshooting steps for every `MTPError`.
/// Never kills processes silently; `pkill -x ptpcamerad` is exposed only as an opt-in descriptor.
public enum MTPConflictDoctor: Sendable {
    /// Safe, opt-in descriptor to restart macOS's camera daemon when it hogs the USB interface.
    public static let ptpCameradRestartCommand = MTPCommandDescriptor(
        executablePath: "/usr/bin/pkill",
        arguments: ["-x", "ptpcamerad"],
        description: "Stops macOS's ptpcamerad background process so McManager can claim the Android USB interface. macOS restarts ptpcamerad automatically the next time a camera is attached.",
        requiresUserConsent: true
    )

    /// Ordered registry of macOS processes known to steal Android/camera USB MTP interfaces.
    public static let knownConflictingProcesses: [String] = [
        "ptpcamerad",
        "Photos",
        "Image Capture",
        "Preview",
        "Dropbox",
        "Google Drive",
        "Smart Switch",
        "Samsung Kies",
        "Android File Transfer"
    ]

    private static let catalog: [MTPConflictProcess] = [
        MTPConflictProcess(
            processName: "ptpcamerad",
            displayName: "macOS Camera Daemon (ptpcamerad)",
            reason: "macOS launches ptpcamerad automatically when a phone or camera is plugged in, blocking MTP helpers from claiming the USB interface.",
            suggestedAction: "Run the opt-in command `pkill -x ptpcamerad` (with your confirmation), then click Retry in McManager.",
            optInCommand: ptpCameradRestartCommand
        ),
        MTPConflictProcess(
            processName: "Photos",
            displayName: "Apple Photos",
            reason: "Photos opens an exclusive PTP/MTP import session for connected phones and cameras.",
            suggestedAction: "Quit Photos (⌘Q) and click Retry."
        ),
        MTPConflictProcess(
            processName: "Image Capture",
            displayName: "Image Capture",
            reason: "Image Capture holds an active USB media transfer handle while open.",
            suggestedAction: "Quit Image Capture (⌘Q) and click Retry."
        ),
        MTPConflictProcess(
            processName: "Preview",
            displayName: "Preview",
            reason: "Preview can import from cameras/phones and hold the USB interface in the background.",
            suggestedAction: "Quit Preview (⌘Q) after saving open documents, then click Retry."
        ),
        MTPConflictProcess(
            processName: "Dropbox",
            displayName: "Dropbox",
            reason: "Dropbox Camera Uploads monitors newly connected phones and claims the USB interface.",
            suggestedAction: "Quit Dropbox from the menu bar (or pause Camera Uploads), then click Retry."
        ),
        MTPConflictProcess(
            processName: "Google Drive",
            displayName: "Google Drive",
            reason: "Google Drive's device photo import watcher can lock MTP devices on attach.",
            suggestedAction: "Quit Google Drive from the menu bar (or disable photo import for USB devices), then click Retry."
        ),
        MTPConflictProcess(
            processName: "Smart Switch",
            displayName: "Samsung Smart Switch",
            reason: "Samsung Smart Switch claims Samsung Galaxy USB interfaces exclusively.",
            suggestedAction: "Quit Smart Switch (⌘Q) and unplug/replug your device, then click Retry."
        ),
        MTPConflictProcess(
            processName: "Samsung Kies",
            displayName: "Samsung Kies",
            reason: "Legacy Samsung Kies holds exclusive USB access on Galaxy devices.",
            suggestedAction: "Quit Samsung Kies (⌘Q) and unplug/replug your device, then click Retry."
        ),
        MTPConflictProcess(
            processName: "Android File Transfer",
            displayName: "Android File Transfer",
            reason: "Google's discontinued Android File Transfer exclusively grabs Android MTP USB sessions.",
            suggestedAction: "Quit Android File Transfer (⌘Q) and remove it from Login Items if it keeps auto-launching."
        )
    ]

    /// Pure conflict analyzer matching running process names (bare names or full paths).
    public static func diagnoseConflicts(runningProcessNames: [String]) -> MTPConflictReport {
        let normalizedRunning = Set(
            runningProcessNames
                .map { extractProcessBasename(from: $0).lowercased() }
                .filter { !$0.isEmpty }
        )

        let matched = catalog.filter { entry in
            normalizedRunning.contains(entry.processName.lowercased())
        }

        guard !matched.isEmpty else {
            return MTPConflictReport(
                conflicts: [],
                summary: "No conflicting macOS apps or daemons detected.",
                steps: [
                    "If the device still does not appear, unlock the screen and choose File Transfer (MTP) in its USB notification.",
                    "Confirm your USB cable supports data transfer (not charge-only)."
                ],
                optInCommands: []
            )
        }

        let holderList = matched.map(\.displayName).joined(separator: ", ")
        let summary = "Detected \(matched.count) process(es) that can block USB MTP access: \(holderList)."
        var steps = matched.map { "\($0.displayName): \($0.suggestedAction)" }
        steps.append("After closing conflicting apps, keep the device unlocked and retry connecting.")

        let commands = matched.compactMap(\.optInCommand)
        return MTPConflictReport(
            conflicts: matched,
            summary: summary,
            steps: steps,
            optInCommands: commands
        )
    }

    /// Plain-English troubleshooting guidance for any `MTPError`.
    public static func troubleshootingSteps(for error: MTPError) -> [String] {
        switch error {
        case .deviceLocked:
            return [
                "Wake and unlock the phone or tablet screen.",
                "Leave the screen unlocked while McManager loads folders and starts transfers.",
                "If it locks quickly, temporarily increase the screen timeout in device Display settings and retry."
            ]

        case .transferModeNotSelected:
            return [
                "Unlock your Android device.",
                "Swipe down the notification shade and tap the USB notification (often labeled \"Charging this device via USB\").",
                "Select \"File Transfer\" or \"MTP\" (on some phones, \"Transferring files / Android Auto\").",
                "Return to McManager and click Retry."
            ]

        case .usbInterfaceBusy(let holders):
            var steps: [String] = []
            if holders.isEmpty {
                steps.append("Another macOS app or daemon is currently holding the device's USB interface.")
                steps.append("Quit Photos, Image Capture, Preview, Dropbox, Google Drive, Smart Switch, or Android File Transfer if open.")
                steps.append("If needed, opt in to running `pkill -x ptpcamerad` to release macOS's camera daemon, then click Retry.")
            } else {
                steps.append("Close the process(es) currently holding the USB interface: \(holders.joined(separator: ", ")).")
                if holders.contains(where: { $0.caseInsensitiveCompare("ptpcamerad") == .orderedSame }) {
                    steps.append("For ptpcamerad, you can explicitly approve `pkill -x ptpcamerad` to stop it safely (macOS restarts it when needed).")
                }
                steps.append("Wait 2 seconds, unplug and reconnect the USB cable if needed, then click Retry.")
            }
            return steps

        case .chargeOnlyCableSuspected:
            return [
                "Replace the USB cable with a known data-capable cable (many bundled power cables only wire charging pins).",
                "Plug directly into a Mac USB port instead of an unpowered hub or dock.",
                "Try flipping a USB-C connector or testing a different port on your Mac.",
                "Unlock the phone and check whether a USB mode notification appears."
            ]

        case .helperNotInstalled:
            return [
                "McManager keeps its native Swift UI lightweight ($0, zero Electron) by isolating MTP in a small external helper binary.",
                "Install the open-source go-mtpx / Kalam MTP helper binary into /opt/homebrew/bin/go-mtpx or configure its path in McManager settings.",
                "Optional $0 alternative: install Android Platform Tools (`brew install android-platform-tools`) and switch to ADB mode (USB or Wi-Fi) with USB Debugging enabled."
            ]

        case .disconnectedMidTransfer:
            return [
                "Check that the USB cable sits firmly in both the device and your Mac.",
                "Wake and unlock the phone — some OEM firmware drops MTP sessions when the screen turns off.",
                "Temporarily extend the device screen timeout for large transfers (> 4 GB).",
                "Click Retry to re-run the transfer, or switch to optional ADB mode for a more resilient connection."
            ]

        case .unsupportedOperation:
            return [
                "This action (such as moving to macOS Trash) is not supported over MTP or ADB.",
                "Use permanent delete after double-checking the selection, or copy files locally first before modifying them."
            ]

        case .invalidURL(let raw):
            return [
                "Verify the device address format (`mtp://<device-id>/<path>` or `adb://<device-id>/<path>`).",
                "Original value: \(raw)"
            ]

        case .deviceNotFound(let id):
            return [
                "Confirm the device (\(id)) is still plugged in (or reachable on the same Wi-Fi network for wireless ADB).",
                "Refresh the device list and ensure the phone is unlocked and in File Transfer (MTP) mode."
            ]

        case .pathNotFound(let path):
            return [
                "Refresh the current folder — the file or directory may have been moved or deleted on the device.",
                "Missing path: \(path)"
            ]

        case .helperFailed(_, let message):
            var steps = [
                "Unlock the device and confirm it is set to File Transfer (MTP) mode.",
                "Run a conflict check to ensure ptpcamerad, Photos, or Android File Transfer is not holding the USB port.",
                "Try unplugging and reconnecting the cable, or switch to optional ADB mode."
            ]
            let trimmed = message.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                steps.append("Helper detail: \(trimmed)")
            }
            return steps
        }
    }

    /// Parses stdout from `/bin/ps -axo comm=` into trimmed process path/name lines.
    public static func parseProcessList(_ output: String) -> [String] {
        output
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
    }

    /// Extracts the executable basename from a bare process name or full POSIX path.
    static func extractProcessBasename(from raw: String) -> String {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        if let last = trimmed.split(separator: "/").last {
            return String(last)
        }
        return trimmed
    }

    #if os(macOS)
    /// Inspects live running macOS processes using `/bin/ps -axo comm=` (no shell interpolation).
    public static func detectRunningConflicts() async throws -> MTPConflictReport {
        let output = try await MTPProcessRunner.run(
            executableURL: URL(fileURLWithPath: "/bin/ps"),
            arguments: ["-axo", "comm="],
            timeoutSeconds: 5
        )
        let names = parseProcessList(output.stdout)
        return diagnoseConflicts(runningProcessNames: names)
    }
    #endif
}
