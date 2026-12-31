// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
import Foundation
import McFilesCore
import McFilesTransfers
import SwiftUI

/// Display metadata describing one side (source or destination) of a file conflict.
public struct ConflictItemMetadata: Sendable, Equatable {
    public let url: URL
    public let name: String
    public let sizeBytes: Int64
    public let modifiedAt: Date?
    public let isDirectory: Bool

    public init(
        url: URL,
        name: String? = nil,
        sizeBytes: Int64 = 0,
        modifiedAt: Date? = nil,
        isDirectory: Bool = false
    ) {
        self.url = url
        self.name = name ?? url.lastPathComponent
        self.sizeBytes = sizeBytes
        self.modifiedAt = modifiedAt
        self.isDirectory = isDirectory
    }

    public init(fileItem: FileItem) {
        self.url = fileItem.url
        self.name = fileItem.displayName
        self.sizeBytes = fileItem.sizeBytes
        self.modifiedAt = fileItem.modifiedAt
        self.isDirectory = fileItem.isDirectoryLike
    }
}

/// Payload presented by `ConflictResolutionSheet` when a destination item already exists.
public struct ConflictPrompt: Identifiable, Sendable, Equatable {
    public let id: UUID
    public let source: ConflictItemMetadata
    public let destination: ConflictItemMetadata
    public let remainingCount: Int

    public init(
        id: UUID = UUID(),
        source: ConflictItemMetadata,
        destination: ConflictItemMetadata,
        remainingCount: Int = 0
    ) {
        self.id = id
        self.source = source
        self.destination = destination
        self.remainingCount = max(0, remainingCount)
    }
}

/// User action selectable inside `ConflictResolutionSheet`.
public enum ConflictAction: String, Sendable, Equatable, CaseIterable, Identifiable {
    case replace
    case skip
    case keepBoth
    case replaceIfNewer
    case cancel

    public var id: String { rawValue }

    /// Maps non-cancel actions to `McFilesTransfers.ConflictResolution`.
    public var resolution: ConflictResolution? {
        switch self {
        case .replace: return .replace
        case .skip: return .skip
        case .keepBoth: return .keepBoth
        case .replaceIfNewer: return .replaceIfNewer
        case .cancel: return nil
        }
    }

    public var title: String {
        switch self {
        case .replace: return "Replace"
        case .skip: return "Skip"
        case .keepBoth: return "Keep Both"
        case .replaceIfNewer: return "Replace If Newer"
        case .cancel: return "Cancel"
        }
    }

    public var subtitle: String {
        switch self {
        case .replace: return "Overwrite the existing item at the destination."
        case .skip: return "Leave the existing item unchanged."
        case .keepBoth: return "Keep both files using numbered naming."
        case .replaceIfNewer: return "Overwrite only if the source was modified later."
        case .cancel: return "Stop the current transfer operation."
        }
    }

    public var symbolName: String {
        switch self {
        case .replace: return "arrow.triangle.2.circlepath"
        case .skip: return "forward.end"
        case .keepBoth: return "doc.on.doc.fill"
        case .replaceIfNewer: return "clock.arrow.circlepath"
        case .cancel: return "xmark.circle"
        }
    }
}

/// Resolution result returned when the user completes `ConflictResolutionSheet`.
public struct ConflictResolutionDecision: Sendable, Equatable {
    public let action: ConflictAction
    public let applyToAll: Bool

    public var resolution: ConflictResolution? {
        action.resolution
    }

    public init(action: ConflictAction, applyToAll: Bool) {
        self.action = action
        self.applyToAll = applyToAll
    }
}

/// FileFlow-styled side-by-side conflict resolution sheet comparing Source vs. Destination metadata.
public struct ConflictResolutionSheet: View {
    public let prompt: ConflictPrompt
    public let onResolve: (ConflictResolutionDecision) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var applyToAll = false

    public init(
        prompt: ConflictPrompt,
        onResolve: @escaping (ConflictResolutionDecision) -> Void
    ) {
        self.prompt = prompt
        self.onResolve = onResolve
    }

    private var accentColor: Color {
        ExplorerTokens.accent(for: colorScheme)
    }

    private var isSourceNewer: Bool {
        guard let src = prompt.source.modifiedAt, let dst = prompt.destination.modifiedAt else {
            return false
        }
        return src > dst
    }

    private var isDestinationNewer: Bool {
        guard let src = prompt.source.modifiedAt, let dst = prompt.destination.modifiedAt else {
            return false
        }
        return dst > src
    }

