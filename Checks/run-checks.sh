#!/bin/sh
set -eu
cd "$(dirname "$0")/.."
CHECK_BUILD_DIR="${FONADO_CHECK_BUILD_DIR:-build/checks}"
mkdir -p "$CHECK_BUILD_DIR/module-cache"
swiftc -parse-as-library -module-cache-path "$CHECK_BUILD_DIR/module-cache" \
  Shared/SIPAccount.swift Shared/MicrosoftSignIn.swift Checks/MicrosoftSignInChecks.swift -o "$CHECK_BUILD_DIR/MicrosoftSignInChecks"
"$CHECK_BUILD_DIR/MicrosoftSignInChecks"
swiftc -parse-as-library -module-cache-path "$CHECK_BUILD_DIR/module-cache" \
  Shared/CallSession.swift Shared/SIPAccount.swift Shared/SIPCore.swift Shared/Diagnostics.swift \
  Shared/SIPConnectionCoordinator.swift Checks/SIPConnectionChecks.swift -o "$CHECK_BUILD_DIR/SIPConnectionChecks"
"$CHECK_BUILD_DIR/SIPConnectionChecks"
swiftc -parse-as-library -module-cache-path "$CHECK_BUILD_DIR/module-cache" \
  Shared/CallSession.swift Shared/SIPAccount.swift Shared/SIPCore.swift Shared/Diagnostics.swift \
  Shared/IncomingCallCoordinator.swift Shared/CallManager.swift Checks/CallFlowChecks.swift -o "$CHECK_BUILD_DIR/CallFlowChecks"
"$CHECK_BUILD_DIR/CallFlowChecks"
swiftc -parse-as-library -module-cache-path "$CHECK_BUILD_DIR/module-cache" \
  Shared/CallSession.swift Shared/DeviceContact.swift Checks/ContactSearchChecks.swift \
  -o "$CHECK_BUILD_DIR/ContactSearchChecks"
"$CHECK_BUILD_DIR/ContactSearchChecks"
swiftc -parse-as-library -module-cache-path "$CHECK_BUILD_DIR/module-cache" \
  Shared/CallSession.swift Shared/DeviceContact.swift Shared/ContactsDirectory.swift \
  Checks/ContactsDirectoryChecks.swift -o "$CHECK_BUILD_DIR/ContactsDirectoryChecks"
"$CHECK_BUILD_DIR/ContactsDirectoryChecks"
swiftc -parse-as-library -module-cache-path "$CHECK_BUILD_DIR/module-cache" \
  Shared/SIPAccount.swift Checks/NATChecks.swift -o "$CHECK_BUILD_DIR/NATChecks"
"$CHECK_BUILD_DIR/NATChecks"
swiftc -parse-as-library -module-cache-path "$CHECK_BUILD_DIR/module-cache" \
  Shared/CallSession.swift Shared/SIPAccount.swift Shared/SIPCore.swift Shared/Diagnostics.swift \
  Shared/IncomingCallCoordinator.swift Checks/IncomingCallChecks.swift -o "$CHECK_BUILD_DIR/IncomingCallChecks"
"$CHECK_BUILD_DIR/IncomingCallChecks"
plutil -lint macos/FonadoMac.xcodeproj/project.pbxproj
python3 Checks/privacy-manifest-checks.py

swiftc -parse-as-library -module-cache-path "$CHECK_BUILD_DIR/module-cache" \
  Shared/CallSession.swift Checks/CallHistoryChecks.swift -o "$CHECK_BUILD_DIR/CallHistoryChecks"
"$CHECK_BUILD_DIR/CallHistoryChecks"

swiftc -parse-as-library -module-cache-path "$CHECK_BUILD_DIR/module-cache" \
  Shared/CallSession.swift macos/FonadoMac/CallbackRequestMail.swift \
  macos/Checks/CallbackRequestChecks.swift -o "$CHECK_BUILD_DIR/CallbackRequestChecks"
"$CHECK_BUILD_DIR/CallbackRequestChecks"

swiftc -parse-as-library -module-cache-path "$CHECK_BUILD_DIR/module-cache" \
  Shared/CallSession.swift Checks/CloudHistoryChecks.swift -o "$CHECK_BUILD_DIR/CloudHistoryChecks"
"$CHECK_BUILD_DIR/CloudHistoryChecks"
python3 Checks/cloud-history-sync-checks.py

swiftc -parse-as-library -module-cache-path "$CHECK_BUILD_DIR/module-cache" \
  Shared/CallSession.swift Shared/SIPAccount.swift Shared/SystemCallActivity.swift \
  Checks/SystemCallActivityChecks.swift -o "$CHECK_BUILD_DIR/SystemCallActivityChecks"
"$CHECK_BUILD_DIR/SystemCallActivityChecks"

# Both apps compile these same models and presentation state.
swiftc -parse-as-library -module-cache-path "$CHECK_BUILD_DIR/module-cache" \
  Shared/CallSession.swift Shared/TeamMember.swift Shared/TeamDirectory.swift \
  Checks/TeamDirectoryChecks.swift -o "$CHECK_BUILD_DIR/TeamDirectoryChecks"
"$CHECK_BUILD_DIR/TeamDirectoryChecks"
swiftc -parse-as-library -module-cache-path "$CHECK_BUILD_DIR/module-cache" \
  Shared/CallSession.swift Shared/TeamMember.swift Shared/LDAPAddressBook.swift \
  Checks/LDAPAddressBookChecks.swift -o "$CHECK_BUILD_DIR/LDAPAddressBookChecks"
"$CHECK_BUILD_DIR/LDAPAddressBookChecks"
swiftc -parse-as-library -module-cache-path "$CHECK_BUILD_DIR/module-cache" \
  Shared/CallSession.swift Shared/TeamMember.swift Checks/DeviceProfileChecks.swift \
  -o "$CHECK_BUILD_DIR/DeviceProfileChecks"
"$CHECK_BUILD_DIR/DeviceProfileChecks"
swiftc -parse-as-library -module-cache-path "$CHECK_BUILD_DIR/module-cache" \
  Shared/CallSession.swift Shared/TeamMember.swift Shared/DeviceContact.swift Checks/TeamPresenceChecks.swift \
  -o "$CHECK_BUILD_DIR/TeamPresenceChecks"
"$CHECK_BUILD_DIR/TeamPresenceChecks"

swiftc -parse-as-library -module-cache-path "$CHECK_BUILD_DIR/module-cache" \
  Shared/CallSession.swift Shared/FavoriteGroups.swift Checks/FavoriteGroupChecks.swift \
  -o "$CHECK_BUILD_DIR/FavoriteGroupChecks"
"$CHECK_BUILD_DIR/FavoriteGroupChecks"
python3 Checks/favorite-sync-checks.py
python3 Checks/account-deletion-checks.py
python3 Checks/microsoft-login-checks.py
