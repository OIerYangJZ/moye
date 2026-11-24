import AppKit
import WebKit

// Integration checks execute inside the actual application bundle and WebKit.
final class AppSelfTest {
    private var document: MarkdownDocument!
    private var controller: EditorWindowController!
    private var failures: [String] = []
    private var completed = false

    func run() {
        print("START application integration test")
        do {
            let source = "# Integration\n\nInline $$x_i$$ and \\(e^{i\\pi}+1=0\\).\n\n\\[\\int_0^1 x\\,dx = \\frac12\\]\n\n$$\nx^2\n$$\n\n`$$literal$$`\n\n<script>window.__unsafe=true</script>\n<img src=x onerror=\"window.__unsafe=true\">"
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
        manager.beginUndoGrouping()
        controller.textView.setSelectedRange(NSRange(location: 0, length: 0))
        controller.textView.insertText("编辑测试\n", replacementRange: NSRange(location: 0, length: 0))
        manager.endUndoGrouping()
        check(document.text.hasPrefix("编辑测试"), "Native editing updates document")
        // NSDocument observes the event's outer undo group when the run loop closes it.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in self?.testUndoAndSave(original: original) }
    }

    private func testUndoAndSave(original: String) {
        let manager = document.undoManager!
        check(document.isDocumentEdited, "Document marks edits as unsaved")
        manager.undo()
        check(document.text == original, "Native undo restores content")
        manager.redo()
        check(document.text.hasPrefix("编辑测试"), "Native redo restores edit")
        for mode in [0, 2, 1] { controller.setMode(mode); check(controller.mode == mode, "View mode \(mode)") }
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
                    self.finish()
                }
            }
        }
    }

    private func finish() {
        guard !completed else { return }; completed = true
        if failures.isEmpty { print("APP SELF-TEST PASSED") }
        else { print("APP SELF-TEST FAILED: \(failures.joined(separator: "; "))") }
        fflush(stdout)
        exit(failures.isEmpty ? 0 : 1)
    }
}
