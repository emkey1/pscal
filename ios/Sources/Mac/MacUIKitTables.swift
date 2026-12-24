// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// The tables Workspace uses. One section, rows of one height, and only the rows on screen have
// views. See MacUIKitViews.

import AppKit

extension IndexPath {
    init(row: Int, section: Int) {
        self.init(item: row, section: section)
    }
    var row: Int { item }
}

@MainActor
protocol UITableViewDataSource: AnyObject {
    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell
    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool
    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath)
}

extension UITableViewDataSource {
    func tableView(_ tableView: UITableView, canEditRowAt indexPath: IndexPath) -> Bool { true }
    func tableView(_ tableView: UITableView, commit editingStyle: UITableViewCell.EditingStyle, forRowAt indexPath: IndexPath) {}
}

@MainActor
protocol UITableViewDelegate: UIScrollViewDelegate {
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath)
    func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle
    func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration?
    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration?
}

extension UITableViewDelegate {
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {}
    /// None unless a table says so: with one, a row can be deleted.
    func tableView(_ tableView: UITableView, editingStyleForRowAt indexPath: IndexPath) -> UITableViewCell.EditingStyle { .none }
    func tableView(_ tableView: UITableView, contextMenuConfigurationForRowAt indexPath: IndexPath, point: CGPoint) -> UIContextMenuConfiguration? { nil }
    func tableView(_ tableView: UITableView, trailingSwipeActionsConfigurationForRowAt indexPath: IndexPath) -> UISwipeActionsConfiguration? { nil }
}

struct UIContextMenuConfiguration {
    let actionProvider: ([UIMenuElement]) -> UIMenu?

    init(identifier: NSCopying?, previewProvider: (() -> UIViewController?)?, actionProvider: @escaping ([UIMenuElement]) -> UIMenu?) {
        self.actionProvider = actionProvider
    }
}

final class UISwipeActionsConfiguration {
    let actions: [UIContextualAction]
    var performsFirstActionWithFullSwipe = true
    init(actions: [UIContextualAction]) { self.actions = actions }
}

final class UIContextualAction {
    enum Style { case normal, destructive }
    typealias Handler = (UIContextualAction, UIView, @escaping (Bool) -> Void) -> Void
    let style: Style
    let title: String?
    let handler: Handler
    var image: UIImage?
    var backgroundColor: UIColor?

    init(style: Style, title: String?, handler: @escaping Handler) {
        self.style = style
        self.title = title
        self.handler = handler
    }
}

// MARK: - Dragging rows

final class UIDragItem {
    var localObject: Any?
    init(itemProvider: NSItemProvider) {}
}

/// A drag that starts and ends in this app.
final class UIDragSession {
    let items: [UIDragItem]
    init(items: [UIDragItem]) { self.items = items }
}

final class UIDropSession {
    let localDragSession: UIDragSession?
    var items: [UIDragItem] { localDragSession?.items ?? [] }
    init(_ session: UIDragSession) { localDragSession = session }
}

enum UIDropOperation { case cancel, forbidden, copy, move }

class UIDropProposal {
    let operation: UIDropOperation
    init(operation: UIDropOperation) { self.operation = operation }
}

final class UITableViewDropProposal: UIDropProposal {
    enum Intent { case unspecified, insertAtDestinationIndexPath, insertIntoDestinationIndexPath }
    let intent: Intent
    init(operation: UIDropOperation, intent: Intent) {
        self.intent = intent
        super.init(operation: operation)
    }
}

@MainActor
struct UITableViewDropCoordinator {
    struct Item {
        let dragItem: UIDragItem
        let sourceIndexPath: IndexPath?
    }
    let items: [Item]
    let destinationIndexPath: IndexPath?
    func drop(_ item: UIDragItem, toRowAt indexPath: IndexPath) {}
}

@MainActor
protocol UITableViewDragDelegate: AnyObject {
    func tableView(_ tableView: UITableView, itemsForBeginning session: UIDragSession, at indexPath: IndexPath) -> [UIDragItem]
}

