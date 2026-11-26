#!/bin/zsh
# SilSüpür'ü derler ve build/SilSupur.app paketini oluşturur.
# Kullanım: ./scripts/build.sh            -> sadece derle
#           ./scripts/build.sh install    -> ~/Applications'a kur ve aç
set -euo pipefail
cd "$(dirname "$0")/.."

APP=build/SilSupur.app
echo "▸ Derleniyor (release)…"
swift build -c release 2>&1 | grep -E "error|Compiling|Build complete" || true
BIN=$(swift build -c release --show-bin-path)/SilSupur
[[ -f "$BIN" ]] || { echo "Derleme başarısız"; exit 1; }

rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/SilSupur"

if [[ ! -f Resources/AppIcon.icns ]]; then
  echo "▸ İkon üretiliyor…"
  TMP=$(mktemp -d)
  swift scripts/make_icon.swift "$TMP/icon.png"
  ICONSET="$TMP/AppIcon.iconset"; mkdir -p "$ICONSET"
  for s in 16 32 128 256 512; do
    sips -z $s $s "$TMP/icon.png" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
    sips -z $((s*2)) $((s*2)) "$TMP/icon.png" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
  done
  iconutil -c icns "$ICONSET" -o Resources/AppIcon.icns
fi
cp Resources/AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"

cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleName</key><string>SilSüpür</string>
  <key>CFBundleDisplayName</key><string>SilSüpür</string>
  <key>CFBundleIdentifier</key><string>com.local.silsupur</string>
  <key>CFBundleExecutable</key><string>SilSupur</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>26.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSPrincipalClass</key><string>NSApplication</string>
  <key>NSAppleEventsUsageDescription</key><string>Çöp kutusunu Finder aracılığıyla boşaltmak için.</string>
</dict></plist>
PLIST

# Geçerli bir "Apple Development" sertifikası varsa onunla imzala: imza kimliği sabit kalır,
# böylece Tam Disk Erişimi izni her yeni derlemede sıfırlanmaz. Yoksa ad-hoc imzaya düş.
IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null | grep "Apple Development" | grep -v REVOKED | head -1 | awk '{print $2}')
if [[ -n "$IDENTITY" ]] && codesign --force --deep --options runtime --sign "$IDENTITY" "$APP" >/dev/null 2>&1; then
  echo "▸ Apple Development sertifikasıyla imzalandı"
else
  codesign --force --deep --sign - "$APP" >/dev/null 2>&1
  echo "▸ Ad-hoc imzalandı (Tam Disk Erişimi her derlemede yeniden verilmeli)"
fi
echo "✓ Hazır: $APP"

if [[ "${1:-}" == "install" ]]; then
  mkdir -p ~/Applications
  pkill -x SilSupur 2>/dev/null || true
  # Eski sürüm tamamen kapanmadan açarsak macOS kapanmakta olanı öne getirir; bekle.
  for _ in {1..50}; do pgrep -x SilSupur >/dev/null || break; sleep 0.1; done
  rm -rf ~/Applications/SilSupur.app
  cp -R "$APP" ~/Applications/
  echo "✓ Kuruldu: ~/Applications/SilSupur.app"
  open ~/Applications/SilSupur.app
fi
