import AppKit
import WebKit

// Integration checks execute inside the actual application bundle and WebKit.
final class AppSelfTest {
    private static let defaultsDomain = "com.moye.self-test." + UUID().uuidString
    static let defaults: UserDefaults = {
        let defaults = UserDefaults(suiteName: defaultsDomain)!
        defaults.set(18, forKey: "editorFontSize")
        return defaults
    }()
    private var document: MarkdownDocument!
    private var controller: EditorWindowController!
    private var failures: [String] = []
    private var completed = false

    func run() {
        print("START application integration test")
        do {
            let source = "# Integration 中文\n\niiiiii中文，\n\nInline $$x_i$$ and \\(e^{i\\pi}+1=0\\).\n\n\\[\\int_0^1 x\\,dx = \\frac12\\]\n\n$$\nx^2\n$$\n\n`中文 $$literal$$`\n\n<script>window.__unsafe=true</script>\n<img src=x onerror=\"window.__unsafe=true\">"
            let fixture = MarkdownDocument()
            check(fixture.fileType == "net.daringfireball.markdown", "New documents default to Markdown for saving")
            try fixture.read(from: source.data(using: .utf8)!, ofType: "net.daringfireball.markdown")
            check(try fixture.data(ofType: "net.daringfireball.markdown") == source.data(using: .utf8), "UTF-8 round trip")
            for encoding in [String.Encoding.utf16LittleEndian, .utf16BigEndian] {
                let sample = "# 中文\r\n\\(x\\)\r\n"
                var bytes = sample.data(using: encoding)!
                bytes.insert(contentsOf: encoding == .utf16LittleEndian ? [0xFF, 0xFE] : [0xFE, 0xFF], at: 0)
                try fixture.read(from: bytes, ofType: "net.daringfireball.markdown")
                check(try fixture.data(ofType: "net.daringfireball.markdown") == bytes, "UTF-16 and CRLF preserved")
            }
            document = MarkdownDocument()
            document.text = source
            NSDocumentController.shared.addDocument(document)
            print("START native window")
            document.makeWindowControllers()
            print("PASS native window created")
            guard let window = document.windowControllers.first as? EditorWindowController else {
                failures.append("Document did not register its window"); finish(); return
            }
            controller = window
            controller.window?.orderFront(nil)
            controller.setMode(1)
            controller.preview.onLayoutReady = { [weak self] in self?.inspectPreview() }
            DispatchQueue.main.asyncAfter(deadline: .now() + 20) { [weak self] in
                guard let self, !self.completed else { return }
                self.failures.append("WebKit timed out"); self.finish()
            }
        } catch { failures.append(error.localizedDescription); finish() }
    }

    private func check(_ condition: Bool, _ name: String) {
        print("\(condition ? "PASS" : "FAIL") \(name)")
        if !condition { failures.append(name) }
    }

