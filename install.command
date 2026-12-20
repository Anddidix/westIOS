#!/bin/bash
# ETL Pipeline - macOS installer. No administrator password needed.
#
# Installs "ETL Pipeline.app" into ~/Applications. The app runs the original
# program code on Python 3.13; its data lives in ~/ETL Pipeline.
# Safe to run again: that is also how you upgrade or repair the app.

set -euo pipefail

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PAYLOAD="$HERE/payload"
APP_NAME="ETL Pipeline"
APPS_DIR="$HOME/Applications"
APP="$APPS_DIR/$APP_NAME.app"
SUPPORT="$HOME/Library/Application Support/ETL Pipeline"
LOG="$SUPPORT/install.log"
STAGE=""

mkdir -p "$SUPPORT"
exec > >(tee -a "$LOG") 2>&1

say()  { printf '\n==> %s\n' "$*"; }
pause_and_exit() {
  local code="$1"
  echo
  read -r -p "按回车键关闭这个窗口…" _ || true
  exit "$code"
}
fail() {
  printf '\n[安装失败] %s\n' "$*"
  printf '安装日志：%s\n' "$LOG"
  [ -n "$STAGE" ] && rm -rf "$STAGE"
  pause_and_exit 1
}
trap 'fail "第 $LINENO 行的命令出错（见上方输出）"' ERR

echo "======== ETL Pipeline 安装  $(date '+%Y-%m-%d %H:%M:%S') ========"
[ "$(uname -s)" = "Darwin" ] || fail "这个安装程序只能在 macOS 上运行。"
[ -f "$PAYLOAD/app/launcher.py" ] || fail "找不到 payload 文件夹，请把整个 ETL-Pipeline-macOS 文件夹解压完整后再运行。"
APP_VERSION="$(tr -d '[:space:]' < "$PAYLOAD/app/seed/VERSION")"
echo "版本：$APP_VERSION    macOS $(sw_vers -productVersion)    $(uname -m)"

# ---------------------------------------------------------------- Python 3.13
# The program code is Python 3.13 bytecode, so exactly 3.13 is required,
# with Tk for the window.
py_ok() {
  [ -n "$1" ] && [ -x "$1" ] &&
    "$1" -c 'import sys, tkinter; assert sys.version_info[:2] == (3, 13); tkinter.Tcl()' >/dev/null 2>&1
}

say "查找 Python 3.13…"
PY=""
for c in \
  "/Library/Frameworks/Python.framework/Versions/3.13/bin/python3.13" \
  "/opt/homebrew/bin/python3.13" \
  "/usr/local/bin/python3.13" \
  "$(command -v python3.13 || true)"; do
  if py_ok "$c"; then PY="$c"; break; fi
done

if [ -z "$PY" ]; then
  say "没有找到可用的 Python 3.13，正在下载一份（只放在你的用户目录里）…"
  # uv (astral.sh) fetches a standalone Python build; it is installed into a
  # private folder and does not touch your shell settings.
  UV_DIR="$HOME/.local/share/etl-pipeline/uv"
  UV="$UV_DIR/uv"
  if [ ! -x "$UV" ] && [ ! -x "$UV_DIR/bin/uv" ]; then
    curl -LsSf https://astral.sh/uv/install.sh | env UV_UNMANAGED_INSTALL="$UV_DIR" INSTALLER_NO_MODIFY_PATH=1 sh
  fi
  [ -x "$UV" ] || UV="$UV_DIR/bin/uv"
  [ -x "$UV" ] || fail "下载 uv 失败，请检查网络后重试。"
  UV_PYTHON_PREFERENCE=only-managed "$UV" python install 3.13
  PY="$(UV_PYTHON_PREFERENCE=only-managed "$UV" python find 3.13)"
  py_ok "$PY" || fail "下载的 Python 3.13 无法打开图形界面（tkinter 不可用）。"
fi
echo "使用 Python：$PY ($("$PY" -c 'import sys; print(sys.version.split()[0])'))"

# ---------------------------------------------------------------- build app
mkdir -p "$APPS_DIR"
STAGE="$(mktemp -d "$APPS_DIR/.etl-pipeline-install.XXXXXX")"
B="$STAGE/$APP_NAME.app"
mkdir -p "$B/Contents/MacOS" "$B/Contents/Resources"
cp -R "$PAYLOAD/app" "$B/Contents/Resources/app"

