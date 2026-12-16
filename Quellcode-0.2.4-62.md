# Fonado für macOS 0.2.4 (62)

Der [Quellstand zu Version 0.2.4 (62)](https://github.com/ivama-dev/fonado-macos/tree/release/macos-0.2.4-62-team) enthält die App, ihre Grafiken, das Xcode-Projekt und die Tests. Die App-Quellen stehen unter der [GNU AGPL v3 oder später](LICENSE). Weitere Angaben zu Urheberrechten und Drittanbietern findest du in [NOTICE.md](NOTICE.md) und [THIRD-PARTY-NOTICES.md](THIRD-PARTY-NOTICES.md).

## Was ist neu?

Unter **Team → Endgeräte** stehen bei jedem gemeinsamen Telefon die interne Durchwahl und der Registrierungsstatus. Nach 20 Sekunden ohne aktuelle Rückmeldung wechselt die Anzeige für ein aktives Gerät auf „Status unbekannt“. Die Durchwahl bleibt sichtbar.

Die Kontoansicht zeigt die aktive Firma, deine Nebenstelle, den Verbindungsstatus und die installierte Version. Für freigeschaltete Firmen unterstützt die App die Anmeldung mit einem verknüpften Microsoft-365-Konto.

## Bauen und prüfen

Das Xcode-Projekt verwendet `MARKETING_VERSION=0.2.4` und `CURRENT_PROJECT_VERSION=62`. Die App unterstützt macOS ab Version 14. Mit Xcode 27.2, dem macOS-SDK und Python 3 kannst du im Stammordner eine unsignierte Release-App für Apple Silicon und Intel bauen und die Prüfungen ausführen.

```sh
xcodebuild -project macos/FonadoMac.xcodeproj -scheme FonadoMac \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath build/DerivedData -clonedSourcePackagesDirPath build/MacSourcePackages \
  -onlyUsePackageVersionsFromResolvedFile \
  CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=NO 'ARCHS=arm64 x86_64' build
python3 Checks/privacy-manifest-checks.py build/DerivedData/Build/Products/Release/Fonado.app
bash Checks/run-checks.sh
python3 Checks/customer-provisioning-checks.py
bash macos/Checks/run-device-checks.sh
bash macos/Checks/run-menu-bar-checks.sh
bash macos/Checks/run-display-checks.sh
```

Lokale Builds verwenden `ai.fonado.macos`. Das [Skript für das Mac-App-Store-Archiv](macos/build-app-store.sh) nutzt die gemeinsame Apple-Kennung `ai.fonado.ios` und setzt lokal verfügbare Pakete und Signierprofile voraus. Für die eigene Verteilung benötigst du deine eigene App-Kennung und Signierkonfiguration.

## Abhängigkeiten

[Package.resolved](macos/FonadoMac.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved) legt das Linphone SDK auf Version 5.5.23 fest. Das [Swift-Package-Manifest](https://gitlab.linphone.org/BC/public/linphone-sdk-swift-macos/-/blob/0ef44246268559dac7b01042ac7a7d6761ea6201/Package.swift) enthält die Prüfsummen der XCFrameworks. Das mitgelieferte SDK-Plug-in `libmswebrtc.so` enthält nur Intel-Code. Die [SDK-Quellen](https://gitlab.linphone.org/BC/public/linphone-sdk/-/tree/5.5.23) mitsamt den referenzierten Submodulen erhältst du so.

```sh
git clone --branch 5.5.23 --recurse-submodules https://gitlab.linphone.org/BC/public/linphone-sdk.git
```

Die Quellen und Lizenztexte von [HIDAPI 0.15.0](macos/Vendor/hidapi/UPSTREAM.md) liegen in diesem Repository. Das [Build-Skript](macos/embed-hidapi.sh) erstellt die Bibliothek für die ausgewählten Architekturen.
