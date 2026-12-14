# Fonado für macOS 0.2.1 (60)

## Was ist neu?

- Beim Vermitteln siehst du die Durchwahlen und den Telefonstatus deines Teams. Gib einen Namen oder eine Durchwahl ein und wähle zwischen Rückfrage und direkter Vermittlung.
- Wenn die Telefonanlage nach einer Vermittlung die neue Gegenstelle meldet, aktualisiert Fonado die Anzeige im Gespräch. Verborgene Nummern bleiben anonym.
- Mit „Hier übernehmen“ kannst du ein laufendes Gespräch vom eigenen Smartphone auf den Mac holen, sobald die Telefonanlage es zur Übernahme anbietet.
- Beim Abmelden meldet Fonado diesen Mac auch aus deinem Geräteprofil ab. Kann der Server das Entfernen nicht bestätigen, bekommst du einen Hinweis.

## Quellcode und Build

Der [Release-Zweig für macOS 0.2.1 (60)](https://github.com/ivama-dev/fonado-macos/tree/release/macos-0.2.1-60-transfer) enthält den App-Code, die Grafiken, die Xcode-Konfiguration und die Tests. Die Lizenz des App-Codes ist [GNU AGPL v3 oder später](LICENSE). Die [Urheberhinweise](NOTICE.md) und [Drittanbieterhinweise](THIRD-PARTY-NOTICES.md) beschreiben die verwendeten Komponenten.

Für den Build verwenden wir Xcode 27.2 mit dem macOS-SDK. Das Projekt heißt `macos/FonadoMac.xcodeproj`, das Scheme `FonadoMac`. Die Versionswerte sind `MARKETING_VERSION=0.2.1` und `CURRENT_PROJECT_VERSION=60`. Der lokale Build nutzt `ai.fonado.macos`. Das [Skript für das App-Store-Archiv](macos/build-app-store.sh) verwendet die gemeinsame Apple-App-ID `ai.fonado.ios` und erzeugt ein Universal Binary für Apple Silicon und Intel. Für die eigene Verteilung sind eine eigene App-ID und die passende Signierkonfiguration erforderlich.

So erstellst du den unsignierten Release-Build und prüfst die Modelle mit synthetischen Testdaten.

```sh
xcodebuild -project macos/FonadoMac.xcodeproj -scheme FonadoMac \
  -configuration Release -destination 'generic/platform=macOS' \
  -derivedDataPath build/DerivedData -clonedSourcePackagesDirPath build/SourcePackages \
  -onlyUsePackageVersionsFromResolvedFile \
  CODE_SIGNING_ALLOWED=NO ONLY_ACTIVE_ARCH=NO 'ARCHS=arm64 x86_64' build
python3 Checks/privacy-manifest-checks.py build/DerivedData/Build/Products/Release/Fonado.app
bash Checks/run-checks.sh
python3 Checks/customer-provisioning-checks.py
bash macos/Checks/run-device-checks.sh
bash macos/Checks/run-menu-bar-checks.sh
bash macos/Checks/run-display-checks.sh
```

[Package.resolved](macos/FonadoMac.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved) legt das Linphone SDK auf Version 5.5.23 fest. Das [macOS-Paketmanifest](https://gitlab.linphone.org/BC/public/linphone-sdk-swift-macos/-/blob/0ef44246268559dac7b01042ac7a7d6761ea6201/Package.swift) enthält die Prüfsummen der XCFrameworks. Die [Quellen für das Linphone SDK](https://gitlab.linphone.org/BC/public/linphone-sdk/-/tree/5.5.23) einschließlich der Submodule erhältst du mit folgendem Befehl.

```sh
git clone --branch 5.5.23 --recurse-submodules https://gitlab.linphone.org/BC/public/linphone-sdk.git
```

Die Quellen und Lizenztexte von [HIDAPI 0.15.0](macos/Vendor/hidapi/UPSTREAM.md) liegen im Repository. Das [Build-Skript](macos/embed-hidapi.sh) erstellt die Bibliothek für die gewählten Architekturen.
