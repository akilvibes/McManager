// SPDX-License-Identifier: MIT
#if canImport(SwiftUI)
#if os(macOS)
import AppKit
#endif
import Foundation
import McFilesCore
import Observation
import SwiftUI

/// Persistent per-command keyboard shortcut overrides backed by `UserDefaults`.
@Observable
@MainActor
public final class CustomShortcutStore {
    public static let shared = CustomShortcutStore()

    private enum DefaultsKey {
        static let preset = "io.mcfiles.keybindingPreset"
        static let overrides = "io.mcfiles.customShortcuts.overrides"
    }

    private let defaults: UserDefaults

    /// Active baseline keybinding preset (Native macOS default or Windows Explorer).
    public var preset: KeybindingPreset {
        didSet {
            defaults.set(preset.rawValue, forKey: DefaultsKey.preset)
        }
    }

    /// Custom per-command bindings. An empty string (`""`) explicitly unbinds a command;
    /// absence of a key inherits the active preset's default hint.
    public private(set) var overrides: [AppCommandID: String]

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let rawPreset = defaults.string(forKey: DefaultsKey.preset) ?? ""
        self.preset = KeybindingPreset(rawValue: rawPreset) ?? .macNative
        self.overrides = Self.loadOverrides(from: defaults)
    }

    /// Number of commands currently customized away from the active preset.
    public var overrideCount: Int {
        overrides.count
    }

    /// Syncs `preset` if another screen (e.g. `ExplorerStore`) updated `UserDefaults`.
    public func reloadPresetFromDefaults() {
        let rawPreset = defaults.string(forKey: DefaultsKey.preset) ?? ""
        let resolved = KeybindingPreset(rawValue: rawPreset) ?? .macNative
        if preset != resolved {
            preset = resolved
        }
    }

    /// Effective shortcut displayed and executed for `id` (nil when unbound).
    public func effectiveShortcut(for id: AppCommandID) -> String? {
        if let custom = overrides[id] {
            return custom.isEmpty ? nil : custom
        }
        return CommandRegistry.shortcutHint(for: id, preset: preset)
    }

    /// Preset default shortcut hint for `id`.
    public func defaultShortcut(for id: AppCommandID) -> String? {
        CommandRegistry.shortcutHint(for: id, preset: preset)
    }

    /// Whether `id` currently overrides the active preset default.
    public func isOverridden(_ id: AppCommandID) -> Bool {
        overrides[id] != nil
    }

    /// Assigns a custom shortcut string to `id`. Empty input unbinds the command;
    /// matching the active preset default removes the override cleanly.
    public func setShortcut(_ rawShortcut: String, for id: AppCommandID) {
        let trimmed = rawShortcut.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            clearShortcut(for: id)
            return
        }

        let formatted = Self.canonicalDisplayShortcut(trimmed)
        if let presetDefault = defaultShortcut(for: id),
           Self.normalizeShortcut(formatted) == Self.normalizeShortcut(presetDefault) {
            overrides.removeValue(forKey: id)
        } else {
            overrides[id] = formatted
        }
        persistOverrides()
    }

    /// Explicitly removes the binding for `id` so no shortcut is assigned.
    public func clearShortcut(for id: AppCommandID) {
        if defaultShortcut(for: id) == nil {
            overrides.removeValue(forKey: id)
        } else {
            overrides[id] = ""
        }
        persistOverrides()
    }

    /// Restores a single command back to the active preset's default shortcut.
    public func resetShortcut(for id: AppCommandID) {
        overrides.removeValue(forKey: id)
        persistOverrides()
    }

    /// Resets the preset to Native macOS (Default) and clears all custom overrides.
    public func resetToMacDefault() {
        preset = .macNative
        overrides = [:]
        persistOverrides()
    }

    /// Applies the classic Windows Explorer preset and clears all custom overrides.
    public func applyWindowsExplorerPreset() {
        preset = .windowsExplorer
        overrides = [:]
        persistOverrides()
    }

    /// Map of normalized shortcut signature -> command IDs sharing that shortcut (duplicates only).
    public var conflicts: [String: [AppCommandID]] {
        var buckets: [String: [AppCommandID]] = [:]
        for command in CommandRegistry.allCommands {
            guard let binding = effectiveShortcut(for: command.id) else { continue }
            let normalized = Self.normalizeShortcut(binding)
            guard !normalized.isEmpty else { continue }
            buckets[normalized, default: []].append(command.id)
        }
        return buckets.filter { $0.value.count >= 2 }
    }

    /// Other commands colliding with the effective shortcut assigned to `id`.
    public func conflictingCommands(for id: AppCommandID) -> [AppCommand] {
        guard let binding = effectiveShortcut(for: id) else { return [] }
        let normalized = Self.normalizeShortcut(binding)
        guard let group = conflicts[normalized] else { return [] }
        return group
            .filter { $0 != id }
            .compactMap { CommandRegistry.command(for: $0) }
    }

    /// Normalizes equivalent shortcut notations (e.g. `Cmd+Shift+N`, `⇧⌘n`, `⌘⇧N`)
    /// into a canonical comparison signature for duplicate detection.
    public static func normalizeShortcut(_ raw: String) -> String {
        let parsed = parseShortcut(raw)
        let modifiers = canonicalModifierPrefix(parsed)
        let keyPart = parsed.key.lowercased()
        guard !keyPart.isEmpty else { return "" }
        return modifiers + keyPart
    }

    /// Formats user-entered shortcut text cleanly while keeping concise symbols.
    public static func canonicalDisplayShortcut(_ raw: String) -> String {
        let parsed = parseShortcut(raw)
        guard !parsed.key.isEmpty else { return "" }
        let modifiers = canonicalModifierPrefix(parsed)
        let displayKey = parsed.key.count == 1 ? parsed.key.uppercased() : parsed.key
        return modifiers + displayKey
    }

    private struct ParsedShortcut {
        var hasControl = false
        var hasOption = false
        var hasShift = false
        var hasCommand = false
        var key = ""
    }

    private static func canonicalModifierPrefix(_ parsed: ParsedShortcut) -> String {
        var prefix = ""
        if parsed.hasControl { prefix += "⌃" }
        if parsed.hasOption { prefix += "⌥" }
        if parsed.hasShift { prefix += "⇧" }
        if parsed.hasCommand { prefix += "⌘" }
        return prefix
    }

    private static func parseShortcut(_ raw: String) -> ParsedShortcut {
        var parsed = ParsedShortcut()
        var working = raw.trimmingCharacters(in: .whitespacesAndNewlines)

        var remaining = ""
        for char in working {
            switch char {
            case "⌃": parsed.hasControl = true
            case "⌥": parsed.hasOption = true
            case "⇧": parsed.hasShift = true
            case "⌘": parsed.hasCommand = true
            default: remaining.append(char)
            }
        }
        working = remaining

        let tokens = working
            .split(whereSeparator: { $0 == "+" || $0.isWhitespace })
            .map { String($0) }
            .filter { !$0.isEmpty }

        var keyTokens: [String] = []
        for token in tokens {
            switch token.lowercased() {
            case "cmd", "command", "meta", "super":
                parsed.hasCommand = true
            case "ctrl", "control":
                parsed.hasControl = true
            case "opt", "option", "alt":
                parsed.hasOption = true
            case "shift":
                parsed.hasShift = true
            default:
                keyTokens.append(normalizeKeyToken(token))
            }
        }

        if keyTokens.isEmpty && remaining.contains("+") {
            keyTokens.append("+")
        }

        parsed.key = keyTokens.joined()
        return parsed
    }

    private static func normalizeKeyToken(_ token: String) -> String {
        switch token.lowercased() {
        case "enter", "return", "ret":
            return "Return"
        case "space", "spacebar":
            return "Space"
        case "backspace", "bksp", "⌫":
            return "⌫"
        case "delete", "del", "fwddelete":
            return "Delete"
        case "esc", "escape":
            return "Escape"
        case "tab":
            return "Tab"
        case "left", "←":
            return "←"
        case "right", "→":
            return "→"
        case "up", "↑":
            return "↑"
        case "down", "↓":
            return "↓"
        default:
            if token.lowercased().hasPrefix("f"),
               let fnNumber = Int(token.dropFirst()),
               (1...12).contains(fnNumber) {
                return "F\(fnNumber)"
            }
            return token
        }
    }

    private func persistOverrides() {
        let rawDictionary = Dictionary(uniqueKeysWithValues: overrides.map { ($0.key.rawValue, $0.value) })
        if rawDictionary.isEmpty {
            defaults.removeObject(forKey: DefaultsKey.overrides)
            return
        }
        if let data = try? JSONEncoder().encode(rawDictionary) {
            defaults.set(data, forKey: DefaultsKey.overrides)
        }
    }

    private static func loadOverrides(from defaults: UserDefaults) -> [AppCommandID: String] {
        guard let data = defaults.data(forKey: DefaultsKey.overrides),
              let raw = try? JSONDecoder().decode([String: String].self, from: data) else {
            return [:]
        }
        var result: [AppCommandID: String] = [:]
        for (key, value) in raw {
            if let commandID = AppCommandID(rawValue: key) {
                result[commandID] = value
            }
        }
        return result
    }

    #if os(macOS)
    /// Converts a macOS `NSEvent` key press into a canonical shortcut string.
    /// Returns `nil` for bare Escape (used to cancel recording).
    public static func shortcutString(from event: NSEvent) -> String? {
        if event.keyCode == 53, event.modifierFlags.intersection([.command, .option, .control, .shift]).isEmpty {
            return nil
        }

        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var prefix = ""
        if mods.contains(.control) { prefix += "⌃" }
        if mods.contains(.option) { prefix += "⌥" }
        if mods.contains(.shift) { prefix += "⇧" }
        if mods.contains(.command) { prefix += "⌘" }

        guard let keyName = keyLabel(for: event) else { return nil }
        return prefix + keyName
    }

    private static func keyLabel(for event: NSEvent) -> String? {
        switch event.keyCode {
        case 36, 76: return "Return"
        case 48: return "Tab"
        case 49: return "Space"
        case 51: return "⌫"
        case 117: return "Delete"
        case 123: return "←"
        case 124: return "→"
        case 125: return "↓"
        case 126: return "↑"
        case 122: return "F1"
        case 120: return "F2"
        case 99: return "F3"
        case 118: return "F4"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 100: return "F8"
        case 101: return "F9"
        case 109: return "F10"
        case 103: return "F11"
        case 111: return "F12"
        default:
            guard let chars = event.charactersIgnoringModifiers, !chars.isEmpty else {
                return nil
            }
            return chars.uppercased()
        }
    }
    #endif
}

