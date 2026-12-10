#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$ROOT_DIR/build"
APP_DIR="$BUILD_DIR/PulseBar.app"

INSTALL_APP=false
for arg in "$@"; do
  case "$arg" in
    --install)
      INSTALL_APP=true
      ;;
    -h|--help)
      echo "Usage: ./build.sh [--install]"
      echo "  --install   Copy built PulseBar.app to /Applications after building"
      exit 0
      ;;
    *)
      echo "Unknown option: $arg" >&2
      exit 1
      ;;
  esac
done

ARCH="${ARCH:-$(uname -m)}"
TARGET="${ARCH}-apple-macosx14.0"

if [[ -z "${SDK:-}" ]]; then
  if SDK="$(xcrun --show-sdk-path 2>/dev/null)" && [[ -d "$SDK" ]]; then
    :
  elif [[ -d "/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk" ]]; then
    SDK="/Library/Developer/CommandLineTools/SDKs/MacOSX.sdk"
  else
    echo "Error: macOS SDK not found. Install Xcode Command Line Tools with: xcode-select --install" >&2
    exit 1
  fi
fi

if [[ -z "${SWIFTC:-}" ]]; then
  if SWIFTC="$(xcrun --find swiftc 2>/dev/null)" && [[ -x "$SWIFTC" ]]; then
    :
  elif [[ -x "/Library/Developer/CommandLineTools/usr/bin/swiftc" ]]; then
    SWIFTC="/Library/Developer/CommandLineTools/usr/bin/swiftc"
  else
    echo "Error: swiftc not found. Install Xcode Command Line Tools with: xcode-select --install" >&2
    exit 1
  fi
fi

MODCACHE="$BUILD_DIR/modcache"
VFS_DIR="$BUILD_DIR/vfs"
VFS_OVERLAY="$VFS_DIR/overlay.yaml"
export TMPDIR="$BUILD_DIR/tmp"
export CLANG_MODULE_CACHE_PATH="$MODCACHE"

echo "==> Preparing build directories..."
echo "    Target : $TARGET"
echo "    SDK    : $SDK"
echo "    swiftc : $SWIFTC"
rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS" "$APP_DIR/Contents/Resources" "$MODCACHE" "$TMPDIR" "$VFS_DIR"

VFS_FLAGS=()
if [[ -f "/Library/Developer/CommandLineTools/usr/include/swift/module.modulemap" ]]; then
  # Work around duplicate SwiftBridging modulemap in macOS CLT without modifying system files
  : > "$VFS_DIR/empty.modulemap"
  cat <<EOF > "$VFS_OVERLAY"
{
  "version": 0,
  "roots": [
    {
      "name": "/Library/Developer/CommandLineTools/usr/include/swift",
      "type": "directory",
      "contents": [
        {
          "name": "module.modulemap",
          "type": "file",
          "external-contents": "$VFS_DIR/empty.modulemap"
        }
      ]
    }
  ]
}
EOF
  VFS_FLAGS=(-vfsoverlay "$VFS_OVERLAY" -Xcc -ivfsoverlay -Xcc "$VFS_OVERLAY")
fi

echo "==> Generating AppIcon.icns..."
"$SWIFTC" \
  -module-cache-path "$MODCACHE" \
  -sdk "$SDK" \
  -target "$TARGET" \
  "${VFS_FLAGS[@]}" \
  "$ROOT_DIR/scripts/make_icon.swift" \
  -o "$BUILD_DIR/make_icon"
"$BUILD_DIR/make_icon" "$APP_DIR/Contents/Resources/AppIcon.icns"

echo "==> Compiling PulseBar (Native SwiftUI / $ARCH)..."
"$SWIFTC" \
  -O \
  -swift-version 5 \
  -module-cache-path "$MODCACHE" \
  -sdk "$SDK" \
  -target "$TARGET" \
  "${VFS_FLAGS[@]}" \
  -framework AppKit \
  -framework SwiftUI \
  -framework IOKit \
  -framework Combine \
  -o "$APP_DIR/Contents/MacOS/PulseBar" \
  "$ROOT_DIR/Sources/SystemMonitor.swift" \
  "$ROOT_DIR/Sources/CacheCleaner.swift" \
  "$ROOT_DIR/Sources/FocusManager.swift" \
  "$ROOT_DIR/Sources/LaunchAtLogin.swift" \
  "$ROOT_DIR/Sources/DashboardView.swift" \
  "$ROOT_DIR/Sources/PulseBarApp.swift"

cp "$ROOT_DIR/Resources/Info.plist" "$APP_DIR/Contents/Info.plist"

echo "==> Ad-hoc signing PulseBar.app..."
codesign --force --deep --sign - "$APP_DIR"

echo "==> Build complete!"
ls -lh "$APP_DIR/Contents/MacOS/PulseBar"
du -sh "$APP_DIR"

if [[ "$INSTALL_APP" == true ]]; then
  echo "==> Installing to /Applications/PulseBar.app..."
  rm -rf "/Applications/PulseBar.app"
  cp -R "$APP_DIR" "/Applications/PulseBar.app"
  echo "==> Installed! Launch with: open /Applications/PulseBar.app"
fi
