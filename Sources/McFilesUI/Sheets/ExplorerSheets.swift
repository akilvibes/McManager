// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import McFilesCore
import McFilesDiagnostics
import McFilesRemote
import McFilesTransfers
import SwiftUI

// MARK: - 1. Drive Doctor Sheet
public struct DriveDoctorSheet: View {
    @Bindable var store: ExplorerStore
    @Environment(\.dismiss) private var dismiss
    @State private var showFastStartupSteps = false
    @State private var exportedReportText: String?

    public init(store: ExplorerStore) {
        self.store = store
    }

    private var report: DiagnosticReport? {
        store.activeDiagnosticReport ?? store.activeVolume.map { store.hardwareDiagnostics.evaluateVolume($0) }
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                if let report {
                    VStack(alignment: .leading, spacing: 16) {
                        headerCard(report)

                        if report.doNotInitializeWarning {
                            doNotInitializeBanner
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text("What We Found")
                                .font(.subheadline.weight(.semibold))
                            Text(report.explanation)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }

                        liveHardwareTelemetrySection(report.volume)

                        if !report.recommendedActions.isEmpty {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Safe Next Steps")
                                    .font(.subheadline.weight(.semibold))
                                ForEach(report.recommendedActions) { action in
                                    actionCard(action, volume: report.volume)
                                }
                            }
                        }

                        if showFastStartupSteps || report.volume.mountAccess == .readOnlyHibernated || report.volume.mountAccess == .readOnlyDirty {
                            windowsFastStartupGuide
                        }

                        if let exportedReportText {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Anonymized Diagnostic Report")
                                    .font(.subheadline.weight(.semibold))
                                Text(exportedReportText)
                                    .font(.caption.monospaced())
                                    .textSelection(.enabled)
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(Color.primary.opacity(0.04))
                                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            }
                        }
                    }
                    .padding(20)
                } else {
                    Text("No volume selected for inspection.")
                        .foregroundStyle(.secondary)
                        .padding(40)
                }
            }
            .navigationTitle("Drive Doctor")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Refresh Probes") {
                        Task {
                            _ = await store.hardwareDiagnostics.refreshDiskInventory()
                            _ = await store.hardwareDiagnostics.probeUSBLinks()
                            _ = store.hardwareDiagnostics.detectNTFSDrivers()
                        }
                    }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task {
                _ = await store.hardwareDiagnostics.refreshDiskInventory()
                _ = await store.hardwareDiagnostics.probeUSBLinks()
                _ = store.hardwareDiagnostics.detectNTFSDrivers()
            }
        }
        .frame(minWidth: 500, minHeight: 460)
    }

    @ViewBuilder
    private func liveHardwareTelemetrySection(_ volume: VolumeInfo) -> some View {
        let diag = store.hardwareDiagnostics
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("Read-Only Hardware & Driver Telemetry")
                    .font(.subheadline.weight(.semibold))
                Spacer()
                Button("Export Report") {
                    let bundle = diag.exportAnonymizedReport(
                        for: volume,
                        usbHealth: diag.usbLinks.first,
                        exfatResult: diag.lastExFATCheck
                    )
                    exportedReportText = bundle.markdown
                }
                .buttonStyle(.bordered)
                .controlSize(.mini)
            }

            if let ntfs = diag.ntfsDriverStatus {
                Text("NTFS Drivers: \(ntfs.summary)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if volume.filesystemType == .ntfs && volume.mountAccess == .readOnlyNativeNTFS {
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Enable $0 NTFS Read/Write:")
                            .font(.caption.weight(.semibold))
                        if ntfs.ntfs3gPath != nil || !ntfs.ntfsProgsAvailable.isEmpty {
                            Text("✓ `ntfs-3g / ntfsprogs` detected — McFiles can create folders/files/rename via isolated DirectNTFSProvider.")
                                .font(.caption2)
                                .foregroundStyle(.green)
                        } else {
                            Text("Option A (Native Finder + McFiles RW): Install free **NTFSTool** from the Mac App Store (macOS 15.6+ FSKit).")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                            Text("Option B (Terminal / McFiles Direct RW): `brew install ntfs-3g`")
                                .font(.caption2.monospaced())
                                .textSelection(.enabled)
                        }
                    }
                    .padding(.top, 4)
                }
            }
            if !diag.usbLinks.isEmpty, let link = diag.usbLinks.first {
                Text("USB Link: \(link.summary)")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let exfat = diag.lastExFATCheck {
                Text("exFAT Dry-Run (`fsck_exfat -n`): \(exfat.summary)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.secondary)
            } else if let bsdID = volume.bsdIdentifier, volume.filesystemType == .exFAT {
                Button("Run Read-Only exFAT Dry-Run (`-n`)") {
                    Task {
                        _ = await diag.runExFATDryRun(bsdID: bsdID)
                    }
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.primary.opacity(0.04))
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
    }

    private func headerCard(_ report: DiagnosticReport) -> some View {
        HStack(spacing: 14) {
            Image(systemName: severityIcon(report.severity))
                .font(.system(size: 34))
                .foregroundStyle(severityColor(report.severity))
            VStack(alignment: .leading, spacing: 4) {
                Text(report.headline)
                    .font(.title3.weight(.semibold))
                HStack(spacing: 6) {
                    Text(report.volume.name)
                        .font(.caption.weight(.medium))
                    Text("·")
                    FilesystemBadge(
                        label: ExplorerFormatting.volumeBadgeLabel(for: report.volume),
                        tone: ExplorerFormatting.badgeTone(for: report.volume)
                    )
                    if let bus = report.volume.busDescription {
                        Text("· \(bus)")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Spacer()
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(severityColor(report.severity).opacity(0.1))
        )
    }

    private var doNotInitializeBanner: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "hand.raised.fill")
                .font(.title3)
                .foregroundStyle(.white)
            VStack(alignment: .leading, spacing: 4) {
                Text("DO NOT CLICK INITIALIZE OR ERASE")
                    .font(.callout.weight(.bold))
                    .foregroundStyle(.white)
                Text("macOS may say this disk is unreadable. Initializing erases your partition map and destroys your files. Inspect safely first.")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.92))
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.red)
        )
    }

    private func actionCard(_ action: DiagnosticAction, volume: VolumeInfo) -> some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(action.title)
                        .font(.callout.weight(.semibold))
                    if action.isDestructive {
                        Text("Wizard")
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Color.orange.opacity(0.2))
                            .foregroundStyle(.orange)
                            .clipShape(Capsule())
                    }
                }
                Text(action.detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button(action.isDestructive ? "Open" : "Run") {
                handleAction(action, volume: volume)
            }
            .buttonStyle(.borderedProminent)
            .tint(action.isDestructive ? .orange : .accentColor)
            .controlSize(.small)
        }
        .padding(12)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }

    private var windowsFastStartupGuide: some View {
        VStack(alignment: .leading, spacing: 8) {
            Label("Fix NTFS Dirty / Hibernated Flag on Windows (3 Steps)", systemImage: "laptopcomputer")
                .font(.subheadline.weight(.semibold))
            Text("1. Plug the drive into Windows and open Command Prompt (Admin).")
            Text("2. Run `chkdsk X: /f` (replace X with your drive letter) and `powercfg /h off` to disable Fast Startup.")
            Text("3. Use **Safely Remove Hardware** before unplugging and reconnecting to your Mac.")
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .fill(Color.orange.opacity(0.09))
        )
    }

    private func handleAction(_ action: DiagnosticAction, volume: VolumeInfo) {
        switch action.kind {
        case .openCopyOffConvertWizard:
            dismiss()
            store.showConvertWizard = true
        case .showWindowsFastStartupGuide:
            withAnimation { showFastStartupSteps = true }
        case .mountReadOnlyAndRescue:
            if let url = volume.mountURL {
                store.navigate(to: url)
            }
            dismiss()
            store.showToast("Opened \(volume.name) in safe Read-Only mode")
        default:
            store.showToast("\(action.title) queued — see Drive Doctor report")
        }
    }

    private func severityIcon(_ severity: DiagnosticSeverity) -> String {
        switch severity {
        case .healthy: return "checkmark.shield.fill"
        case .warning: return "exclamationmark.triangle.fill"
        case .critical: return "xmark.octagon.fill"
        case .unsupported: return "lock.shield.fill"
        }
    }

    private func severityColor(_ severity: DiagnosticSeverity) -> Color {
        switch severity {
        case .healthy: return .green
        case .warning: return .orange
        case .critical: return .red
        case .unsupported: return .purple
        }
    }
}

