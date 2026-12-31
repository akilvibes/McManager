// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import McFilesCore
import McFilesTransfers
import SwiftUI

/// Bottom status bar surfacing item count, selection summary, active tag filter,
/// toast status, active Transfer HUD pill, volume free space, and clickable Filesystem badge.
public struct StatusBarView: View {
    @Bindable var store: ExplorerStore
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    public init(store: ExplorerStore) {
        self.store = store
    }

    private var visibleCount: Int {
        if store.isSearchMode {
            return store.filteredSearchResults.count
        }
        if store.currentPane.isHome {
            return store.recentFiles.count
        }
        return store.filteredItems(for: store.currentPane).count
    }

    private var selectedItems: [FileItem] {
        store.selectedItems
    }

    public var body: some View {
        HStack(spacing: 10) {
            Text(countLabel)
                .monospacedDigit()

            if !selectedItems.isEmpty && !store.currentPane.isHome {
                Text("·")
                    .foregroundStyle(.tertiary)
                if selectedItems.count == 1, let single = selectedItems.first, single.isDirectoryLike {
                    Text("1 folder selected")
                } else {
                    Text("\(selectedItems.count) selected (\(ExplorerFormatting.byteCount(store.selectedTotalBytes)))")
                        .monospacedDigit()
                }
            }

            if let tag = store.activeTagFilter {
                Button {
                    store.filterByTag(nil)
                } label: {
                    HStack(spacing: 4) {
                        Circle()
                            .fill(ExplorerTagOption.color(forTagName: tag))
                            .frame(width: 6, height: 6)
                        Text(tag)
                        Image(systemName: "xmark")
                            .font(.system(size: 8, weight: .bold))
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Capsule().fill(ExplorerTagOption.color(forTagName: tag).opacity(0.14)))
                    .foregroundStyle(ExplorerTagOption.color(forTagName: tag))
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear tag filter \(tag)")
            }

            if let toast = store.statusToastMessage {
                Text("·")
                    .foregroundStyle(.tertiary)
                Text(toast)
                    .foregroundStyle(store.accentColor)
                    .lineLimit(1)
                    .transition(.opacity)
            }

            Spacer(minLength: 8)

            if let activeJob = store.activeTransferJobs.first {
                Button {
                    if store.isTransferHUDDismissed {
                        store.isTransferHUDDismissed = false
                    } else {
                        store.showTransferQueue = true
                    }
                } label: {
                    HStack(spacing: 6) {
                        ProgressView(value: activeJob.fractionCompleted)
                            .progressViewStyle(.linear)
                            .frame(width: 48)
                        Text("\(activeJob.title) (\(Int((activeJob.fractionCompleted * 100).rounded()))%)")
                            .lineLimit(1)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(ExplorerTokens.accentSoft(for: store.accentColor, colorScheme: colorScheme))
                    .foregroundStyle(store.accentColor)
                    .clipShape(Capsule())
                }
                .buttonStyle(.plain)
                .help("Show Transfer Speed HUD or Transfer Queue")
                .accessibilityLabel("Active transfer \(activeJob.title), \(Int((activeJob.fractionCompleted * 100).rounded())) percent")
            }

            if let volume = store.activeVolume {
                if volume.freeBytes > 0 {
                    Text("\(ExplorerFormatting.byteCount(volume.freeBytes)) free")
                        .font(.system(size: 11, design: .monospaced).monospacedDigit())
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
                .accessibilityLabel("Drive Doctor: \(volume.name), \(ExplorerFormatting.volumeBadgeLabel(for: volume))")
            } else {
                Text(store.viewMode.rawValue.capitalized)
            }
        }
        .font(.system(size: 11))
        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
        .padding(.horizontal, ExplorerTokens.spaceMD)
        .padding(.vertical, 6)
        .background(ExplorerTokens.surface(for: colorScheme))
        .animation(reduceMotion ? nil : .easeOut(duration: ExplorerTokens.crispTransitionDuration), value: store.statusToastMessage)
    }

    private var countLabel: String {
        if store.isSearchMode {
            return "\(visibleCount) match\(visibleCount == 1 ? "" : "es")"
        }
        if store.currentPane.isHome {
            return "\(visibleCount) recent item\(visibleCount == 1 ? "" : "s")"
        }
        return "\(visibleCount) item\(visibleCount == 1 ? "" : "s")"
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
            .font(.system(size: 10, weight: .semibold, design: .rounded))
            .padding(.horizontal, 6)
            .padding(.vertical, 2)
            .background(backgroundColor)
            .foregroundStyle(foregroundColor)
            .clipShape(Capsule())
    }

    private var backgroundColor: Color {
        switch tone {
        case .neutral: return Color.secondary.opacity(0.14)
        case .positive: return ExplorerTokens.success.opacity(0.18)
        case .warning: return ExplorerTokens.warning.opacity(0.20)
        case .critical: return ExplorerTokens.danger.opacity(0.18)
        }
    }

    private var foregroundColor: Color {
        switch tone {
        case .neutral: return .secondary
        case .positive: return ExplorerTokens.success
        case .warning: return ExplorerTokens.warning
        case .critical: return ExplorerTokens.danger
        }
    }
}
#endif
