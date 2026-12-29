#!/usr/bin/env zsh
set -euo pipefail
cd -- "${0:A:h}"

APP_NAME="AirMouse"
APP_BUNDLE="${APP_NAME}.app"
SIGN_IDENTITY="${AIRMOUSE_SIGNING_IDENTITY:--}"
OPT_LEVEL="${AIRMOUSE_OPTIMIZATION:--O}"

echo "▸ Ensuring original procedural assets exist..."
if [[ ! -f Resources/Generated/AppIcon.icns || ! -f Resources/Generated/CaseFront.png || ! -f Resources/Generated/TapClick.wav ]]; then
    swift scripts/make-assets.swift Resources/Generated
fi

compiled="$(mktemp -d)"
trap 'rm -rf "$compiled"' EXIT

echo "▸ Compiling ClosedCaseMotion.bin (with --experimental-airpods5 support)..."
clang -fobjc-arc -Wall -Wextra -Werror \
    -framework Foundation -framework CoreBluetooth -framework IOBluetooth -framework CoreMotion \
    Sources/ClosedCaseMotion/CaseSustainedRenewal.m \
    -o "$compiled/ClosedCaseMotion.bin"

echo "▸ Compiling ClosedCaseRestore.bin..."
xcrun swiftc -swift-version 5 "$OPT_LEVEL" \
    Sources/ClosedCaseRestore/ClosedCaseRestore.swift \
    -o "$compiled/ClosedCaseRestore.bin" \
    -framework Foundation -framework CoreBluetooth -framework IOBluetooth

echo "▸ Compiling AirCursorCore module..."
xcrun swiftc -swift-version 5 "$OPT_LEVEL" \
    -emit-module -emit-library \
    -module-name AirCursorCore \
    -emit-module-path "$compiled/AirCursorCore.swiftmodule" \
    -o "$compiled/libAirCursorCore.dylib" \
    -Xlinker -install_name -Xlinker @rpath/libAirCursorCore.dylib \
    Sources/AirCursorCore/*.swift

echo "▸ Compiling AirMouse app..."
APP_SOURCES=(
    Sources/AirMouse/App/*.swift
    Sources/AirMouse/Output/*.swift
    Sources/AirMouse/HeadMode/*.swift
    Sources/AirMouse/CaseMode/*.swift
    Sources/AirMouse/Interface/*.swift
)
xcrun swiftc -swift-version 5 "$OPT_LEVEL" \
    -I "$compiled" -L "$compiled" -lAirCursorCore \
    -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
    "${APP_SOURCES[@]}" \
    -o "$compiled/$APP_NAME" \
    -framework AppKit -framework SwiftUI -framework CoreMotion -framework IOBluetooth \
    -framework CoreBluetooth -framework MediaPlayer -framework Carbon -framework CoreAudio \
    -framework AVFoundation -framework JavaScriptCore -framework QuartzCore \
    -framework ApplicationServices -framework CryptoKit

echo "▸ Compiling AirCursorCoreTests runner..."
xcrun swiftc -swift-version 5 "$OPT_LEVEL" -parse-as-library \
    -I "$compiled" -L "$compiled" -lAirCursorCore \
    -Xlinker -rpath -Xlinker "$compiled" \
    Tests/AirCursorCoreTests/CoreTestRunner.swift \
    -o "$compiled/AirCursorCoreTests"

echo "▸ Compiling ModeSwitchTests runner..."
MODE_TEST_SOURCES=(
    Sources/AirMouse/App/Protocols.swift
    Sources/AirMouse/App/ModeManager.swift
    Sources/AirMouse/App/AirMouseSettings.swift
    Sources/AirMouse/App/DiagnosticLogger.swift
    Sources/AirMouse/CaseMode/ClosedCaseAirPods.swift
    Tests/ModeSwitchTests/ModeSwitchTestRunner.swift
)
xcrun swiftc -swift-version 5 "$OPT_LEVEL" \
    -I "$compiled" -L "$compiled" -lAirCursorCore \
    -Xlinker -rpath -Xlinker "$compiled" \
    "${MODE_TEST_SOURCES[@]}" \
    -o "$compiled/ModeSwitchTests" \
    -framework Foundation -framework CoreBluetooth

echo "▸ Assembling $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS" "$APP_BUNDLE/Contents/Resources" "$APP_BUNDLE/Contents/Frameworks"

cp "$compiled/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/$APP_NAME"
cp "$compiled/libAirCursorCore.dylib" "$APP_BUNDLE/Contents/Frameworks/libAirCursorCore.dylib"
cp "$compiled/ClosedCaseMotion.bin" "$APP_BUNDLE/Contents/Resources/ClosedCaseMotion.bin"
cp "$compiled/ClosedCaseRestore.bin" "$APP_BUNDLE/Contents/Resources/ClosedCaseRestore.bin"
cp Resources/Info.plist "$APP_BUNDLE/Contents/Info.plist"
cp Resources/Generated/AppIcon.icns "$APP_BUNDLE/Contents/Resources/AppIcon.icns"
cp Resources/Generated/CaseFront.png "$APP_BUNDLE/Contents/Resources/CaseFront.png"
for i in {00..11}; do
    cp "Resources/Generated/CaseLid${i}.png" "$APP_BUNDLE/Contents/Resources/CaseLid-${i}.png"
done
cp Resources/Generated/TapClick.wav "$APP_BUNDLE/Contents/Resources/TapClick.wav"
cp Resources/Generated/NotchShimmer.wav "$APP_BUNDLE/Contents/Resources/NotchShimmer.wav"
cp Sources/AirMouse/CaseMode/Orientation.js "$APP_BUNDLE/Contents/Resources/ClosedCaseOrientation.js"
cp LICENSE "$APP_BUNDLE/Contents/Resources/LICENSE"
printf 'APPL????' > "$APP_BUNDLE/Contents/PkgInfo"

echo "▸ Signing $APP_BUNDLE ($SIGN_IDENTITY)..."
codesign --force --sign "$SIGN_IDENTITY" --timestamp=none "$APP_BUNDLE/Contents/Frameworks/libAirCursorCore.dylib"
codesign --force --sign "$SIGN_IDENTITY" --timestamp=none "$APP_BUNDLE/Contents/Resources/ClosedCaseMotion.bin"
codesign --force --sign "$SIGN_IDENTITY" --timestamp=none "$APP_BUNDLE/Contents/Resources/ClosedCaseRestore.bin"
codesign --force --sign "$SIGN_IDENTITY" --timestamp=none --entitlements Resources/AirMouse.entitlements "$APP_BUNDLE"
codesign --verify --strict --verbose=1 "$APP_BUNDLE"

/System/Library/Frameworks/CoreServices.framework/Versions/A/Frameworks/LaunchServices.framework/Versions/A/Support/lsregister -f "$PWD/$APP_BUNDLE"

echo "▸ Running all offline checks and unit tests..."
"$APP_BUNDLE/Contents/Resources/ClosedCaseMotion.bin" --self-test
"$APP_BUNDLE/Contents/MacOS/$APP_NAME" --self-test
"$APP_BUNDLE/Contents/MacOS/$APP_NAME" --check-closed-case-native
"$APP_BUNDLE/Contents/MacOS/$APP_NAME" --check-audio-output-policy
"$APP_BUNDLE/Contents/MacOS/$APP_NAME" --check-closed-case-tap Tests/Fixtures/TapFixtures.csv
"$compiled/AirCursorCoreTests"
"$compiled/ModeSwitchTests"

echo "✓ AirMouse built and all offline checks & unit tests passed!"