// MARK: - 2. Copy-Off & Convert Wizard (4-Step Safety Flow)
public struct CopyOffConvertWizardSheet: View {
    @Bindable var store: ExplorerStore
    @Environment(\.dismiss) private var dismiss

    @State private var step = 1
    @State private var backupConfirmed = false
    @State private var checksumVerified = false
    @State private var typedVolumeName = ""
    @State private var selectedTargetFormat: FilesystemType = .exFAT

    public init(store: ExplorerStore) {
        self.store = store
    }

    private var targetVolumeName: String {
        store.activeDiagnosticReport?.volume.name ?? store.activeVolume?.name ?? "ExternalDrive"
    }

    public var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 8) {
                    ForEach(1...4, id: \.self) { index in
                        Capsule()
                            .fill(index <= step ? Color.accentColor : Color.primary.opacity(0.12))
                            .frame(height: 5)
                    }
                }

                Text("Step \(step) of 4 · \(stepTitle)")
                    .font(.headline)

                stepBody
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

                Divider()

                HStack {
                    Button("Back") {
                        if step > 1 { step -= 1 }
                    }
                    .disabled(step == 1)

                    Spacer()

                    Button("Cancel") { dismiss() }
                        .buttonStyle(.bordered)

                    if step < 4 {
                        Button("Continue") { step += 1 }
                            .buttonStyle(.borderedProminent)
                            .disabled(!canAdvance)
                    } else {
                        Button("Finish Plan") {
                            if let vol = store.activeDiagnosticReport?.volume ?? store.activeVolume {
                                let rec = store.hardwareDiagnostics.recommendFormat(
                                    usesMac: true,
                                    usesWindows: true,
                                    usesMobile: false,
                                    maxFileOver4GB: true
                                )
                                let plan = store.hardwareDiagnostics.buildConvertPlan(
                                    volume: vol,
                                    backupURL: ExplorerFormatting.defaultHomeURL(),
                                    targetFormat: selectedTargetFormat,
                                    freeBytes: vol.freeBytes,
                                    destinationVolumeName: targetVolumeName
                                )
                                store.showToast("Plan ready (\(plan.steps.count) steps, recommended: \(rec.recommended.rawValue))")
                            } else {
                                store.showToast("Conversion plan ready for \(targetVolumeName) → \(selectedTargetFormat.rawValue)")
                            }
                            dismiss()
                        }
                        .buttonStyle(.borderedProminent)
                    }
                }
            }
            .padding(20)
            .navigationTitle("Copy-Off & Convert Wizard")
        }
        .frame(minWidth: 480, minHeight: 380)
    }

    private var stepTitle: String {
        switch step {
        case 1: return "Back Up Existing Files"
        case 2: return "Verify Backup Integrity"
        case 3: return "Confirm Drive Name"
        default: return "Choose Target Format"
        }
    }

    private var canAdvance: Bool {
        switch step {
        case 1: return backupConfirmed
        case 2: return checksumVerified
        case 3: return typedVolumeName.trimmingCharacters(in: .whitespacesAndNewlines) == targetVolumeName
        default: return true
        }
    }

    @ViewBuilder
    private var stepBody: some View {
        switch step {
        case 1:
            VStack(alignment: .leading, spacing: 12) {
                Text("Never format an NTFS or dirty drive until every file you need is safely copied elsewhere.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Toggle("I have backed up all important files from \"\(targetVolumeName)\" to another drive or folder.", isOn: $backupConfirmed)
            }
        case 2:
            VStack(alignment: .leading, spacing: 12) {
                Text("McFiles recommends verifying file counts and SHA-256 checksums before clearing the source drive.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Toggle("I have verified my backup is readable and complete.", isOn: $checksumVerified)
            }
        case 3:
            VStack(alignment: .leading, spacing: 12) {
                Text("To prevent accidental erasure of the wrong drive, type the exact volume name:")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Text(targetVolumeName)
                    .font(.callout.monospaced().weight(.semibold))
                    .padding(6)
                    .background(Color.orange.opacity(0.14))
                    .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                TextField("Type \(targetVolumeName) to confirm", text: $typedVolumeName)
                    .textFieldStyle(.roundedBorder)
            }
        default:
            VStack(alignment: .leading, spacing: 12) {
                Text("Recommended format advisor:")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Picker("Target Filesystem", selection: $selectedTargetFormat) {
                    Text("exFAT — Best for Mac + Windows + iPhone").tag(FilesystemType.exFAT)
                    Text("APFS — Best for Mac only (fastest, snapshots)").tag(FilesystemType.apfs)
                    Text("FAT32 — Legacy devices (4 GB max file size)").tag(FilesystemType.fat32)
                }
                .explorerChoicePickerStyle()
                Text(formatAdvice)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(10)
                    .background(Color.primary.opacity(0.04))
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
            }
        }
    }

    private var formatAdvice: String {
        switch selectedTargetFormat {
        case .exFAT:
            return "Read & write natively on macOS, Windows, iPhone, iPad, and cameras with no 4 GB file limit. Keep Metadata Hygiene enabled."
        case .apfs:
            return "Ideal for Time Machine and Mac-only SSDs. Windows and older Linux systems cannot read APFS natively."
        default:
            return "Wide compatibility with older TVs/consoles, but refuses any single file larger than 4 GB."
        }
    }
}

