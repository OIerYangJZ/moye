import AppKit
import Combine

final class EditorWindowController: NSWindowController, NSWindowDelegate, NSTextViewDelegate, NSSplitViewDelegate {
    let textView = MarkdownTextView(frame: .zero)
    let preview = PreviewController()
    let editorScroll = NSScrollView()
    private let splitView = NSSplitView()
    private let editorPane = SurfaceView(Palette.editor)
    private let previewPane = SurfaceView(Palette.paper)
    private let titleLabel = label("未命名", size: 16, color: Palette.ink, weight: .semibold)
    private let pathLabel = label("本地 Markdown 文档", size: 10, color: Palette.muted)
    private let countLabel = label("", size: 11, color: Palette.muted)
    private let cursorLabel = label("", size: 11, color: Palette.muted)
    private let saveLabel = label("", size: 11, color: Palette.muted)
    private let mathLabel = label("", size: 11, color: Palette.accent)
    private let modeControl = NSSegmentedControl(labels: ["编辑", "分栏", "阅读"], trackingMode: .selectOne, target: nil, action: nil)
    private var lineRuler: LineNumberRuler!
    private var pendingRender: DispatchWorkItem?
    private var outline: [[String: Any]] = []
    private var syncingScroll = false
    private var observations: [NSObjectProtocol] = []
    private var appearanceObservation: NSKeyValueObservation?
    private var preferencesObservation: AnyCancellable?
    private let settings: PreferencesStore
    private var preferences: AppPreferences
    private weak var sourceDocument: MarkdownDocument?
    private(set) var mode = 1
    private var splitFraction: CGFloat = 0.5
    var markdownDocument: MarkdownDocument { sourceDocument! }

