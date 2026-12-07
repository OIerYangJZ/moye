import AppKit
import Combine

extension PreferencesStore {
    static let shared = PreferencesStore(defaults: CommandLine.arguments.contains("--self-test") ? AppSelfTest.defaults : .standard)
}

@objc(MoyeApplication)
final class MoyeApplication: NSApplication {
    override func reportException(_ exception: NSException) {
        if CommandLine.arguments.contains("--self-test") {
            print("APP EXCEPTION: \(exception)\n\(exception.callStackSymbols.joined(separator: "\n"))")
            fflush(stdout)
            exit(1)
        }
        super.reportException(exception)
    }
}

final class DocumentController: NSDocumentController {
    override var defaultType: String? { "net.daringfireball.markdown" }
    override func documentClass(forType typeName: String) -> AnyClass? { MarkdownDocument.self }
    override func makeUntitledDocument(ofType typeName: String) throws -> NSDocument { MarkdownDocument() }
    override func noteNewRecentDocumentURL(_ url: URL) {
        if !CommandLine.arguments.contains("--self-test") { super.noteNewRecentDocumentURL(url) }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {
    let documents = DocumentController()
    private var testRunner: AppSelfTest?
    private lazy var settings = SettingsWindowController()
    private var themeObservation: AnyCancellable?

    func applicationWillFinishLaunching(_ notification: Notification) {
        themeObservation = PreferencesStore.shared.$values.map(\.theme).removeDuplicates().sink {
            NSApp.appearance = $0.appearance
        }
        buildMenu()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        NSApp.setActivationPolicy(.regular)
        if CommandLine.arguments.contains("--self-test") {
            testRunner = AppSelfTest()
            testRunner?.run()
            return
        }
        if documents.documents.isEmpty { showWelcome(nil) }
        NSApp.activate(ignoringOtherApps: true)
        if let index = CommandLine.arguments.firstIndex(of: "--snapshot"), CommandLine.arguments.count > index + 1,
           let controller = documents.documents.first?.windowControllers.first as? EditorWindowController {
            controller.setMode(1)
            controller.window?.appearance = NSAppearance(named: CommandLine.arguments.contains("--dark") ? .darkAqua : .aqua)
            controller.preview.onLayoutReady = {
                AppSnapshot.capture(controller, to: CommandLine.arguments[index + 1])
            }
        }
    }

    func applicationShouldOpenUntitledFile(_ sender: NSApplication) -> Bool { false }
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !flag { documents.newDocument(nil) }
        return true
    }

    @objc func showWelcome(_ sender: Any?) {
        let document = MarkdownDocument()
        if let url = Bundle.main.url(forResource: "Welcome", withExtension: "md"), let text = try? String(contentsOf: url, encoding: .utf8) {
            document.text = text
        }
        documents.addDocument(document)
        document.makeWindowControllers(); document.showWindows()
    }

    @objc func showSettings(_ sender: Any?) {
        settings.showWindow(sender)
        settings.window?.makeKeyAndOrderFront(sender)
    }

    @objc func showAbout(_ sender: Any?) {
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "墨页 Moye",
            .credits: NSAttributedString(string: "轻盈的 Markdown 编辑器\n\nSwift · AppKit · WebKit\nMarked · KaTeX · DOMPurify\n\n公式与文字，自然相处。", attributes: [.font: NSFont.systemFont(ofSize: 12)])
        ])
    }

    private func item(_ title: String, _ action: Selector?, _ key: String = "", target: AnyObject? = nil, modifiers: NSEvent.ModifierFlags = .command, tag: Int = 0) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: key)
        item.target = target; item.keyEquivalentModifierMask = modifiers; item.tag = tag
        return item
    }

    private func buildMenu() {
        let main = NSMenu()
        func submenu(_ title: String) -> NSMenu {
            let root = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            let menu = NSMenu(title: title); root.submenu = menu; main.addItem(root)
            return menu
        }
        let app = submenu("墨页")
        app.addItem(item("关于墨页", #selector(showAbout(_:)), target: self))
        app.addItem(.separator())
        app.addItem(item("设置…", #selector(showSettings(_:)), ",", target: self))
        app.addItem(.separator())
        let services = item("服务", nil); services.submenu = NSMenu(title: "服务"); app.addItem(services); NSApp.servicesMenu = services.submenu
        app.addItem(.separator())
        app.addItem(item("隐藏墨页", #selector(NSApplication.hide(_:)), "h"))
        app.addItem(item("隐藏其他", #selector(NSApplication.hideOtherApplications(_:)), "h", modifiers: [.command, .option]))
        app.addItem(item("显示全部", #selector(NSApplication.unhideAllApplications(_:))))
        app.addItem(.separator())
        app.addItem(item("退出墨页", #selector(NSApplication.terminate(_:)), "q"))

        let file = submenu("文件")
        file.addItem(item("新建", #selector(NSDocumentController.newDocument(_:)), "n", target: documents))
        file.addItem(item("打开…", #selector(NSDocumentController.openDocument(_:)), "o", target: documents))
        let recent = item("最近打开", nil); recent.submenu = NSMenu(title: "最近打开"); recent.submenu?.delegate = self; file.addItem(recent)
        file.addItem(.separator())
        file.addItem(item("关闭", #selector(NSWindow.performClose(_:)), "w"))
        file.addItem(item("保存", #selector(NSDocument.save(_:)), "s"))
        file.addItem(item("另存为…", #selector(NSDocument.saveAs(_:)), "s", modifiers: [.command, .shift]))
        file.addItem(item("恢复到已保存版本…", #selector(NSDocument.revertToSaved(_:))))

        let edit = submenu("编辑")
        edit.addItem(item("撤销", Selector(("undo:")), "z"))
        edit.addItem(item("重做", Selector(("redo:")), "z", modifiers: [.command, .shift]))
        edit.addItem(.separator())
        edit.addItem(item("剪切", #selector(NSText.cut(_:)), "x"))
        edit.addItem(item("复制", #selector(NSText.copy(_:)), "c"))
        edit.addItem(item("粘贴", #selector(NSText.paste(_:)), "v"))
        edit.addItem(item("全选", #selector(NSText.selectAll(_:)), "a"))
        edit.addItem(.separator())
        edit.addItem(item("查找…", #selector(EditorWindowController.showFind(_:)), "f"))

        let format = submenu("格式")
        format.addItem(item("粗体", #selector(EditorWindowController.formatSelection(_:)), "b", tag: 1))
        format.addItem(item("斜体", #selector(EditorWindowController.formatSelection(_:)), "i", tag: 2))
        format.addItem(item("行内代码", #selector(EditorWindowController.formatSelection(_:)), "e", tag: 3))

        let view = submenu("视图")
        for (index, title) in ["编辑", "分栏", "阅读"].enumerated() {
            view.addItem(item(title, #selector(EditorWindowController.chooseMode(_:)), "\(index + 1)", tag: index))
        }
        view.addItem(.separator())
        view.addItem(item("放大文字", #selector(EditorWindowController.zoom(_:)), "+", tag: 1))
        view.addItem(item("缩小文字", #selector(EditorWindowController.zoom(_:)), "-", tag: -1))
        view.addItem(item("实际大小", #selector(EditorWindowController.zoom(_:)), "0", tag: 0))
        view.addItem(.separator())
        view.addItem(item("进入全屏", #selector(NSWindow.toggleFullScreen(_:)), "f", modifiers: [.command, .control]))

        let window = submenu("窗口")
        window.addItem(item("最小化", #selector(NSWindow.performMiniaturize(_:)), "m"))
        window.addItem(item("缩放", #selector(NSWindow.performZoom(_:))))
        window.addItem(item("前置所有窗口", #selector(NSApplication.arrangeInFront(_:))))
        NSApp.windowsMenu = window

        let help = submenu("帮助")
        help.addItem(item("使用指南与公式示例", #selector(showWelcome(_:)), target: self))
        NSApp.helpMenu = help
        NSApp.mainMenu = main
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let urls = documents.recentDocumentURLs.prefix(12)
        for url in urls {
            let entry = item(url.lastPathComponent, #selector(openRecent(_:)), target: self)
            entry.representedObject = url; entry.toolTip = url.path; menu.addItem(entry)
        }
        if urls.isEmpty { let empty = item("没有最近打开的文件", nil); empty.isEnabled = false; menu.addItem(empty) }
        menu.addItem(.separator())
        menu.addItem(item("清除菜单", #selector(NSDocumentController.clearRecentDocuments(_:)), target: documents))
    }
    @objc func openRecent(_ sender: NSMenuItem) {
        guard let url = sender.representedObject as? URL else { return }
        documents.openDocument(withContentsOf: url, display: true) { _, _, error in if let error { NSApp.presentError(error) } }
    }
}

if CommandLine.arguments.contains("--self-test") || CommandLine.arguments.contains("--snapshot") {
    setbuf(stdout, nil)
    DispatchQueue.global().asyncAfter(deadline: .now() + 35) {
        fputs("APP SELF-TEST FAILED: startup deadline exceeded\n", stderr)
        exit(1)
    }
}
let application = MoyeApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.run()