@MainActor
protocol UITableViewDropDelegate: AnyObject {
    func tableView(_ tableView: UITableView, canHandle session: UIDropSession) -> Bool
    func tableView(_ tableView: UITableView, dropSessionDidUpdate session: UIDropSession, withDestinationIndexPath destinationIndexPath: IndexPath?) -> UITableViewDropProposal
    func tableView(_ tableView: UITableView, performDropWith coordinator: UITableViewDropCoordinator)
}

@MainActor
protocol UIDropInteractionDelegate: AnyObject {
    func dropInteraction(_ interaction: UIDropInteraction, canHandle session: UIDropSession) -> Bool
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidUpdate session: UIDropSession) -> UIDropProposal
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidEnter session: UIDropSession)
    func dropInteraction(_ interaction: UIDropInteraction, sessionDidExit session: UIDropSession)
    func dropInteraction(_ interaction: UIDropInteraction, performDrop session: UIDropSession)
}

final class UIDropInteraction {
    weak var delegate: UIDropInteractionDelegate?
    weak var view: UIView?
    init(delegate: UIDropInteractionDelegate) { self.delegate = delegate }
}

// MARK: - A row

class UITableViewCell: UIView {
    enum CellStyle { case `default`, subtitle }
    enum EditingStyle { case none, delete, insert }
    enum AccessoryType { case none, disclosureIndicator, checkmark }
    enum SelectionStyle { case none, `default` }

    let reuseIdentifier: String?
    let contentView = UIView()
    private let style: CellStyle
    private let title = UILabel()
    private let detail = UILabel()
    private let picture = UIImageView()
    private let chevron = UIImageView()
    private let deleteButton = UIButton(type: .system)
    private let hairline = UIView()
    fileprivate weak var table: UITableView?
    fileprivate(set) var row = 0

    var textLabel: UILabel? { title }
    var detailTextLabel: UILabel? { style == .subtitle ? detail : nil }
    var imageView: UIImageView? { picture }
    var selectionStyle = SelectionStyle.default
    var accessoryType = AccessoryType.none {
        didSet {
            chevron.image = accessoryType == .none ? nil
                : UIImage(systemName: accessoryType == .checkmark ? "checkmark" : "chevron.right",
                          withConfiguration: UIImage.SymbolConfiguration(pointSize: 11, weight: .semibold))
            needsLayout = true
        }
    }
    var accessoryView: UIView? {
        didSet { swap(oldValue, for: accessoryView) }
    }
    var editingAccessoryView: UIView? {
        didSet { swap(oldValue, for: editingAccessoryView) }
    }

