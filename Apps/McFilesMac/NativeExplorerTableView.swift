// SPDX-License-Identifier: MIT
#if os(macOS)
import AppKit
import McFilesCore
import McFilesUI
import SwiftUI

/// High-performance `NSTableView` bridge (`NSViewRepresentable`) for 100k+ row 60/120fps
/// Explorer Details scrolling with sortable headers, double-click open, ghosted cut opacity,
/// and native right-click context menu.
struct NativeExplorerTableView: NSViewRepresentable {
    let items: [FileItem]
    let selectedIDs: Set<URL>
    let sortDescriptor: FileSortDescriptor
    let onSelectionChange: (Set<URL>) -> Void
    let onOpen: (FileItem) -> Void
    let onSortChange: (SortField, SortDirection) -> Void
    let onCut: (FileItem) -> Void
    let onCopy: (FileItem) -> Void
    let onDuplicate: (FileItem) -> Void
    let onCopyPath: (FileItem) -> Void
    let onProperties: (FileItem) -> Void
    let onTrash: (FileItem) -> Void
    var onDropURLs: (([URL], URL?) -> Bool)?

    private enum ColumnID {
        static let name = NSUserInterfaceItemIdentifier("name")
        static let modified = NSUserInterfaceItemIdentifier("modified")
        static let type = NSUserInterfaceItemIdentifier("type")
        static let size = NSUserInterfaceItemIdentifier("size")
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(parent: self)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false

        let tableView = NSTableView()
        tableView.usesAlternatingRowBackgroundColors = true
        tableView.allowsMultipleSelection = true
        tableView.columnAutoresizingStyle = .firstColumnOnlyAutoresizingStyle
        tableView.rowHeight = 24
        tableView.intercellSpacing = NSSize(width: 8, height: 2)
        tableView.dataSource = context.coordinator
        tableView.delegate = context.coordinator
        tableView.target = context.coordinator
        tableView.doubleAction = #selector(Coordinator.handleDoubleClick(_:))

        let nameCol = NSTableColumn(identifier: ColumnID.name)
        nameCol.title = "Name"
        nameCol.minWidth = 180
        nameCol.width = 320
        nameCol.sortDescriptorPrototype = NSSortDescriptor(key: SortField.name.rawValue, ascending: true)

        let modifiedCol = NSTableColumn(identifier: ColumnID.modified)
        modifiedCol.title = "Date Modified"
        modifiedCol.minWidth = 120
        modifiedCol.width = 155
        modifiedCol.sortDescriptorPrototype = NSSortDescriptor(key: SortField.modifiedAt.rawValue, ascending: false)

        let typeCol = NSTableColumn(identifier: ColumnID.type)
        typeCol.title = "Type"
        typeCol.minWidth = 90
        typeCol.width = 125
        typeCol.sortDescriptorPrototype = NSSortDescriptor(key: SortField.typeDescription.rawValue, ascending: true)

        let sizeCol = NSTableColumn(identifier: ColumnID.size)
        sizeCol.title = "Size"
        sizeCol.minWidth = 75
        sizeCol.width = 95
        sizeCol.sortDescriptorPrototype = NSSortDescriptor(key: SortField.sizeBytes.rawValue, ascending: false)

        tableView.addTableColumn(nameCol)
        tableView.addTableColumn(modifiedCol)
        tableView.addTableColumn(typeCol)
        tableView.addTableColumn(sizeCol)

        let menu = NSMenu()
        menu.delegate = context.coordinator
        tableView.menu = menu
        tableView.registerForDraggedTypes([.fileURL])
        tableView.setDraggingSourceOperationMask([.copy, .move], forLocal: false)
        tableView.setDraggingSourceOperationMask([.copy, .move], forLocal: true)

        scrollView.documentView = tableView
        context.coordinator.tableView = tableView
        return scrollView
    }

    func updateNSView(_ scrollView: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        coordinator.parent = self
        guard let tableView = coordinator.tableView else { return }

        let itemsChanged = coordinator.cachedItems != items
        coordinator.cachedItems = items

        if itemsChanged {
            coordinator.isSyncingSelection = true
            tableView.reloadData()
            applySelection(selectedIDs, to: tableView, items: items)
            coordinator.isSyncingSelection = false
        } else {
            coordinator.isSyncingSelection = true
            applySelection(selectedIDs, to: tableView, items: items)
            coordinator.isSyncingSelection = false
        }

        let desiredSort = NSSortDescriptor(
            key: sortDescriptor.field.rawValue,
            ascending: sortDescriptor.direction == .ascending
        )
        if tableView.sortDescriptors.first?.key != desiredSort.key ||
            tableView.sortDescriptors.first?.ascending != desiredSort.ascending {
            coordinator.isSyncingSort = true
            tableView.sortDescriptors = [desiredSort]
            coordinator.isSyncingSort = false
        }
    }

