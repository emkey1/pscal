// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// View controllers and what they present, as a Mac shows it: an alert is a sheet, an action
// sheet a menu, a popover an NSPopover and a form a sheet of its own. See MacUIKitViews.

import AppKit
import AVKit
import IOKit.ps
import SwiftUI

enum UIModalPresentationStyle { case automatic, none, popover, formSheet, pageSheet, fullScreen }

class UIPresentationController {}

@MainActor
protocol UIPopoverPresentationControllerDelegate: AnyObject {}

struct UIPopoverArrowDirection: OptionSet {
    let rawValue: Int
    static let up = UIPopoverArrowDirection(rawValue: 1)
    static let down = UIPopoverArrowDirection(rawValue: 2)
    static let any: UIPopoverArrowDirection = [.up, .down]
}

final class UIPopoverPresentationController: UIPresentationController {
    weak var sourceView: UIView?
    var sourceRect = CGRect.zero
    var permittedArrowDirections = UIPopoverArrowDirection.any
    weak var delegate: UIPopoverPresentationControllerDelegate?
    var backgroundColor: UIColor?
}

// MARK: - View controller

class UIViewController: NSResponder {
    init(nibName: String?, bundle: Bundle?) {
        super.init()
    }

    override init() {
        super.init()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    // MARK: Its view

    private(set) var viewIfLoaded: UIView?
    var isViewLoaded: Bool { viewIfLoaded != nil }
    private var isLoading = false

    var view: UIView! {
        get {
            loadViewIfNeeded()
            return viewIfLoaded
        }
        set {
            viewIfLoaded = newValue
            newValue?.viewController = self
        }
    }

    func loadView() {
        view = UIView(frame: CGRect(x: 0, y: 0, width: 640, height: 480))
    }

    func loadViewIfNeeded() {
        guard viewIfLoaded == nil, !isLoading else { return }
        isLoading = true
        loadView()
        isLoading = false
        applyStyle()
        viewDidLoad()
    }

    func viewDidLoad() {}
    func viewWillAppear(_ animated: Bool) {}
    func viewDidAppear(_ animated: Bool) {}
    func viewWillDisappear(_ animated: Bool) {}
    func viewDidDisappear(_ animated: Bool) {}
    func viewDidLayoutSubviews() {}

    private var hasAppeared = false

    func viewWillMove(toWindow window: NSWindow?) {
        if window != nil, !hasAppeared {
            viewWillAppear(false)
        } else if window == nil, hasAppeared {
            viewWillDisappear(false)
            // A window keeps hold of its first responder only while that's a view of its own.
            if viewIfLoaded?.window?.firstResponder === self { viewIfLoaded?.window?.makeFirstResponder(nil) }
        }
    }

    func viewDidMoveToWindow() {
        let shown = viewIfLoaded?.window != nil
        guard shown != hasAppeared else { return }
        hasAppeared = shown
        if shown {
            viewDidAppear(false)
        } else {
            viewDidDisappear(false)
        }
    }

    var overrideUserInterfaceStyle = UIUserInterfaceStyle.unspecified { didSet { applyStyle() } }

    private func applyStyle() {
        switch overrideUserInterfaceStyle {
        case .unspecified: viewIfLoaded?.appearance = nil
        case .light: viewIfLoaded?.appearance = NSAppearance(named: .aqua)
        case .dark: viewIfLoaded?.appearance = NSAppearance(named: .darkAqua)
        }
    }

    var traitCollection: UITraitCollection { view.traitCollection }

    // MARK: Parents and children

    private(set) weak var parent: UIViewController?
    private(set) var children: [UIViewController] = []

    func addChild(_ child: UIViewController) {
        child.willMove(toParent: self)
        child.parent?.children.removeAll { $0 === child }
        children.append(child)
        child.parent = self
    }

    func removeFromParent() {
        parent?.children.removeAll { $0 === self }
        parent = nil
        didMove(toParent: nil)
    }

    func willMove(toParent parent: UIViewController?) {}
    func didMove(toParent parent: UIViewController?) {}

    private var root: UIViewController { parent?.root ?? self }
    private var lineage: [UIViewController] { [self] + (parent?.lineage ?? []) }

    // MARK: Keyboard

    var keyCommands: [UIKeyCommand]? { nil }
    var canBecomeFirstResponder: Bool { false }
    override var acceptsFirstResponder: Bool { canBecomeFirstResponder }
    var isFirstResponder: Bool { viewIfLoaded?.window?.firstResponder === self }
    private var isChangingResponder = false

    @discardableResult
    override func becomeFirstResponder() -> Bool {
        guard canBecomeFirstResponder, let window = viewIfLoaded?.window else { return false }
        guard !isChangingResponder, window.firstResponder !== self else { return true }
        isChangingResponder = true
        defer { isChangingResponder = false }
        return window.makeFirstResponder(self)
    }

    @discardableResult
    override func resignFirstResponder() -> Bool {
        guard !isChangingResponder, let window = viewIfLoaded?.window, window.firstResponder === self else { return true }
        isChangingResponder = true
        defer { isChangingResponder = false }
        return window.makeFirstResponder(nil)
    }

    override var nextResponder: NSResponder? {
        get { viewIfLoaded?.superview ?? super.nextResponder }
        set { super.nextResponder = newValue }
    }

    /// A key nothing had a use for. It isn't worth a beep: on iOS it's nothing at all.
    override func keyDown(with event: NSEvent) {}

    // MARK: Titles and bars

    var title: String? { didSet { navigationItem.changed() } }
    lazy var navigationItem = UINavigationItem()
    var navigationController: UINavigationController? {
        lineage.dropFirst().lazy.compactMap { $0 as? UINavigationController }.first
    }

    // MARK: Presenting

    var preferredContentSize = CGSize.zero
    var modalPresentationStyle = UIModalPresentationStyle.automatic
    var definesPresentationContext = false
    lazy var popoverPresentationController: UIPopoverPresentationController? = UIPopoverPresentationController()

    private var presented: UIViewController?
    private weak var presenter: UIViewController?
    /// Whose `presented` this is. The presenter may have left the tree since.
    private weak var holder: UIViewController?
    private(set) var isBeingPresented = false
    private(set) var isBeingDismissed = false
    private var whenDismissed: [() -> Void] = []

    var presentedViewController: UIViewController? { root.presented }
    var presentingViewController: UIViewController? { root.presenter }

    func present(_ controller: UIViewController, animated: Bool, completion: (() -> Void)? = nil) {
        let root = self.root
        guard root.presented == nil, let window = viewIfLoaded?.window else {
            NSLog("PSCAL: %@ can't present %@ now", String(describing: type(of: self)), String(describing: type(of: controller)))
            return
        }
        root.presented = controller
        controller.presenter = self
        controller.holder = root
        controller.isBeingDismissed = false
        controller.show(from: self, in: window)
        completion?()
    }

    /// What this presented, or else this, if it was presented itself.
    func dismiss(animated: Bool, completion: (() -> Void)? = nil) {
        guard let target = presentedViewController ?? (root.presenter == nil ? nil : root) else {
            completion?()
            return
        }
        if let completion { target.whenDismissed.append(completion) }
        guard !target.isBeingDismissed else { return }
        target.presented?.dismiss(animated: false)
        target.isBeingDismissed = true
        target.hide()
    }

    private var sheet: NSWindow?
    private var popover: NSPopover?
    /// What closes the popover: see `watchForClosing`.
    private var closers: [Any] = []

    fileprivate func show(from presenter: UIViewController, in window: NSWindow) {
        loadViewIfNeeded()
        if modalPresentationStyle == .popover, let source = popoverPresentationController?.sourceView, source.window != nil {
            let holder = NSViewController()
            holder.view = view
            let popover = NSPopover()
            popover.contentViewController = holder
            popover.contentSize = preferredContentSize
            // Not `transient`. In an app that is in front, AppKit then sometimes closed it on the
            // click that was choosing something in it, and told nobody.
            popover.behavior = .applicationDefined
            // It's a menu here, and what was picked waits for it to be gone.
            popover.animates = false
            popover.appearance = view.appearance ?? source.effectiveAppearance
            popover.delegate = self
            self.popover = popover
            let below = popoverPresentationController?.permittedArrowDirections.contains(.up) == true
            popover.show(relativeTo: popoverPresentationController?.sourceRect ?? source.bounds, of: source, preferredEdge: below ? .maxY : .minY)
            watchForClosing()
            return
        }
        let wanted = preferredContentSize == .zero ? CGSize(width: 520, height: 560) : preferredContentSize
        let room = window.contentLayoutRect.size
        let size = CGSize(width: min(wanted.width, max(320, room.width - 40)), height: min(wanted.height, max(240, room.height - 20)))
        let sheet = NSWindow(contentRect: CGRect(origin: .zero, size: size), styleMask: [.titled, .resizable], backing: .buffered, defer: true)
        sheet.isReleasedWhenClosed = false
        sheet.appearance = view.appearance
        view.translatesAutoresizingMaskIntoConstraints = true
        sheet.contentView = view
        sheet.setContentSize(size)
        self.sheet = sheet
        window.beginSheet(sheet) { [weak self] _ in self?.finished() }
    }

    /// A click anywhere else, Escape, or another app coming to the front puts a popover away. The
    /// click still does what it does, so one on another menu's button opens that menu.
    private func watchForClosing() {
        let events = NSEvent.addLocalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown, .otherMouseDown, .keyDown]) { [weak self] event in
            MainActor.assumeIsolated {
                guard let self, let own = self.viewIfLoaded?.window else { return event }
                if event.type == .keyDown {
                    guard event.keyCode == 53 else { return event }
                    self.dismiss(animated: false)
                    return nil
                }
                if event.window !== own { self.dismiss(animated: false) }
                return event
            }
        }
        let away = NotificationCenter.default.addObserver(forName: NSApplication.didResignActiveNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.dismiss(animated: false) }
        }
        closers = [events, away].compactMap { $0 }
    }

    private func stopWatching() {
        if let events = closers.first { NSEvent.removeMonitor(events) }
        closers.dropFirst().forEach(NotificationCenter.default.removeObserver)
        closers = []
    }

    fileprivate func hide() {
        if let sheet {
            sheet.sheetParent?.endSheet(sheet)
        } else if let popover {
            // Closed while it is still opening, it doesn't always tell its delegate.
            popover.delegate = nil
            popover.close()
            finished()
        } else {
            finished()
        }
    }

    /// It's gone from the screen, whoever closed it.
    fileprivate func finished() {
        sheet?.orderOut(nil)
        sheet?.contentView = nil
        sheet = nil
        popover = nil
        stopWatching()
        if holder?.presented === self { holder?.presented = nil }
        holder = nil
        presenter = nil
        isBeingDismissed = false
        let after = whenDismissed
        whenDismissed = []
        after.forEach { $0() }
    }
}

