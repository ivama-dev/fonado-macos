#!/bin/bash
set -euo pipefail
MAC_HID_SOURCE="$SRCROOT/Vendor/hidapi"
MAC_HID_OUTPUT="$TARGET_BUILD_DIR/$FRAMEWORKS_FOLDER_PATH/libhidapi.0.dylib"
MAC_HID_DSYM_OUTPUT="$DWARF_DSYM_FOLDER_PATH/libhidapi.0.dylib.dSYM"
MAC_HID_STAGE=$(mktemp -d "$TARGET_TEMP_DIR/hidapi.XXXXXXXX")
trap 'rm -rf "$MAC_HID_STAGE"' EXIT
MAC_HID_BINARY="$MAC_HID_STAGE/libhidapi.0.dylib"
MAC_HID_FLAGS=()
for architecture in $ARCHS; do MAC_HID_FLAGS+=(-arch "$architecture"); done
# Clang emits the companion dSYM while its temporary object files still exist.
xcrun clang -dynamiclib -O2 -g "${MAC_HID_FLAGS[@]}" -isysroot "$SDKROOT" \
  -mmacosx-version-min="$MACOSX_DEPLOYMENT_TARGET" \
  -I "$MAC_HID_SOURCE/hidapi" -I "$MAC_HID_SOURCE/mac" \
  "$MAC_HID_SOURCE/mac/hid.c" -framework IOKit -framework CoreFoundation \
  -install_name '@rpath/libhidapi.0.dylib' -compatibility_version 0.0.0 -current_version 0.15.0 \
  -o "$MAC_HID_BINARY"
test -s "$MAC_HID_BINARY.dSYM/Contents/Resources/DWARF/libhidapi.0.dylib"
xcrun strip -S "$MAC_HID_BINARY"
if [[ "${CODE_SIGNING_ALLOWED:-YES}" == YES && -n "${EXPANDED_CODE_SIGN_IDENTITY:-}" ]]; then
  codesign --force --sign "$EXPANDED_CODE_SIGN_IDENTITY" --options runtime --timestamp=none "$MAC_HID_BINARY"
fi
mkdir -p "$(dirname "$MAC_HID_OUTPUT")" "$DWARF_DSYM_FOLDER_PATH"
mv -f "$MAC_HID_BINARY" "$MAC_HID_OUTPUT"
rm -rf "$MAC_HID_DSYM_OUTPUT"
mv "$MAC_HID_BINARY.dSYM" "$MAC_HID_DSYM_OUTPUT"
mkdir -p "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH"
cp "$MAC_HID_SOURCE/LICENSE-bsd.txt" "$TARGET_BUILD_DIR/$UNLOCALIZED_RESOURCES_FOLDER_PATH/HIDAPI-LICENSE.txt"
