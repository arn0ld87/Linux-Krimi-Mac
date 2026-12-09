#!/bin/zsh
# Baut NACHTDIFF fuer das iPhone nach dist/ios-simulator/NACHTDIFF.app.
# Build-Produkte liegen in ~/Library/Developer/StaffelZwei, ausserhalb des Repos.
#
# Usage: ./build-ios.sh              Debug-Build fuer den iOS-Simulator
#        ./build-ios.sh --release    Release-Build fuer den iOS-Simulator
#        ./build-ios.sh --run        zusaetzlich im gebooteten Simulator installieren und starten
#        ./build-ios.sh --device     fuer echte Geraete kompilieren (arm64, unsigniert) nach dist/ios-device/
#
# Sicherheitsregeln (wie build.sh):
#  * Simulator-Bundles werden ausschliesslich ad-hoc signiert.
#  * Das Geraete-Bundle bleibt unsigniert: Zertifikat, Team und Provisioning
#    gehoeren zum Apple-Konto und werden hier nie angefasst. Ohne Signatur
#    laesst es sich auf keinem iPhone installieren.
#  * Kein --force. Vorhandene Bundles werden mit Zeitstempel gesichert.
set -euo pipefail
here=${0:A:h}
name="StaffelZwei"
bundle_name="NACHTDIFF"
bundle_id="de.alex-schneider.staffelzwei"
min_os="18.0"
config=debug
run=0
device=0

for arg in "$@"; do
  case "$arg" in
    --release) config=release ;;
    --debug)   config=debug ;;
    --run)     run=1 ;;
    --device)  device=1 ;;
    *) echo "unknown option: $arg"; exit 2 ;;
  esac
done
if [[ "$device" == 1 && "$run" == 1 ]]; then
  echo "--run needs the simulator build; an unsigned device build cannot be installed"; exit 2
fi

if [[ "$device" == 1 ]]; then
  sdk_name=iphoneos; triple="arm64-apple-ios$min_os"; platform=iPhoneOS; flavor=ios-device
else
  sdk_name=iphonesimulator; triple="arm64-apple-ios$min_os-simulator"; platform=iPhoneSimulator; flavor=ios-simulator
fi
sdk=$(xcrun --sdk "$sdk_name" --show-sdk-path 2>/dev/null) || {
  echo "build failed: no $sdk_name SDK (full Xcode with the iOS platform is required)"; exit 1; }
scratch="$HOME/Library/Developer/$name/build-$flavor"
staging_root="$HOME/Library/Developer/$name/staging"

build_log=$(mktemp)
build_ok=1
swift build -c "$config" --package-path "$here" --scratch-path "$scratch" \
  --triple "$triple" --sdk "$sdk" --product "$name" > "$build_log" 2>&1 || build_ok=0
sed $'s/\x1b\\[[0-9;]*m//g' "$build_log" | grep -E "error:|warning:|Build complete" | grep -v "^\[" | sort -u | head -30 || true
rm -f "$build_log"
[[ "$build_ok" == 1 ]] || { echo "build failed"; exit 1; }

bin="$scratch/$config/$name"
[[ -x "$bin" ]] || { echo "build failed: no binary"; exit 1; }
stale=$(find "$here/Sources" -name '*.swift' -newer "$bin" | head -1)
[[ -z "$stale" ]] || { echo "build failed: binary is older than $stale"; exit 1; }

guest_root="$HOME/Library/Developer/$name/linux-guest-x86"
guest_cache="$HOME/Library/Developer/$name/guest-download-x86"
guest_stale=0
for needed in bzImage initramfs.cpio.gz libv86.mjs v86.wasm seabios.bin; do
  [[ -s "$guest_root/$needed" ]] || guest_stale=1
