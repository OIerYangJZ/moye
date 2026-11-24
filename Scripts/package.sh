#!/bin/bash
set -euo pipefail

PROJECT_ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="${1:-$PROJECT_ROOT/build/墨页.app}"
APP="$(cd "$(dirname "$APP")" && pwd)/$(basename "$APP")"
if [[ ! -f "$APP/Contents/MacOS/Moye" ]]; then
  echo "App bundle not found: $APP" >&2
  exit 1
fi

codesign --verify --deep --strict "$APP"
VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
ARCH="$(lipo -archs "$APP/Contents/MacOS/Moye" | tr ' ' '-')"
mkdir -p "$PROJECT_ROOT/build"
STAGING_DIR="$(mktemp -d "$PROJECT_ROOT/build/dmg-staging.XXXXXX")"
ditto "$APP" "$STAGING_DIR/墨页.app"
ln -s /Applications "$STAGING_DIR/应用程序"
cat > "$STAGING_DIR/安装与使用.txt" <<'GUIDE'
墨页 · Markdown 编辑器

安装：将「墨页.app」拖到旁边的「应用程序」文件夹。
启动：在「应用程序」中双击「墨页」，或通过 Spotlight 搜索「墨页」。
安装完成后可以推出此磁盘映像。

墨页是独立的原生 macOS App，编辑器、Markdown 渲染、数学公式字体均已内置。
可以关闭 Codex、终端和浏览器后使用；源码文件夹和开发环境不是运行条件。

⌘O：打开 Markdown 文件
⌘N：新建文档
⌘S：保存；首次保存后支持自动保存
⌘1 / ⌘2 / ⌘3：编辑 / 分栏 / 阅读
⌘F：查找与替换

公式：
同一行的 $$x$$ 和 \(x\) 显示为行内公式，可混用。
\[x\] 和上下各自占一行的 $$ 分隔符显示为块级公式。
代码中的公式标记保留原样。

系统要求：macOS 14 或更新版本，Apple Silicon。
这是本地签名版本，未做 Apple Developer ID 公证。
GUIDE

DMG="$PROJECT_ROOT/build/墨页-$VERSION-$ARCH.dmg"
hdiutil create -volname "墨页" -srcfolder "$STAGING_DIR" -fs HFS+ -format UDZO -ov "$DMG"
hdiutil verify "$DMG"
echo "Packaged: $DMG"