// MARK: - 3. Command Palette Sheet (`⌘⇧P` / `⌘K`)
public struct CommandPaletteSheet: View {
    @Bindable var store: ExplorerStore
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @FocusState private var searchFocused: Bool

    public init(store: ExplorerStore) {
        self.store = store
    }

    private struct PaletteAction: Identifiable {
        let id: String
        let title: String
        let shortcut: String
        let systemImage: String
        let run: () -> Void
    }

    private var actions: [PaletteAction] {
        [
            PaletteAction(id: "go-home", title: "Go to Home Dashboard", shortcut: "⌘⇧H", systemImage: "house") {
                store.navigateHome()
            },
            PaletteAction(id: "new-folder", title: "New Folder", shortcut: "⌘⇧N", systemImage: "folder.badge.plus") {
                store.showNewFolderDialog = true
            },
            PaletteAction(id: "new-tab", title: "New Tab", shortcut: "⌘T", systemImage: "plus.square.on.square") {
                store.newTab()
            },
            PaletteAction(id: "reopen-tab", title: "Reopen Closed Tab", shortcut: "⌘⇧T", systemImage: "arrow.uturn.backward.square") {
                store.reopenClosedTab()
            },
            PaletteAction(id: "dual-pane", title: "Toggle Dual Pane", shortcut: "⌘⇧D", systemImage: "rectangle.split.2x1") {
                store.toggleDualPane()
            },
            PaletteAction(id: "preview", title: "Toggle Preview Pane", shortcut: "⌥⌘P", systemImage: "sidebar.right") {
                store.showPreviewPane.toggle()
            },
            PaletteAction(id: "hidden", title: store.showHiddenFiles ? "Hide Hidden Files" : "Show Hidden Files", shortcut: "⌘⇧.", systemImage: "eye") {
                store.showHiddenFiles.toggle()
            },
            PaletteAction(id: "omnibar", title: "Focus Address Bar (Omnibar)", shortcut: "⌘L", systemImage: "text.cursor") {
                store.requestOmnibarEdit()
            },
            PaletteAction(id: "refresh", title: "Refresh Folder", shortcut: "⌘R", systemImage: "arrow.clockwise") {
                store.refresh()
            },
            PaletteAction(id: "doctor", title: "Open Drive Doctor", shortcut: "", systemImage: "stethoscope") {
                store.openDriveDoctor()
            },
            PaletteAction(id: "duplicates", title: "Find Duplicate Files…", shortcut: "", systemImage: "square.on.square.dashed") {
                store.showDuplicateFinder = true
            },
            PaletteAction(id: "storage-usage", title: "Storage Usage Breakdown…", shortcut: "", systemImage: "chart.pie") {
                store.showStorageUsage = true
            },
            PaletteAction(id: "batch-rename", title: "Batch Rename Selected…", shortcut: "", systemImage: "text.badge.plus") {
                store.showBatchRename = true
            },
            PaletteAction(id: "undo", title: "Undo Last Action", shortcut: store.shortcutStore.effectiveShortcut(for: .undo) ?? "⌘Z", systemImage: "arrow.uturn.backward") {
                store.undoLastOperation()
            },
            PaletteAction(id: "redo", title: "Redo Last Action", shortcut: store.shortcutStore.effectiveShortcut(for: .redo) ?? "⌘⇧Z", systemImage: "arrow.uturn.forward") {
                store.redoLastOperation()
            },
            PaletteAction(id: "extract-zip", title: "Extract ZIP Archive Here…", shortcut: "", systemImage: "archivebox.fill") {
                store.extractSelectedArchive()
            },
            PaletteAction(id: "mtp-devices", title: "USB / MTP Devices (Android & Camera)…", shortcut: "⌘⇧M", systemImage: "cable.connector") {
                store.openMTPDevices()
            },
            PaletteAction(id: "transfers", title: "Open Transfer Queue", shortcut: "", systemImage: "arrow.left.arrow.right.circle") {
                store.showTransferQueue = true
            },
            PaletteAction(id: "companion", title: "Share to iPhone (Companion Bridge)", shortcut: "", systemImage: "iphone.radiowaves.left.and.right") {
                store.showCompanionPairing = true
            },
            PaletteAction(id: "remote", title: "Connect Remote Server (SMB/SFTP/WebDAV)", shortcut: "", systemImage: "server.rack") {
                store.showRemoteConnect = true
            },
            PaletteAction(id: "properties", title: "Properties / Get Info", shortcut: store.shortcutStore.effectiveShortcut(for: .properties) ?? "⌘I", systemImage: "info.circle") {
                store.showProperties = true
            },
            PaletteAction(id: "shortcuts", title: "Customize Keyboard Shortcuts…", shortcut: "", systemImage: "keyboard") {
                store.showShortcutEditor = true
            },
            PaletteAction(id: "settings", title: "Settings…", shortcut: store.shortcutStore.effectiveShortcut(for: .settings) ?? "⌘,", systemImage: "gearshape") {
                store.showSettings = true
            }
        ]
    }

    private var filteredActions: [PaletteAction] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return actions }
        let registryMatches = Set(store.backend.searchCommands(q).map(\.title))
        return actions.filter {
            $0.title.localizedCaseInsensitiveContains(q) || registryMatches.contains($0.title)
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "command")
                    .foregroundStyle(.secondary)
                TextField("Type a command…", text: $query)
                    .textFieldStyle(.plain)
                    .font(.title3)
                    .focused($searchFocused)
                    .onSubmit {
                        if let first = filteredActions.first {
                            dismiss()
                            first.run()
                        }
                    }
                Button("Esc") { dismiss() }
                    .buttonStyle(.bordered)
                    .controlSize(.mini)
            }
            .padding(14)

            Divider()

            List(filteredActions) { action in
                Button {
                    dismiss()
                    action.run()
                } label: {
                    HStack(spacing: 10) {
                        Image(systemName: action.systemImage)
                            .foregroundStyle(Color.accentColor)
                            .frame(width: 22)
                        Text(action.title)
                        Spacer()
                        if !action.shortcut.isEmpty {
                            Text(action.shortcut)
                                .font(.caption.monospaced())
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.vertical, 2)
                }
                .buttonStyle(.plain)
            }
            .listStyle(.plain)
        }
        .frame(minWidth: 440, minHeight: 340)
        .onAppear { searchFocused = true }
    }
}

// MARK: - 4. Transfer Queue Sheet
public struct TransferQueueSheet: View {
    @Bindable var store: ExplorerStore
    @Environment(\.dismiss) private var dismiss