/// Per-command keyboard shortcut editor with inline editing, macOS key-event recording,
/// duplicate conflict detection, and one-click preset resets.
public struct ShortcutEditorView: View {
    @Bindable var shortcutStore: CustomShortcutStore
    public var onPresetChange: ((KeybindingPreset) -> Void)?

    @Environment(\.colorScheme) private var colorScheme
    @State private var searchQuery = ""
    @State private var selectedCategory: CommandCategory?
    @State private var showConflictsOnly = false
    @State private var editingCommandID: AppCommandID?
    @State private var draftShortcut = ""
    @State private var recordingCommandID: AppCommandID?
    #if os(macOS)
    @State private var keyMonitor: Any?
    #endif

    public init(
        shortcutStore: CustomShortcutStore = .shared,
        onPresetChange: ((KeybindingPreset) -> Void)? = nil
    ) {
        self.shortcutStore = shortcutStore
        self.onPresetChange = onPresetChange
    }

    private var conflictCount: Int {
        shortcutStore.conflicts.count
    }

    private var visibleCommands: [AppCommand] {
        var list = CommandRegistry.search(searchQuery)
        if let selectedCategory {
            list = list.filter { $0.category == selectedCategory }
        }
        if showConflictsOnly {
            let collidingIDs = Set(shortcutStore.conflicts.values.flatMap { $0 })
            list = list.filter { collidingIDs.contains($0.id) }
        }
        return list
    }

