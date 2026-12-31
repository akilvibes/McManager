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

    public init(store: ExplorerStore) {
        self.store = store
    }

    private var report: DiagnosticReport? {
        store.activeDiagnosticReport ?? store.activeVolume.map(DiagnosticRuleEvaluator.evaluate(volume:))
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
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .frame(minWidth: 460, minHeight: 420)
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
                            store.showToast("Conversion plan ready for \(targetVolumeName) → \(selectedTargetFormat.rawValue)")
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
            PaletteAction(id: "batch-rename", title: "Batch Rename Selected…", shortcut: "", systemImage: "text.badge.plus") {
                store.showBatchRename = true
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
            PaletteAction(id: "properties", title: "Properties / Get Info", shortcut: "⌘I", systemImage: "info.circle") {
                store.showProperties = true
            },
            PaletteAction(id: "settings", title: "Settings…", shortcut: "⌘,", systemImage: "gearshape") {
                store.showSettings = true
            }
        ]
    }

    private var filteredActions: [PaletteAction] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return actions }
        return actions.filter { $0.title.localizedCaseInsensitiveContains(q) }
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
        return selected.enumerated().map { idx, item in
            let ns = item.name as NSString
            let stem = item.isDirectoryLike ? item.name : ns.deletingPathExtension
            let ext = item.isDirectoryLike ? "" : ns.pathExtension
            var updatedStem = stem
            if !findText.isEmpty {
                updatedStem = updatedStem.replacingOccurrences(of: findText, with: replaceText)
            }
            updatedStem = "\(prefix)\(updatedStem)\(suffix)"
            if addCounter {
                updatedStem += "-\(String(format: "%02d", startNumber + idx))"
            }
            let finalName = ext.isEmpty ? updatedStem : "\(updatedStem).\(ext)"
            return (item, finalName)
        }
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
        .frame(minWidth: 420, minHeight: 380)
    }
}

// MARK: - 7. Companion Pairing Sheet (Local Web PWA + SMB Instructions)
public struct CompanionPairingSheet: View {
    @Bindable var store: ExplorerStore
    @Environment(\.dismiss) private var dismiss

    public init(store: ExplorerStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Access Mac drives (including NTFS & external SSDs) from your iPhone wirelessly — zero cloud, zero expiry.")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    HStack(spacing: 18) {
                        qrMatrixCanvas(seed: "\(store.companionLocalURLString)?token=\(store.companionPairingToken)")
                            .frame(width: 112, height: 112)
                            .padding(8)
                            .background(Color.white)
                            .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            .overlay(
                                RoundedRectangle(cornerRadius: 10, style: .continuous)
                                    .strokeBorder(Color.primary.opacity(0.1), lineWidth: 1)
                            )

                        VStack(alignment: .leading, spacing: 8) {
                            Text("Local Web Explorer (PWA)")
                                .font(.subheadline.weight(.semibold))
                            Text(store.companionLocalURLString)
                                .font(.callout.monospaced())
                                .textSelection(.enabled)
                            HStack(spacing: 6) {
                                Text("Token:")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(store.companionPairingToken)
                                    .font(.caption.monospaced().weight(.bold))
                                    .padding(.horizontal, 6)
                                    .padding(.vertical, 2)
                                    .background(Color.accentColor.opacity(0.14))
                                    .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                            }
                            Button("Rotate Token") {
                                store.regeneratePairingToken()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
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
        .frame(minWidth: 460, minHeight: 380)
    }

    private func qrMatrixCanvas(seed: String) -> some View {
        Canvas { context, size in
            let grid = 17
            let cell = min(size.width, size.height) / CGFloat(grid)
            let bytes = Array(seed.utf8)
            var hash: UInt64 = 14695981039346656037
            for b in bytes {
                hash ^= UInt64(b)
                hash &*= 1099511628211
            }

            func drawFinder(rowOffset: Int, colOffset: Int) {
                for r in 0..<5 {
                    for c in 0..<5 {
                        let border = r == 0 || r == 4 || c == 0 || c == 4
                        let center = r == 2 && c == 2
                        if border || center {
                            let rect = CGRect(x: CGFloat(colOffset + c) * cell, y: CGFloat(rowOffset + r) * cell, width: cell, height: cell)
                            context.fill(Path(rect), with: .color(.black))
                        }
                    }
                }
            }

            drawFinder(rowOffset: 0, colOffset: 0)
            drawFinder(rowOffset: 0, colOffset: grid - 5)
            drawFinder(rowOffset: grid - 5, colOffset: 0)

            var state = hash
            for r in 0..<grid {
                for c in 0..<grid {
                    let inTopLeft = r < 6 && c < 6
                    let inTopRight = r < 6 && c >= grid - 6
                    let inBottomLeft = r >= grid - 6 && c < 6
                    if inTopLeft || inTopRight || inBottomLeft { continue }
                    state = state &* 6364136223846793005 &+ 1442695040888963407
                    if (state >> 32) & 1 == 1 {
                        let rect = CGRect(x: CGFloat(c) * cell, y: CGFloat(r) * cell, width: cell, height: cell)
                        context.fill(Path(rect), with: .color(.black))
                    }
                }
            }
        }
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

                Section("Identity") {
                    TextField("Display Name (optional)", text: $displayName)
                    TextField("Username (optional)", text: $username)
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
                        store.addRemoteServer(entry)
                        dismiss()
                    }
                    .disabled(host.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
        }
        .frame(minWidth: 440, minHeight: 380)
    }
}

// MARK: - 9. Settings Sheet
public struct SettingsSheet: View {
    @Bindable var store: ExplorerStore
    @Environment(\.dismiss) private var dismiss

    public init(store: ExplorerStore) {
        self.store = store
    }

    public var body: some View {
        NavigationStack {
            Form {
                Section("Keyboard Shortcuts") {
                    Picker("Preset", selection: $store.keybindingPreset) {
                        Text("Native macOS (Default — Return rename, ⌘O open, ⌘X/V cut)").tag(KeybindingPreset.macNative)
                        Text("Windows Explorer (F2 rename, Return open, F5 refresh)").tag(KeybindingPreset.windowsExplorer)
                    }
                    .explorerChoicePickerStyle()
                }

                Section("Cross-Platform Drive Hygiene") {
                    Toggle("Skip macOS metadata clutter (._*, .DS_Store) on NTFS/exFAT/FAT32", isOn: $store.skipMacMetadataOnWindowsDrives)
                    Text("Keeps Windows, Android, TV, and camera drives spotless when copying from Mac.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                Section("Browsing Defaults") {
                    Toggle("Show Hidden Files (⌘⇧.)", isOn: $store.showHiddenFiles)
                    Toggle("Always Keep Folders First", isOn: $store.foldersFirst)
                    Picker("Default View", selection: $store.viewMode) {
                        Text("Details").tag(FileViewMode.details)
                        Text("Grid").tag(FileViewMode.grid)
                        Text("List").tag(FileViewMode.list)
                        Text("Compact").tag(FileViewMode.compact)
                    }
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
        .frame(minWidth: 480, minHeight: 380)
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