say "安装运行库（pandas、openpyxl 等，第一次需要几分钟）…"
"$PY" -m venv "$B/Contents/Resources/venv"
VPY="$B/Contents/Resources/venv/bin/python"
"$VPY" -m pip install --disable-pip-version-check --only-binary=:all: \
  -r "$PAYLOAD/requirements.txt"

sed "s/@VERSION@/$APP_VERSION/g" "$PAYLOAD/Info.plist.in" > "$B/Contents/Info.plist"
plutil -lint "$B/Contents/Info.plist" >/dev/null

cat > "$B/Contents/MacOS/$APP_NAME" <<'EOF'
#!/bin/bash
CONTENTS="$(cd "$(dirname "$0")/.." && pwd)"
export PYTHONUTF8=1
exec "$CONTENTS/Resources/venv/bin/python" "$CONTENTS/Resources/app/launcher.py" "$@"
EOF
chmod 755 "$B/Contents/MacOS/$APP_NAME"

make_icns() {
  local png="$1" out="$2" tmp iconset s d
  tmp="$(mktemp -d)"
  iconset="$tmp/AppIcon.iconset"
  mkdir -p "$iconset"
  for s in 16 32 128 256 512; do
    d=$((s * 2))
    sips -z "$s" "$s" "$png" --out "$iconset/icon_${s}x${s}.png" >/dev/null
    sips -z "$d" "$d" "$png" --out "$iconset/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$iconset" -o "$out"
  rm -rf "$tmp"
}
if ! make_icns "$PAYLOAD/app/seed/assets/app_icon.png" "$B/Contents/Resources/AppIcon.icns"; then
  echo "（图标生成失败，不影响使用）"
fi

# ---------------------------------------------------------------- self-test
# The app's own --selftest renders every view and dialog, then quits.
# It runs against a throw-away data folder, so ~/ETL Pipeline is untouched.
if [ "${SKIP_SELFTEST:-0}" = "1" ]; then
  say "已按要求跳过自检。"
else
  say "自检：打开一次界面做渲染测试（窗口会闪一下）…"
  TEST_HOME="$(mktemp -d)"
  ETL_PIPELINE_HOME="$TEST_HOME/data" "$B/Contents/MacOS/$APP_NAME" --selftest \
    > "$TEST_HOME/selftest.log" 2>&1 &
  TEST_PID=$!
  for _ in $(seq 1 180); do
    kill -0 "$TEST_PID" 2>/dev/null || break
    sleep 1
  done
  kill "$TEST_PID" 2>/dev/null || true
  wait "$TEST_PID" 2>/dev/null || true
  tail -n 20 "$TEST_HOME/selftest.log"
  if ! grep -q "SELFTEST OK" "$TEST_HOME/selftest.log"; then
    cp "$TEST_HOME/selftest.log" "$SUPPORT/selftest-failed.log" || true
    fail "自检没有通过，旧版本（如果有）保持不变。自检日志：$SUPPORT/selftest-failed.log"
  fi
  rm -rf "$TEST_HOME"
  echo "自检通过。"
fi

# ---------------------------------------------------------------- install
say "安装到 $APP"
if [ -d "$APP" ]; then
  mv "$APP" "$STAGE/previous.app"
fi
mv "$B" "$APP"
rm -rf "$STAGE"
STAGE=""
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
[ -x "$LSREGISTER" ] && "$LSREGISTER" -f "$APP" >/dev/null 2>&1 || true
touch "$APP"

trap - ERR
cat <<EOF

✅ 安装完成：ETL Pipeline $APP_VERSION

  • 打开方式：访达 → 前往 → 个人（主目录）→ 应用程序 → ETL Pipeline，
    或者按 ⌘+空格 搜索 "ETL Pipeline"。可以把它拖到程序坞里。
  • 数据文件夹：$HOME/ETL Pipeline
    （config、output、logs、backup 和两个 Excel 模板都在这里，
     和 Windows 版的安装目录结构一样）
  • 第一次打开后，在左侧 Settings 里填坚果云 cookies 和 Google 密钥，
    方法见数据文件夹里的 QUICKSTART.md。
EOF
open -R "$APP" || true
pause_and_exit 0
