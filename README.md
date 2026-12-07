# 墨页 Moye

一个简洁的原生 macOS Markdown 编辑器。Swift + AppKit 构建界面，WebKit 实时预览。所有 Markdown、公式渲染库和字体随 App 打包，日常编辑与公式排版无需联网。

[下载安装包](https://github.com/OIerYangJZ/moye/releases/latest) · [查看深色界面](docs/images/dark.png)

![墨页：Markdown 编辑与数学公式实时预览](docs/images/light.png)

## 运行

1. 从 [Releases](https://github.com/OIerYangJZ/moye/releases/latest) 下载 DMG 安装包，或下载 ZIP 后解压。
2. 将「墨页.app」拖进「应用程序」。
3. 在「应用程序」中双击「墨页」，或用 Spotlight 搜索「墨页」。

从源码构建后，也可以直接双击 `build/墨页.app`。

App 的可执行文件、预览页面、公式库和字体都包含在 `.app` 内；运行时不需要项目源码、Node.js、Swift 开发工具、终端或 Codex。安装后可以关闭开发工具，单独使用墨页。

- macOS 14 或更新版本。
- 当前构建面向本机架构（Apple Silicon / arm64）。Intel Mac 可在对应机器上用同一脚本重新构建。
- 本地构建使用临时签名，未做 Apple Developer ID 签名与公证。

## 编辑与阅读

- 原生文件打开、保存、另存为、最近打开与多窗口；支持 `.md`、`.markdown`、`.mdown`、`.mkd`、`.txt`。
- 已命名文件由 macOS 文档系统自动保存；未命名文档关闭时会提示保存。
- 编辑和阅读模式各自占满窗口。分栏模式可以拖动分隔线，切换回来时保留两栏比例。
- 原生撤销、重做、查找与替换；粗体、斜体、行内代码快捷键。
- 源码着色、行号、自动延续列表、字数及光标位置。
- 目录跳转，分栏时按滚动比例同步位置。
- 点击右上角齿轮或按 **⌘,** 打开设置。从本机字体中分别选择预览的中文、英文字体和字号，混排示例会即时更新。
- 设置中也可以调整源码字号、行号、语法高亮、回车延续列表、分栏同步滚动和明暗外观。更改对所有文档生效并自动保存。
- Markdown 表格、任务列表、代码块和图片。相对图片路径从文档所在目录读取；远程图片需要网络。
- UTF-8 / UTF-16 文件保持原编码、BOM 和换行风格。

| 快捷键 | 功能 |
| --- | --- |
| ⌘N / ⌘O | 新建 / 打开 |
| ⌘S / ⇧⌘S | 保存 / 另存为 |
| ⌘1 / ⌘2 / ⌘3 | 编辑 / 分栏 / 阅读 |
| ⌘F | 查找与替换 |
| ⌘B / ⌘I / ⌘E | 粗体 / 斜体 / 行内代码 |
| ⌘Z / ⇧⌘Z | 撤销 / 重做 |
| ⌘, | 打开设置 |
| ⌘+ / ⌘− / ⌘0 | 放大 / 缩小 / 恢复设置中的字号 |

## 数学公式规则

| 写法 | 显示方式 |
| --- | --- |
| `$$x^2$$`（同一行） | 行内公式，即便公式单独占一段 |
| `\(x^2\)` | 行内公式 |
| `\[x^2\]` | 块级公式 |
| 首尾 `$$` 各自占一行，中间放公式 | 块级公式 |

也兼容从转义文本中复制的双反斜杠分隔符 `\\(…\\)`、`\\[…\\]`。公式内部仍使用通常的 LaTeX 命令，例如 `\frac{a}{b}`。

代码块与行内代码里的标记保持原样。单个 `$` 不开启公式，避免把价格误识别为数学表达式。语法错误会保留原公式并提示，不会使整篇预览失败。公式范围遵循 [KaTeX 支持列表](https://katex.org/docs/supported.html)。

## 构建与验证

构建需要 macOS 和 Apple Command Line Tools（`xcode-select --install`），运行公式测试需要 Node.js 20+。离线渲染依赖已包含在仓库中，无需 npm 安装。

```sh
git clone https://github.com/OIerYangJZ/moye.git
cd moye
bash Scripts/build.sh
bash Scripts/package.sh
node --test Tests/math.test.cjs
"build/墨页.app/Contents/MacOS/Moye" --self-test
```

最后一条会打开测试窗口，验证实际 WebKit 渲染、离线字体、HTML 清理、原生编辑与撤销、视图切换、保存和重新读取，完成后自动退出。构建输出是完整 `.app`，源码不需要随应用分发。

## 源码

- `Sources/Moye/`：原生文档、窗口、编辑器、菜单与 WebKit 桥接。
- `Resources/Preview/math.js`：先于 Markdown 转义执行的公式 tokenizer。
- `Resources/Preview/`：本地预览页面、样式与第三方渲染库。
- `Scripts/build.sh`：编译、应用打包、图标生成与本地签名。
- `Scripts/package.sh`：制作带「应用程序」快捷入口的 DMG 安装包。
- `Scripts/vendor.py`：固定版本分发包的 SHA-512 校验与资源提取。

构建缓存、`.app`、DMG 和 ZIP 位于被 Git 忽略的 `build/` 目录；已发布的安装包通过 GitHub Releases 下载。

固定依赖版本：Marked 18.3.0、KaTeX 0.19.1、DOMPurify 3.5.0。对应许可证位于 `Resources/Preview/vendor/`。实现参考 [Marked 扩展接口](https://marked.js.org/using_pro) 与 [KaTeX 渲染选项](https://katex.org/docs/options.html)。

预览内容经过 DOMPurify 清理；数学渲染关闭可信 HTML 命令。文档内脚本无法执行，本地图片读取限制在该文档目录内。点击网页链接会在默认浏览器打开。
