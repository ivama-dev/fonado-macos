#!/bin/bash
set -euo pipefail
umask 022
cd "$(dirname "$0")/.."

# The universal App Store record shares ai.fonado.ios across Apple platforms.
# Ordinary local Mac builds continue to use ai.fonado.macos.
STORE_BUILD_NUMBER="${FONADO_STORE_BUILD_NUMBER:-62}"
STORE_OUTPUT_DIR="${FONADO_STORE_OUTPUT_DIR:-/private/tmp/FonadoMacAppStore}"
STORE_PACKAGE_DIR="${FONADO_STORE_PACKAGE_DIR:-$PWD/build/MacSourcePackages}"
mkdir -p "$STORE_OUTPUT_DIR"

xcodebuild -project macos/FonadoMac.xcodeproj -scheme FonadoMac \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath "$STORE_OUTPUT_DIR/DerivedData" \
  -clonedSourcePackagesDirPath "$STORE_PACKAGE_DIR" \
  -disableAutomaticPackageResolution -skipPackageUpdates -onlyUsePackageVersionsFromResolvedFile -jobs 2 \
  -archivePath "$STORE_OUTPUT_DIR/Fonado.xcarchive" \
  PRODUCT_BUNDLE_IDENTIFIER=ai.fonado.ios \
  CURRENT_PROJECT_VERSION="$STORE_BUILD_NUMBER" \
  ONLY_ACTIVE_ARCH=NO 'ARCHS=arm64 x86_64' archive

STORE_ARCHIVE="$STORE_OUTPUT_DIR/Fonado.xcarchive"
STORE_APP_PATH=$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:ApplicationPath' "$STORE_ARCHIVE/Info.plist")
STORE_IDENTITY=$(/usr/libexec/PlistBuddy -c 'Print :ApplicationProperties:SigningIdentity' "$STORE_ARCHIVE/Info.plist")
STORE_APP="$STORE_ARCHIVE/Products/$STORE_APP_PATH"
STORE_MEDIASTREAMER="$STORE_APP/Contents/Frameworks/mediastreamer2.framework/Versions/A"
STORE_WEBRTC_PLUGIN="$STORE_MEDIASTREAMER/Libraries/libmswebrtc.so"

# Xcode's store exporter preserves this identifier. Without it, Apple rejects
# the signature because the generated identifier and designated requirement differ.
/usr/bin/codesign --force --sign "$STORE_IDENTITY" --identifier libmswebrtc.so "$STORE_WEBRTC_PLUGIN"
/usr/bin/codesign --force --sign "$STORE_IDENTITY" --preserve-metadata=identifier,flags,runtime "$STORE_MEDIASTREAMER"
/usr/bin/codesign --force --sign "$STORE_IDENTITY" --preserve-metadata=identifier,entitlements,flags,runtime \
  --generate-entitlement-der "$STORE_APP"
/usr/bin/codesign --verify --deep --strict --all-architectures --verbose=3 "$STORE_APP"

printf '\nMac App Store archive: %s\n' "$STORE_ARCHIVE"
# Export/upload is deliberately a separate release step, after archive checks.
