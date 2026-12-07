import AppKit
import Combine
import CoreText
import SwiftUI

enum AppTheme: Int, CaseIterable, Codable {
    case system, light, dark

    var title: String {
        switch self {
        case .system: return "跟随系统"
        case .light: return "浅色"
        case .dark: return "深色"
        }
    }

    var appearance: NSAppearance? {
        switch self {
        case .system: return nil
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        }
    }
}

struct PreviewTypography: Codable, Equatable {
    var chineseFamily = ""
    var englishFamily = ""
    var chineseSize = 16
    var englishSize = 16
}

struct AppPreferences: Codable, Equatable {
    static let sizeRange = 10...36
    var preview = PreviewTypography()
    var editorSize = 14
    var showsLineNumbers = true
    var highlightsSyntax = true
    var continuesLists = true
    var syncsScrolling = true
    var theme = AppTheme.system
    var zoomOffset = 0

    var displayedTypography: PreviewTypography {
        var result = preview
        result.chineseSize += zoomOffset
        result.englishSize += zoomOffset
        return result
    }

    mutating func zoom(by step: Int) {
        let lower = 8 - min(editorSize, preview.chineseSize, preview.englishSize)
        let upper = 72 - max(editorSize, preview.chineseSize, preview.englishSize)
        zoomOffset = step == 0 ? 0 : min(upper, max(lower, zoomOffset + step))
    }
}

final class PreferencesStore: ObservableObject {
    private let defaults: UserDefaults
    var lastViewMode: Int {
        get { defaults.object(forKey: "viewMode") as? Int ?? 1 }
        set { defaults.set(newValue, forKey: "viewMode") }
    }
    @Published var values: AppPreferences {
        didSet {
            guard oldValue != values, let data = try? PropertyListEncoder().encode(values) else { return }
            defaults.set(data, forKey: "preferences")
        }
    }

    init(defaults: UserDefaults) {
        self.defaults = defaults
        if let data = defaults.data(forKey: "preferences"),
           let saved = try? PropertyListDecoder().decode(AppPreferences.self, from: data) {
            values = saved
        } else {
            var initial = AppPreferences()
            let size = defaults.integer(forKey: "editorFontSize")
            if (12...24).contains(size) {
                initial.editorSize = size
                initial.preview.chineseSize = size + 2
                initial.preview.englishSize = size + 2
            }
            initial.theme = AppTheme(rawValue: defaults.integer(forKey: "theme")) ?? .system
            values = initial
        }
    }
}

struct InstalledFontFamily: Identifiable {
    let id: String
    let title: String
    let supportsChinese: Bool
    let supportsEnglish: Bool

    static func available() -> [Self] {
        let manager = NSFontManager.shared
        return manager.availableFontFamilies.compactMap { family in
            guard !family.hasPrefix("."),
                  let font = manager.font(withFamily: family, traits: [], weight: 5, size: 16) else { return nil }
            let characters = font.coveredCharacterSet
            return Self(id: family, title: manager.localizedName(forFamily: family, face: nil),
                        supportsChinese: characters.contains("中"), supportsEnglish: characters.contains("A"))
        }.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
    }
}

private struct SettingsView: View {
    @ObservedObject var store: PreferencesStore
    var fonts: [InstalledFontFamily]

    var body: some View {
        Form {
            Section("预览排版") {
                fontRow("中文", families: fonts.filter(\.supportsChinese),
                        selection: $store.values.preview.chineseFamily, size: \.preview.chineseSize)
                fontRow("英文", families: fonts.filter(\.supportsEnglish),
                        selection: $store.values.preview.englishFamily, size: \.preview.englishSize)
                let chinese = Text("山川与湖泊").font(sampleFont(store.values.preview.chineseFamily, store.values.preview.chineseSize))
                let english = Text("Mountains and lakes").font(sampleFont(store.values.preview.englishFamily, store.values.preview.englishSize))
                Text("\(chinese)  \(english)")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.vertical, 5)
            }
            Section("编辑器") {
                LabeledContent("源码字号") { sizePicker("源码字号", \.editorSize) }
                Toggle("显示行号", isOn: $store.values.showsLineNumbers)
                Toggle("Markdown 语法高亮", isOn: $store.values.highlightsSyntax)
                Toggle("回车时自动延续列表", isOn: $store.values.continuesLists)
            }
            Section("通用") {
                Picker("外观", selection: $store.values.theme) {
                    ForEach(AppTheme.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                Toggle("分栏时同步滚动", isOn: $store.values.syncsScrolling)
            }
        }
        .formStyle(.grouped)
    }

    private func fontRow(_ language: String, families: [InstalledFontFamily], selection: Binding<String>,
                         size: WritableKeyPath<AppPreferences, Int>) -> some View {
        LabeledContent(language) {
            HStack(spacing: 10) {
                Picker("\(language)字体", selection: selection) {
                    Text("系统默认").tag("")
                    if !selection.wrappedValue.isEmpty && !families.contains(where: { $0.id == selection.wrappedValue }) {
                        Text("\(selection.wrappedValue)（不可用）").tag(selection.wrappedValue)
                    }
                    Divider()
                    ForEach(families) { Text($0.title).tag($0.id) }
                }
                .labelsHidden()
                .frame(width: 205)
                sizePicker("\(language)字号", size)
            }
        }
    }

    private func sizePicker(_ title: String, _ path: WritableKeyPath<AppPreferences, Int>) -> some View {
        Picker(title, selection: Binding(get: { store.values[keyPath: path] }, set: { size in
            var values = store.values
            values[keyPath: path] = size
            values.zoomOffset = 0
            store.values = values
        })) {
            ForEach(AppPreferences.sizeRange, id: \.self) { Text("\($0) pt").tag($0) }
        }
        .labelsHidden()
        .frame(width: 74)
    }

    private func sampleFont(_ family: String, _ size: Int) -> Font {
        family.isEmpty ? .system(size: CGFloat(size)) : .custom(family, fixedSize: CGFloat(size))
    }
}

final class SettingsWindowController: NSWindowController {
    private var fontObservation: AnyCancellable?

    init(store: PreferencesStore = .shared) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 500, height: 540),
                              styleMask: [.titled, .closable], backing: .buffered, defer: false)
        window.title = "设置"
        window.tabbingMode = .disallowed
        window.isReleasedWhenClosed = false
        let form = NSHostingView(rootView: SettingsView(store: store, fonts: InstalledFontFamily.available()))
        window.contentView = form
        window.center()
        super.init(window: window)
        let changed = Notification.Name(kCTFontManagerRegisteredFontsChangedNotification as String)
        fontObservation = DistributedNotificationCenter.default().publisher(for: changed).receive(on: RunLoop.main).sink { [weak form] _ in
            form?.rootView.fonts = InstalledFontFamily.available()
        }
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }
}
