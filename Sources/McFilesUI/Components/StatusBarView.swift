// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import McFilesCore
import McFilesTransfers
import SwiftUI

/// Bottom status bar surfacing item count, selection summary, free space,
/// clickable Filesystem Pill (opens Drive Doctor), and active Transfer progress pill.
public struct StatusBarView: View {
    @Bindable var store: ExplorerStore

    public init(store: ExplorerStore) {
        self.store = store
    }

    private var visibleCount: Int {
        store.filteredItems(for: store.currentPane).count
    }

    private var selectedItems: [FileItem] {
        store.selectedItems
    }

    public var body: some View {
        HStack(spacing: 10) {
            Text("\(visibleCount) item\(visibleCount == 1 ? "" : "s")")
                .monospacedDigit()

            if !selectedItems.isEmpty {
                Text("·")
                    .foregroundStyle(.tertiary)
                if selectedItems.count == 1, let single = selectedItems.first, single.isDirectoryLike {
                    Text("1 folder selected")
                } else {
                    Text("\(selectedItems.count) selected (\(ExplorerFormatting.byteCount(store.selectedTotalBytes)))")
                        .monospacedDigit()
                }
            }

            if let toast = store.statusToastMessage {
                Text("·")
                    .foregroundStyle(.tertiary)
                Text(toast)
                    .foregroundStyle(Color.accentColor)
                    .lineLimit(1)
                    .transition(.opacity)
            }

            Spacer(minLength: 8)

            if let activeJob = store.activeTransferJobs.first {
                Button {
                    store.showTransferQueue = true
                } label: {
                    HStack(spacing: 6) {
                        ProgressView(value: activeJob.fractionCompleted)
                            .progressViewStyle(.linear)
                            .frame(width: 48)
                        Text("\(activeJob.title) (\(Int(activeJob.fractionCompleted * 100))%)")
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.14))
                    .foregroundStyle(Color.accentColor)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Open Transfer Queue")
            }

            if let volume = store.activeVolume {
                if volume.freeBytes > 0 {
                    Text("\(ExplorerFormatting.byteCount(volume.freeBytes)) free")
                        .monospacedDigit()
                }
                Button {
                    store.openDriveDoctor(for: volume)
                } label: {
                    FilesystemBadge(
                        label: ExplorerFormatting.volumeBadgeLabel(for: volume),
                        tone: ExplorerFormatting.badgeTone(for: volume)
                    )
                }
                .buttonStyle(.plain)
                .help("Open Drive Doctor for \(volume.name)")
            } else {
                Text(store.viewMode.rawValue.capitalized)
            }
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
        .animation(.easeInOut(duration: 0.18), value: store.statusToastMessage)
    }
}

/// Compact pill displaying a volume's filesystem and health state.
public struct FilesystemBadge: View {
    public let label: String
    public let tone: FilesystemBadgeTone

    public init(label: String, isWarning: Bool) {
        self.label = label
        self.tone = isWarning ? .warning : .neutral
    }

    public init(label: String, tone: FilesystemBadgeTone) {
        self.label = label
        self.tone = tone
    }

    public var body: some View {
        Text(label)
            .font(.caption2.weight(.medium))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(backgroundColor)
            .foregroundStyle(foregroundColor)
            .clipShape(Capsule())
    }

    private var backgroundColor: Color {
        switch tone {
        case .neutral: return Color.secondary.opacity(0.14)
        case .positive: return Color.green.opacity(0.18)
        case .warning: return Color.orange.opacity(0.20)
        case .critical: return Color.red.opacity(0.18)
        }
    }

    private var foregroundColor: Color {
        switch tone {
        case .neutral: return .secondary
        case .positive: return .green
        case .warning: return .orange
        case .critical: return .red
        }
    }
}
#endif