    required init(style: CellStyle, reuseIdentifier: String?) {
        self.style = style
        self.reuseIdentifier = reuseIdentifier
        super.init(frame: .zero)
        title.font = .systemFont(ofSize: 14)
        detail.font = .systemFont(ofSize: 11)
        chevron.tintColor = .tertiaryLabelColor
        deleteButton.setImage(UIImage(systemName: "minus.circle.fill", withConfiguration: .init(pointSize: 16, weight: .regular)), for: .normal)
        deleteButton.tintColor = .systemRed
        deleteButton.accessibilityLabel = "Delete"
        deleteButton.addAction(UIAction(title: "") { [weak self] _ in
            guard let self else { return }
            self.table?.deleteRequested(self.row)
        }, for: .touchUpInside)
        [contentView, picture, title, detail, chevron, deleteButton, hairline].forEach(addSubview)
        contentView.isHidden = true
        for label in [title, detail] { label.setAccessibilityElement(false) }
        setAccessibilityElement(true)
        setAccessibilityRole(.button)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    private func swap(_ old: UIView?, for new: UIView?) {
        guard old !== new else { return }
        old?.removeFromSuperview()
        if let new { addSubview(new) }
        needsLayout = true
    }

    fileprivate func refresh() {
        needsLayout = true
        needsDisplay = true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let editing = table?.isEditing == true && table?.editingStyle(forRow: row) == .delete
        deleteButton.isHidden = !editing
        var left: CGFloat = 12
        if editing {
            deleteButton.frame = CGRect(x: 6, y: 0, width: 28, height: bounds.height)
            left = 40
        }
        var right = bounds.width - 12
        accessoryView?.isHidden = editing
        editingAccessoryView?.isHidden = !editing
        if let accessory = editing ? editingAccessoryView : accessoryView {
            let size = accessory.frame.size
            accessory.frame = CGRect(x: right - size.width, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
            right -= size.width + 8
        } else if let size = chevron.image?.size, !editing {
            chevron.frame = CGRect(x: right - size.width, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
            right -= size.width + 8
        }
        chevron.isHidden = chevron.image == nil || editing
        picture.isHidden = picture.image == nil
        if let size = picture.image?.size {
            let side: CGFloat = 24
            let scale = min(1, side / max(size.width, size.height, 1))
            let shown = CGSize(width: size.width * scale, height: size.height * scale)
            picture.frame = CGRect(x: left + (side - shown.width) / 2, y: (bounds.height - shown.height) / 2, width: shown.width, height: shown.height)
            left += side + 10
        }
        let width = max(0, right - left)
        let above = title.intrinsicContentSize.height
        let below = style == .subtitle && detail.text?.isEmpty == false ? detail.intrinsicContentSize.height : 0
        detail.isHidden = below == 0
        let top = ((bounds.height - above - below) / 2).rounded()
        title.frame = CGRect(x: left, y: top, width: width, height: above)
        detail.frame = CGRect(x: left, y: top + above, width: width, height: below)
        let inset = table?.separatorInset.left ?? 12
        let thickness = 1 / traitCollection.displayScale
        hairline.frame = CGRect(x: inset, y: bounds.height - thickness, width: max(0, bounds.width - inset), height: thickness)
        hairline.backgroundColor = table?.separatorColor ?? .separatorColor
    }

    override func accessibilityLabel() -> String? {
        super.accessibilityLabel() ?? [title.text, detail.text].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: ", ")
    }

    override func accessibilityPerformPress() -> Bool {
        table?.rowChosen(row)
        return true
    }

    // MARK: The mouse

    private var pressedAt: CGPoint?
    fileprivate var shade: UIColor? {
        didSet { layer?.backgroundColor = (shade ?? backgroundColor)?.cgColor }
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard let hit = super.hitTest(point) else { return nil }
        return hit is UIControl ? hit : self
    }

    override func mouseDown(with event: NSEvent) {
        pressedAt = event.locationInWindow
        if selectionStyle != .none { shade = NSColor.secondaryLabelColor.withAlphaComponent(0.18) }
    }

    override func mouseDragged(with event: NSEvent) {
        guard let pressedAt, let table else { return }
        let point = event.locationInWindow
        if !table.isDraggingRow, hypot(point.x - pressedAt.x, point.y - pressedAt.y) > 4 {
            shade = nil
            guard table.beginDrag(ofRow: row) else { return }
        }
        table.drag(to: point)
    }

    override func mouseUp(with event: NSEvent) {
        guard pressedAt != nil else { return }
        pressedAt = nil
        shade = nil
        if let table, table.isDraggingRow {
            table.endDrag(at: event.locationInWindow)
        } else if bounds.contains(convert(event.locationInWindow, from: nil)) {
            table?.rowChosen(row)
        }
    }

    /// A swipe's actions are in the menu too. Few would think to swipe a row on a Mac.
    override func menu(for event: NSEvent) -> NSMenu? {
        table?.menu(forRow: row, at: event)
    }
}

// MARK: - The table

class UITableView: UIScrollView {
    enum Style { case plain, grouped, insetGrouped }
    enum ScrollPosition { case none, top, middle, bottom }
    enum RowAnimation { case automatic, fade, none }

    weak var dataSource: UITableViewDataSource? { didSet { reloadData() } }
    private weak var rowDelegate: UITableViewDelegate?
    override weak var delegate: UIScrollViewDelegate? { didSet { rowDelegate = delegate as? UITableViewDelegate } }

    var rowHeight: CGFloat = 40 { didSet { if rowHeight != oldValue { layoutRows(rebuild: false) } } }
    var estimatedRowHeight: CGFloat = 0
    var separatorColor: UIColor? { didSet { shown.values.forEach { $0.refresh() } } }
    var separatorInset = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 0)
    var allowsSelectionDuringEditing = false
    var tableFooterView: UIView?
    weak var dragDelegate: UITableViewDragDelegate?
    weak var dropDelegate: UITableViewDropDelegate?
    var dragInteractionEnabled = false
    private(set) var isEditing = false

    var backgroundView: UIView? {
        didSet {
            guard oldValue !== backgroundView else { return }
            oldValue?.removeFromSuperview()
            guard let backgroundView else { return }
            backgroundView.frame = bounds
            backgroundView.autoresizingMask = [.width, .height]
            // Behind the rows, and still where a spinner or a message can be seen.
            scroller.superview?.addSubview(backgroundView, positioned: .below, relativeTo: scroller)
        }
    }

    private var rowCount = 0
    private var shown: [Int: UITableViewCell] = [:]
    private var spare: [String: [UITableViewCell]] = [:]
    private var classes: [String: UITableViewCell.Type] = [:]
    private lazy var height = documentContent.heightAnchor.constraint(equalToConstant: 0)

    init(frame: CGRect, style: Style) {
        super.init(frame: frame)
        contentMode = .redraw
        height.priority = UILayoutPriority(900)
        height.isActive = true
        scroller.hasHorizontalScroller = false
        setAccessibilityRole(.list)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    // MARK: Rows

    func register(_ type: UITableViewCell.Type, forCellReuseIdentifier identifier: String) {
        classes[identifier] = type
    }

    func dequeueReusableCell(withIdentifier identifier: String) -> UITableViewCell? {
        spare[identifier]?.popLast()
    }

    func dequeueReusableCell(withIdentifier identifier: String, for indexPath: IndexPath) -> UITableViewCell {
        dequeueReusableCell(withIdentifier: identifier)
            ?? (classes[identifier] ?? UITableViewCell.self).init(style: .default, reuseIdentifier: identifier)
    }

    func reloadData() {
        rowCount = dataSource?.tableView(self, numberOfRowsInSection: 0) ?? 0
        layoutRows(rebuild: true)
    }

    func numberOfRows(inSection section: Int) -> Int { rowCount }

    private func retire(_ row: Int) {
        guard let cell = shown.removeValue(forKey: row) else { return }
        cell.removeFromSuperview()
        if let identifier = cell.reuseIdentifier, spare[identifier, default: []].count < 40 {
            spare[identifier, default: []].append(cell)
        }
    }

    private func layoutRows(rebuild: Bool) {
        let total = CGFloat(rowCount) * rowHeight
        if height.constant != total {
            height.constant = total
            // Now, or an offset set next is held to the old height.
            documentContent.setFrameSize(CGSize(width: documentContent.frame.width, height: total))
        }
        if rebuild { Array(shown.keys).forEach(retire) }
        guard rowCount > 0, rowHeight > 0, let dataSource, bounds.width > 0 else {
            Array(shown.keys).forEach(retire)
            return
        }
        // A table that doesn't scroll is as tall as its rows, whatever it's been laid out to yet.
        let visible = isScrollEnabled ? CGRect(origin: contentOffset, size: scroller.contentSize) : CGRect(x: 0, y: 0, width: 1, height: total)
        let first = max(0, min(rowCount - 1, Int(visible.minY / rowHeight) - 2))
        let last = max(first, min(rowCount - 1, Int(visible.maxY / rowHeight) + 2))
        for row in Array(shown.keys) where row < first || row > last { retire(row) }
        for row in first...last {
            let cell: UITableViewCell
            if let there = shown[row] {
                cell = there
            } else {
                cell = dataSource.tableView(self, cellForRowAt: IndexPath(row: row, section: 0))
                cell.table = self
                cell.row = row
                cell.shade = nil
                shown[row] = cell
                documentContent.addSubview(cell)
                cell.refresh()
            }
            let frame = CGRect(x: 0, y: CGFloat(row) * rowHeight, width: bounds.width, height: rowHeight)
            if cell.frame != frame { cell.frame = frame }
        }
    }

    override func didScroll() { layoutRows(rebuild: false) }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        layoutRows(rebuild: false)
    }

    func scrollToRow(at indexPath: IndexPath, at position: ScrollPosition, animated: Bool) {
        setContentOffset(CGPoint(x: 0, y: CGFloat(indexPath.row) * rowHeight), animated: false)
    }

    func deselectRow(at indexPath: IndexPath, animated: Bool) {}
    func deleteRows(at indexPaths: [IndexPath], with animation: RowAnimation) { reloadData() }
    func moveRow(at from: IndexPath, to: IndexPath) { reloadData() }

    func setEditing(_ editing: Bool, animated: Bool) {
        isEditing = editing
        shown.values.forEach { $0.refresh() }
    }

    fileprivate func editingStyle(forRow row: Int) -> UITableViewCell.EditingStyle {
        rowDelegate?.tableView(self, editingStyleForRowAt: IndexPath(row: row, section: 0)) ?? .none
    }

    // MARK: What's done to a row

    fileprivate func rowChosen(_ row: Int) {
        guard row < rowCount, !isEditing || allowsSelectionDuringEditing else { return }
        rowDelegate?.tableView(self, didSelectRowAt: IndexPath(row: row, section: 0))
    }

    fileprivate func deleteRequested(_ row: Int) {
        guard row < rowCount else { return }
        dataSource?.tableView(self, commit: .delete, forRowAt: IndexPath(row: row, section: 0))
    }

    fileprivate func menu(forRow row: Int, at event: NSEvent) -> NSMenu? {
        guard row < rowCount, let rowDelegate else { return nil }
        let path = IndexPath(row: row, section: 0)
        let point = convert(event.locationInWindow, from: nil)
        let menu = rowDelegate.tableView(self, contextMenuConfigurationForRowAt: path, point: point)?.actionProvider([]) ?? UIMenu(title: "", children: [])
        let there = Set(menu.items.map(\.title))
        for action in rowDelegate.tableView(self, trailingSwipeActionsConfigurationForRowAt: path)?.actions ?? [] {
            guard let title = action.title, !there.contains(title) else { continue }
            menu.addItem(UIAction(title: title, attributes: action.style == .destructive ? .destructive : []) { [weak self] _ in
                guard let self else { return }
                action.handler(action, self) { _ in }
            }.menuItem())
        }
        if !isEditing, there.isEmpty, menu.items.isEmpty, editingStyle(forRow: row) == .delete {
            menu.addItem(UIAction(title: "Delete", attributes: .destructive) { [weak self] _ in self?.deleteRequested(row) }.menuItem())
        }
        return menu.items.isEmpty ? nil : menu
    }

    // MARK: Dragging a row

    private var dragSession: UIDragSession?
    private var dragSource = 0
    private var dragTarget: IndexPath?
    private weak var dragOver: UIDropInteraction?
    private let dragMark = UIView()
    private var dragPicture: NSImageView?
    var isDraggingRow: Bool { dragSession != nil }

    fileprivate func beginDrag(ofRow row: Int) -> Bool {
        guard dragInteractionEnabled, let dragDelegate, let cell = shown[row] else { return false }
        let items = dragDelegate.tableView(self, itemsForBeginning: UIDragSession(items: []), at: IndexPath(row: row, section: 0))
        guard !items.isEmpty else { return false }
        let session = UIDragSession(items: items)
        guard dropDelegate?.tableView(self, canHandle: UIDropSession(session)) == true else { return false }
        dragSession = session
        dragSource = row
        if let root = window?.contentView, let picture = cell.bitmapImageRepForCachingDisplay(in: cell.bounds) {
            cell.cacheDisplay(in: cell.bounds, to: picture)
            let image = NSImage(size: cell.bounds.size)
            image.addRepresentation(picture)
            let view = NSImageView(image: image)
            view.frame.size = cell.bounds.size
            view.alphaValue = 0.75
            root.addSubview(view)
            dragPicture = view
        }
        cell.alphaValue = 0.35
        return true
    }

    /// The interaction under the pointer, such as the Launcher's Back row.
    private func dropInteraction(at point: CGPoint, for session: UIDropSession) -> UIDropInteraction? {
        guard let content = window?.contentView else { return nil }
        var view = content.hitTest(content.superview?.convert(point, from: nil) ?? point)
        while let current = view {
            if let found = (current as? UIView)?.dropInteractions.first(where: { $0.delegate?.dropInteraction($0, canHandle: session) == true }) {
                return found
            }
            view = current.superview
        }
        return nil
    }

    fileprivate func drag(to point: CGPoint) {
        guard let dragSession else { return }
        let session = UIDropSession(dragSession)
        if let dragPicture, let root = dragPicture.superview {
            let place = root.convert(point, from: nil)
            dragPicture.setFrameOrigin(CGPoint(x: place.x + 6, y: place.y - (root.isFlipped ? 0 : dragPicture.frame.height)))
        }
        let over = dropInteraction(at: point, for: session)
        if over !== dragOver {
            if let dragOver { dragOver.delegate?.dropInteraction(dragOver, sessionDidExit: session) }
            if let over { over.delegate?.dropInteraction(over, sessionDidEnter: session) }
            dragOver = over
        }
        let place = documentContent.convert(point, from: nil)
        dragTarget = nil
        dragMark.removeFromSuperview()
        guard over == nil, documentContent.bounds.insetBy(dx: 0, dy: -rowHeight).contains(place), rowCount > 0 else { return }
        let target = IndexPath(row: min(max(Int(place.y / rowHeight), 0), rowCount - 1), section: 0)
        dragTarget = target
        let proposal = dropDelegate?.tableView(self, dropSessionDidUpdate: session, withDestinationIndexPath: target)
        let top = CGFloat(target.row) * rowHeight
        dragMark.backgroundColor = NSColor.controlAccentColor.withAlphaComponent(proposal?.intent == .insertIntoDestinationIndexPath ? 0.25 : 0.9)
        if proposal?.intent == .insertIntoDestinationIndexPath {
            dragMark.frame = CGRect(x: 0, y: top, width: bounds.width, height: rowHeight)
        } else {
            dragMark.frame = CGRect(x: 0, y: target.row > dragSource ? top + rowHeight - 2 : top, width: bounds.width, height: 2)
        }
        documentContent.addSubview(dragMark)
    }

    fileprivate func endDrag(at point: CGPoint) {
        guard let dragSession, let item = dragSession.items.first else { return }
        drag(to: point)
        let session = UIDropSession(dragSession)
        let target = dragTarget, over = dragOver, source = dragSource
        self.dragSession = nil
        dragTarget = nil
        dragOver = nil
        dragMark.removeFromSuperview()
        dragPicture?.removeFromSuperview()
        dragPicture = nil
        shown[source]?.alphaValue = 1
        if let over {
            over.delegate?.dropInteraction(over, performDrop: session)
        } else if let target {
            let from = UITableViewDropCoordinator.Item(dragItem: item, sourceIndexPath: IndexPath(row: source, section: 0))
            dropDelegate?.tableView(self, performDropWith: UITableViewDropCoordinator(items: [from], destinationIndexPath: target))
        }
    }
}
