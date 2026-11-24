import AppKit

@objc(MarkdownDocument)
final class MarkdownDocument: NSDocument {
    var text = ""
    private var encoding = String.Encoding.utf8
    private var byteOrderMark = false
    private var lineEnding = "\n"

    override class var autosavesInPlace: Bool { true }

    override init() {
        super.init()
        hasUndoManager = true
        fileType = "net.daringfireball.markdown"
    }

    override func makeWindowControllers() {
        addWindowController(EditorWindowController(document: self))
    }

    override func read(from data: Data, ofType typeName: String) throws {
        let decoded: String?
        if data.starts(with: [0xFF, 0xFE]) {
            encoding = .utf16LittleEndian
            byteOrderMark = true
            decoded = String(data: data.dropFirst(2), encoding: encoding)
        } else if data.starts(with: [0xFE, 0xFF]) {
            encoding = .utf16BigEndian
            byteOrderMark = true
            decoded = String(data: data.dropFirst(2), encoding: encoding)
        } else {
            encoding = .utf8
            byteOrderMark = data.starts(with: [0xEF, 0xBB, 0xBF])
            decoded = String(data: byteOrderMark ? data.dropFirst(3) : data, encoding: .utf8)
        }
        guard let decoded else {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileReadInapplicableStringEncodingError,
                          userInfo: [NSLocalizedDescriptionKey: "无法读取文件编码，请先将文件转换为 UTF-8 或 UTF-16。"])
        }
        lineEnding = decoded.contains("\r\n") ? "\r\n" : decoded.contains("\r") ? "\r" : "\n"
        text = decoded.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        for controller in windowControllers {
            (controller as? EditorWindowController)?.reloadDocument()
        }
    }

    override func data(ofType typeName: String) throws -> Data {
        let output = text.replacingOccurrences(of: "\n", with: lineEnding)
        guard var data = output.data(using: encoding) else {
            throw NSError(domain: NSCocoaErrorDomain, code: NSFileWriteInapplicableStringEncodingError)
        }
        if byteOrderMark {
            let prefix: [UInt8] = encoding == .utf8 ? [0xEF, 0xBB, 0xBF] : encoding == .utf16LittleEndian ? [0xFF, 0xFE] : [0xFE, 0xFF]
            data.insert(contentsOf: prefix, at: 0)
        }
        return data
    }

    override func updateChangeCount(_ change: NSDocument.ChangeType) {
        super.updateChangeCount(change)
        (windowControllers.first as? EditorWindowController)?.updateDocumentStatus()
    }

    override var fileURL: URL? {
        didSet { (windowControllers.first as? EditorWindowController)?.updateDocumentStatus() }
    }

    var encodingLabel: String {
        encoding == .utf8 ? "UTF-8" : "UTF-16"
    }
}