    private var hasSameTimestamp: Bool {
        guard let src = prompt.source.modifiedAt, let dst = prompt.destination.modifiedAt else {
            return false
        }
        return abs(src.timeIntervalSince(dst)) < 1.0
    }

    public var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: ExplorerTokens.spaceLG) {
                headerBanner

                comparisonSection

                Toggle(isOn: $applyToAll) {
                    HStack(spacing: ExplorerTokens.spaceSM) {
                        Text("Apply to all remaining conflicts")
                            .font(.callout.weight(.medium))
                            .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                        if prompt.remainingCount > 0 {
                            Text("\(prompt.remainingCount) more")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(accentColor)
                                .padding(.horizontal, 6)
                                .padding(.vertical, 2)
                                .background(
                                    Capsule()
                                        .fill(ExplorerTokens.accentSoft(for: accentColor, colorScheme: colorScheme))
                                )
                        }
                    }
                }
                #if os(macOS)
                .toggleStyle(.checkbox)
                #endif

                actionButtons
            }
            .padding(ExplorerTokens.spaceXL)
            .background(ExplorerTokens.background(for: colorScheme))
            .navigationTitle("Resolve File Conflict")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
        }
        #if os(macOS)
        .frame(minWidth: 560, idealWidth: 620, minHeight: 380)
        #elseif os(iOS)
        .presentationDetents([.medium, .large])
        #endif
    }

    private var headerBanner: some View {
        HStack(alignment: .top, spacing: ExplorerTokens.spaceMD) {
            ZStack {
                RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                    .fill(ExplorerTokens.warning.opacity(0.15))
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 18, weight: .semibold))
                    .foregroundStyle(ExplorerTokens.warning)
            }
            .frame(width: 38, height: 38)

            VStack(alignment: .leading, spacing: 3) {
                Text("\"\(prompt.destination.name)\" already exists")
                    .font(.headline)
                    .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                    .lineLimit(2)
                Text("Compare the incoming source and existing destination before choosing how to proceed.")
                    .font(.callout)
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            }
            Spacer(minLength: 0)
        }
    }

    @ViewBuilder
    private var comparisonSection: some View {
        #if os(iOS)
        ViewThatFits(in: .horizontal) {
            sideBySideCards
            VStack(spacing: ExplorerTokens.spaceMD) {
                comparisonCard(
                    roleLabel: "Source (Incoming)",
                    metadata: prompt.source,
                    badgeText: badgeLabel(isNewer: isSourceNewer, isSameDate: hasSameTimestamp, otherSize: prompt.destination.sizeBytes),
                    isHighlighted: isSourceNewer
                )
                comparisonCard(
                    roleLabel: "Destination (Existing)",
                    metadata: prompt.destination,
                    badgeText: badgeLabel(isNewer: isDestinationNewer, isSameDate: hasSameTimestamp, otherSize: prompt.source.sizeBytes),
                    isHighlighted: isDestinationNewer
                )
            }
        }
        #else
        sideBySideCards
        #endif
    }

    private var sideBySideCards: some View {
        HStack(alignment: .top, spacing: ExplorerTokens.spaceMD) {
            comparisonCard(
                roleLabel: "Source (Incoming)",
                metadata: prompt.source,
                badgeText: badgeLabel(isNewer: isSourceNewer, isSameDate: hasSameTimestamp, otherSize: prompt.destination.sizeBytes),
                isHighlighted: isSourceNewer
            )
            comparisonCard(
                roleLabel: "Destination (Existing)",
                metadata: prompt.destination,
                badgeText: badgeLabel(isNewer: isDestinationNewer, isSameDate: hasSameTimestamp, otherSize: prompt.source.sizeBytes),
                isHighlighted: isDestinationNewer
            )
        }
    }

    private func comparisonCard(
        roleLabel: String,
        metadata: ConflictItemMetadata,
        badgeText: String?,
        isHighlighted: Bool
    ) -> some View {
        VStack(alignment: .leading, spacing: ExplorerTokens.spaceMD) {
            HStack(spacing: ExplorerTokens.spaceSM) {
                Text(roleLabel.uppercased())
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(isHighlighted ? accentColor : ExplorerTokens.textSecondary(for: colorScheme))
                Spacer(minLength: 4)
                if let badgeText {
                    Text(badgeText)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(isHighlighted ? ExplorerTokens.success : ExplorerTokens.textSecondary(for: colorScheme))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(
                            Capsule()
                                .fill(isHighlighted ? ExplorerTokens.success.opacity(0.14) : ExplorerTokens.divider(for: colorScheme).opacity(0.5))
                        )
                }
            }

            HStack(alignment: .top, spacing: ExplorerTokens.spaceSM) {
                Image(systemName: metadata.isDirectory ? "folder.fill" : "doc.fill")
                    .font(.system(size: 24))
                    .foregroundStyle(isHighlighted ? accentColor : ExplorerTokens.textSecondary(for: colorScheme))
                VStack(alignment: .leading, spacing: 2) {
                    Text(metadata.name)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                        .lineLimit(2)
                        .truncationMode(.middle)
                    Text(metadata.url.deletingLastPathComponent().path)
                        .font(.caption2)
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                        .lineLimit(1)
                        .truncationMode(.head)
                }
            }

            Divider()
                .overlay(ExplorerTokens.divider(for: colorScheme))

            VStack(alignment: .leading, spacing: 6) {
                metadataRow(
                    label: "Size",
                    value: metadata.isDirectory ? "Folder" : ExplorerFormatting.byteCount(metadata.sizeBytes)
                )
                metadataRow(
                    label: "Modified",
                    value: ExplorerFormatting.shortDate(metadata.modifiedAt)
                )
            }
        }
        .padding(ExplorerTokens.spaceMD)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(
            RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                .fill(ExplorerTokens.surface(for: colorScheme))
        )
        .overlay(
            RoundedRectangle(cornerRadius: ExplorerTokens.cardRadius, style: .continuous)
                .strokeBorder(
                    isHighlighted ? accentColor.opacity(0.65) : ExplorerTokens.divider(for: colorScheme),
                    lineWidth: isHighlighted ? 1.5 : 1
                )
        )
    }

    private func metadataRow(label: String, value: String) -> some View {
        HStack(spacing: ExplorerTokens.spaceSM) {
            Text(label)
                .font(.caption)
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                .frame(width: 56, alignment: .leading)
            Text(value)
                .font(.caption.monospacedDigit().weight(.medium))
                .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                .lineLimit(1)
            Spacer(minLength: 0)
        }
    }

    private func badgeLabel(isNewer: Bool, isSameDate: Bool, otherSize: Int64) -> String? {
        if isNewer {
            return "Newer"
        }
        if isSameDate {
            return "Same Date"
        }
        if prompt.source.isDirectory || prompt.destination.isDirectory {
            return nil
        }
        if otherSize == prompt.source.sizeBytes && otherSize == prompt.destination.sizeBytes {
            return "Same Size"
        }
        return nil
    }

    private var actionButtons: some View {
        VStack(spacing: ExplorerTokens.spaceSM) {
            HStack(spacing: ExplorerTokens.spaceSM) {
                Button(role: .cancel) {
                    finish(.cancel)
                } label: {
                    Label(ConflictAction.cancel.title, systemImage: ConflictAction.cancel.symbolName)
                }
                .keyboardShortcut(.cancelAction)

                Spacer(minLength: 8)

                Button {
                    finish(.skip)
                } label: {
                    Label(ConflictAction.skip.title, systemImage: ConflictAction.skip.symbolName)
                }
                .buttonStyle(.bordered)
                .help(ConflictAction.skip.subtitle)

                Button {
                    finish(.replaceIfNewer)
                } label: {
                    Label(ConflictAction.replaceIfNewer.title, systemImage: ConflictAction.replaceIfNewer.symbolName)
                }
                .buttonStyle(.bordered)
                .help(ConflictAction.replaceIfNewer.subtitle)

                Button(role: .destructive) {
                    finish(.replace)
                } label: {
                    Label(ConflictAction.replace.title, systemImage: ConflictAction.replace.symbolName)
                }
                .buttonStyle(.bordered)
                .tint(ExplorerTokens.danger)
                .help(ConflictAction.replace.subtitle)

                Button {
                    finish(.keepBoth)
                } label: {
                    Label(ConflictAction.keepBoth.title, systemImage: ConflictAction.keepBoth.symbolName)
                }
                .buttonStyle(.borderedProminent)
                .tint(accentColor)
                .keyboardShortcut(.defaultAction)
                .help(ConflictAction.keepBoth.subtitle)
            }
        }
    }

    private func finish(_ action: ConflictAction) {
        let decision = ConflictResolutionDecision(
            action: action,
            applyToAll: action == .cancel ? false : applyToAll
        )
        onResolve(decision)
        dismiss()
    }
}
#endif