    private var groupedSections: [(category: CommandCategory, commands: [AppCommand])] {
        CommandCategory.allCases.compactMap { category in
            let matches = visibleCommands.filter { $0.category == category }
            return matches.isEmpty ? nil : (category, matches)
        }
    }

    public var body: some View {
        VStack(spacing: 0) {
            headerControls
            Divider()
                .overlay(ExplorerTokens.divider(for: colorScheme))

            if conflictCount > 0 {
                conflictBanner
                Divider()
                    .overlay(ExplorerTokens.divider(for: colorScheme))
            }

            if groupedSections.isEmpty {
                emptyState
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: ExplorerTokens.spaceLG) {
                        ForEach(groupedSections, id: \.category) { section in
                            categorySection(section.category, commands: section.commands)
                        }
                    }
                    .padding(ExplorerTokens.spaceLG)
                }
            }
        }
        .background(ExplorerTokens.background(for: colorScheme))
        .onAppear {
            shortcutStore.reloadPresetFromDefaults()
        }
        .onDisappear {
            stopRecording()
        }
    }

    private var headerControls: some View {
        VStack(alignment: .leading, spacing: ExplorerTokens.spaceMD) {
            HStack(alignment: .center, spacing: ExplorerTokens.spaceMD) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Keyboard Shortcuts")
                        .font(.title3.weight(.semibold))
                        .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
                    Text(presetSummaryText)
                        .font(.caption)
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                }
                Spacer()
                presetButtons
            }

            HStack(spacing: ExplorerTokens.spaceSM) {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .font(.caption)
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                    TextField("Search commands…", text: $searchQuery)
                        .textFieldStyle(.plain)
                        .font(.callout)
                    if !searchQuery.isEmpty {
                        Button {
                            searchQuery = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.caption)
                                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Clear command search")
                    }
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(
                    RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                        .fill(ExplorerTokens.surface(for: colorScheme))
                )
                .overlay(
                    RoundedRectangle(cornerRadius: ExplorerTokens.controlRadius, style: .continuous)
                        .strokeBorder(ExplorerTokens.divider(for: colorScheme), lineWidth: 1)
                )

                categoryFilterMenu
            }
        }
        .padding(ExplorerTokens.spaceLG)
        .background(ExplorerTokens.surface(for: colorScheme))
    }

    private var presetSummaryText: String {
        let base = shortcutStore.preset == .macNative
            ? "Active preset: Native macOS (Default)"
            : "Active preset: Windows Explorer"
        if shortcutStore.overrideCount == 0 {
            return "\(base) · Click any shortcut to customize"
        }
        let noun = shortcutStore.overrideCount == 1 ? "override" : "overrides"
        return "\(base) · \(shortcutStore.overrideCount) custom \(noun)"
    }

    private var presetButtons: some View {
        HStack(spacing: ExplorerTokens.spaceSM) {
            Button("Reset to Native macOS (Default)") {
                cancelEditing()
                shortcutStore.resetToMacDefault()
                onPresetChange?(.macNative)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            Button("Apply Windows Explorer Preset") {
                cancelEditing()
                shortcutStore.applyWindowsExplorerPreset()
                onPresetChange?(.windowsExplorer)
            }
            .buttonStyle(.borderedProminent)
            .tint(ExplorerTokens.accent(for: colorScheme))
            .controlSize(.small)
        }
    }

    private var categoryFilterMenu: some View {
        Picker("Category", selection: $selectedCategory) {
            Text("All Categories").tag(CommandCategory?.none)
            ForEach(CommandCategory.allCases, id: \.self) { category in
                Text(category.rawValue).tag(CommandCategory?.some(category))
            }
        }
        .labelsHidden()
        .frame(maxWidth: 170)
    }

    private var conflictBanner: some View {
        HStack(spacing: ExplorerTokens.spaceSM) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(ExplorerTokens.warning)
            Text(
                "\(conflictCount) duplicate shortcut \(conflictCount == 1 ? "conflict" : "conflicts") detected."
            )
            .font(.callout.weight(.medium))
            .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))
            Spacer()
            Button(showConflictsOnly ? "Show All" : "Show Conflicts") {
                showConflictsOnly.toggle()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
        }
        .padding(.horizontal, ExplorerTokens.spaceLG)
        .padding(.vertical, 10)
        .background(ExplorerTokens.warning.opacity(0.12))
    }

    private func categorySection(_ category: CommandCategory, commands: [AppCommand]) -> some View {
        VStack(alignment: .leading, spacing: ExplorerTokens.spaceSM) {
            Text(category.rawValue.uppercased())
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                .padding(.horizontal, 4)

            VStack(spacing: 0) {
                ForEach(Array(commands.enumerated()), id: \.element.id) { index, command in
                    ShortcutCommandRow(
                        command: command,
                        effectiveShortcut: shortcutStore.effectiveShortcut(for: command.id),
                        isOverridden: shortcutStore.isOverridden(command.id),
                        conflicts: shortcutStore.conflictingCommands(for: command.id),
                        isEditing: editingCommandID == command.id,
                        isRecording: recordingCommandID == command.id,
                        draftShortcut: editingCommandID == command.id ? $draftShortcut : .constant(""),
                        onBeginEdit: { beginEdit(for: command) },
                        onToggleRecord: { toggleRecording(for: command) },
                        onSave: { saveEdit(for: command.id) },
                        onCancel: { cancelEditing() },
                        onClear: {
                            shortcutStore.clearShortcut(for: command.id)
                            cancelEditing()
                        },
                        onReset: {
                            shortcutStore.resetShortcut(for: command.id)
                            cancelEditing()
                        }
                    )

                    if index < commands.count - 1 {
                        Divider()
                            .overlay(ExplorerTokens.divider(for: colorScheme).opacity(0.7))
                            .padding(.leading, 40)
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

    private var emptyState: some View {
        VStack(spacing: 10) {
            Image(systemName: showConflictsOnly ? "checkmark.shield" : "keyboard")
                .font(.system(size: 32))
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme).opacity(0.6))
            Text(showConflictsOnly ? "No shortcut conflicts found" : "No commands match \"\(searchQuery)\"")
                .font(.callout)
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            if showConflictsOnly {
                Button("Show All Commands") {
                    showConflictsOnly = false
                }
                .buttonStyle(.bordered)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(ExplorerTokens.spaceXL)
    }

    private func beginEdit(for command: AppCommand) {
        stopRecording()
        editingCommandID = command.id
        draftShortcut = shortcutStore.effectiveShortcut(for: command.id) ?? ""
    }

    private func saveEdit(for id: AppCommandID) {
        stopRecording()
        shortcutStore.setShortcut(draftShortcut, for: id)
        editingCommandID = nil
        draftShortcut = ""
    }

    private func cancelEditing() {
        stopRecording()
        editingCommandID = nil
        draftShortcut = ""
    }

    private func toggleRecording(for command: AppCommand) {
        #if os(macOS)
        if recordingCommandID == command.id {
            stopRecording()
            return
        }
        stopRecording()
        editingCommandID = command.id
        recordingCommandID = command.id
        draftShortcut = shortcutStore.effectiveShortcut(for: command.id) ?? ""

        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            MainActor.assumeIsolated {
                if let captured = CustomShortcutStore.shortcutString(from: event) {
                    draftShortcut = captured
                    shortcutStore.setShortcut(captured, for: command.id)
                }
                stopRecording()
                editingCommandID = nil
                return nil
            }
        }
        #else
        beginEdit(for: command)
        #endif
    }

    private func stopRecording() {
        recordingCommandID = nil
        #if os(macOS)
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        #endif
    }
}

private struct ShortcutCommandRow: View {
    let command: AppCommand
    let effectiveShortcut: String?
    let isOverridden: Bool
    let conflicts: [AppCommand]
    let isEditing: Bool
    let isRecording: Bool
    @Binding var draftShortcut: String
    let onBeginEdit: () -> Void
    let onToggleRecord: () -> Void
    let onSave: () -> Void
    let onCancel: () -> Void
    let onClear: () -> Void
    let onReset: () -> Void

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        HStack(spacing: ExplorerTokens.spaceMD) {
            Image(systemName: command.symbolName)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(ExplorerTokens.accent(for: colorScheme))
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(command.title)
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(ExplorerTokens.textPrimary(for: colorScheme))

                    if isOverridden {
                        Text("Custom")
                            .font(.system(size: 9, weight: .semibold, design: .rounded))
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(ExplorerTokens.accent(for: colorScheme).opacity(0.16))
                            .foregroundStyle(ExplorerTokens.accent(for: colorScheme))
                            .clipShape(Capsule())
                    }
                }

                if !conflicts.isEmpty {
                    let names = conflicts.map(\.title).joined(separator: ", ")
                    Label("Conflicts with \(names)", systemImage: "exclamationmark.triangle.fill")
                        .font(.caption2)
                        .foregroundStyle(ExplorerTokens.warning)
                        .lineLimit(1)
                }
            }

            Spacer(minLength: 8)

            if isEditing {
                inlineEditor
            } else {
                displayControls
            }
        }
        .padding(.horizontal, ExplorerTokens.spaceMD)
        .padding(.vertical, 9)
        .background(
            conflicts.isEmpty
                ? Color.clear
                : ExplorerTokens.warning.opacity(0.06)
        )
    }

    private var inlineEditor: some View {
        HStack(spacing: 6) {
            if isRecording {
                Text("Press keys… (Esc cancels)")
                    .font(.system(size: 11, weight: .medium, design: .monospaced))
                    .foregroundStyle(ExplorerTokens.accent(for: colorScheme))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .fill(ExplorerTokens.accent(for: colorScheme).opacity(0.12))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6, style: .continuous)
                            .strokeBorder(ExplorerTokens.accent(for: colorScheme), lineWidth: 1)
                    )
            } else {
                TextField("e.g. ⌘⇧K or F2", text: $draftShortcut)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 12, design: .monospaced))
                    .frame(width: 130)
                    .onSubmit { onSave() }
            }

            #if os(macOS)
            Button(isRecording ? "Stop" : "Record") {
                onToggleRecord()
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            #endif

            if !isRecording {
                Button("Save") { onSave() }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.small)
            }

            Button("Clear") { onClear() }
                .buttonStyle(.bordered)
                .controlSize(.small)

            Button("Cancel") { onCancel() }
                .buttonStyle(.plain)
                .font(.caption)
                .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
        }
    }

    private var displayControls: some View {
        HStack(spacing: 6) {
            Button {
                onBeginEdit()
            } label: {
                ShortcutKeyCap(
                    label: effectiveShortcut ?? "Unassigned",
                    isPlaceholder: effectiveShortcut == nil,
                    hasConflict: !conflicts.isEmpty
                )
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit shortcut for \(command.title)")

            #if os(macOS)
            Button {
                onToggleRecord()
            } label: {
                Image(systemName: "record.circle")
                    .font(.system(size: 13))
                    .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
            }
            .buttonStyle(.plain)
            .help("Record shortcut key press")
            .accessibilityLabel("Record shortcut for \(command.title)")
            #endif

            if isOverridden {
                Button {
                    onReset()
                } label: {
                    Image(systemName: "arrow.counterclockwise")
                        .font(.system(size: 12))
                        .foregroundStyle(ExplorerTokens.textSecondary(for: colorScheme))
                }
                .buttonStyle(.plain)
                .help("Reset to preset default")
                .accessibilityLabel("Reset \(command.title) shortcut to default")
            }
        }
    }
}

private struct ShortcutKeyCap: View {
    let label: String
    let isPlaceholder: Bool
    let hasConflict: Bool

    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Text(label)
            .font(.system(size: 11, weight: isPlaceholder ? .regular : .semibold, design: .monospaced))
            .foregroundStyle(
                hasConflict
                    ? ExplorerTokens.warning
                    : (isPlaceholder
                        ? ExplorerTokens.textSecondary(for: colorScheme)
                        : ExplorerTokens.textPrimary(for: colorScheme))
            )
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .frame(minWidth: 74)
            .background(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(ExplorerTokens.background(for: colorScheme))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .strokeBorder(
                        hasConflict ? ExplorerTokens.warning : ExplorerTokens.divider(for: colorScheme),
                        lineWidth: 1
                    )
            )
    }
}
#endif
