import AppKit

enum Palette {
    static func color(_ name: String, light: UInt32, dark: UInt32) -> NSColor {
        NSColor(name: NSColor.Name(name)) { appearance in
            let value = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
            return NSColor(srgbRed: CGFloat((value >> 16) & 255) / 255,
                           green: CGFloat((value >> 8) & 255) / 255,
                           blue: CGFloat(value & 255) / 255, alpha: 1)
        }
    }
    static let paper = color("paper", light: 0xFFFFFF, dark: 0x202326)
    static let editor = color("editor", light: 0xF8F9FA, dark: 0x1C1F22)
    static let ink = color("ink", light: 0x343C43, dark: 0xD6DBDF)
    static let muted = color("muted", light: 0x92999E, dark: 0x7F898F)
    static let line = color("line", light: 0xE8EBED, dark: 0x343A3D)
    static let accent = color("accent", light: 0x397568, dark: 0x8BC7B6)
    static let code = color("code", light: 0x826348, dark: 0xD1B18B)
}

final class SurfaceView: NSView {
    let color: NSColor
    init(_ color: NSColor) {
        self.color = color
        super.init(frame: .zero)
        wantsLayer = true
        refresh()
    }
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func viewDidChangeEffectiveAppearance() { super.viewDidChangeEffectiveAppearance(); refresh() }
    func refresh() { effectiveAppearance.performAsCurrentDrawingAppearance { layer?.backgroundColor = color.cgColor } }
}

func label(_ text: String, size: CGFloat = 12, color: NSColor = .secondaryLabelColor, weight: NSFont.Weight = .regular) -> NSTextField {
    let result = NSTextField(labelWithString: text)
    result.font = .systemFont(ofSize: size, weight: weight)
    result.textColor = color
    result.lineBreakMode = .byTruncatingMiddle
    result.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
    return result
}

func pin(_ view: NSView, in parent: NSView, inset: CGFloat = 0) {
    view.translatesAutoresizingMaskIntoConstraints = false
    parent.addSubview(view)
    NSLayoutConstraint.activate([
        view.leadingAnchor.constraint(equalTo: parent.leadingAnchor, constant: inset),
        view.trailingAnchor.constraint(equalTo: parent.trailingAnchor, constant: -inset),
        view.topAnchor.constraint(equalTo: parent.topAnchor, constant: inset),
        view.bottomAnchor.constraint(equalTo: parent.bottomAnchor, constant: -inset)
    ])
}

final class MarkdownTextView: NSTextView {
    var continuesLists = true

    override func insertTab(_ sender: Any?) { insertText("    ", replacementRange: selectedRange()) }

    override func insertNewline(_ sender: Any?) {
        let string = self.string as NSString
        let range = selectedRange()
        let lineRange = string.lineRange(for: NSRange(location: range.location, length: 0))
        let prefix = string.substring(with: NSRange(location: lineRange.location, length: range.location - lineRange.location))
        let pattern = #"^(\s*)(?:(- |\* |\+ |\d+\. )(\[[ xX]\] )?)?"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: prefix, range: NSRange(location: 0, length: (prefix as NSString).length)) else {
            super.insertNewline(sender); return
        }
        let ns = prefix as NSString
        var continuation = ns.substring(with: match.range(at: 1))
        if continuesLists, match.range(at: 2).location != NSNotFound {
            let marker = ns.substring(with: match.range(at: 2))
            if prefix.trimmingCharacters(in: .whitespaces) == ns.substring(with: match.range).trimmingCharacters(in: .whitespaces) {
                insertText("\n", replacementRange: NSRange(location: lineRange.location, length: range.location - lineRange.location))
                return
            }
            if let number = Int(marker.replacingOccurrences(of: ". ", with: "")) { continuation += "\(number + 1). " }
            else { continuation += marker }
            if match.range(at: 3).location != NSNotFound { continuation += "[ ] " }
        }
        insertText("\n" + continuation, replacementRange: range)
    }
}

final class LineNumberRuler: NSRulerView {
    weak var textView: NSTextView?
    init(scrollView: NSScrollView, textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: scrollView, orientation: .verticalRuler)
        clientView = textView
        ruleThickness = 44
    }
    required init(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView, let layout = textView.layoutManager, let container = textView.textContainer else { return }
        Palette.editor.setFill()
        bounds.fill()
        guard layout.numberOfGlyphs > 0 else {
            ("1" as NSString).draw(at: NSPoint(x: 24, y: textView.textContainerInset.height + 2), withAttributes: [.font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular), .foregroundColor: Palette.muted])
            return
        }
        let visible = textView.visibleRect
        let glyphs = layout.glyphRange(forBoundingRect: visible.offsetBy(dx: -textView.textContainerInset.width, dy: -textView.textContainerInset.height), in: container)
        let string = textView.string as NSString
        let characterStart = layout.characterIndexForGlyph(at: min(glyphs.location, max(0, layout.numberOfGlyphs - 1)))
        var line = string.substring(to: min(characterStart, string.length)).reduce(1) { $1 == "\n" ? $0 + 1 : $0 }
        var glyph = glyphs.location
        let attributes: [NSAttributedString.Key: Any] = [.font: NSFont.monospacedDigitSystemFont(ofSize: 10, weight: .regular), .foregroundColor: Palette.muted]
        while glyph < NSMaxRange(glyphs) && glyph < layout.numberOfGlyphs {
            var effective = NSRange()
            let fragment = layout.lineFragmentRect(forGlyphAt: glyph, effectiveRange: &effective)
            let character = layout.characterIndexForGlyph(at: glyph)
            if character == 0 || (character > 0 && string.character(at: character - 1) == 10) {
                let value = "\(line)" as NSString
                let y = fragment.minY + textView.textContainerInset.height - visible.minY + 2
                value.draw(at: NSPoint(x: 31 - value.size(withAttributes: attributes).width, y: y), withAttributes: attributes)
            }
            let charRange = layout.characterRange(forGlyphRange: effective, actualGlyphRange: nil)
            if NSMaxRange(charRange) <= string.length && string.substring(with: charRange).contains("\n") { line += 1 }
            glyph = NSMaxRange(effective)
        }
    }
}