    public init(store: ExplorerStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            Group {
                if store.transferJobs.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "arrow.left.arrow.right.circle")
                            .font(.system(size: 38))
                            .foregroundStyle(.tertiary)
                        Text("No Active Transfers")
                            .font(.headline)
                        Text("Copy, cut, or move files to see live speed, pause/resume controls, and hygiene status here.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .frame(maxWidth: 320)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .padding()
                } else {
                    List(store.transferJobs) { job in
                        VStack(alignment: .leading, spacing: 6) {
                            HStack {
                                Text(job.title)
                                    .font(.callout.weight(.semibold))
                                Spacer()
                                Text(job.state.rawValue.capitalized)
                                    .font(.caption2.weight(.semibold))
                                    .foregroundStyle(stateColor(job.state))
                            }
                            ProgressView(value: job.fractionCompleted)
                                .progressViewStyle(.linear)
                            HStack {
                                Text("\(job.itemsCompleted)/\(job.itemsTotal) items · \(ExplorerFormatting.byteCount(job.bytesCompleted)) / \(ExplorerFormatting.byteCount(job.bytesTotal))")
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Spacer()
                                if job.state == .running {
                                    Text(ExplorerFormatting.speed(job.speedBytesPerSecond))
                                        .font(.caption2.monospacedDigit())
                                        .foregroundStyle(.secondary)
                                    Button("Pause") { store.pauseTransfer(id: job.id) }
                                        .controlSize(.mini)
                                    Button("Cancel") { store.cancelTransfer(id: job.id) }
                                        .controlSize(.mini)
                                } else if job.state == .paused {
                                    Button("Resume") { store.resumeTransfer(id: job.id) }
                                        .controlSize(.mini)
                                    Button("Cancel") { store.cancelTransfer(id: job.id) }
                                        .controlSize(.mini)
                                }
                            }
                            if let error = job.errorMessage {
                                Text(error)
                                    .font(.caption2)
                                    .foregroundStyle(.red)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
            }
            .navigationTitle("Transfers")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Clear Finished") {
                        store.clearFinishedTransfers()
                    }
                    .disabled(store.transferJobs.allSatisfy { $0.state == .running || $0.state == .paused || $0.state == .queued })
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .frame(minWidth: 460, minHeight: 340)
    }

    private func stateColor(_ state: TransferState) -> Color {
        switch state {
        case .running, .verifying: return .accentColor
        case .paused: return .orange
        case .completed: return .green
        case .failed: return .red
        default: return .secondary
        }
    }
}

// MARK: - 5. Batch Rename Sheet (Live Preview)
public struct BatchRenameSheet: View {
    @Bindable var store: ExplorerStore
    @Environment(\.dismiss) private var dismiss

    @State private var findText = ""
    @State private var replaceText = ""
    @State private var prefix = ""
    @State private var suffix = ""
    @State private var addCounter = false
    @State private var startNumber = 1

    public init(store: ExplorerStore) {
        self.store = store
    }

    private var previewPairs: [(item: FileItem, newName: String)] {
        let selected = store.selectedItems
        let rule = BatchRenameRule(
            findText: findText,
            replaceText: replaceText,
            prefix: prefix,
            suffix: suffix,
            numbering: addCounter ? NumberingSequence(start: startNumber, padWidth: 2) : nil
        )
        let previews = store.backend.previewBatchRename(
            urls: selected.map(\.url),
            rule: rule,
            existingNames: Set(store.currentPane.items.map(\.name))
        )
        return zip(selected, previews).map { ($0, $1.proposedName) }
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 12) {
                Form {
                    Section("Pattern") {
                        TextField("Find", text: $findText)
                        TextField("Replace with", text: $replaceText)
                        TextField("Prefix", text: $prefix)
                        TextField("Suffix", text: $suffix)
                        Toggle("Append sequential number (-01, -02…)", isOn: $addCounter)
                        if addCounter {
                            Stepper("Start at \(startNumber)", value: $startNumber, in: 0...999)
                        }
                    }

                    Section("Live Preview (\(previewPairs.count) items)") {
                        ForEach(previewPairs, id: \.item.id) { pair in
                            HStack(spacing: 8) {
                                Text(pair.item.name)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(1)
                                Image(systemName: "arrow.right")
                                    .font(.caption2)
                                    .foregroundStyle(.tertiary)
                                Text(pair.newName)
                                    .fontWeight(pair.item.name != pair.newName ? .semibold : .regular)
                                    .foregroundStyle(pair.item.name != pair.newName ? Color.accentColor : .primary)
                                    .lineLimit(1)
                            }
                            .font(.caption.monospaced())
                        }
                    }
                }
                .formStyle(.grouped)
            }
            .navigationTitle("Batch Rename")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Rename All") {
                        let pairs = previewPairs.map { (source: $0.item.url, newName: $0.newName) }
                        store.batchRename(pairs)
                        dismiss()
                    }
                    .disabled(previewPairs.isEmpty)
                }
            }
        }
        .frame(minWidth: 460, minHeight: 420)
    }
}

// MARK: - 6. Properties / Get Info Sheet
public struct PropertiesInspectorSheet: View {
    @Bindable var store: ExplorerStore
    @Environment(\.dismiss) private var dismiss
    @State private var checksumBundle: FileChecksumBundle?
    @State private var isComputingChecksums = false

    public init(store: ExplorerStore) {
        self.store = store
    }

    private var targetItem: FileItem? {
        store.selectedItems.first
    }

