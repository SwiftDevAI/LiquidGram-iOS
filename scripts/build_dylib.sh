#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

SDK_PATH="$(xcrun --sdk iphoneos --show-sdk-path)"
TOOLCHAIN_SWIFT_LIB="$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain/usr/lib/swift/iphoneos"
SDK_SWIFT_LIB="$SDK_PATH/usr/lib/swift"

OBJ_DIR="$ROOT_DIR/.build_dylib_obj"
DIST_DIR="$ROOT_DIR/dist"
rm -rf "$OBJ_DIR"
mkdir -p "$OBJ_DIR" "$DIST_DIR"

echo "==> [1a/4] Compiling ExpressiveUI Material 3 Expressive Swift Module (arm64, iOS 16.0+)..."
EXPRESSIVE_UI_SOURCES=()
while IFS= read -r f; do
  EXPRESSIVE_UI_SOURCES+=("$f")
done < <(find Vendor/ExpressiveUI/Sources/ExpressiveUI -name "*.swift" | sort)

xcrun --sdk iphoneos swiftc \
  -target arm64-apple-ios16.0 \
  -sdk "$SDK_PATH" \
  -O \
  -whole-module-optimization \
  -parse-as-library \
  -module-name ExpressiveUI \
  -emit-module \
  -emit-module-path "$OBJ_DIR/ExpressiveUI.swiftmodule" \
  -emit-object \
  -o "$OBJ_DIR/ExpressiveUI.o" \
  "${EXPRESSIVE_UI_SOURCES[@]}"

echo "==> [1b/4] Compiling LiquidGramSwift (Mirror Bridge + ExpressiveUI Studio & Edit Sheet)..."
xcrun --sdk iphoneos swiftc \
  -target arm64-apple-ios16.0 \
  -sdk "$SDK_PATH" \
  -O \
  -whole-module-optimization \
  -parse-as-library \
  -module-name LiquidGramSwift \
  -I "$OBJ_DIR" \
  -import-objc-header Sources/UI/LGExpressiveBridgeHeader.h \
  -c \
  Sources/Hooks/LGSwiftBridge.swift \
  Sources/UI/LGExpressiveStudio.swift \
  -o "$OBJ_DIR/LiquidGramSwift.o"

echo "==> [2/4] Compiling C & Objective-C Tweak Sources (arm64, iOS 16.0+)..."
xcrun --sdk iphoneos clang \
  -arch arm64 \
  -isysroot "$SDK_PATH" \
  -miphoneos-version-min=16.0 \
  -O2 -Wall -Wextra -Werror \
  -ISources \
  -c Sources/Core/LGTLCore.c \
  -o "$OBJ_DIR/LGTLCore.o"

OBJC_SOURCES=(
  Sources/Core/LGSideloadFix.m
  Sources/Core/LGConfig.m
  Sources/Core/LGMessageVault.m
  Sources/Core/LGMTProtoInterceptor.m
  Sources/Theme/LGMaterialYouPalette.m
  Sources/Theme/LGLiquidGlassView.m
  Sources/UI/LGBubbleStatusBadgeView.m
  Sources/UI/LGEditHistorySheet.m
  Sources/UI/LGSettingsViewController.m
  Sources/Hooks/LGRuntimeHooks.m
)

for src in "${OBJC_SOURCES[@]}"; do
  base="$(basename "${src%.m}")"
  xcrun --sdk iphoneos clang \
    -arch arm64 \
    -isysroot "$SDK_PATH" \
    -miphoneos-version-min=16.0 \
    -fobjc-arc \
    -O2 -Wall -Wextra -Werror -Wno-deprecated-declarations \
    -ISources \
    -c "$src" \
    -o "$OBJ_DIR/${base}.o"
done

echo "==> [3/4] Linking substrate-free LiquidGram.dylib..."
xcrun --sdk iphoneos clang \
  -dynamiclib \
  -arch arm64 \
  -isysroot "$SDK_PATH" \
  -miphoneos-version-min=16.0 \
  -install_name "@executable_path/Frameworks/LiquidGram.dylib" \
  -L"$SDK_SWIFT_LIB" \
  -L"$TOOLCHAIN_SWIFT_LIB" \
  -Wl,-rpath,/usr/lib/swift \
  -Wl,-rpath,@executable_path/Frameworks \
  -framework UIKit \
  -framework SwiftUI \
  -framework Foundation \
  -framework Security \
  -framework QuartzCore \
  -framework CoreGraphics \
  -lsqlite3 \
  "$OBJ_DIR"/*.o \
  -o "$DIST_DIR/LiquidGram.dylib"

codesign -f -s - "$DIST_DIR/LiquidGram.dylib"

echo "--- Verifying LiquidGram.dylib Mach-O linkage ---"
file "$DIST_DIR/LiquidGram.dylib"
otool -L "$DIST_DIR/LiquidGram.dylib"

# Copy custom Liquid Glass x Material You AppIcon into dist/ for 1-tap selection in Feather / ESign
cp Resources/AppIcon.png "$DIST_DIR/LiquidGram-AppIcon-1024.png"

echo "==> [4/4] Packaging Rootless & Rootful .deb packages..."
RL_STAGE="$OBJ_DIR/deb_rootless"
mkdir -p "$RL_STAGE/DEBIAN" "$RL_STAGE/var/jb/Library/MobileSubstrate/DynamicLibraries"
sed 's/Architecture: iphoneos-arm/Architecture: iphoneos-arm64/' control > "$RL_STAGE/DEBIAN/control"
cp "$DIST_DIR/LiquidGram.dylib" "$RL_STAGE/var/jb/Library/MobileSubstrate/DynamicLibraries/LiquidGram.dylib"
cp LiquidGram.plist "$RL_STAGE/var/jb/Library/MobileSubstrate/DynamicLibraries/LiquidGram.plist"
python3 scripts/make_deb.py "$RL_STAGE" "$DIST_DIR/LiquidGram-Rootless-arm64.deb"

RF_STAGE="$OBJ_DIR/deb_rootful"
mkdir -p "$RF_STAGE/DEBIAN" "$RF_STAGE/Library/MobileSubstrate/DynamicLibraries"
cp control "$RF_STAGE/DEBIAN/control"
cp "$DIST_DIR/LiquidGram.dylib" "$RF_STAGE/Library/MobileSubstrate/DynamicLibraries/LiquidGram.dylib"
cp LiquidGram.plist "$RF_STAGE/Library/MobileSubstrate/DynamicLibraries/LiquidGram.plist"
python3 scripts/make_deb.py "$RF_STAGE" "$DIST_DIR/LiquidGram-Rootful-arm.deb"

ls -lh "$DIST_DIR"
