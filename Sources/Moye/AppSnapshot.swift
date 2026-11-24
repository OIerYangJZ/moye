import AppKit
import WebKit

// Captures only this app's own views, including WebKit's separately composited layer.
final class AppSnapshot {
    static func capture(_ controller: EditorWindowController, to path: String) {
        controller.preview.onLayoutReady = nil
        controller.window?.makeKeyAndOrderFront(nil)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
            guard let root = controller.window?.contentView,
                  let bitmap = root.bitmapImageRepForCachingDisplay(in: root.bounds) else { exit(1) }
            root.cacheDisplay(in: root.bounds, to: bitmap)
            controller.preview.webView.takeSnapshot(with: nil) { snapshot, error in
                guard let snapshot, error == nil else { exit(1) }
                let image = NSImage(size: root.bounds.size)
                image.addRepresentation(bitmap)
                image.lockFocus()
                snapshot.draw(in: controller.preview.webView.convert(controller.preview.webView.bounds, to: root))
                image.unlockFocus()
                guard let tiff = image.tiffRepresentation,
                      let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else { exit(1) }
                do {
                    try png.write(to: URL(fileURLWithPath: path))
                    print("SNAPSHOT: \(path)")
                    fflush(stdout)
                    exit(0)
                } catch { fputs("\(error)\n", stderr); exit(1) }
            }
        }
    }
}
