import AppKit
import Carbon.HIToolbox
import SwiftUI

@main @MainActor struct VeilApplication {
    static func main() {
        let app = NSApplication.shared
        let args = CommandLine.arguments
        if args.contains("--self-test") {
            let localized = args.count == 5 && args[3] == "-AppleLanguages" && ["(en)", "(ko)"].contains(args[4])
            guard (args.count == 3 || localized) && args[1] == "--self-test" else {
                print("Usage: Veil --self-test DIRECTORY")
                exit(2)
            }
            app.setActivationPolicy(.prohibited)
            Task { @MainActor in
                do {
                    try await VeilChecks.run(URL(fileURLWithPath: args[2], isDirectory: true).absoluteURL)
                    exit(0)
                } catch {
                    print("Veil self-test failed. \(error.localizedDescription)")
                    exit(1)
                }
            }
            app.run()
            return
        }
        app.setActivationPolicy(.accessory)
        let delegate = VeilDelegate()
        app.delegate = delegate
        withExtendedLifetime(delegate) { app.run() }
    }
}

@MainActor final class VeilHost: NSView {
    let model: VeilModel
    static let normalSize = NSSize(width: 1080, height: 695)
    static let minimum = NSSize(width: 860, height: 595)
    static let types: [NSPasteboard.PasteboardType] = [.fileURL, .png, .tiff]
    init(_ model: VeilModel) {
        self.model = model
        super.init(frame: NSRect(origin: .zero, size: Self.normalSize))
        let root = NSHostingView(rootView: VeilView(model: model))
        root.sizingOptions = []
        root.frame = bounds
        root.autoresizingMask = [.width, .height]
        addSubview(root)
        registerForDraggedTypes(Self.types)
        model.focusCanvas = { [weak self] in self?.focusCanvas($0) }
    }
    required init?(coder: NSCoder) { fatalError("Use init(_:)") }
    private func accepts(_ sender: NSDraggingInfo) -> Bool {
        !model.busy && !model.dragging && sender.draggingSourceOperationMask.contains(.copy) &&
        sender.draggingPasteboard.availableType(from: Self.types) != nil
    }
    override func draggingEntered(_ sender: NSDraggingInfo) -> NSDragOperation {
        model.target = accepts(sender)
        return model.target ? .copy : []
    }
    override func draggingUpdated(_ sender: NSDraggingInfo) -> NSDragOperation { accepts(sender) ? .copy : [] }
    override func draggingExited(_ sender: NSDraggingInfo?) { model.target = false }
    override func draggingEnded(_ sender: NSDraggingInfo) { model.target = false }
    override func prepareForDragOperation(_ sender: NSDraggingInfo) -> Bool { accepts(sender) }
    override func performDragOperation(_ sender: NSDraggingInfo) -> Bool {
        model.target = false
        return accepts(sender) && model.receive(sender.draggingPasteboard)
    }
    func focusCanvas(_ rect: CGRect? = nil) {
        func find(in view: NSView) -> VeilBoard? {
            if let board = view as? VeilBoard { return board }
            for subview in view.subviews {
                if let found = find(in: subview) { return found }
            }
            return nil
        }
        if let canvas = find(in: self) {
            window?.makeFirstResponder(canvas)
            if let rect { canvas.reveal(rect) }
        }
    }
}