    private func applySelection(_ ids: Set<URL>, to tableView: NSTableView, items: [FileItem]) {
        let indexes = NSMutableIndexSet()
        for (idx, item) in items.enumerated() where ids.contains(item.id) {
            indexes.add(idx)
        }
        if tableView.selectedRowIndexes != indexes as IndexSet {
            tableView.selectRowIndexes(indexes as IndexSet, byExtendingSelection: false)
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSMenuDelegate {
        var parent: NativeExplorerTableView
        weak var tableView: NSTableView?
        var cachedItems: [FileItem] = []
        var isSyncingSelection = false
        var isSyncingSort = false

        init(parent: NativeExplorerTableView) {
            self.parent = parent
        }

        func numberOfRows(in tableView: NSTableView) -> Int {
            cachedItems.count
        }

        func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
            guard cachedItems.indices.contains(row), let column = tableColumn else { return nil }
            let item = cachedItems[row]
            let identifier = column.identifier

            let cell = (tableView.makeView(withIdentifier: identifier, owner: self) as? NSTableCellView) ?? makeCell(identifier: identifier)
            cell.alphaValue = item.isCutGhost ? 0.42 : (item.isHidden ? 0.65 : 1.0)

            switch identifier {
            case ColumnID.name:
                cell.textField?.stringValue = item.displayName
                cell.textField?.alignment = .left
                cell.imageView?.image = NSImage(
                    systemSymbolName: ExplorerFormatting.symbolName(for: item),
                    accessibilityDescription: item.typeDescription
                )
                cell.imageView?.contentTintColor = item.isDirectoryLike ? .controlAccentColor : .secondaryLabelColor
            case ColumnID.modified:
                cell.textField?.stringValue = ExplorerFormatting.shortDate(item.modifiedAt)
                cell.textField?.alignment = .left
                cell.textField?.textColor = .secondaryLabelColor
            case ColumnID.type:
                cell.textField?.stringValue = item.typeDescription.isEmpty ? (item.isDirectoryLike ? "Folder" : "File") : item.typeDescription
                cell.textField?.alignment = .left
                cell.textField?.textColor = .secondaryLabelColor
            case ColumnID.size:
                cell.textField?.stringValue = item.isDirectoryLike ? "—" : ExplorerFormatting.byteCount(item.sizeBytes)
                cell.textField?.alignment = .right
                cell.textField?.textColor = .secondaryLabelColor
            default:
                break
            }

            return cell
        }

        func tableViewSelectionDidChange(_ notification: Notification) {
            guard !isSyncingSelection, let tableView else { return }
            let selected = Set(tableView.selectedRowIndexes.compactMap { row in
                cachedItems.indices.contains(row) ? cachedItems[row].id : nil
            })
            parent.onSelectionChange(selected)
        }

        func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
            guard cachedItems.indices.contains(row) else { return nil }
            return cachedItems[row].url as NSURL
        }

        func tableView(
            _ tableView: NSTableView,
            validateDrop info: NSDraggingInfo,
            proposedRow row: Int,
            proposedDropOperation dropOperation: NSTableView.DropOperation
        ) -> NSDragOperation {
            guard parent.onDropURLs != nil,
                  info.draggingPasteboard.canReadObject(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) else {
                return []
            }
            if dropOperation == .on, cachedItems.indices.contains(row), !cachedItems[row].isDirectoryLike {
                tableView.setDropRow(-1, dropOperation: .on)
            }
            return .copy
        }

        func tableView(
            _ tableView: NSTableView,
            acceptDrop info: NSDraggingInfo,
            row: Int,
            dropOperation: NSTableView.DropOperation
        ) -> Bool {
            guard let handler = parent.onDropURLs,
                  let urls = info.draggingPasteboard.readObjects(
                      forClasses: [NSURL.self],
                      options: [.urlReadingFileURLsOnly: true]
                  ) as? [URL],
                  !urls.isEmpty else {
                return false
            }
            let targetDir: URL?
            if dropOperation == .on, cachedItems.indices.contains(row), cachedItems[row].isDirectoryLike {
                targetDir = cachedItems[row].url
            } else {
                targetDir = nil
            }
            return handler(urls, targetDir)
        }

        func tableView(_ tableView: NSTableView, sortDescriptorsDidChange oldDescriptors: [NSSortDescriptor]) {
            guard !isSyncingSort,
                  let descriptor = tableView.sortDescriptors.first,
                  let key = descriptor.key,
                  let field = SortField(rawValue: key) else { return }
            let direction: SortDirection = descriptor.ascending ? .ascending : .descending
            parent.onSortChange(field, direction)
        }

        @objc func handleDoubleClick(_ sender: Any?) {
            guard let tableView else { return }
            let row = tableView.clickedRow
            guard cachedItems.indices.contains(row) else { return }
            parent.onOpen(cachedItems[row])
        }

        func menuNeedsUpdate(_ menu: NSMenu) {
            menu.removeAllItems()
            guard let tableView else { return }
            let row = tableView.clickedRow
            guard cachedItems.indices.contains(row) else { return }
            let item = cachedItems[row]

            let openItem = NSMenuItem(title: "Open", action: #selector(contextOpen(_:)), keyEquivalent: "")
            openItem.target = self
            openItem.representedObject = item.url

            let cutItem = NSMenuItem(title: "Cut", action: #selector(contextCut(_:)), keyEquivalent: "")
            cutItem.target = self
            cutItem.representedObject = item.url

            let copyItem = NSMenuItem(title: "Copy", action: #selector(contextCopy(_:)), keyEquivalent: "")
            copyItem.target = self
            copyItem.representedObject = item.url

            let dupItem = NSMenuItem(title: "Duplicate", action: #selector(contextDuplicate(_:)), keyEquivalent: "")
            dupItem.target = self
            dupItem.representedObject = item.url

            let copyPathItem = NSMenuItem(title: "Copy Path", action: #selector(contextCopyPath(_:)), keyEquivalent: "")
            copyPathItem.target = self
            copyPathItem.representedObject = item.url

            let infoItem = NSMenuItem(title: "Properties / Get Info", action: #selector(contextInfo(_:)), keyEquivalent: "")
            infoItem.target = self
            infoItem.representedObject = item.url

            let trashItem = NSMenuItem(title: "Move to Trash", action: #selector(contextTrash(_:)), keyEquivalent: "")
            trashItem.target = self
            trashItem.representedObject = item.url

            menu.addItem(openItem)
            menu.addItem(.separator())
            menu.addItem(cutItem)
            menu.addItem(copyItem)
            menu.addItem(dupItem)
            menu.addItem(.separator())
            menu.addItem(copyPathItem)
            menu.addItem(infoItem)
            menu.addItem(.separator())
            menu.addItem(trashItem)
        }

        private func item(from sender: NSMenuItem) -> FileItem? {
            guard let url = sender.representedObject as? URL else { return nil }
            return cachedItems.first { $0.url == url }
        }

        @objc private func contextOpen(_ sender: NSMenuItem) {
            if let target = item(from: sender) { parent.onOpen(target) }
        }
        @objc private func contextCut(_ sender: NSMenuItem) {
            if let target = item(from: sender) { parent.onCut(target) }
        }
        @objc private func contextCopy(_ sender: NSMenuItem) {
            if let target = item(from: sender) { parent.onCopy(target) }
        }
        @objc private func contextDuplicate(_ sender: NSMenuItem) {
            if let target = item(from: sender) { parent.onDuplicate(target) }
        }
        @objc private func contextCopyPath(_ sender: NSMenuItem) {
            if let target = item(from: sender) { parent.onCopyPath(target) }
        }
        @objc private func contextInfo(_ sender: NSMenuItem) {
            if let target = item(from: sender) { parent.onProperties(target) }
        }
        @objc private func contextTrash(_ sender: NSMenuItem) {
            if let target = item(from: sender) { parent.onTrash(target) }
        }

        private func makeCell(identifier: NSUserInterfaceItemIdentifier) -> NSTableCellView {
            let cell = NSTableCellView()
            cell.identifier = identifier

            let textField = NSTextField(labelWithString: "")
            textField.lineBreakMode = .byTruncatingMiddle
            textField.translatesAutoresizingMaskIntoConstraints = false
            cell.addSubview(textField)
            cell.textField = textField

            if identifier == ColumnID.name {
                let imageView = NSImageView()
                imageView.translatesAutoresizingMaskIntoConstraints = false
                cell.addSubview(imageView)
                cell.imageView = imageView

                NSLayoutConstraint.activate([
                    imageView.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                    imageView.centerYAnchor.constraint(equalTo: cell.centerYAnchor),
                    imageView.widthAnchor.constraint(equalToConstant: 16),
                    imageView.heightAnchor.constraint(equalToConstant: 16),
                    textField.leadingAnchor.constraint(equalTo: imageView.trailingAnchor, constant: 6),
                    textField.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                    textField.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
                ])
            } else {
                NSLayoutConstraint.activate([
                    textField.leadingAnchor.constraint(equalTo: cell.leadingAnchor, constant: 4),
                    textField.trailingAnchor.constraint(equalTo: cell.trailingAnchor, constant: -4),
                    textField.centerYAnchor.constraint(equalTo: cell.centerYAnchor)
                ])
            }

            return cell
        }
    }
}
#endif
