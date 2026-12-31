// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import Foundation
import McFilesCore
import McFilesMTP
import SwiftUI
#if os(macOS)
import AppKit
#elseif os(iOS)
import UIKit
#endif

/// FileFlow-styled sheet for browsing connected Android phones, tablets, cameras, and drones
/// over zero-Electron MTP or `$0` wired/wireless ADB, with live `MTPConflictDoctor` guidance.
public struct MTPDevicesSheet: View {
    @Bindable var coordinator: HardwareDiagnosticsCoordinator
    public let onBrowseDevice: (URL) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var wirelessHost = ""
    @State private var wirelessPortText = "5555"
    @State private var copiedCommandID: String?
    @State private var showHelperDetails = false

    public init(
        coordinator: HardwareDiagnosticsCoordinator,
        onBrowseDevice: @escaping (URL) -> Void
    ) {
        self.coordinator = coordinator
        self.onBrowseDevice = onBrowseDevice
    }

    private var accent: Color {
        ExplorerTokens.accent(for: colorScheme)
    }

    private var isRefreshingAny: Bool {
        coordinator.isScanningMTPConflicts || coordinator.isRefreshingMTP || coordinator.isRefreshingADB
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: ExplorerTokens.spaceLG) {
                    headerBanner
                    conflictDoctorCard
                    devicesSection
                    adbModeSection
                    troubleshootingChecklistCard
                    helperInstallationCard
                }
                .padding(ExplorerTokens.spaceLG)
            }
            .background(ExplorerTokens.background(for: colorScheme))
            .navigationTitle("Android & Camera Devices")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button {
                        Task {
                            await coordinator.refreshAllMTPAndADB()
                        }
                    } label: {
                        Label("Refresh", systemImage: "arrow.clockwise")
                    }
                    .disabled(isRefreshingAny)
                }

                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 560, idealWidth: 620, minHeight: 540, idealHeight: 680)
        #endif
        .task {
            await coordinator.refreshAllMTPAndADB()
        }
    }

    // MARK: - Header

    private var headerBanner: some View {
        HStack(spacing: ExplorerTokens.spaceMD) {
            ZStack {
                RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                    .fill(ExplorerTokens.accentSoft(for: accent, colorScheme: colorScheme))
                    .frame(width: 44, height: 44)
                Image(systemName: "smartphone")
                    .font(.system(size: 20, weight: .semibold))
                    .foregroundStyle(accent)
            }

            VStack(alignment: .leading, spacing: 3) {
                Text("MTP & ADB Device Bridge")
                    .font(.headline)
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                Text("Native Swift USB browsing with zero Electron. Files larger than 4 GB stream straight to disk.")
                    .font(.caption)
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            }

            Spacer()

            if isRefreshingAny {
                ProgressView()
                    .controlSize(.small)
            }
        }
        .padding(ExplorerTokens.spaceMD)
        .background(cardSurface)
        .overlay(cardBorder)
    }

    // MARK: - Live MTPConflictDoctor Card

    @ViewBuilder
    private var conflictDoctorCard: some View {
        if let report = coordinator.conflictReport, report.hasConflicts {
            VStack(alignment: .leading, spacing: ExplorerTokens.spaceMD) {
                HStack(alignment: .top, spacing: ExplorerTokens.spaceSM) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.title3)
                        .foregroundStyle(ExplorerTokens.warning)

                    VStack(alignment: .leading, spacing: 2) {
                        Text("USB Interface Conflict Detected")
                            .font(.subheadline.weight(.semibold))
                            .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                        Text(report.summary)
                            .font(.caption)
                            .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    }

                    Spacer()

                    Button("Re-scan") {
                        Task { await coordinator.scanMTPConflicts() }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
                    .disabled(coordinator.isScanningMTPConflicts)
                }

                VStack(alignment: .leading, spacing: ExplorerTokens.spaceSM) {
                    ForEach(report.conflicts) { process in
                        conflictProcessRow(process)
                    }
                }

                Text("McManager never terminates processes automatically. Quit conflicting apps above or review and run any command yourself in Terminal.")
                    .font(.caption2)
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            }
            .padding(ExplorerTokens.spaceMD)
            .background(
                RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                    .fill(ExplorerTokens.warning.opacity(colorScheme == .dark ? 0.14 : 0.09))
            )
            .overlay(
                RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                    .strokeBorder(ExplorerTokens.warning.opacity(0.35), lineWidth: 1)
            )
        } else {
            HStack(spacing: ExplorerTokens.spaceSM) {
                Image(systemName: "checkmark.shield.fill")
                    .font(.callout)
                    .foregroundStyle(ExplorerTokens.success)
                VStack(alignment: .leading, spacing: 2) {
                    Text("MTP Conflict Doctor")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                    Text(coordinator.conflictReport?.summary ?? "Scanning macOS processes for USB conflicts…")
                        .font(.caption)
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                }
                Spacer()
                Button("Check") {
                    Task { await coordinator.scanMTPConflicts() }
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
                .disabled(coordinator.isScanningMTPConflicts)
            }
            .padding(ExplorerTokens.spaceMD)
            .background(
                RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                    .fill(ExplorerTokens.success.opacity(colorScheme == .dark ? 0.12 : 0.08))
            )
            .overlay(
                RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                    .strokeBorder(ExplorerTokens.success.opacity(0.28), lineWidth: 1)
            )
        }
    }

    private func conflictProcessRow(_ process: MTPConflictProcess) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline, spacing: ExplorerTokens.spaceSM) {
                Text(process.displayName)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                Text(process.processName)
                    .font(.caption2.monospaced())
                    .padding(.horizontal, 5)
                    .padding(.vertical, 1)
                    .background(ExplorerTokens.elevatedSurface(for: colorScheme))
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                Spacer()
            }

            Text(process.suggestedAction)
                .font(.caption2)
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))

            if let cmd = process.optInCommand {
                commandCopyPill(command: cmd.displayCommand, id: cmd.id, hint: "Opt-in Terminal release command")
            }
        }
        .padding(ExplorerTokens.spaceSM)
        .background(
            RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                .fill(ExplorerTokens.surface(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                .strokeBorder(ExplorerTokens.divider(for: colorScheme), lineWidth: 1)
        )
    }

    // MARK: - Connected Devices List

    private var devicesSection: some View {
        VStack(alignment: .leading, spacing: ExplorerTokens.spaceSM) {
            HStack {
                Text("Connected Devices")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                Text("\(coordinator.allConnectedDevices.count)")
                    .font(.caption2.weight(.semibold).monospacedDigit())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(ExplorerTokens.divider(for: colorScheme).opacity(0.7))
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    .clipShape(Capsule())
                Spacer()
            }

            if coordinator.allConnectedDevices.isEmpty {
                emptyDevicesCard
            } else {
                VStack(spacing: ExplorerTokens.spaceSM) {
                    ForEach(coordinator.allConnectedDevices) { device in
                        deviceCard(device)
                    }
                }
            }
        }
    }

    private var emptyDevicesCard: some View {
        VStack(spacing: ExplorerTokens.spaceSM) {
            Image(systemName: "cable.connector")
                .font(.system(size: 28))
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            Text("No Android or Camera Devices Found")
                .font(.callout.weight(.semibold))
                .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
            Text(emptyStateDescription)
                .font(.caption)
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
        }
        .padding(ExplorerTokens.spaceXL)
        .frame(maxWidth: .infinity)
        .background(cardSurface)
        .overlay(cardBorder)
    }

    private var emptyStateDescription: String {
        if !coordinator.isMTPHelperAvailable && !coordinator.isADBAvailable {
            return "Install the free go-mtpx / Kalam helper or Android Platform Tools (adb) below to browse devices natively."
        }
        if let err = coordinator.lastMTPError, err != .helperNotInstalled {
            return err.localizedDescription
        }
        if let err = coordinator.lastADBError, err != .helperNotInstalled {
            return err.localizedDescription
        }
        return "Plug in your device with a data-capable USB cable, unlock it, and choose File Transfer (MTP) — or connect over wireless ADB below."
    }

    private func deviceCard(_ device: MTPDeviceInfo) -> some View {
        let quirk = coordinator.quirks(for: device)
        let adbRecord = coordinator.adbRecord(for: device)
        let isADBBlocked = adbRecord.map { !$0.state.isReady } ?? false

        return VStack(alignment: .leading, spacing: ExplorerTokens.spaceSM) {
            HStack(alignment: .center, spacing: ExplorerTokens.spaceMD) {
                Image(systemName: deviceIconName(for: device))
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(modeTint(for: device.connectionMode))
                    .frame(width: 36, height: 36)
                    .background(modeTint(for: device.connectionMode).opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous))

                VStack(alignment: .leading, spacing: 3) {
                    HStack(spacing: 6) {
                        Text(device.displayName)
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                        modeBadge(for: device.connectionMode)
                        if let adbRecord, !adbRecord.state.isReady {
                            adbStateBadge(adbRecord.state)
                        }
                    }

                    HStack(spacing: 8) {
                        if device.vendorID != 0 || device.productID != 0 {
                            Text("VID:PID \(device.vendorProductKey)")
                                .font(.caption2.monospaced())
                                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                        }
                        Text(device.serialRedacted)
                            .font(.caption2.monospaced())
                            .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                        if device.storageTotalBytes > 0 {
                            Text("\(ExplorerFormatting.byteCount(device.storageFreeBytes)) free of \(ExplorerFormatting.byteCount(device.storageTotalBytes))")
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                        }
                    }
                }

                Spacer()

                HStack(spacing: 6) {
                    if device.connectionMode == .adbWiFi, let endpoint = parseHostPort(from: device.id) {
                        Button("Disconnect") {
                            Task {
                                _ = await coordinator.disconnectWirelessADB(host: endpoint.host, port: endpoint.port)
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                    }

                    Button("Browse") {
                        let url = coordinator.browseURL(for: device)
                        dismiss()
                        onBrowseDevice(url)
                    }
                    .buttonStyle(.borderedProminent)
                    .tint(accent)
                    .controlSize(.small)
                    .disabled(isADBBlocked)
                }
            }

            if device.storageTotalBytes > 0 {
                let fraction = min(1.0, max(0.0, Double(device.storageUsedBytes) / Double(device.storageTotalBytes)))
                ProgressView(value: fraction)
                    .progressViewStyle(.linear)
                    .tint(fraction > 0.9 ? ExplorerTokens.danger : accent)
            }

            if device.needsUnlockOrFileTransferPrompt {
                HStack(spacing: 6) {
                    Image(systemName: "lock.open.fill")
                        .font(.caption2)
                        .foregroundStyle(ExplorerTokens.warning)
                    Text(
                        device.connectionMode == .mtp
                            ? "Unlock device and select File Transfer (MTP) from the USB notification."
                            : "Approve the USB Debugging authorization prompt on your Android device."
                    )
                    .font(.caption2)
                    .foregroundStyle(ExplorerTokens.warning)
                }
            }

            if let quirk {
                quirkProfileBox(quirk)
            }
        }
        .padding(ExplorerTokens.spaceMD)
        .background(cardSurface)
        .overlay(cardBorder)
    }

    private func quirkProfileBox(_ quirk: MTPDeviceQuirkProfile) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack(spacing: 6) {
                Label("Quirk Profile (\(quirk.id))", systemImage: "info.circle.fill")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(accent)
                Spacer()
                if quirk.requiresShortTimeout {
                    quirkChip("Short Timeout")
                }
                if quirk.skipPartialRead {
                    quirkChip("Whole-File Stream")
                }
                if quirk.preferADBFallback {
                    quirkChip("Prefer ADB", tint: ExplorerTokens.purple)
                }
                if quirk.screenLockDropsSession {
                    quirkChip("Keep Awake", tint: ExplorerTokens.warning)
                }
            }

            if !quirk.notes.isEmpty {
                Text(quirk.notes)
                    .font(.caption2)
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            }
        }
        .padding(ExplorerTokens.spaceSM)
        .background(
            RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                .fill(ExplorerTokens.accentSoft(for: accent, colorScheme: colorScheme).opacity(0.65))
        )
    }

    private func quirkChip(_ label: String, tint: Color? = nil) -> some View {
        let color = tint ?? ExplorerTokens.textSecondary(for: colorScheme)
        return Text(label)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(color.opacity(0.14))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }

    // MARK: - $0 ADB Wired / Wireless Section

    private var adbModeSection: some View {
        VStack(alignment: .leading, spacing: ExplorerTokens.spaceMD) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text("$0 ADB Mode (Wired & Wireless)")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                    Text("Optional fast alternative to buggy OEM MTP stacks — no paid drivers required.")
                        .font(.caption)
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                }
                Spacer()
                Toggle("Wireless ADB", isOn: $coordinator.adbWirelessEnabled)
                    .toggleStyle(.switch)
                    .labelsHidden()
                    .accessibilityLabel("Enable Wireless ADB")
            }

            Picker("Transport Mode", selection: $coordinator.preferredConnectionMode) {
                Text("MTP (USB)").tag(MTPConnectionMode.mtp)
                Text("ADB (USB)").tag(MTPConnectionMode.adbUSB)
                Text("ADB (Wi-Fi)").tag(MTPConnectionMode.adbWiFi)
            }
            .pickerStyle(.segmented)
            .onChange(of: coordinator.preferredConnectionMode) { _, newValue in
                coordinator.adbWirelessEnabled = (newValue == .adbWiFi)
            }
            .onChange(of: coordinator.adbWirelessEnabled) { _, enabled in
                if enabled {
                    coordinator.preferredConnectionMode = .adbWiFi
                } else if coordinator.preferredConnectionMode == .adbWiFi {
                    coordinator.preferredConnectionMode = .mtp
                }
            }

            if coordinator.adbWirelessEnabled {
                VStack(alignment: .leading, spacing: ExplorerTokens.spaceSM) {
                    HStack(spacing: ExplorerTokens.spaceSM) {
                        TextField("Phone IP (e.g. 192.168.1.42)", text: $wirelessHost)
                            .textFieldStyle(.roundedBorder)
                            .font(.callout.monospaced())

                        TextField("Port", text: $wirelessPortText)
                            .textFieldStyle(.roundedBorder)
                            .font(.callout.monospaced())
                            .frame(width: 78)

                        Button("Connect") {
                            let port = Int(wirelessPortText.trimmingCharacters(in: .whitespacesAndNewlines)) ?? 5555
                            Task {
                                _ = await coordinator.connectWirelessADB(host: wirelessHost, port: port)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(accent)
                        .controlSize(.small)
                        .disabled(
                            wirelessHost.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                                || coordinator.isConnectingWirelessADB
                                || !coordinator.isADBAvailable
                        )
                    }

                    Text("On Android 11+, enable Developer Options → Wireless debugging, pair once via `adb pair`, then enter the IP & port shown on your phone.")
                        .font(.caption2)
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))

                    if let adbErr = coordinator.lastADBError {
                        Text(adbErr.localizedDescription)
                            .font(.caption2)
                            .foregroundStyle(ExplorerTokens.danger)
                    }
                }
            }
        }
        .padding(ExplorerTokens.spaceMD)
        .background(cardSurface)
        .overlay(cardBorder)
    }

    // MARK: - USB Troubleshooting Checklist

    private var troubleshootingChecklistCard: some View {
        VStack(alignment: .leading, spacing: ExplorerTokens.spaceSM) {
            Label("USB Connection Checklist", systemImage: "checklist")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))

            checklistRow(
                step: "1",
                title: "Unlock the screen",
                detail: "Wake and unlock your phone or tablet, and keep it awake during > 4 GB video copies."
            )
            checklistRow(
                step: "2",
                title: "Select File Transfer (MTP)",
                detail: "Swipe down the notification shade, tap the USB notification, and choose File Transfer instead of Charging only."
            )
            checklistRow(
                step: "3",
                title: "Use a data-capable USB cable",
                detail: "Many bundled power cables lack data wires. Plug directly into your Mac instead of an unpowered hub."
            )

            if let activeError = coordinator.lastMTPError ?? coordinator.lastADBError {
                Divider()
                    .padding(.vertical, 2)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Guidance for Current Issue")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ExplorerTokens.warning)
                    ForEach(Array(coordinator.mtpTroubleshootingSteps(for: activeError).enumerated()), id: \.offset) { _, line in
                        HStack(alignment: .top, spacing: 6) {
                            Text("•")
                                .foregroundStyle(ExplorerTokens.warning)
                            Text(line)
                                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                        }
                        .font(.caption2)
                    }
                }
            }
        }
        .padding(ExplorerTokens.spaceMD)
        .background(cardSurface)
        .overlay(cardBorder)
    }

    private func checklistRow(step: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: ExplorerTokens.spaceSM) {
            Text(step)
                .font(.caption2.weight(.bold).monospacedDigit())
                .foregroundStyle(accent)
                .frame(width: 20, height: 20)
                .background(ExplorerTokens.accentSoft(for: accent, colorScheme: colorScheme))
                .clipShape(Circle())

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                Text(detail)
                    .font(.caption2)
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            }
        }
    }

    // MARK: - Helper Installation Card (go-mtpx / adb)

    private var helperInstallationCard: some View {
        VStack(alignment: .leading, spacing: ExplorerTokens.spaceSM) {
            HStack {
                Label("Open-Source Helpers ($0)", systemImage: "terminal")
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                Spacer()
                Button(showHelperDetails ? "Hide Details" : "Install Guide") {
                    withAnimation(.easeInOut(duration: ExplorerTokens.crispTransitionDuration)) {
                        showHelperDetails.toggle()
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            HStack(spacing: ExplorerTokens.spaceMD) {
                helperStatusBadge(name: "go-mtpx / Kalam", installed: coordinator.isMTPHelperAvailable)
                helperStatusBadge(name: "adb (Platform Tools)", installed: coordinator.isADBAvailable)
                Spacer()
            }

            if showHelperDetails || !coordinator.isMTPHelperAvailable || !coordinator.isADBAvailable {
                VStack(alignment: .leading, spacing: ExplorerTokens.spaceSM) {
                    Text(coordinator.mtpHelperInstallInstructions)
                        .font(.caption2)
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))

                    commandCopyPill(
                        command: "brew install android-platform-tools",
                        id: "brew-adb",
                        hint: "Optional $0 ADB installer (Homebrew)"
                    )
                    commandCopyPill(
                        command: "ls -l /opt/homebrew/bin/go-mtpx",
                        id: "check-mtpx",
                        hint: "Expected go-mtpx / Kalam helper path"
                    )
                }
                .padding(.top, 2)
            }
        }
        .padding(ExplorerTokens.spaceMD)
        .background(cardSurface)
        .overlay(cardBorder)
    }

    private func helperStatusBadge(name: String, installed: Bool) -> some View {
        HStack(spacing: 5) {
            Circle()
                .fill(installed ? ExplorerTokens.success : ExplorerTokens.warning)
                .frame(width: 7, height: 7)
            Text(name)
                .font(.caption2.weight(.medium))
                .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
            Text(installed ? "Ready" : "Missing")
                .font(.caption2)
                .foregroundStyle(installed ? ExplorerTokens.success : ExplorerTokens.warning)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .background(
            Capsule()
                .fill((installed ? ExplorerTokens.success : ExplorerTokens.warning).opacity(0.12))
        )
    }

    // MARK: - Shared UI Helpers

    private func modeBadge(for mode: MTPConnectionMode) -> some View {
        let label: String
        switch mode {
        case .mtp: label = "MTP"
        case .adbUSB: label = "ADB USB"
        case .adbWiFi: label = "ADB Wi-Fi"
        }
        let tint = modeTint(for: mode)
        return Text(label)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tint.opacity(0.16))
            .foregroundStyle(tint)
            .clipShape(Capsule())
    }

    private func adbStateBadge(_ state: ADBDeviceState) -> some View {
        let label: String
        let tint: Color
        switch state {
        case .device:
            label = "Ready"
            tint = ExplorerTokens.success
        case .unauthorized:
            label = "Unauthorized"
            tint = ExplorerTokens.warning
        case .offline:
            label = "Offline"
            tint = ExplorerTokens.danger
        case .noPermissions:
            label = "No Permissions"
            tint = ExplorerTokens.danger
        case .recovery:
            label = "Recovery"
            tint = ExplorerTokens.purple
        case .sideload:
            label = "Sideload"
            tint = ExplorerTokens.purple
        case .unknown(let raw):
            label = raw.capitalized
            tint = ExplorerTokens.textSecondary(for: colorScheme)
        }
        return Text(label)
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(tint.opacity(0.16))
            .foregroundStyle(tint)
            .clipShape(Capsule())
    }

    private func commandCopyPill(command: String, id: String, hint: String) -> some View {
        HStack(spacing: ExplorerTokens.spaceSM) {
            VStack(alignment: .leading, spacing: 1) {
                Text(hint)
                    .font(.system(size: 10))
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                Text(command)
                    .font(.caption.monospaced())
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                    .textSelection(.enabled)
            }
            Spacer()
            Button {
                copyToClipboard(command, id: id)
            } label: {
                Label(copiedCommandID == id ? "Copied" : "Copy", systemImage: copiedCommandID == id ? "checkmark" : "doc.on.doc")
                    .font(.caption2.weight(.semibold))
            }
            .buttonStyle(.bordered)
            .controlSize(.mini)
        }
        .padding(.horizontal, ExplorerTokens.spaceSM)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                .fill(ExplorerTokens.elevatedSurface(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                .strokeBorder(ExplorerTokens.divider(for: colorScheme), lineWidth: 1)
        )
    }

    private func modeTint(for mode: MTPConnectionMode) -> Color {
        switch mode {
        case .mtp: return accent
        case .adbUSB: return ExplorerTokens.success
        case .adbWiFi: return ExplorerTokens.purple
        }
    }

    private func deviceIconName(for device: MTPDeviceInfo) -> String {
        switch device.connectionMode {
        case .mtp:
            return device.vendorID == 0x054C ? "camera.fill" : "smartphone"
        case .adbUSB:
            return "cable.connector"
        case .adbWiFi:
            return "wifi"
        }
    }

    private var cardSurface: some View {
        RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
            .fill(ExplorerTokens.surface(for: colorScheme))
    }

    private var cardBorder: some View {
        RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
            .strokeBorder(ExplorerTokens.divider(for: colorScheme), lineWidth: 1)
    }

    private func parseHostPort(from deviceID: String) -> (host: String, port: Int)? {
        guard let colon = deviceID.lastIndex(of: ":") else { return nil }
        let host = String(deviceID[..<colon])
        let portString = String(deviceID[deviceID.index(after: colon)...])
        guard !host.isEmpty, let port = Int(portString), (1...65535).contains(port) else {
            return nil
        }
        return (host, port)
    }

    private func copyToClipboard(_ text: String, id: String) {
        #if os(macOS)
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        #elseif os(iOS)
        UIPasteboard.general.string = text
        #endif
        copiedCommandID = id
        Task {
            try? await Task.sleep(nanoseconds: 1_800_000_000)
            if copiedCommandID == id {
                copiedCommandID = nil
            }
        }
    }
}
#endif