    public var body: some View {
        NavigationStack {
            Form {
                if let item = targetItem {
                    Section("General") {
                        LabeledContent("Name", value: item.displayName)
                        LabeledContent("Kind", value: item.typeDescription.isEmpty ? (item.isDirectoryLike ? "Folder" : "File") : item.typeDescription)
                        LabeledContent("Size", value: item.isDirectoryLike ? "Folder" : ExplorerFormatting.byteCount(item.sizeBytes))
                        LabeledContent("On Disk", value: item.isDirectoryLike ? "—" : ExplorerFormatting.byteCount(item.allocatedSizeBytes))
                    }
                    Section("Dates") {
                        LabeledContent("Created", value: ExplorerFormatting.shortDate(item.createdAt))
                        LabeledContent("Modified", value: ExplorerFormatting.shortDate(item.modifiedAt))
                    }
                    Section("Permissions & Path") {
                        LabeledContent("POSIX Mode", value: ExplorerFormatting.posixString(item.posixPermissions))
                        HStack {
                            Text("Status")
                            Spacer()
                            FilesystemBadge(
                                label: item.isReadOnly ? "Read-Only" : "Read & Write",
                                tone: item.isReadOnly ? .warning : .positive
                            )
                        }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("POSIX Path")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                            Text(item.url.path)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                            Button("Copy Path") {
                                store.copyPathOfSelected()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                        }
                    }
                    if !item.isDirectoryLike {
                        Section("Checksums") {
                            if let bundle = checksumBundle, bundle.url == item.url {
                                if let sha256 = bundle.sha256 {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("SHA-256").font(.caption2).foregroundStyle(.secondary)
                                        Text(sha256).font(.caption2.monospaced()).textSelection(.enabled)
                                    }
                                }
                                if let md5 = bundle.md5 {
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("MD5").font(.caption2).foregroundStyle(.secondary)
                                        Text(md5).font(.caption2.monospaced()).textSelection(.enabled)
                                    }
                                }
                                if let crc32 = bundle.crc32 {
                                    LabeledContent("CRC-32", value: crc32)
                                        .font(.caption.monospaced())
                                }
                            } else {
                                Button(isComputingChecksums ? "Computing…" : "Compute SHA-256 / MD5 / CRC-32") {
                                    isComputingChecksums = true
                                    Task {
                                        checksumBundle = try? await store.backend.computeChecksums(for: item.url)
                                        isComputingChecksums = false
                                    }
                                }
                                .disabled(isComputingChecksums)
                            }
                        }
                    }
                } else {
                    Section("Current Folder") {
                        LabeledContent("Folder", value: store.currentPane.title)
                        LabeledContent("Path", value: store.currentURL.path)
                        if let vol = store.activeVolume {
                            LabeledContent("Volume", value: "\(vol.name) (\(vol.filesystemType.rawValue))")
                            LabeledContent("Free Space", value: ExplorerFormatting.byteCount(vol.freeBytes))
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Properties")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .frame(minWidth: 440, minHeight: 420)
    }
}

// MARK: - 7. Companion Pairing Sheet (Local Web PWA + SMB Instructions)
public struct CompanionPairingSheet: View {
    @Bindable var store: ExplorerStore
    @Environment(\.dismiss) private var dismiss

    public init(store: ExplorerStore) {
        self.store = store
    }

    private var qrPayloadString: String {
        store.companion.pairingURLString ?? "\(store.companionLocalURLString)?token=\(store.companionPairingToken)"
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Access Mac drives (including NTFS & external SSDs) from your iPhone wirelessly — zero cloud, zero expiry.")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 18) {
                        RealQRCodeView(payload: qrPayloadString, size: 120)

                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Text("Local Web Explorer (PWA)")
                                    .font(.subheadline.weight(.semibold))
                                FilesystemBadge(
                                    label: store.companion.isRunning ? "Live" : "Stopped",
                                    tone: store.companion.isRunning ? .positive : .neutral
                                )
                            }
                            Text(store.companion.activeURL?.absoluteString ?? store.companionLocalURLString)
                                .font(.callout.monospaced())
                                .textSelection(.enabled)
                            HStack(spacing: 6) {
                                Text("Token:")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(store.companion.pairingPayload?.token ?? store.companionPairingToken)
                                    .font(.caption.monospaced().weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.14))
                                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                            }
                            HStack(spacing: 8) {
                                Button(store.companion.isRunning ? "Stop Bridge" : "Start Bridge") {
                                    Task {
                                        if store.companion.isRunning {
                                            await store.companion.stopSharing()
                                        } else {
                                            let roots = store.volumes.compactMap(\.mountURL)
                                            await store.companion.startSharing(
                                                roots: roots.isEmpty ? [ExplorerFormatting.defaultHomeURL()] : roots,
                                                port: UInt16(store.companionPort)
                                            )
                                        }
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)

                                Button("Rotate Token") {
                                    store.regeneratePairingToken()
                                    Task {
                                        await store.companion.rotatePairingToken()
                                    }
                                }
                                .buttonStyle(.bordered)
                                .controlSize(.small)
                            }
                            if let err = store.companion.lastError {
                                Text(err)
                                    .font(.caption2)
                                    .foregroundStyle(.red)
                            }
                        }
                    }

                    Divider()

                    VStack(alignment: .leading, spacing: 6) {
                        Label("Zero-Expiry iPhone Access via SMB", systemImage: "iphone")
                            .font(.subheadline.weight(.semibold))
                        Text("1. On your Mac: System Settings → General → Sharing → File Sharing (ON).")
                        Text("2. On your iPhone: open the Apple Files app → ⋯ → Connect to Server.")
                        Text("3. Enter `smb://\(URL(string: store.companionLocalURLString)?.host ?? "mac.local")` and sign in with your Mac account.")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.primary.opacity(0.04))
                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                }
                .padding(20)
            }
            .navigationTitle("Companion Share")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .frame(minWidth: 480, minHeight: 400)
    }
}

// MARK: - 8. Remote Connect Sheet (SMB / SFTP / WebDAV)
public struct RemoteConnectSheet: View {
    @Bindable var store: ExplorerStore
    @Environment(\.dismiss) private var dismiss

    @State private var scheme = "smb"
    @State private var displayName = ""
    @State private var host = ""
    @State private var portText = "445"
    @State private var sharePath = ""
    @State private var username = ""
    @State private var password = ""