done
if [[ "$guest_stale" == 0 ]]; then
  for source in tools/build-linux-guest-x86.py tools/build-linux-guest.py tools/linux-guest/init-x86.sh \
                tools/linux-guest/main.go tools/linux-guest/missions.go tools/linux-guest/terminal.go \
                tools/linux-guest/terminal.bashrc tools/linux-guest/freigabe.png \
                Sources/StaffelCore/Resources/Missions.json Resources/Einsatzszene/wiederganger-zettel.png; do
    [[ "$here/$source" -nt "$guest_root/initramfs.cpio.gz" ]] && guest_stale=1
  done
fi
if [[ "$guest_stale" == 1 ]]; then
  python3 "$here/tools/build-linux-guest-x86.py" "$guest_root" "$guest_cache"
fi

stamp=$(date +%Y%m%d%H%M%S)
stage="$staging_root/$flavor-$stamp"
app="$stage/$bundle_name.app"
mkdir -p "$app"
cp "$bin" "$app/$name"
cp "$here/Resources/StaffelZwei-Trailer.mp4" "$app/"
cp -R "$here/Resources/Einsatzszene" "$app/"
cp "$here/Sources/StaffelCore/Resources/Missions.json" "$app/"
# Emuliertes Linux: x86-Gast und Emulator, aus fixierten Archiven gebaut.
mkdir -p "$app/LinuxGuest"
cp "$guest_root/bzImage" "$guest_root/initramfs.cpio.gz" "$guest_root/libv86.mjs" "$guest_root/v86.wasm" \
   "$guest_root/seabios.bin" "$guest_root/LICENSE-v86.txt" "$app/LinuxGuest/"
cp "$here/Resources/PhoneEmulator/host.html" "$here/Resources/PhoneEmulator/host.js" \
   "$here/Resources/PhoneEmulator/LICENSES.txt" "$app/LinuxGuest/"
sed -e "s/__BUILD__/$stamp/" -e "s/__PLATFORM__/$platform/" -e "s/__PLATFORM_NAME__/$sdk_name/" \
  "$here/Info-iOS.plist.in" > "$app/Info.plist"

# App-Icon aus derselben Icon-Composer-Quelle wie die Mac-App, dazu die Startfarbe.
icon_work=$(mktemp -d)
xcrun actool "$here/Icon/AppIcon.icon" "$here/Resources/PhoneAssets.xcassets" --compile "$icon_work" --platform "$sdk_name" \
  --minimum-deployment-target "$min_os" --target-device iphone --app-icon AppIcon \
  --output-partial-info-plist "$icon_work/partial.plist" --errors --warnings > "$icon_work/actool.log" 2>&1 || {
    cat "$icon_work/actool.log"; echo "build failed: app icon"; exit 1; }
[[ -s "$icon_work/Assets.car" ]] || { echo "build failed: no Assets.car"; exit 1; }
cp "$icon_work/Assets.car" "$app/"
find "$icon_work" -maxdepth 1 -name 'AppIcon*.png' -exec cp {} "$app/" \;
/usr/libexec/PlistBuddy -c "Merge $icon_work/partial.plist" "$app/Info.plist"
rm -rf "$icon_work"
plutil -lint "$app/Info.plist" > /dev/null

xattr -cr "$app"
if codesign -dv "$app/$name" >/dev/null 2>&1; then
  codesign --remove-signature "$app/$name"
fi
if [[ "$device" == 0 ]]; then
  codesign --sign - "$app"
  codesign --verify --deep --strict "$app"
  echo "codesign --verify --deep --strict: ok (ad-hoc, simulator only)"
else
  echo "device build left unsigned: sign it with your Apple developer identity to install it"
fi

target="$here/dist/$flavor/$bundle_name.app"
mkdir -p "$here/dist/$flavor"
if [[ -e "$target" ]]; then
  backup="$here/dist/$flavor/$bundle_name.app.bak-$stamp"
  mv "$target" "$backup"
  echo "moved previous app to $backup"
fi
mv "$app" "$target"
echo "built $target"

if [[ "$run" == 1 ]]; then
  xcrun simctl install booted "$target"
  xcrun simctl launch booted "$bundle_id"
fi