    private func inspectPreview() {
        controller.preview.onLayoutReady = nil
        controller.preview.webView.evaluateJavaScript("JSON.stringify({...window.moye.inspect(), unsafe: Boolean(window.__unsafe)})") { [weak self] result, error in
            guard let self else { return }
            if let error { self.failures.append(error.localizedDescription); self.finish(); return }
            guard let string = result as? String, let data = string.data(using: .utf8),
                  let state = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                self.failures.append("Missing WebKit result"); self.finish(); return
            }
            self.check(state["inline"] as? Int == 2, "WebKit inline math")
            self.check(state["display"] as? Int == 2, "WebKit display math")
            self.check(state["errors"] as? Int == 0, "KaTeX rendered without errors")
            self.check(state["loadedFonts"] as? String == "loaded", "Offline math fonts loaded")
            self.check(state["unsafe"] as? Bool == false, "Preview strips executable HTML")
            self.check(state["overflow"] as? Bool == false, "Preview fits pane")
            self.testEditing()
        }
    }

    private func testEditing() {
        let original = document.text
        let manager = document.undoManager!
        // This edit originates in a WebKit callback, outside an AppKit input event.
        let groupsByEvent = manager.groupsByEvent
        manager.groupsByEvent = false
        manager.beginUndoGrouping()
        controller.textView.setSelectedRange(NSRange(location: 0, length: 0))
        controller.textView.insertText("编辑测试\n", replacementRange: NSRange(location: 0, length: 0))
        manager.endUndoGrouping()
        manager.groupsByEvent = groupsByEvent
        check(document.text.hasPrefix("编辑测试"), "Native editing updates document")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.testUndoAndSave(original: original) }
    }

    private func testUndoAndSave(original: String) {
        let manager = document.undoManager!
        check(document.isDocumentEdited, "Document marks edits as unsaved")
        manager.undo()
        check(document.text == original, "Native undo restores content")
        manager.redo()
        check(document.text.hasPrefix("编辑测试"), "Native redo restores edit")
        testViewModes()
        let target = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("moye-self-test-\(UUID().uuidString).md")
        document.save(to: target, ofType: "net.daringfireball.markdown", for: .saveAsOperation) { [weak self] error in
            guard let self else { return }
            self.check(error == nil, "Native save succeeds")
            do {
                let reopened = try NSDocumentController.shared.makeDocument(withContentsOf: target, ofType: "net.daringfireball.markdown") as? MarkdownDocument
                self.check(reopened?.text == self.document.text, "Native document controller reopens saved Markdown")
            } catch { self.failures.append(error.localizedDescription) }
            try? FileManager.default.removeItem(at: target)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                self.controller.preview.webView.evaluateJavaScript("window.moye.inspect().text.includes('编辑测试')") { result, _ in
                    self.check(result as? Bool == true, "Live preview updates after native edits")
                    self.testPreferences()
                }
            }
        }
    }

    private func testViewModes() {
        guard let split = controller.editorScroll.superview?.superview as? NSSplitView,
              split.arrangedSubviews.count == 2 else { check(false, "Split layout available"); return }
        split.setPosition(split.bounds.width * 0.4, ofDividerAt: 0)
        let position = split.arrangedSubviews[0].frame.maxX
        for mode in [0, 2, 0] {
            controller.setMode(mode)
            let pane = mode == 0 ? controller.editorScroll.superview : controller.preview.webView.superview
            check(split.arrangedSubviews.count == 1 && split.arrangedSubviews.first === pane && pane?.frame == split.bounds,
                  "Mode \(mode) fills the whole split view with one pane")
        }
        controller.setMode(1)
        check(split.arrangedSubviews.count == 2 && abs(split.arrangedSubviews[0].frame.maxX - position) <= 1,
              "Split mode restores the dragged divider")
    }

    private func testPreferences() {
        let store = PreferencesStore.shared
        check(store.values.editorSize == 18 && store.values.preview.englishSize == 20 && store.values.preview.chineseSize == 20,
              "Existing text size carries over to both preview languages")
        let item = NSApp.mainMenu?.items.first?.submenu?.item(withTitle: "设置…")
        check(item?.keyEquivalent == ",", "Settings has the standard shortcut")
        if let item, let action = item.action {
            NSApp.sendAction(action, to: item.target, from: item)
            let settingsWindow = NSApp.windows.first { $0.title == "设置" && $0.isVisible }
            check(settingsWindow != nil, "Settings opens from the application menu")
            settingsWindow?.close()
            NSApp.sendAction(action, to: item.target, from: item)
            check(settingsWindow?.isVisible == true, "Settings window reopens")
            settingsWindow?.close()
        }
        let families = InstalledFontFamily.available()
        guard let chinese = families.first(where: { $0.id == "Songti SC" }) ?? families.first(where: \.supportsChinese),
              let english = families.first(where: { $0.id == "Menlo" }) ?? families.first(where: \.supportsEnglish) else {
            check(false, "Enumerate local Chinese and English fonts"); finish(); return
        }
        let second = MarkdownDocument()
        second.text = String(repeating: "分栏滚动测试\n", count: 100) + "  - item"
        second.makeWindowControllers()
        let other = second.windowControllers[0] as! EditorWindowController
        var preferences = store.values
        preferences.preview = PreviewTypography(chineseFamily: chinese.id, englishFamily: english.id, chineseSize: 22, englishSize: 17)
        preferences.editorSize = 15
        preferences.showsLineNumbers = false
        preferences.highlightsSyntax = false
        preferences.continuesLists = false
        preferences.syncsScrolling = false
        store.values = preferences
        check(PreferencesStore(defaults: Self.defaults).values == preferences, "Settings persist across launches")
        check([controller!, other].allSatisfy { !$0.editorScroll.rulersVisible && $0.textView.font?.pointSize == 15 },
              "Editing preferences update both open windows")
        let layout = controller.textView.layoutManager!
        let heading = (document.text as NSString).range(of: "# Integration").location
        check(layout.temporaryAttribute(.foregroundColor, atCharacterIndex: heading, effectiveRange: nil) == nil,
              "Turning off syntax highlighting clears existing colors")
        store.values.highlightsSyntax = true
        check(layout.temporaryAttribute(.foregroundColor, atCharacterIndex: heading, effectiveRange: nil) != nil,
              "Turning syntax highlighting back on restores colors")
        let clip = other.editorScroll.contentView
        let oldTop = clip.bounds.minY
        other.preview.onScroll?(0.75)
        check(clip.bounds.minY == oldTop, "Scroll sync can be disabled")
        store.values.syncsScrolling = true
        other.preview.onScroll?(0.75)
        check(clip.bounds.minY > oldTop, "Scroll sync resumes in split mode")
        let zoom = NSMenuItem()
        zoom.tag = 1; controller.zoom(zoom)
        check(other.textView.font?.pointSize == 16, "Zoom applies across documents")
        zoom.tag = 0; controller.zoom(zoom)
        check(other.textView.font?.pointSize == 15 && store.values.preview == preferences.preview, "Actual size restores configured sizes")
        check(!document.isDocumentEdited, "Changing settings leaves the saved document clean")

        let script = """
        const p = [...document.querySelectorAll('p')].find(p => p.textContent === 'iiiiii中文，');
        const han = p.querySelector('.preview-chinese');
        const en = getComputedStyle(p), zh = getComputedStyle(han);
        const latin = document.createRange();
        latin.selectNodeContents(p.firstChild);
        return en.fontFamily.includes(english) && zh.fontFamily.includes(chinese)
          && Math.abs(latin.getBoundingClientRect().width - expectedWidth) < 2
          && en.fontSize === '17px' && Math.abs(parseFloat(zh.fontSize) - 22) < 0.01
          && Math.abs(parseFloat(getComputedStyle(document.querySelector('h1 .preview-chinese')).fontSize) - 44) < 0.01
          && han.textContent === '中文，' && !document.querySelector('code .preview-chinese, .katex .preview-chinese');
        """
        let font = NSFontManager.shared.font(withFamily: english.id, traits: [], weight: 5, size: 17)!
        let width = ("iiiiii" as NSString).size(withAttributes: [.font: font]).width
        controller.preview.webView.callAsyncJavaScript(script, arguments: ["english": english.id, "chinese": chinese.id, "expectedWidth": width], in: nil, in: .page) { result in
            self.check((try? result.get()) as? Bool == true, "Mixed text and headings use the selected fonts and sizes immediately")
            self.testReturnKey(in: other, document: second)
        }
    }

    private func testReturnKey(in editor: EditorWindowController, document: MarkdownDocument) {
        guard let window = editor.window else { check(false, "Editor window for typing"); finish(); return }
        editor.setMode(0)
        window.makeKeyAndOrderFront(nil)
        editor.textView.setSelectedRange(NSRange(location: (document.text as NSString).length, length: 0))
        guard let event = NSEvent.keyEvent(
            with: .keyDown, location: .zero, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
            windowNumber: window.windowNumber, context: nil, characters: "\r", charactersIgnoringModifiers: "\r",
            isARepeat: false, keyCode: 36) else { check(false, "Create Return key event"); finish(); return }
        NSApp.postEvent(event, atStart: false)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            self.check(document.text.hasSuffix("  - item\n  "), "Return respects the list setting and keeps indentation")
            self.check(document.isDocumentEdited, "A keyboard edit in full-width edit mode marks the document as unsaved")
            document.close()
            self.finish()
        }
    }

    private func finish() {
        guard !completed else { return }; completed = true
        Self.defaults.removePersistentDomain(forName: Self.defaultsDomain)
        if failures.isEmpty { print("APP SELF-TEST PASSED") }
        else { print("APP SELF-TEST FAILED: \(failures.joined(separator: "; "))") }
        fflush(stdout)
        exit(failures.isEmpty ? 0 : 1)
    }
}