    public init(store: ExplorerStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("Protocol & Host") {
                    Picker("Protocol", selection: $scheme) {
                        Text("SMB").tag("smb")
                        Text("SFTP").tag("sftp")
                        Text("WebDAV (HTTPS)").tag("webdavs")
                    }
                    .onChange(of: scheme) { _, next in
                        switch next {
                        case "smb": portText = "445"
                        case "sftp": portText = "22"
                        default: portText = "443"
                        }
                    }
                    TextField("Host or IP (e.g. nas.local)", text: $host)
                    TextField("Port", text: $portText)
                    TextField("Share / Path (optional)", text: $sharePath)
                }

                Section("Identity (Stored in Keychain)") {
                    TextField("Display Name (optional)", text: $displayName)
                    TextField("Username (optional)", text: $username)
                    SecureField("Password (optional, saved in Keychain)", text: $password)
                }

                if !store.remoteServers.isEmpty {
                    Section("Saved Servers") {
                        ForEach(store.remoteServers) { server in
                            HStack {
                                VStack(alignment: .leading) {
                                    Text(server.displayName)
                                        .fontWeight(.medium)
                                    Text(server.connectionURLString)
                                        .font(.caption.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Button("Remove", role: .destructive) {
                                    store.removeRemoteServer(id: server.id)
                                    _ = try? store.companion.deletePassword(
                                        server: server.host,
                                        account: server.username
                                    )
                                }
                                .controlSize(.small)
                            }
                        }
                    }
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Connect Server")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save & Connect") {
                        let trimmedHost = host.trimmingCharacters(in: .whitespacesAndNewlines)
                        let entry = RemoteServerEntry(
                            displayName: displayName.isEmpty ? trimmedHost : displayName,
                            protocolScheme: scheme,
                            host: trimmedHost,
                            port: Int(portText) ?? 445,
                            sharePath: sharePath,
                            username: username
                        )
                        if !password.isEmpty && !username.isEmpty {
                            try? store.companion.savePassword(password, server: trimmedHost, account: username)
                        }
                        store.addRemoteServer(entry)
                        if scheme == "smb" {
                            Task {
                                let mounted = try? await store.companion.mountSMB(
                                    host: trimmedHost,
                                    share: sharePath,
                                    username: username.isEmpty ? nil : username,
                                    password: password.isEmpty ? nil : password
                                )
                                if let mounted {
                                    store.navigate(to: mounted)
                                }
                            }
                        } else if scheme == "sftp" {
                            _ = store.companion.createSFTPClient(
                                host: trimmedHost,
                                port: Int(portText) ?? 22,
                                username: username.isEmpty ? nil : username
                            )
                        } else if let url = URL(string: entry.connectionURLString) {
                            _ = store.companion.createWebDAVClient(
                                baseURL: url,
                                username: username.isEmpty ? nil : username,
                                password: password.isEmpty ? nil : password
                            )
                        }
                        dismiss()
                    }
                    .disabled(host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .frame(minWidth: 460, minHeight: 420)
    }
}

// MARK: - 9. Duplicate Finder Sheet (Wired to `McFilesTransfers.DuplicateFinderService`)
public struct DuplicateFinderSheet: View {
    @Bindable var store: ExplorerStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var isScanning = false
    @State private var scanPhaseLabel = "Ready to scan"
    @State private var filesScanned = 0
    @State private var groups: [DuplicateGroup] = []
    @State private var selectedForRemoval: Set<URL> = []
    @State private var scanError: String?
    @State private var scanTask: Task<Void, Never>?

    public init(store: ExplorerStore) {
        self.store = store
    }

    private var rootURL: URL {
        store.currentPane.isHome ? ExplorerFormatting.defaultHomeURL() : store.currentURL
    }

    private var totalWastedBytes: Int64 {
        groups.reduce(0) { $0 + $1.wastedBytes }
    }

    private var selectedRemovalBytes: Int64 {
        var bytes: Int64 = 0
        for group in groups {
            for url in group.files where selectedForRemoval.contains(url) {
                bytes += group.fileSizeBytes
            }
        }
        return bytes
    }

    public var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Header summary strip
                HStack(spacing: ExplorerTokens.spaceMD) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Scanning: \(PaneState.displayTitle(for: rootURL))")
                            .font(.callout.weight(.semibold))
                        Text(scanPhaseLabel + (filesScanned > 0 ? " · \(filesScanned) files checked" : ""))
                            .font(.caption)
                            .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    }
                    Spacer()
                    if !groups.isEmpty {
                        VStack(alignment: .trailing, spacing: 2) {
                            Text(ExplorerFormatting.byteCount(totalWastedBytes))
                                .font(.callout.monospacedDigit().weight(.semibold))
                                .foregroundStyle(ExplorerTokens.warning)
                            Text("Reclaimable")
                                .font(.caption2)
                                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                        }
                    }
                    Button(isScanning ? "Stop" : "Rescan") {
                        if isScanning {
                            scanTask?.cancel()
                            isScanning = false
                            scanPhaseLabel = "Scan cancelled"
                        } else {
                            startScan()
                        }
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.small)
                }
                .padding(ExplorerTokens.spaceLG)
                .background(ExplorerTokens.background(for: colorScheme))

                Divider()

                Group {
                    if let scanError {
                        VStack(spacing: 10) {
                            Image(systemName: "exclamationmark.triangle.fill")
                                .font(.title)
                                .foregroundStyle(ExplorerTokens.warning)
                            Text(scanError)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if isScanning && groups.isEmpty {
                        VStack(spacing: 12) {
                            ProgressView()
                            Text(scanPhaseLabel)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else if groups.isEmpty {
                        VStack(spacing: 10) {
                            Image(systemName: "checkmark.seal.fill")
                                .font(.system(size: 36))
                                .foregroundStyle(ExplorerTokens.success)
                            Text("No Duplicate Files Found")
                                .font(.headline)
                            Text("Every scanned file in \(PaneState.displayTitle(for: rootURL)) has unique contents.")
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        List(groups) { group in
                            Section {
                                ForEach(Array(group.files.enumerated()), id: \.element) { idx, fileURL in
                                    let isChecked = selectedForRemoval.contains(fileURL)
                                    HStack(spacing: 10) {
                                        Button {
                                            if isChecked {
                                                selectedForRemoval.remove(fileURL)
                                            } else {
                                                selectedForRemoval.insert(fileURL)
                                            }
                                        } label: {
                                            Image(systemName: isChecked ? "checkmark.circle.fill" : "circle")
                                                .foregroundStyle(isChecked ? ExplorerTokens.danger : .secondary)
                                        }
                                        .buttonStyle(.plain)
                                        .accessibilityLabel(isChecked ? "Unmark \(fileURL.lastPathComponent)" : "Mark \(fileURL.lastPathComponent) for removal")

                                        VStack(alignment: .leading, spacing: 2) {
                                            HStack(spacing: 6) {
                                                Text(fileURL.lastPathComponent)
                                                    .font(.callout.weight(.medium))
                                                    .lineLimit(1)
                                                if idx == 0 {
                                                    Text("Keep")
                                                        .font(.system(size: 9, weight: .semibold, design: .rounded))
                                                        .padding(.horizontal, 5)
                                                        .padding(.vertical, 1)
                                                        .background(Capsule().fill(ExplorerTokens.success.opacity(0.18)))
                                                        .foregroundStyle(ExplorerTokens.success)
                                                }
                                            }
                                            Text(fileURL.deletingLastPathComponent().path)
                                                .font(.caption2.monospaced())
                                                .foregroundStyle(.secondary)
                                                .lineLimit(1)
                                                .truncationMode(.head)
                                        }
                                        Spacer()
                                    }
                                    .padding(.vertical, 2)
                                }
                            } header: {
                                HStack {
                                    Text("\(group.files.count) identical copies · \(ExplorerFormatting.byteCount(group.fileSizeBytes)) each")
                                        .font(.caption.weight(.semibold))
                                    Spacer()
                                    Text("Hash \(String(group.sha256Hex.prefix(10)))…")
                                        .font(.caption2.monospaced())
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                if !groups.isEmpty {
                    Divider()
                    HStack {
                        Button("Select Duplicates (Keep First)") {
                            var selection: Set<URL> = []
                            for group in groups where group.files.count > 1 {
                                for dup in group.files.dropFirst() {
                                    selection.insert(dup)
                                }
                            }
                            selectedForRemoval = selection
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.small)

                        Spacer()

                        Button("Move \(selectedForRemoval.count) to Trash (\(ExplorerFormatting.byteCount(selectedRemovalBytes)))", role: .destructive) {
                            removeSelectedDuplicates()
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(ExplorerTokens.danger)
                        .controlSize(.small)
                        .disabled(selectedForRemoval.isEmpty)
                    }
                    .padding(ExplorerTokens.spaceMD)
                    .background(ExplorerTokens.background(for: colorScheme))
                }
            }
            .navigationTitle("Find Duplicates")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .frame(minWidth: 560, minHeight: 440)
        .onAppear {
            startScan()
        }
        .onDisappear {
            scanTask?.cancel()
        }
    }

    private func startScan() {
        scanTask?.cancel()
        isScanning = true
        scanError = nil
        groups = []
        selectedForRemoval = []
        filesScanned = 0
        scanPhaseLabel = "Enumerating files…"
        let target = rootURL

        scanTask = Task {
            let service = DuplicateFinderService()
            do {
                let found = try await service.findDuplicates(in: [target]) { progress in
                    Task { @MainActor in
                        filesScanned = progress.filesScanned
                        switch progress.phase {
                        case .enumerating: scanPhaseLabel = "Enumerating files…"
                        case .partialHashing: scanPhaseLabel = "Comparing partial hashes (\(progress.candidateGroups) groups)…"
                        case .fullHashing: scanPhaseLabel = "Confirming full hashes…"
                        case .completed: scanPhaseLabel = "Scan complete · \(foundLabel(progress.duplicatesFound))"
                        }
                    }
                }
                guard !Task.isCancelled else { return }
                groups = found
                isScanning = false
                scanPhaseLabel = found.isEmpty ? "No duplicates found" : "Found \(found.count) duplicate group\(found.count == 1 ? "" : "s")"
            } catch {
                guard !Task.isCancelled else { return }
                scanError = error.localizedDescription
                isScanning = false
            }
        }
    }

    private func foundLabel(_ count: Int) -> String {
        count == 1 ? "1 duplicate" : "\(count) duplicates"
    }

    private func removeSelectedDuplicates() {
        let targets = Array(selectedForRemoval)
        Task {
            let removed = await Task.detached(priority: .userInitiated) { () -> Int in
                let fm = FileManager.default
                var count = 0
                for url in targets {
                    do {
                        #if os(macOS)
                        try fm.trashItem(at: url, resultingItemURL: nil)
                        #else
                        try fm.removeItem(at: url)
                        #endif
                        count += 1
                    } catch {
                        continue
                    }
                }
                return count
            }.value
            store.refreshAllVisiblePanes()
            store.showToast("Removed \(removed) duplicate file\(removed == 1 ? "" : "s")")
            startScan()
        }
    }
}

// MARK: - 10. Storage Usage Sheet (Wired to `McFilesDiagnostics.StorageUsageAnalyzer`)
public struct StorageUsageSheet: View {
    @Bindable var store: ExplorerStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme

    @State private var isAnalyzing = false
    @State private var result: StorageAnalysisResult?
    @State private var errorMessage: String?

    public init(store: ExplorerStore) {
        self.store = store
    }

    private var targetURL: URL {
        store.currentPane.isHome ? ExplorerFormatting.defaultHomeURL() : store.currentURL
    }

    public var body: some View {
        NavigationStack {
            Group {
                if isAnalyzing {
                    VStack(spacing: 12) {
                        ProgressView()
                        Text("Analyzing storage in \(PaneState.displayTitle(for: targetURL))…")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let errorMessage {
                    VStack(spacing: 10) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.title)
                            .foregroundStyle(ExplorerTokens.warning)
                        Text(errorMessage)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Button("Retry") { runAnalysis() }
                            .buttonStyle(.bordered)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else if let result {
                    ScrollView {
                        VStack(alignment: .leading, spacing: ExplorerTokens.spaceXL) {
                            // Summary Header
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(PaneState.displayTitle(for: result.rootURL))
                                        .font(.title3.weight(.semibold))
                                    Text("\(result.totalFiles) files analyzed")
                                        .font(.caption)
                                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                                }
                                Spacer()
                                Text(ExplorerFormatting.byteCount(result.totalBytes))
                                    .font(.title3.monospacedDigit().weight(.semibold))
                                    .foregroundStyle(store.accentColor)
                            }

                            // Category Stacked Bar
                            categoryStackedBar(result)

                            // Top Folders Horizontal Bar Chart
                            if !result.topChildren.isEmpty {
                                topFoldersSection(result)
                            }

                            // Largest Files
                            if !result.largestFiles.isEmpty {
                                largestFilesSection(result)
                            }
                        }
                        .padding(ExplorerTokens.spaceXL)
                    }
                } else {
                    Text("No data yet.")
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Storage Usage")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Rescan") { runAnalysis() }
                        .disabled(isAnalyzing)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .frame(minWidth: 560, minHeight: 460)
        .onAppear {
            if result == nil { runAnalysis() }
        }
    }

    private func categoryStackedBar(_ result: StorageAnalysisResult) -> some View {
        VStack(alignment: .leading, spacing: ExplorerTokens.spaceMD) {
            Text("By Category")
                .font(.subheadline.weight(.semibold))

            GeometryReader { proxy in
                HStack(spacing: 2) {
                    ForEach(result.categories) { summary in
                        let width = max(4, proxy.size.width * CGFloat(summary.percentage / 100.0))
                        Rectangle()
                            .fill(Color(mcHex: summary.category.colorHex))
                            .frame(width: width)
                            .help("\(summary.category.displayName): \(ExplorerFormatting.byteCount(summary.sizeBytes))")
                    }
                }
                .clipShape(Capsule())
            }
            .frame(height: 14)

            let columns = [GridItem(.adaptive(minimum: 140), spacing: 8)]
            LazyVGrid(columns: columns, alignment: .leading, spacing: 8) {
                ForEach(result.categories) { summary in
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color(mcHex: summary.category.colorHex))
                            .frame(width: 8, height: 8)
                        Text(summary.category.displayName)
                            .font(.caption.weight(.medium))
                        Spacer()
                        Text(ExplorerFormatting.byteCount(summary.sizeBytes))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .padding(ExplorerTokens.spaceLG)
        .background(
            RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                .fill(ExplorerTokens.surface(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                .strokeBorder(ExplorerTokens.divider(for: colorScheme), lineWidth: 1)
        )
    }

    private func topFoldersSection(_ result: StorageAnalysisResult) -> some View {
        let maxBytes = max(result.topChildren.first?.sizeBytes ?? 1, 1)
        return VStack(alignment: .leading, spacing: ExplorerTokens.spaceSM) {
            Text("Top Folders & Items")
                .font(.subheadline.weight(.semibold))

            VStack(spacing: 10) {
                ForEach(result.topChildren.prefix(8)) { node in
                    Button {
                        if node.isDirectory {
                            store.navigate(to: node.url)
                            dismiss()
                        }
                    } label: {
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Image(systemName: node.isDirectory ? "folder.fill" : "doc.fill")
                                    .foregroundStyle(node.isDirectory ? store.accentColor : .secondary)
                                    .font(.caption)
                                Text(node.name)
                                    .font(.callout.weight(.medium))
                                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                                    .lineLimit(1)
                                Spacer()
                                Text(ExplorerFormatting.byteCount(node.sizeBytes))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Text(String(format: "%.1f%%", node.percentageOfParent))
                                    .font(.caption2.monospacedDigit())
                                    .foregroundStyle(.tertiary)
                                    .frame(width: 44, alignment: .trailing)
                            }
                            GeometryReader { proxy in
                                ZStack(alignment: .leading) {
                                    Capsule().fill(Color.primary.opacity(0.07))
                                    Capsule()
                                        .fill(node.isDirectory ? store.accentColor : Color.secondary.opacity(0.6))
                                        .frame(width: max(4, proxy.size.width * CGFloat(Double(node.sizeBytes) / Double(maxBytes))))
                                }
                            }
                            .frame(height: 6)
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(ExplorerTokens.spaceLG)
            .background(
                RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                    .fill(ExplorerTokens.surface(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                    .strokeBorder(ExplorerTokens.divider(for: colorScheme), lineWidth: 1)
            )
        }
    }

    private func largestFilesSection(_ result: StorageAnalysisResult) -> some View {
        VStack(alignment: .leading, spacing: ExplorerTokens.spaceSM) {
            Text("Largest Files")
                .font(.subheadline.weight(.semibold))

            VStack(spacing: 0) {
                ForEach(Array(result.largestFiles.prefix(10).enumerated()), id: \.element.id) { idx, node in
                    HStack(spacing: 10) {
                        Image(systemName: StorageCategory.category(for: node.url).sfSymbol)
                            .foregroundStyle(Color(mcHex: StorageCategory.category(for: node.url).colorHex))
                            .frame(width: 20)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(node.name)
                                .font(.callout)
                                .lineLimit(1)
                            Text(node.url.deletingLastPathComponent().path)
                                .font(.caption2.monospaced())
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.head)
                        }
                        Spacer()
                        Text(ExplorerFormatting.byteCount(node.sizeBytes))
                            .font(.caption.monospacedDigit().weight(.medium))
                    }
                    .padding(.horizontal, ExplorerTokens.spaceLG)
                    .padding(.vertical, 8)
                    if idx < min(result.largestFiles.count, 10) - 1 {
                        Divider().padding(.leading, 44)
                    }
                }
            }
            .background(
                RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                    .fill(ExplorerTokens.surface(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                    .strokeBorder(ExplorerTokens.divider(for: colorScheme), lineWidth: 1)
            )
        }
    }

    private func runAnalysis() {
        isAnalyzing = true
        errorMessage = nil
        let target = targetURL
        Task {
            let analyzer = StorageUsageAnalyzer()
            do {
                let analysis = try await analyzer.analyze(url: target, maxDepth: 3, maxChildrenPerNode: 12, maxLargestFiles: 15)
                result = analysis
                isAnalyzing = false
            } catch {
                errorMessage = error.localizedDescription
                isAnalyzing = false
            }
        }
    }
}

// MARK: - 11. Settings Sheet (Upgraded FileFlow Theme, Appearance, Landing Screen, Shortcuts & Hygiene)
public struct SettingsSheet: View {
    @Bindable var store: ExplorerStore
    @Environment(\.dismiss) private var dismiss

    public init(store: ExplorerStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("Appearance & Theme") {
                    Picker("Appearance", selection: $store.appearanceMode) {
                        ForEach(AppearanceMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)

                    VStack(alignment: .leading, spacing: 8) {
                        Text("Theme Accent")
                            .font(.callout)
                        HStack(spacing: 12) {
                            ForEach(AccentThemeSwatch.all) { swatch in
                                let isSelected = store.accentThemeHex.uppercased() == swatch.hex
                                Button {
                                    store.accentThemeHex = swatch.hex
                                } label: {
                                    VStack(spacing: 4) {
                                        ZStack {
                                            Circle()
                                                .fill(swatch.color)
                                                .frame(width: 26, height: 26)
                                            if isSelected {
                                                Image(systemName: "checkmark")
                                                    .font(.system(size: 11, weight: .bold))
                                                    .foregroundStyle(.white)
                                            }
                                        }
                                        .overlay(
                                            Circle()
                                                .strokeBorder(isSelected ? Color.primary : Color.clear, lineWidth: 2)
                                                .padding(-3)
                                        )
                                        Text(swatch.name)
                                            .font(.caption2)
                                            .foregroundStyle(isSelected ? .primary : .secondary)
                                    }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("\(swatch.name) accent color")
                                .accessibilityAddTraits(isSelected ? .isSelected : [])
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }

                Section("Startup & Layout") {
                    Picker("Landing Screen", selection: $store.landingScreenMode) {
                        ForEach(LandingScreenMode.allCases) { mode in
                            Text(mode.displayName).tag(mode)
                        }
                    }
                    .explorerChoicePickerStyle()

                    Picker("Default Folder View", selection: $store.viewMode) {
                        Text("Details (Default)").tag(FileViewMode.details)
                        Text("Grid").tag(FileViewMode.grid)
                        Text("List").tag(FileViewMode.list)
                        Text("Compact").tag(FileViewMode.compact)
                        Text("Columns").tag(FileViewMode.columns)
                        Text("Gallery").tag(FileViewMode.gallery)
                    }

                    Toggle("Compact Row Density (32pt rows)", isOn: $store.isCompactRowDensity)
                    Toggle("Always Keep Folders First", isOn: $store.foldersFirst)
                    Toggle("Show File Name Extensions", isOn: $store.showFileExtensions)
                    Toggle("Show Hidden Files (⌘⇧.)", isOn: $store.showHiddenFiles)
                }

                Section("Keyboard Shortcuts") {
                    Picker("Preset", selection: $store.keybindingPreset) {
                        Text("Native macOS (Default — Return rename, ⌘O open, ⌘X/V cut)").tag(KeybindingPreset.macNative)
                        Text("Windows Explorer (F2 rename, Return open, F5 refresh)").tag(KeybindingPreset.windowsExplorer)
                    }
                    .explorerChoicePickerStyle()

                    Button("Customize Individual Shortcuts…") {
                        dismiss()
                        store.showShortcutEditor = true
                    }
                    .buttonStyle(.bordered)
                }

                Section("Cross-Platform Metadata Hygiene") {
                    Toggle("Skip macOS metadata clutter (._*, .DS_Store) on NTFS/exFAT/FAT32", isOn: $store.skipMacMetadataOnWindowsDrives)
                    Text("Keeps Windows, Android, TV, and camera drives spotless when copying from Mac.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            .formStyle(.grouped)
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .frame(minWidth: 520, minHeight: 500)
    }
}

private extension View {
    @ViewBuilder
    func explorerChoicePickerStyle() -> some View {
        #if os(macOS)
        self.pickerStyle(.radioGroup)
        #else
        self.pickerStyle(.inline)
        #endif
    }
}
#endif