    init(document: MarkdownDocument, settings: PreferencesStore = .shared) {
        self.settings = settings
        preferences = settings.values
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1180, height: 800),
                              styleMask: [.titled, .closable, .miniaturizable, .resizable], backing: .buffered, defer: false)
        window.minSize = NSSize(width: 720, height: 480)
        window.titlebarAppearsTransparent = true
        window.backgroundColor = Palette.paper
        window.title = "墨页"
        window.tabbingMode = .preferred
        window.setFrameAutosaveName("MoyeEditorWindow")
        window.center()
        super.init(window: window)
        sourceDocument = document
        window.delegate = self
        preview.document = document
        buildInterface()
        configureEditor()
        configurePreview()
        reloadDocument()
        updateDocumentStatus()
        setMode(settings.lastViewMode)
        preview.load()
        preferencesObservation = settings.$values.dropFirst().sink { [weak self] in self?.applyPreferences($0) }
        appearanceObservation = window.observe(\.effectiveAppearance) { [weak self] _, _ in
            DispatchQueue.main.async { self?.refreshAppearance() }
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    deinit {
        pendingRender?.cancel()
        for observation in observations { NotificationCenter.default.removeObserver(observation) }
    }

    private func buildInterface() {
        let root = SurfaceView(Palette.paper)
        window?.contentView = root
        let header = SurfaceView(Palette.paper)
        let status = SurfaceView(Palette.paper)
        let headerLine = SurfaceView(Palette.line)
        let footerLine = SurfaceView(Palette.line)
        [header, headerLine, splitView, footerLine, status].forEach { $0.translatesAutoresizingMaskIntoConstraints = false; root.addSubview($0) }
        NSLayoutConstraint.activate([
            header.topAnchor.constraint(equalTo: root.topAnchor), header.leadingAnchor.constraint(equalTo: root.leadingAnchor), header.trailingAnchor.constraint(equalTo: root.trailingAnchor), header.heightAnchor.constraint(equalToConstant: 74),
            headerLine.topAnchor.constraint(equalTo: header.bottomAnchor), headerLine.leadingAnchor.constraint(equalTo: root.leadingAnchor), headerLine.trailingAnchor.constraint(equalTo: root.trailingAnchor), headerLine.heightAnchor.constraint(equalToConstant: 1),
            splitView.topAnchor.constraint(equalTo: headerLine.bottomAnchor), splitView.leadingAnchor.constraint(equalTo: root.leadingAnchor), splitView.trailingAnchor.constraint(equalTo: root.trailingAnchor), splitView.bottomAnchor.constraint(equalTo: footerLine.topAnchor),
            footerLine.leadingAnchor.constraint(equalTo: root.leadingAnchor), footerLine.trailingAnchor.constraint(equalTo: root.trailingAnchor), footerLine.heightAnchor.constraint(equalToConstant: 1), footerLine.bottomAnchor.constraint(equalTo: status.topAnchor),
            status.leadingAnchor.constraint(equalTo: root.leadingAnchor), status.trailingAnchor.constraint(equalTo: root.trailingAnchor), status.bottomAnchor.constraint(equalTo: root.bottomAnchor), status.heightAnchor.constraint(equalToConstant: 32)
        ])
        let mark = NSImageView(image: NSImage(systemSymbolName: "leaf", accessibilityDescription: "墨页")!)
        mark.contentTintColor = Palette.accent
        mark.symbolConfiguration = NSImage.SymbolConfiguration(pointSize: 26, weight: .light)
        mark.widthAnchor.constraint(equalToConstant: 36).isActive = true
        let titles = NSStackView(views: [titleLabel, pathLabel])
        titles.orientation = .vertical; titles.alignment = .leading; titles.spacing = 5
        let identity = NSStackView(views: [mark, titles]); identity.spacing = 12
        modeControl.target = self; modeControl.action = #selector(changeMode(_:))
        modeControl.selectedSegment = 1
        modeControl.setAccessibilityLabel("视图模式")
        modeControl.toolTip = "编辑 ⌘1 · 分栏 ⌘2 · 阅读 ⌘3"
        for i in 0..<3 { modeControl.setWidth(53, forSegment: i) }
        let open = button("folder", title: "打开文件 · ⌘O", action: #selector(openFile(_:)))
        let save = button("square.and.arrow.down", title: "保存 · ⌘S", action: #selector(saveFile(_:)))
        let theme = button("circle.lefthalf.filled", title: "外观", action: #selector(showThemeMenu(_:)))
        let settingsButton = button("gearshape", title: "设置 · ⌘,", action: #selector(AppDelegate.showSettings(_:)))
        settingsButton.target = NSApp.delegate
        let actions = NSStackView(views: [open, save, theme, settingsButton]); actions.spacing = 9
        let spacer = NSView()
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        let bar = NSStackView(views: [identity, spacer, modeControl, actions]); bar.spacing = 24
        bar.translatesAutoresizingMaskIntoConstraints = false
        header.addSubview(bar)
        NSLayoutConstraint.activate([bar.leadingAnchor.constraint(equalTo: header.leadingAnchor, constant: 24), bar.trailingAnchor.constraint(equalTo: header.trailingAnchor, constant: -22), bar.centerYAnchor.constraint(equalTo: header.centerYAnchor)])
        identity.widthAnchor.constraint(greaterThanOrEqualToConstant: 170).isActive = true

        splitView.isVertical = true; splitView.dividerStyle = .thin; splitView.delegate = self
        splitView.arrangesAllSubviews = false
        addPaneHeader(to: editorPane, title: "MARKDOWN", trailing: label("⌘1", size: 10, color: Palette.muted), body: editorScroll)
        let outlineButton = button("list.bullet.indent", title: "文档目录", action: #selector(showOutline(_:)))
        let live = label("●  实时预览", size: 10, color: Palette.accent)
        let previewActions = NSStackView(views: [live, outlineButton]); previewActions.spacing = 14
        addPaneHeader(to: previewPane, title: "预览", trailing: previewActions, body: preview.webView)

        let leftStatus = NSStackView(views: [countLabel, cursorLabel]); leftStatus.spacing = 18
        let rightStatus = NSStackView(views: [mathLabel, saveLabel]); rightStatus.spacing = 18
        let statusSpacer = NSView()
        let bottom = NSStackView(views: [leftStatus, statusSpacer, rightStatus]); bottom.spacing = 12
        bottom.translatesAutoresizingMaskIntoConstraints = false; status.addSubview(bottom)
        NSLayoutConstraint.activate([bottom.leadingAnchor.constraint(equalTo: status.leadingAnchor, constant: 21), bottom.trailingAnchor.constraint(equalTo: status.trailingAnchor, constant: -21), bottom.centerYAnchor.constraint(equalTo: status.centerYAnchor)])
    }

    private func button(_ symbol: String, title: String, action: Selector) -> NSButton {
        let button = NSButton(image: NSImage(systemSymbolName: symbol, accessibilityDescription: title)!, target: self, action: action)
        button.isBordered = false; button.bezelStyle = .accessoryBarAction
        button.contentTintColor = .secondaryLabelColor; button.toolTip = title
        button.setAccessibilityLabel(title)
        button.widthAnchor.constraint(equalToConstant: 28).isActive = true
        button.heightAnchor.constraint(equalToConstant: 28).isActive = true
        return button
    }

    private func addPaneHeader(to parent: NSView, title: String, trailing: NSView, body: NSView) {
        let heading = label(title, size: 10, color: Palette.muted, weight: .medium)
        let spacer = NSView()
        let bar = NSStackView(views: [heading, spacer, trailing]); bar.spacing = 10
        bar.translatesAutoresizingMaskIntoConstraints = false; body.translatesAutoresizingMaskIntoConstraints = false
        parent.addSubview(bar); parent.addSubview(body)
        NSLayoutConstraint.activate([
            bar.topAnchor.constraint(equalTo: parent.topAnchor, constant: 8), bar.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: 24), bar.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -20), bar.heightAnchor.constraint(equalToConstant: 28),
            body.topAnchor.constraint(equalTo: bar.bottomAnchor, constant: 4), body.bottomAnchor.constraint(equalTo: parent.bottomAnchor), body.leadingAnchor.constraint(equalTo: parent.leadingAnchor), body.trailingAnchor.constraint(equalTo: parent.trailingAnchor)
        ])
    }

    private func configureEditor() {
        editorScroll.hasVerticalScroller = true; editorScroll.hasHorizontalScroller = false
        editorScroll.autohidesScrollers = true; editorScroll.borderType = .noBorder
        editorScroll.drawsBackground = true; editorScroll.backgroundColor = Palette.editor
        textView.frame = NSRect(x: 0, y: 0, width: 500, height: 600)
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true; textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.widthTracksTextView = true
        textView.textContainer?.containerSize = NSSize(width: 500, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainerInset = NSSize(width: 16, height: 26)
        textView.isRichText = false; textView.importsGraphics = false; textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false; textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false; textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticLinkDetectionEnabled = false; textView.isAutomaticDataDetectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false; textView.isAutomaticTextCompletionEnabled = false
        textView.usesFindBar = true; textView.isIncrementalSearchingEnabled = true
        textView.backgroundColor = Palette.editor; textView.insertionPointColor = Palette.accent
        textView.textColor = Palette.ink; textView.delegate = self
        textView.setAccessibilityLabel("Markdown 源码编辑器")
        textView.continuesLists = preferences.continuesLists
        editorScroll.documentView = textView
        lineRuler = LineNumberRuler(scrollView: editorScroll, textView: textView)
        editorScroll.verticalRulerView = lineRuler
        editorScroll.hasVerticalRuler = true; editorScroll.rulersVisible = preferences.showsLineNumbers
        editorScroll.contentView.postsBoundsChangedNotifications = true
        observations.append(NotificationCenter.default.addObserver(forName: NSView.boundsDidChangeNotification, object: editorScroll.contentView, queue: .main) { [weak self] _ in
            self?.editorDidScroll()
        })
    }

    private func configureFont() {
        let fontSize = CGFloat(preferences.editorSize + preferences.zoomOffset)
        let paragraph = NSMutableParagraphStyle()
        paragraph.lineSpacing = 7
        paragraph.defaultTabInterval = fontSize * 2.4
        textView.font = .monospacedSystemFont(ofSize: fontSize, weight: .regular)
        textView.defaultParagraphStyle = paragraph
        textView.typingAttributes = [.font: textView.font!, .foregroundColor: Palette.ink, .paragraphStyle: paragraph]
        textView.textStorage?.addAttribute(.paragraphStyle, value: paragraph, range: NSRange(location: 0, length: (textView.string as NSString).length))
    }

    private func configurePreview() {
        preview.onOutline = { [weak self] in self?.outline = $0 }
        preview.onRendered = { [weak self] formulas, errors in
            self?.mathLabel.stringValue = errors > 0 ? "\(errors) 处公式待检查" : formulas > 0 ? "\(formulas) 个公式" : ""
            self?.mathLabel.textColor = errors > 0 ? .systemOrange : Palette.accent
        }
        preview.onScroll = { [weak self] fraction in
            guard let self, self.mode == 1, self.preferences.syncsScrolling, !self.syncingScroll else { return }
            self.syncingScroll = true
            let maximum = max(0, self.textView.bounds.height - self.editorScroll.contentView.bounds.height)
            self.editorScroll.contentView.scroll(to: NSPoint(x: 0, y: maximum * fraction))
            self.editorScroll.reflectScrolledClipView(self.editorScroll.contentView)
            self.syncingScroll = false
        }
    }

    func reloadDocument() {
        textView.string = markdownDocument.text
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        configureFont()
        highlight()
        refreshPreview()
        updateCounts()
    }

    func updateDocumentStatus() {
        guard isWindowLoaded else { return }
        let doc = markdownDocument
        titleLabel.stringValue = doc.fileURL?.lastPathComponent ?? "未命名"
        pathLabel.stringValue = doc.fileURL?.deletingLastPathComponent().path.replacingOccurrences(of: NSHomeDirectory(), with: "~") ?? "墨页 · 让写作回归简单"
        saveLabel.stringValue = doc.fileURL == nil ? "未保存 · \(doc.encodingLabel)" : doc.isDocumentEdited ? "正在编辑 · \(doc.encodingLabel)" : "已保存 · \(doc.encodingLabel)"
    }

    func textDidChange(_ notification: Notification) {
        markdownDocument.text = textView.string
        updateCounts()
        highlight()
        pendingRender?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.refreshPreview(); self?.updateDocumentStatus() }
        pendingRender = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.14, execute: work)
    }

    func textViewDidChangeSelection(_ notification: Notification) { updateCursor() }
    func undoManager(for view: NSTextView) -> UndoManager? { markdownDocument.undoManager }

    private func updateCounts() {
        let text = textView.string
        let characters = text.reduce(0) { $1.isWhitespace ? $0 : $0 + 1 }
        let lines = text.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
        countLabel.stringValue = "\(characters) 字  ·  \(lines) 行"
        updateCursor()
        lineRuler?.needsDisplay = true
    }

    private func updateCursor() {
        let text = textView.string as NSString
        let cursor = min(textView.selectedRange().location, text.length)
        let prefix = text.substring(to: cursor)
        let line = prefix.reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
        let column = (prefix.split(separator: "\n", omittingEmptySubsequences: false).last?.count ?? 0) + 1
        cursorLabel.stringValue = "行 \(line)，列 \(column)"
    }

    private func highlight() {
        guard let layout = textView.layoutManager else { return }
        let text = textView.string
        let range = NSRange(location: 0, length: (text as NSString).length)
        layout.removeTemporaryAttribute(.foregroundColor, forCharacterRange: range)
        // Bound expensive highlighting without limiting editing or preview.
        guard preferences.highlightsSyntax, range.length < 250_000 else { return }
        let rules: [(String, NSColor)] = [
            (#"(?m)^#{1,6} .+$"#, Palette.accent),
            (#"\*\*[^*\n]+\*\*"#, Palette.accent),
            (#"(?m)^\s*(?:>|[-*+] |\d+\. )"#, Palette.muted),
            (#"!?(\[[^\]\n]*\])\([^\)\n]*\)"#, Palette.accent),
            (#"\$\$[\s\S]*?\$\$|\\{1,2}\([\s\S]*?\\{1,2}\)|\\{1,2}\[[\s\S]*?\\{1,2}\]"#, Palette.code),
            (#"`[^`\n]+`|(?m)^```[\s\S]*?^```"#, Palette.muted)
        ]
        for (pattern, color) in rules {
            guard let regex = try? NSRegularExpression(pattern: pattern) else { continue }
            regex.enumerateMatches(in: text, range: range) { match, _, _ in
                if let match { layout.addTemporaryAttribute(.foregroundColor, value: color, forCharacterRange: match.range) }
            }
        }
    }

    private func refreshPreview() {
        let dark = window?.effectiveAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
        preview.render(markdownDocument.text, theme: dark ? "dark" : "light", typography: preferences.displayedTypography)
    }

    private func editorDidScroll() {
        lineRuler?.needsDisplay = true
        guard mode == 1, preferences.syncsScrolling, !syncingScroll else { return }
        let maximum = max(0, textView.bounds.height - editorScroll.contentView.bounds.height)
        preview.scroll(to: maximum > 0 ? editorScroll.contentView.bounds.minY / maximum : 0)
    }

    @objc func changeMode(_ sender: NSSegmentedControl) { setMode(sender.selectedSegment) }
    @objc func chooseMode(_ sender: NSMenuItem) { setMode(sender.tag) }
    func setMode(_ value: Int) {
        let next = min(2, max(0, value))
        let wasSplit = splitView.arrangedSubviews.count == 2
        if wasSplit, next != 1, splitView.bounds.width > 0 {
            splitFraction = editorPane.frame.width / splitView.bounds.width
        }
        mode = next
        modeControl.selectedSegment = mode
        if mode == 0 { previewPane.removeFromSuperview() }
        if mode == 2 { editorPane.removeFromSuperview() }
        if mode != 2, editorPane.superview == nil { splitView.insertArrangedSubview(editorPane, at: 0) }
        if mode != 0, previewPane.superview == nil { splitView.addArrangedSubview(previewPane) }
        window?.contentView?.layoutSubtreeIfNeeded()
        splitView.adjustSubviews()
        if mode == 1, !wasSplit { splitView.setPosition(splitView.bounds.width * splitFraction, ofDividerAt: 0) }
        settings.lastViewMode = mode
        if mode == 2 { window?.makeFirstResponder(preview.webView) }
        else { window?.makeFirstResponder(textView) }
        cursorLabel.isHidden = mode == 2
    }

    func splitView(_ splitView: NSSplitView, constrainMinCoordinate proposedMinimumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat { 260 }
    func splitView(_ splitView: NSSplitView, constrainMaxCoordinate proposedMaximumPosition: CGFloat, ofSubviewAt dividerIndex: Int) -> CGFloat { splitView.bounds.width - 280 }

    @objc func openFile(_ sender: Any?) { NSDocumentController.shared.openDocument(sender) }
    @objc func saveFile(_ sender: Any?) { markdownDocument.save(sender) }
    @objc func showFind(_ sender: Any?) {
        if mode == 2 { setMode(1) }
        window?.makeFirstResponder(textView)
        let item = NSMenuItem(); item.tag = NSTextFinder.Action.showFindInterface.rawValue
        textView.performFindPanelAction(item)
    }

    @objc func formatSelection(_ sender: NSMenuItem) {
        if mode == 2 { setMode(1) }
        let marker = sender.tag == 1 ? "**" : sender.tag == 2 ? "*" : "`"
        let range = textView.selectedRange()
        let selected = (textView.string as NSString).substring(with: range)
        textView.insertText(marker + selected + marker, replacementRange: range)
        textView.setSelectedRange(NSRange(location: range.location + marker.utf16.count, length: range.length))
        window?.makeFirstResponder(textView)
    }

    @objc func zoom(_ sender: NSMenuItem) {
        settings.values.zoom(by: sender.tag)
    }

    @objc func showOutline(_ sender: NSButton) {
        let menu = NSMenu()
        if outline.isEmpty { let item = menu.addItem(withTitle: "还没有标题", action: nil, keyEquivalent: ""); item.isEnabled = false }
        for heading in outline {
            let item = NSMenuItem(title: heading["title"] as? String ?? "", action: #selector(jumpToHeading(_:)), keyEquivalent: "")
            item.target = self; item.indentationLevel = max(0, (heading["level"] as? Int ?? 1) - 1)
            item.representedObject = heading["id"]; menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 4), in: sender)
    }
    @objc func jumpToHeading(_ sender: NSMenuItem) { if let id = sender.representedObject as? String { preview.jump(to: id) } }

    @objc func showThemeMenu(_ sender: NSButton) {
        let menu = NSMenu()
        for theme in AppTheme.allCases {
            let item = NSMenuItem(title: theme.title, action: #selector(chooseTheme(_:)), keyEquivalent: "")
            item.target = self; item.tag = theme.rawValue
            item.state = preferences.theme == theme ? .on : .off
            menu.addItem(item)
        }
        menu.popUp(positioning: nil, at: NSPoint(x: 0, y: sender.bounds.maxY + 4), in: sender)
    }
    @objc func chooseTheme(_ sender: NSMenuItem) {
        if let theme = AppTheme(rawValue: sender.tag) { settings.values.theme = theme }
    }

    private func applyPreferences(_ next: AppPreferences) {
        let previous = preferences
        preferences = next
        if next.editorSize != previous.editorSize || next.zoomOffset != previous.zoomOffset { configureFont() }
        if next.highlightsSyntax != previous.highlightsSyntax { highlight() }
        if next.showsLineNumbers != previous.showsLineNumbers { editorScroll.rulersVisible = next.showsLineNumbers }
        textView.continuesLists = next.continuesLists
        if next.displayedTypography != previous.displayedTypography { refreshPreview() }
    }
    private func refreshAppearance() {
        highlight(); refreshPreview()
        textView.needsDisplay = true; lineRuler?.needsDisplay = true
    }
}