@MainActor private final class VeilDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate {
    let model = VeilModel(testing: false)
    private let hotkey = SystemHotKey()
    private let status = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
    private lazy var panel: NSWindow = {
        let frame = NSRect(origin: .zero, size: VeilHost.normalSize)
        let window = NSWindow(contentRect: frame, styleMask: [.titled,.resizable,.closable,.miniaturizable],
                              backing: .buffered, defer: false)
        window.title = "Veil"
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.contentView = VeilHost(model)
        window.contentMinSize = VeilHost.minimum
        window.setContentSize(frame.size)
        window.center()
        return window
    }()
    func applicationDidFinishLaunching(_ notification: Notification) {
        status.button?.image = NSImage(systemSymbolName: "eye.slash", accessibilityDescription: "Veil")
        status.button?.toolTip = "Veil"
        let menu = NSMenu()
        menu.autoenablesItems = false
        menu.delegate = self
        status.menu = menu
        let main = NSMenu()
        let entry = NSMenuItem()
        let actions = NSMenu(title: "Veil")
        actions.addItem(withTitle: V("Close window", "윈도우 닫기"), action: #selector(NSWindow.performClose(_:)), keyEquivalent: "w")
        actions.addItem(withTitle: V("Quit Veil", "Veil 종료"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q")
        main.addItem(entry)
        entry.submenu = actions
        let editEntry = NSMenuItem()
        main.addItem(editEntry)
        let edit = NSMenu(title: V("Edit", "편집"))
        edit.autoenablesItems = false
        for (label, action, key) in [
            (V("Undo", "실행 취소"), #selector(undo), "z"),
            (V("Redo", "다시 실행"), #selector(redo), "Z"),
            (V("Open image…", "이미지 열기…"), #selector(open), "o"),
            (V("Paste image", "이미지 붙여넣기"), #selector(paste), "v"),
            (V("Copy flattened PNG", "단일 레이어 PNG 복사"), #selector(copyPNG), "c"),
            (V("Save PNG…", "PNG 저장…"), #selector(savePNG), "s")
        ] {
            let item = edit.addItem(withTitle: label, action: action, keyEquivalent: key)
            item.target = self
        }
        editEntry.submenu = edit
        NSApp.mainMenu = main
        model.show = { [weak self] in self?.show() }
        model.hide = { [weak self] in self?.panel.orderOut(nil) }
        model.visible = { [weak self] in self?.panel.isVisible == true }
        model.hotKeyAvailable = hotkey.register(keyCode: UInt32(kVK_ANSI_R), modifiers: UInt32(controlKey | shiftKey)) { [weak self] in
            DispatchQueue.main.async { self?.model.capture() }
        }
        if !model.hotKeyAvailable {
            model.note(V("⌃⇧R is already in use. Use Capture in the menu bar.", "⌃⇧R 단축키가 사용 중입니다. 메뉴 막대에서 영역 캡처를 선택하세요."), error: true)
        }
        SystemFileService.install(limit: 1) { [weak self] files in
            if let file = files.first { self?.model.open(file) }
        }
        show()
    }
    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        func add(_ name: String, _ selector: Selector, _ on: Bool = true) {
            let item = menu.addItem(withTitle: name, action: selector, keyEquivalent: "")
            item.target = self
            item.isEnabled = on
        }
        let idle = !model.busy && !model.dragging
        add(V("Capture area", "영역 캡처") + (model.hotKeyAvailable ? "     ⌃⇧R" : ""), #selector(capture), idle)
        add(V("Show Veil", "Veil 보기"), #selector(show))
        menu.addItem(.separator())
        add(V("Open image…", "이미지 열기…"), #selector(open), idle)
        add(V("Paste image", "이미지 붙여넣기"), #selector(paste), idle)
        add(V("Try a sample", "예제 체험"), #selector(sample), idle)
        menu.addItem(.separator())
        add(V("Undo", "실행 취소"), #selector(undo), model.editable && model.document?.changes.isEmpty == false)
        add(V("Redo", "다시 실행"), #selector(redo), model.editable && model.document?.redos.isEmpty == false)
        add(V("Copy flattened PNG", "단일 레이어 PNG 복사"), #selector(copyPNG), model.canExport)
        add(V("Save PNG…", "PNG 저장…"), #selector(savePNG), model.canExport)
        menu.addItem(.separator())
        add(V("Quit Veil", "Veil 종료"), #selector(quit))
    }
    func application(_ application: NSApplication, open urls: [URL]) {
        guard urls.count == 1, let url = urls.first, url.isFileURL else {
            model.note(VeilIssue.selection.localizedDescription, error: true)
            show()
            return
        }
        model.open(url)
    }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool { show(); return true }
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        model.clear()
        return !model.busy && model.document == nil
    }
    func windowDidResignKey(_ notification: Notification) {
        if model.dragging { (panel.firstResponder as? VeilBoard)?.end(cancelled: true) }
        model.before = false
    }
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        if model.busy || model.dragging { show(); return .terminateCancel }
        return model.canReplace() ? .terminateNow : .terminateCancel
    }
    func applicationWillTerminate(_ notification: Notification) { hotkey.unregister() }
    @objc private func show() {
        NSApp.activate(ignoringOtherApps: true)
        if panel.isMiniaturized { panel.deminiaturize(nil) }
        panel.makeKeyAndOrderFront(nil)
    }
    @objc private func open() { model.open() }
    @objc private func paste() { model.paste() }
    @objc private func capture() { model.capture() }
    @objc private func sample() { show(); model.sample() }
    @objc private func undo() { model.edit { $0.undo() } }
    @objc private func redo() { model.edit { $0.redo() } }
    @objc private func copyPNG() { model.copy() }
    @objc private func savePNG() { show(); model.save() }
    @objc private func quit() { NSApp.terminate(nil) }
}