extension UIViewController: NSPopoverDelegate {
    func popoverDidClose(_ notification: Notification) {
        finished()
    }
}

// MARK: - Alerts and action sheets

final class UIAlertAction: NSObject {
    enum Style { case `default`, cancel, destructive }
    let title: String?
    let style: Style
    fileprivate let handler: ((UIAlertAction) -> Void)?
    var isEnabled = true { didSet { button?.isEnabled = isEnabled } }
    var accessibilityIdentifier: String?
    fileprivate weak var button: NSButton?

    init(title: String?, style: Style, handler: ((UIAlertAction) -> Void)? = nil) {
        self.title = title
        self.style = style
        self.handler = handler
    }
}

final class UIAlertController: UIViewController {
    enum Style { case alert, actionSheet }

    let preferredStyle: Style
    var message: String?
    private(set) var actions: [UIAlertAction] = []
    private(set) var textFields: [UITextField]?
    var preferredAction: UIAlertAction?
    private var alert: NSAlert?
    private var sheetMenu: NSMenu?
    private var chosen: UIAlertAction?

    init(title: String?, message: String?, preferredStyle: Style) {
        self.preferredStyle = preferredStyle
        super.init(nibName: nil, bundle: nil)
        self.title = title
        self.message = message
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func addAction(_ action: UIAlertAction) { actions.append(action) }

    func addTextField(configurationHandler: ((UITextField) -> Void)? = nil) {
        let field = UITextField(frame: CGRect(x: 0, y: 0, width: 260, height: 24), bezeled: true)
        textFields = (textFields ?? []) + [field]
        configurationHandler?(field)
    }

    fileprivate override func show(from presenter: UIViewController, in window: NSWindow) {
        if preferredStyle == .alert {
            showAlert(in: window)
        } else {
            showMenu(from: presenter)
        }
    }

    private func showAlert(in window: NSWindow) {
        let alert = NSAlert()
        alert.messageText = title ?? message ?? ""
        alert.informativeText = title == nil ? "" : message ?? ""
        let shown = actions.isEmpty ? [UIAlertAction(title: "OK", style: .cancel)] : actions
        let first = preferredAction ?? shown.first { $0.style == .default } ?? shown.first { $0.style == .destructive }
        let ordered = [first].compactMap { $0 } + shown.filter { $0 !== first && $0.style != .cancel } + shown.filter { $0 !== first && $0.style == .cancel }
        for action in ordered {
            let button = alert.addButton(withTitle: action.title ?? "")
            button.isEnabled = action.isEnabled
            button.hasDestructiveAction = action.style == .destructive
            if action.style == .cancel, ordered.count > 1 { button.keyEquivalent = "\u{1b}" }
            if let identifier = action.accessibilityIdentifier { button.setAccessibilityIdentifier(identifier) }
            action.button = button
        }
        // Return mustn't delete anything.
        if ordered.first?.style == .destructive { alert.buttons.first?.keyEquivalent = "" }
        if let textFields {
            let box = NSStackView(views: textFields)
            box.orientation = .vertical
            box.spacing = 8
            for field in textFields {
                field.widthAnchor.constraint(equalToConstant: 260).isActive = true
            }
            box.frame = CGRect(origin: .zero, size: box.fittingSize)
            alert.accessoryView = box
            alert.window.initialFirstResponder = textFields.first?.field
        }
        self.alert = alert
        alert.beginSheetModal(for: window) { [weak self] response in
            guard let self else { return }
            let index = response.rawValue - NSApplication.ModalResponse.alertFirstButtonReturn.rawValue
            self.chosen = ordered.indices.contains(index) ? ordered[index] : nil
            self.finished()
        }
    }

    private func showMenu(from presenter: UIViewController) {
        let menu = NSMenu()
        menu.autoenablesItems = false
        for text in [title, message].compactMap({ $0 }) where !text.isEmpty {
            let item = NSMenuItem(title: text.count > 70 ? String(text.prefix(69)) + "…" : text, action: nil, keyEquivalent: "")
            item.isEnabled = false
            menu.addItem(item)
        }
        if !menu.items.isEmpty { menu.addItem(.separator()) }
        // A menu is cancelled by closing it.
        for action in actions where action.style != .cancel {
            let item = NSMenuItem(title: action.title ?? "", action: #selector(menuChosen(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = action
            if let identifier = action.accessibilityIdentifier { item.setAccessibilityIdentifier(identifier) }
            item.isEnabled = action.isEnabled
            menu.addItem(item)
        }
        self.sheetMenu = menu
        let popover = popoverPresentationController
        afterThisEvent { [self] in
            let source: UIView = popover?.sourceView ?? presenter.view
            let rect = popover?.sourceView == nil ? CGRect(x: source.bounds.midX, y: source.bounds.midY, width: 0, height: 0) : popover?.sourceRect ?? source.bounds
            // Dismissed already, or what it belongs to has gone.
            if self.sheetMenu != nil, source.window != nil {
                menu.popUp(positioning: nil, at: CGPoint(x: rect.minX, y: rect.maxY + 2), in: source)
            }
            self.finished()
        }
    }

    @objc private func menuChosen(_ item: NSMenuItem) {
        chosen = item.representedObject as? UIAlertAction
    }

    fileprivate override func hide() {
        if let alert {
            alert.window.sheetParent?.endSheet(alert.window, returnCode: .abort)
        } else if let menu = sheetMenu {
            self.sheetMenu = nil
            menu.cancelTrackingWithoutAnimation()
        }
    }

    fileprivate override func finished() {
        guard alert != nil || sheetMenu != nil || isBeingDismissed else { return }
        let dismissed = isBeingDismissed
        alert = nil
        sheetMenu = nil
        super.finished()
        // Closed by the person without choosing is the Cancel that a menu leaves out.
        if let action = chosen ?? (dismissed ? nil : actions.first { $0.style == .cancel }) {
            chosen = nil
            action.handler?(action)
        }
    }
}

// MARK: - Menus

protocol UIMenuElement {
    @MainActor func menuItem() -> NSMenuItem
}

final class UIAction: NSObject, UIMenuElement {
    struct Attributes: OptionSet {
        let rawValue: Int
        static let destructive = Attributes(rawValue: 1)
        static let disabled = Attributes(rawValue: 2)
    }
    enum State { case off, on }

    let title: String
    let image: UIImage?
    let attributes: Attributes
    let state: State
    let handler: (UIAction) -> Void

    init(title: String = "", image: UIImage? = nil, attributes: Attributes = [], state: State = .off, handler: @escaping (UIAction) -> Void) {
        self.title = title
        self.image = image
        self.attributes = attributes
        self.state = state
        self.handler = handler
    }

    @objc private func chosen() { handler(self) }

    @MainActor func menuItem() -> NSMenuItem {
        let item = NSMenuItem(title: title, action: #selector(chosen), keyEquivalent: "")
        item.target = self
        // An item doesn't keep its target.
        item.representedObject = self
        item.image = image
        item.state = state == .on ? .on : .off
        item.isEnabled = !attributes.contains(.disabled)
        return item
    }
}

final class UIMenu: NSMenu, UIMenuElement {
    private var picture: UIImage?

    @MainActor init(title: String = "", image: UIImage? = nil, children: [UIMenuElement]) {
        picture = image
        super.init(title: title)
        autoenablesItems = false
        children.forEach { addItem($0.menuItem()) }
    }

    required init(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func menuItem() -> NSMenuItem {
        let item = NSMenuItem(title: title, action: nil, keyEquivalent: "")
        item.image = picture
        item.submenu = self
        return item
    }
}

// MARK: - Navigation

final class UIBarButtonItem {
    enum SystemItem { case cancel, close, done }
    enum Style { case plain, done }

    let button: NSButton
    var isEnabled: Bool {
        get { button.isEnabled }
        set { button.isEnabled = newValue }
    }
    var accessibilityIdentifier: String? {
        didSet { button.setAccessibilityIdentifier(accessibilityIdentifier) }
    }

    @MainActor init(title: String, style: Style, target: AnyObject?, action: Selector?) {
        button = NSButton(title: title, target: target, action: action)
        if style == .done { button.keyEquivalent = "\r" }
    }

    @MainActor convenience init(barButtonSystemItem: SystemItem, target: AnyObject?, action: Selector?) {
        let title = barButtonSystemItem == .cancel ? "Cancel" : barButtonSystemItem == .close ? "Close" : "Done"
        self.init(title: title, style: .plain, target: target, action: action)
        button.keyEquivalent = barButtonSystemItem == .done ? "\r" : "\u{1b}"
    }
}

final class UINavigationItem {
    var prompt: String? { didSet { changed() } }
    var leftBarButtonItem: UIBarButtonItem? { didSet { changed() } }
    var rightBarButtonItem: UIBarButtonItem? { didSet { changed() } }
    var searchController: UISearchController? { didSet { changed() } }
    var hidesSearchBarWhenScrolling = true
    fileprivate var onChange: (() -> Void)?
    fileprivate func changed() { onChange?() }
}

final class UINavigationController: UIViewController {
    private var stack: [UIViewController]
    private let bar = UIStackView()
    private let content = UIView()
    private lazy var backButton: NSButton = {
        let button = NSButton(title: "Back", target: self, action: #selector(goBack))
        button.image = NSImage(systemName: "chevron.left")
        button.imagePosition = .imageLeading
        return button
    }()

    init(rootViewController: UIViewController) {
        stack = [rootViewController]
        super.init(nibName: nil, bundle: nil)
        addChild(rootViewController)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    var topViewController: UIViewController? { stack.last }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .windowBackgroundColor
        bar.axis = .vertical
        bar.spacing = 6
        bar.layoutMargins = UIEdgeInsets(top: 10, left: 12, bottom: 8, right: 12)
        bar.isLayoutMarginsRelativeArrangement = true
        for part in [bar, content] {
            part.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(part)
        }
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: view.topAnchor),
            bar.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            bar.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            content.topAnchor.constraint(equalTo: bar.bottomAnchor),
            content.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            content.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            content.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])
        showTop()
    }

    func pushViewController(_ controller: UIViewController, animated: Bool) {
        addChild(controller)
        stack.append(controller)
        showTop()
    }

    @objc private func goBack() {
        guard stack.count > 1 else { return }
        let gone = stack.removeLast()
        gone.willMove(toParent: nil)
        gone.view.removeFromSuperview()
        gone.removeFromParent()
        showTop()
    }

    private func showTop() {
        guard isViewLoaded, let top = topViewController else { return }
        content.subviews.forEach { $0.removeFromSuperview() }
        content.fill(with: top.view)
        top.navigationItem.onChange = { [weak self] in self?.refreshBar() }
        refreshBar()
    }

    private func refreshBar() {
        guard let top = topViewController else { return }
        bar.arrangedSubviews.forEach { $0.removeFromSuperview() }
        let item = top.navigationItem
        if let prompt = item.prompt {
            let label = UILabel()
            label.text = prompt
            label.font = .systemFont(ofSize: 11)
            label.textColor = .secondaryLabel
            label.textAlignment = .center
            label.lineBreakMode = .byTruncatingHead
            label.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
            bar.addArrangedSubview(label)
        }
        let row = UIView()
        let title = UILabel()
        title.text = top.title
        title.font = .systemFont(ofSize: 14, weight: .semibold)
        title.textAlignment = .center
        title.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        // Cancel stays, beside Back.
        let leading = [stack.count > 1 ? backButton : nil, item.leftBarButtonItem?.button].compactMap { $0 }
        let left = UIStackView(arrangedSubviews: leading)
        let right = UIStackView(arrangedSubviews: [item.rightBarButtonItem?.button].compactMap { $0 })
        left.spacing = 8
        for part in [left, title, right] {
            part.translatesAutoresizingMaskIntoConstraints = false
            row.addSubview(part)
        }
        let centred = title.centerXAnchor.constraint(equalTo: row.centerXAnchor)
        centred.priority = .defaultLow
        NSLayoutConstraint.activate([
            row.heightAnchor.constraint(equalToConstant: 28),
            left.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            left.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            right.trailingAnchor.constraint(equalTo: row.trailingAnchor),
            right.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            title.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            title.leadingAnchor.constraint(greaterThanOrEqualTo: left.trailingAnchor, constant: 8),
            title.trailingAnchor.constraint(lessThanOrEqualTo: right.leadingAnchor, constant: -8),
            centred,
        ])
        bar.addArrangedSubview(row)
        if let search = item.searchController { bar.addArrangedSubview(search.searchBar) }
    }
}

class UITableViewController: UIViewController, UITableViewDataSource, UITableViewDelegate {
    let tableView: UITableView

    init(style: UITableView.Style) {
        tableView = UITableView(frame: CGRect(x: 0, y: 0, width: 400, height: 400), style: style)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    override func loadView() {
        view = tableView
        tableView.dataSource = self
        tableView.delegate = self
    }

    func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { 0 }
    func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell { UITableViewCell(style: .default, reuseIdentifier: nil) }
    func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {}
}

@MainActor
protocol UISearchResultsUpdating: AnyObject {
    func updateSearchResults(for searchController: UISearchController)
}

final class UISearchBar: UIView, NSSearchFieldDelegate {
    private let field = NSSearchField()
    fileprivate var onChange: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        field.delegate = self
        fill(with: field)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    var text: String? {
        get { field.stringValue }
        set { field.stringValue = newValue ?? "" }
    }
    var placeholder: String? {
        get { field.placeholderString }
        set { field.placeholderString = newValue }
    }
    override var accessibilityIdentifier: String? { didSet { field.setAccessibilityIdentifier(accessibilityIdentifier) } }
    func controlTextDidChange(_ notification: Notification) { onChange?() }
}

@MainActor
final class UISearchController {
    let searchBar = UISearchBar()
    weak var searchResultsUpdater: UISearchResultsUpdating?
    var obscuresBackgroundDuringPresentation = true

    init(searchResultsController: UIViewController?) {
        searchBar.onChange = { [weak self] in
            guard let self else { return }
            self.searchResultsUpdater?.updateSearchResults(for: self)
        }
    }
}

// MARK: - SwiftUI, sharing, fonts and printing

final class UIHostingController<Content: View>: UIViewController {
    private let host: NSHostingView<Content>

    init(rootView: Content) {
        host = NSHostingView(rootView: rootView)
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    var rootView: Content {
        get { host.rootView }
        set { host.rootView = newValue }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        // As big as it's made, and not as big as it would like.
        host.sizingOptions = []
        view.fill(with: host)
    }
}

final class AVPlayerViewController: UIViewController {
    private let playerView = AVPlayerView()

    var player: AVPlayer? {
        get { playerView.player }
        set { playerView.player = newValue }
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = .black
        playerView.controlsStyle = .inline
        playerView.showsFullScreenToggleButton = true
        playerView.allowsPictureInPicturePlayback = true
        view.fill(with: playerView)
    }
}

final class UIActivityViewController: UIViewController, NSSharingServicePickerDelegate {
    private let items: [Any]
    private var picker: NSSharingServicePicker?

    init(activityItems: [Any], applicationActivities: [Any]?) {
        items = activityItems
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    fileprivate override func show(from presenter: UIViewController, in window: NSWindow) {
        let picker = NSSharingServicePicker(items: items)
        picker.delegate = self
        self.picker = picker
        let popover = popoverPresentationController
        let source: UIView = popover?.sourceView ?? presenter.view
        afterThisEvent {
            if source.window != nil {
                picker.show(relativeTo: popover?.sourceView == nil ? source.bounds : popover?.sourceRect ?? source.bounds, of: source, preferredEdge: .maxY)
            }
            // The system's from here, and nothing here waits for it.
            self.finished()
        }
    }

    fileprivate override func hide() { finished() }
}

@MainActor
protocol UIFontPickerViewControllerDelegate: AnyObject {
    func fontPickerViewControllerDidPickFont(_ viewController: UIFontPickerViewController)
}

/// The system's font panel, which stays up beside the text while fonts are tried.
final class UIFontPickerViewController: UIViewController {
    final class Configuration { var includeFaces = false }

    private static var current: UIFontPickerViewController?
    weak var delegate: UIFontPickerViewControllerDelegate?
    private(set) var selectedFontDescriptor: NSFontDescriptor?

    init(configuration: Configuration) {
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    fileprivate override func show(from presenter: UIViewController, in window: NSWindow) {
        Self.current = self
        NSFontManager.shared.target = self
        NSFontManager.shared.action = #selector(fontChosen(_:))
        NSFontManager.shared.orderFrontFontPanel(nil)
        finished()
    }

    @objc private func fontChosen(_ manager: NSFontManager) {
        selectedFontDescriptor = manager.convert(.monospacedSystemFont(ofSize: 13, weight: .regular)).fontDescriptor
        delegate?.fontPickerViewControllerDidPickFont(self)
    }
}

final class UIPrintInfo {
    enum OutputType { case general }
    var outputType = OutputType.general
    var jobName = ""
    static func printInfo() -> UIPrintInfo { UIPrintInfo() }
}

final class UISimpleTextPrintFormatter {
    fileprivate let text: String
    var font: UIFont?
    init(text: String) { self.text = text }
}

@MainActor
final class UIPrintInteractionController {
    static let shared = UIPrintInteractionController()
    var printInfo: UIPrintInfo?
    var printFormatter: UISimpleTextPrintFormatter?

    func present(from rect: CGRect, in view: UIView, animated: Bool, completionHandler: (() -> Void)?) {
        guard let window = view.window, let printFormatter else { return }
        let info = NSPrintInfo.shared
        info.isVerticallyCentered = false
        let width = info.paperSize.width - info.leftMargin - info.rightMargin
        let page = NSTextView(frame: CGRect(x: 0, y: 0, width: width, height: 100))
        page.string = printFormatter.text
        page.font = printFormatter.font
        page.textColor = .black
        page.sizeToFit()
        let operation = NSPrintOperation(view: page, printInfo: info)
        operation.jobTitle = printInfo?.jobName
        operation.printPanel.options.formUnion([.showsPaperSize, .showsOrientation])
        operation.runModal(for: window, delegate: nil, didRun: nil, contextInfo: nil)
    }
}

// MARK: - The app and the device

struct UIBackgroundTaskIdentifier: Hashable {
    let rawValue: Int
    static let invalid = UIBackgroundTaskIdentifier(rawValue: 0)
}

@MainActor
final class UIApplication {
    static let shared = UIApplication()
    /// An iOS app is told as it leaves the screen, since it may never come back. A Mac app is
    /// told as it quits.
    nonisolated static let didEnterBackgroundNotification = Notification.Name("com.pscal.mac.isQuitting")
    nonisolated static let didBecomeActiveNotification = NSApplication.didBecomeActiveNotification

    func open(_ url: URL) { NSWorkspace.shared.open(url) }

    func open(_ url: URL, options: [String: Any], completionHandler: ((Bool) -> Void)?) {
        completionHandler?(NSWorkspace.shared.open(url))
    }

    // MARK: What has to finish before the app goes

    private var tasks = Set<UIBackgroundTaskIdentifier>()
    private var lastTask = 0
    private var isWaitingToQuit = false

    func beginBackgroundTask(withName name: String?, expirationHandler: (() -> Void)?) -> UIBackgroundTaskIdentifier {
        lastTask += 1
        let task = UIBackgroundTaskIdentifier(rawValue: lastTask)
        tasks.insert(task)
        return task
    }

    func endBackgroundTask(_ task: UIBackgroundTaskIdentifier) {
        tasks.remove(task)
        if tasks.isEmpty { quitNow() }
    }

    func prepareToQuit() -> NSApplication.TerminateReply {
        NotificationCenter.default.post(name: Self.didEnterBackgroundNotification, object: nil)
        guard !tasks.isEmpty else { return .terminateNow }
        isWaitingToQuit = true
        let limit = Timer(timeInterval: 5, repeats: false) { _ in
            MainActor.assumeIsolated { UIApplication.shared.quitNow() }
        }
        RunLoop.main.add(limit, forMode: .common)
        return .terminateLater
    }

    private func quitNow() {
        guard isWaitingToQuit else { return }
        isWaitingToQuit = false
        NSApp.reply(toApplicationShouldTerminate: true)
    }
}

enum UIScene {
    /// Never posted.
    static let didEnterBackgroundNotification = Notification.Name("com.pscal.mac.sceneDidEnterBackground")
}

/// The keyboard on the screen that a Mac hasn't got, so none of these is ever posted.
typealias UIResponder = NSResponder
extension NSResponder {
    static let keyboardWillChangeFrameNotification = Notification.Name("com.pscal.mac.keyboardWillChangeFrame")
    static let keyboardWillHideNotification = Notification.Name("com.pscal.mac.keyboardWillHide")
    static let keyboardFrameEndUserInfoKey = "keyboardFrameEnd"
}

extension NSValue {
    var cgRectValue: CGRect { rectValue }
}

@MainActor
final class UIScreen {
    static let main = UIScreen()
    var scale: CGFloat { PlatformApp.screenScale }
}

@MainActor
final class UIDevice {
    enum Idiom { case phone, pad, mac }
    enum BatteryState { case unknown, unplugged, charging, full }

    static let current = UIDevice()
    let userInterfaceIdiom = Idiom.mac
    var isBatteryMonitoringEnabled = false

    private var battery: [String: Any]? {
        guard let info = IOPSCopyPowerSourcesInfo()?.takeRetainedValue(),
              let sources = IOPSCopyPowerSourcesList(info)?.takeRetainedValue() as? [CFTypeRef] else { return nil }
        return sources.lazy
            .compactMap { IOPSGetPowerSourceDescription(info, $0)?.takeUnretainedValue() as? [String: Any] }
            .first { $0[kIOPSTypeKey] as? String == kIOPSInternalBatteryType }
    }

    var batteryLevel: Float {
        guard let battery, let now = battery[kIOPSCurrentCapacityKey] as? Int, let most = battery[kIOPSMaxCapacityKey] as? Int, most > 0 else { return -1 }
        return Float(now) / Float(most)
    }

    var batteryState: BatteryState {
        guard let battery else { return .unknown }
        if battery[kIOPSIsChargedKey] as? Bool == true { return .full }
        if battery[kIOPSIsChargingKey] as? Bool == true { return .charging }
        return battery[kIOPSPowerSourceStateKey] as? String == kIOPSACPowerValue ? .charging : .unplugged
    }
}

@MainActor
final class UIPasteboard {
    static let general = UIPasteboard()
    /// The self-test's own while that runs, so as to leave the user's alone.
    private var board: NSPasteboard { HtermMacContainerView.pasteboard }
    var url: URL? {
        NSURL(from: board) as URL? ?? board.string(forType: .string).flatMap { $0.contains("://") ? URL(string: $0) : nil }
    }
    var hasURLs: Bool { url != nil }
    var string: String? {
        get { board.string(forType: .string) }
        set {
            board.clearContents()
            if let newValue { board.setString(newValue, forType: .string) }
        }
    }
}
