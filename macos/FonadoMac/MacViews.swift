import AppKit
import Combine
import SwiftUI

enum MacStyle {
    static let accent = Color("AccentColor")
    static let action = Color("ActionColor")
    static let contactLink = Color("ContactLinkColor")
    static let actionText = Color(red: 55 / 255, green: 55 / 255, blue: 55 / 255)
}

/// Keep the systemIQ green surface and charcoal label independent of the
/// system accent color. Native prominent buttons override that combination.
struct MacPrimaryButtonStyle: ButtonStyle {
    var background: Color = MacStyle.action
    var foreground: Color = MacStyle.actionText
    @Environment(\.isEnabled) private var enabled
    @Environment(\.controlSize) private var controlSize
    @Environment(\.isFocused) private var focused

    private var verticalPadding: CGFloat {
        switch controlSize {
        case .mini: 3
        case .small: 4
        case .large, .extraLarge: 8
        default: 5
        }
    }

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .fontWeight(.medium)
            .padding(.horizontal, 12)
            .padding(.vertical, verticalPadding)
            .foregroundStyle(enabled ? foreground : Color.secondary)
            .background(enabled ? background : Color.secondary.opacity(0.12),
                        in: RoundedRectangle(cornerRadius: 6))
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(focused ? MacStyle.accent : .clear, lineWidth: 2)
            }
            .opacity(configuration.isPressed && enabled ? 0.8 : 1)
            .contentShape(RoundedRectangle(cornerRadius: 6))
    }
}

/// The supplied wordmark keeps its original proportions and dark appearance.
struct FonadoLogoView: View {
    var width: CGFloat = 160
    var body: some View {
        Image("FonadoLogo")
            .renderingMode(.original)
            .resizable()
            .scaledToFit()
            .frame(width: width, height: width * 500 / 1332)
            .accessibilityLabel("Fonado")
    }
}

enum MacDestination: String, CaseIterable, Identifiable {
    case conversation = "Gespräch", dial = "Wählen", favorites = "Favoriten", recents = "Anrufliste", contacts = "Kontakte", addressbook = "Adressbuch", team = "Team", account = "Konto", diagnostics = "Diagnose"
    var id: String { rawValue }
    var symbol: String {
        switch self {
        case .conversation: "phone.fill"
        case .dial: "circle.grid.3x3.fill"
        case .favorites: "star"
        case .recents: "clock"
        case .contacts: "person.crop.rectangle"
        case .addressbook: "book.closed"
        case .team: "person.2.fill"
        case .account: "person.crop.circle"
        case .diagnostics: "waveform.path.ecg"
        }
    }
}

struct MacRootView: View {
    @EnvironmentObject private var phone: PhoneStore
    @EnvironmentObject private var customer: CustomerAccount
    @EnvironmentObject private var navigation: MacWindowNavigation
    @State private var destination: MacDestination? = .dial
    @State private var destinationBeforeCall: MacDestination = .dial
    @State private var dialNumber = ""
    @State private var audioPresented = false
    @State private var availabilityPresented = false
    @State private var columnVisibility: NavigationSplitViewVisibility = .all
    @State private var previousColumnVisibility: NavigationSplitViewVisibility = .all
    @State private var inspectorColumnChange: NavigationSplitViewVisibility?
    @AppStorage("fonado.mac.sidebar.compact") private var prefersCompactSidebar = false
    var isPreview = false
    var isTeamPreview = false
    var body: some View {
        NavigationSplitView(columnVisibility: $columnVisibility) {
            VStack(alignment: .leading, spacing: 20) {
                sidebarNavigation(compact: false)
                VStack(alignment: .leading, spacing: 10) {
                    FonadoLogoView(width: 96)
                        // Both logo variants have an 85-unit leading margin in their 1332-unit SVG canvas.
                        .offset(x: -96 * 85 / 1332)
                    Label(phone.registration == .registered ? "Verbunden" : phone.registration.label,
                          systemImage: phone.registration == .registered ? "circle.fill" : "circle")
                        .font(.caption).foregroundStyle(phone.registration == .registered ? .green : .secondary)
                    if let membership = customer.activeCloudMembership {
                        Text(membership.name).font(.caption)
                        Text("Nebenstelle " + (membership.number ?? "–")).font(.caption).foregroundStyle(.secondary)
                    }
                    if customer.teamContext != nil {
                        Button("Profile verwalten") { availabilityPresented = true }
                    } else { Toggle("Nicht stören", isOn: $phone.doNotDisturb).toggleStyle(.checkbox) }
                }.padding(16)
            }.navigationSplitViewColumnWidth(min: 200, ideal: 220, max: 270)
        } detail: {
            HStack(spacing: 0) {
                if columnVisibility == .detailOnly {
                    compactSidebar
                    Divider()
                }
            VStack(spacing: 0) {
                if phone.call != nil && destination != .conversation {
                    MacCallReturnBar { destination = .conversation }
                } else if phone.call == nil && !customer.accountDeletionPending {
                    MacCallPullBar()
                }
                if customer.accountDeletionPending {
                    MacAccountView()
                } else if phone.call != nil && destination == .conversation {
                    MacCallView()
                } else if destination == .diagnostics {
                    MacDiagnosticsView(diagnostics: phone.diagnostics)
                } else if customer.needsPasswordSetup && !isPreview {
                    MacAccountView()
                } else if destination == .team && customer.signedIn {
                    TeamView()
                } else if destination == .addressbook && customer.signedIn {
                    MacAddressBookView()
                } else if (isPreview || customer.signedIn) && destination != .account {
                    switch destination ?? .dial {
                    case .conversation, .dial: MacDialView(number: $dialNumber)
                    case .favorites: MacFavoritesView()
                    case .recents: MacRecentsView()
                    case .contacts: MacContactsView()
                    case .addressbook: MacAddressBookView()
                    case .team: TeamView()
                    case .account: MacAccountView()
                    case .diagnostics: MacDiagnosticsView(diagnostics: phone.diagnostics)
                    }
                } else { MacAccountView() }
                if let notice = phone.notice {
                    HStack {
                        Image(systemName: "info.circle")
                        Text(notice).textSelection(.enabled)
                        Spacer()
                        Button { phone.clearNotice() } label: { Image(systemName: "xmark") }.buttonStyle(.plain)
                    }.padding().background(.quaternary)
                }
            }
            .navigationTitle(customer.accountDeletionPending || customer.accountDeletionReceipt != nil ? "Kontolöschung" : phone.call != nil && destination == .conversation ? "Gespräch" :
                (customer.needsPasswordSetup && !isPreview ? "Konto einrichten" : isPreview || customer.signedIn ? (destination?.rawValue ?? "Fonado") : "Anmelden"))
            .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
            .toolbar { ToolbarItemGroup { AvailabilityProfileMenu(); MacAudioMenu(isPresented: $audioPresented) } }
            }
        }
        .navigationSplitViewStyle(.balanced)
        .inspector(isPresented: $audioPresented) {
            MacAudioSettingsView { audioPresented = false }
                .frame(maxHeight: .infinity, alignment: .top)
                .inspectorColumnWidth(min: 360, ideal: 360, max: 400)
        }
        .onAppear {
            if prefersCompactSidebar { columnVisibility = .detailOnly }
            if isTeamPreview { destination = .team }
        }
        .onChange(of: columnVisibility) { _, visibility in
            if inspectorColumnChange == visibility {
                inspectorColumnChange = nil
            } else {
                prefersCompactSidebar = visibility == .detailOnly
                if audioPresented { previousColumnVisibility = visibility }
            }
        }
        .onChange(of: customer.addressBookEnabled) { _, enabled in
            if !enabled && destination == .addressbook { destination = .dial }
        }
        .onReceive(navigation.$destination) { requested in
            guard let requested else { return }
            destination = requested
            navigation.destination = nil
        }
        .onReceive(navigation.$profilesRequested) { requested in
            guard requested else { return }
            availabilityPresented = true
            navigation.profilesRequested = false
        }
        .sheet(isPresented:$availabilityPresented) { MacScaledPresentation { AvailabilityView() } }
        .onChange(of: audioPresented) { _, presented in
            if presented {
                previousColumnVisibility = columnVisibility
                inspectorColumnChange = columnVisibility == .detailOnly ? nil : .detailOnly
                columnVisibility = .detailOnly
            } else {
                inspectorColumnChange = nil
                columnVisibility = previousColumnVisibility
            }
        }
        .onChange(of: phone.call?.id, initial: true) { _, id in
            if id != nil {
                if let destination, destination != .conversation { destinationBeforeCall = destination }
                destination = .conversation
            } else if destination == .conversation || destination == nil {
                destination = destinationBeforeCall
            }
        }
    }

    private var sidebarDestinations: [MacDestination] {
        MacDestination.allCases.filter {
            ($0 != .conversation || phone.call != nil) && ($0 != .addressbook || customer.addressBookEnabled)
        }
    }

    private func sidebarNavigation(compact: Bool) -> some View {
        List(selection: $destination) {
            ForEach(sidebarDestinations) { item in
                HStack(spacing: 8) {
                    Image(systemName: item.symbol)
                        .imageScale(compact ? .large : .medium)
                        .frame(width: 20)
                    if !compact { Text(item.rawValue) }
                }
                .frame(maxWidth: .infinity, alignment: compact ? .center : .leading)
                .tag(item)
                .help(item.rawValue)
                .accessibilityElement(children: .combine)
                .accessibilityLabel(item.rawValue)
                .accessibilityIdentifier("sidebar.destination.\(item.rawValue)")
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(compact ? .hidden : .automatic)
        .frame(minWidth: 0, maxWidth: .infinity, maxHeight: .infinity)
    }

    /// The native split-view column can collapse, but navigation stays available.
    /// Keep the detail view in the same HStack slot so toggling preserves its state.
    private var compactSidebar: some View {
        VStack(spacing: 12) {
            sidebarNavigation(compact: true)
            VStack(spacing: 14) {
                Image("FonadoMenuBar")
                    .renderingMode(.template)
                    .resizable()
                    .scaledToFit()
                    .frame(width: 28, height: 28)
                    .foregroundStyle(.primary)
                    .accessibilityLabel("Fonado")
                Image(systemName: phone.registration == .registered ? "circle.fill" : "circle")
                    .font(.system(size: 9))
                    .foregroundStyle(phone.registration == .registered ? .green : .secondary)
                    .help(phone.registration == .registered ? "Verbunden" : phone.registration.label)
                    .accessibilityLabel(phone.registration == .registered ? "Verbunden" : phone.registration.label)
                if customer.teamContext != nil {
                    Button { availabilityPresented = true } label: {
                        Image(systemName: "slider.horizontal.3").frame(width: 32, height: 28)
                    }
                    .buttonStyle(.borderless)
                    .help(compactProfileHelp)
                    .accessibilityLabel("Profile verwalten")
                    .accessibilityIdentifier("sidebar.profiles")
                } else {
                    Toggle(isOn: $phone.doNotDisturb) {
                        Label("Nicht stören", systemImage: "moon")
                    }
                    .toggleStyle(.button)
                    .labelStyle(.iconOnly)
                    .help("Nicht stören")
                    .accessibilityLabel("Nicht stören")
                }
            }
            .padding(.horizontal, 8)
            .padding(.bottom, 16)
        }
        .frame(width: 64)
        .background(Color(nsColor: .windowBackgroundColor))
        .accessibilityIdentifier("sidebar.compact")
    }

    private var compactProfileHelp: String {
        guard let membership = customer.activeCloudMembership else { return "Profile verwalten" }
        return "Profile verwalten · \(membership.name) · Nebenstelle \(membership.number ?? "–")"
    }
}

struct MacAccountView: View {
    @EnvironmentObject private var phone: PhoneStore
    @EnvironmentObject private var customer: CustomerAccount
    @State private var usePassword = false
    @State private var deletionPresented = false
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                if phone.connectionRestarting || phone.connectionFailure != nil {
                    GroupBox {
                        SIPConnectionStatusView(showsSDKDetails: false)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                Text(customer.accountDeletionPending || customer.accountDeletionReceipt != nil ? "Deine Kontolöschung" : customer.signedIn ? "Dein Fonado-Konto" : "Willkommen auf deinem Mac")
                    .font(.largeTitle.bold())
                if customer.accountDeletionPending || customer.signedIn {
                    Text(customer.email).foregroundStyle(.secondary)
                } else if customer.accountDeletionReceipt == nil {
                    Text("Melde dich an. Deine Firma und Nebenstelle werden automatisch eingerichtet.")
                        .foregroundStyle(.secondary)
                }
                if let receipt = customer.accountDeletionReceipt {
                    MacAccountDeletionReceiptView(receipt: receipt)
                    if !customer.accountDeletionPending {
                        Button("Bestätigung schließen") { customer.dismissAccountDeletionReceipt() }
                    }
                }
                if customer.accountDeletionPending {
                    GroupBox("Löschanfrage bestätigen") {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(customer.accountDeletionReceipt == nil
                                 ? "Deine Anfrage wurde noch nicht eindeutig bestätigt. Prüfe den Eingang erneut. Dabei wird dieselbe Anfrage verwendet."
                                 : "Die Anfrage ist eingegangen. Die lokale Bereinigung muss noch abgeschlossen werden.")
                            Button("Erneut versuchen") { Task { await customer.requestAccountDeletion(confirmation: "") } }
                        }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
                    }
                } else if !customer.signedIn && customer.accountDeletionReceipt == nil {
                    VStack(alignment: .leading, spacing: 14) {
                        TextField("E-Mail-Adresse", text: $customer.email).textContentType(.emailAddress)
                        Picker("Anmelden mit", selection: $usePassword) {
                            Text("Passwort").tag(true)
                            Text("E-Mail-Code").tag(false)
                        }.pickerStyle(.segmented)
                        if usePassword {
                            SecureField("Passwort", text: $customer.password)
                                .onSubmit { login() }
                            Button("Anmelden", action: login)
                                .buttonStyle(MacPrimaryButtonStyle())
                                .disabled(customer.email.isEmpty || customer.password.isEmpty)
                        } else if customer.challenge.isEmpty {
                            Button("Anmeldecode senden") { Task { await customer.sendCode() } }
                                .disabled(customer.email.isEmpty)
                        } else {
                            TextField("Sechsstelliger Code", text: $customer.code)
                                .onSubmit { Task { await customer.verify() } }
                            Button("Code bestätigen") { Task { await customer.verify() } }
                                .buttonStyle(MacPrimaryButtonStyle()).disabled(customer.code.count != 6)
                            Button("Neuen Code senden") { Task { await customer.sendCode() } }
                        }
                    }.textFieldStyle(.roundedBorder).controlSize(.large).frame(maxWidth: 380)
                } else if customer.signedIn {
                    if !customer.passwordManaged && (!customer.rememberedDevice || customer.needsPasswordSetup) {
                        GroupBox {
                            VStack(alignment: .leading, spacing: 14) {
                                if !customer.rememberedDevice || !customer.challenge.isEmpty {
                                    Text("Diesen Mac merken").font(.title2.bold())
                                    Text("Bestätige diesen Mac einmal mit dem E-Mail-Code. Danach bleibt Fonado hier automatisch angemeldet.")
                                    if customer.challenge.isEmpty {
                                        Button("E-Mail-Code senden") { Task { await customer.sendCode() } }
                                    } else {
                                        TextField("Sechsstelliger Code", text: $customer.code).textContentType(.oneTimeCode)
                                        Button("Mac bestätigen") { Task { await customer.verify() } }
                                            .buttonStyle(MacPrimaryButtonStyle()).disabled(customer.code.count != 6)
                                    }
                                } else if customer.needsPasswordSetup {
                                    Text("Dein Kennwort festlegen").font(.title2.bold())
                                    Text("Mindestens 15 Zeichen. Verwende eine längere Wortfolge oder einen Passwortmanager.")
                                    SecureField("Neues Kennwort", text: $customer.password).textContentType(.newPassword)
                                    SecureField("Kennwort wiederholen", text: $customer.passwordConfirmation).textContentType(.newPassword)
                                        .onSubmit { Task { await customer.setOwnPassword() } }
                                    Button("Kennwort speichern") { Task { await customer.setOwnPassword() } }
                                        .buttonStyle(MacPrimaryButtonStyle())
                                        .disabled(customer.password.count < 15 || customer.password != customer.passwordConfirmation)
                                    Button("E-Mail erneut bestätigen") { Task { await customer.sendCode() } }
                                }
                            }.textFieldStyle(.roundedBorder).frame(maxWidth: 400, alignment: .leading).padding(8)
                        }
                    } else if customer.rememberedDevice {
                        Label("Dieser Mac bleibt angemeldet", systemImage: "checkmark.shield")
                    }
                    ProfilePortrait(thumbnail: customer.pictureThumbnail, initials: String(customer.email.prefix(1)).uppercased(), size: 64)
                    ForEach(customer.cloudMemberships) { membership in
                        GroupBox {
                            VStack(alignment: .leading, spacing: 10) {
                                Text(membership.name).font(.headline)
                                Text(membership.number.map { "Nebenstelle \($0)" } ?? "Noch keine Nebenstelle zugewiesen")
                                if customer.configuringTenantID == membership.id {
                                    ProgressView("Nebenstelle wird eingerichtet …")
                                } else if customer.isCloudConfigured(membership, phone: phone) {
                                    Text(phone.registration.label).foregroundStyle(.secondary)
                                    if phone.registration != .registered {
                                        Button("Erneut verbinden") {
                                            Task {
                                                do {
                                                    try await phone.prepareExplicitCloudReconnect()
                                                    try phone.reregisterSavedAccount()
                                                } catch { phone.manager.show(error.localizedDescription) }
                                            }
                                        }.disabled(phone.busy)
                                    }
                                } else if membership.trial.expired {
                                    Text("Die Testzeit ist beendet.")
                                } else if membership.number == nil || membership.trial.telephony_status != "internal_ready" {
                                    Text("Deine Telefonie wird noch vorbereitet.")
                                } else {
                                    Button("Mit dieser Firma telefonieren") {
                                        Task { await customer.applyCloud(membership, to: phone) }
                                    }.disabled(phone.busy)
                                }
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
                        }
                    }
                    if customer.cloudMemberships.isEmpty {
                        Text("Noch keine Firma zugeordnet. Nimm die Einladung deiner Firma mit der E-Mail-Adresse dieses Kontos an.")
                    }
                    Text("Für eingehende Anrufe muss Fonado laufen und dein Mac wach sein. Wenn du das Fenster schließt, bleibt Fonado in der Menüleiste aktiv. Im Anrufprofil wählst du, welche Geräte klingeln.")
                        .font(.callout).foregroundStyle(.secondary)
                    HStack {
                        Button("Status aktualisieren") { Task { await customer.refresh() } }
                        Link("Profilbild ändern", destination: URL(string: "https://app.fonado.ai/kunden/?section=profile")!).foregroundStyle(MacStyle.accent)
                        Link("Kundenbereich öffnen", destination: URL(string: "https://app.fonado.ai/kunden/")!).foregroundStyle(MacStyle.accent)
                    }
                    Button("Abmelden") { Task { await customer.signOut() } }.disabled(phone.busy)
                    Text("Beim Abmelden wird dieser Mac aus deinem Geräteprofil entfernt. Deine anderen Geräte bleiben angemeldet.")
                        .font(.callout).foregroundStyle(.secondary)
                    Button("Konto löschen", role: .destructive) { deletionPresented = true }
                        .disabled(phone.busy)
                }
                Link("Datenschutzerklärung", destination: URL(string: "https://fonado.ai/datenschutz/")!)
                    .foregroundStyle(MacStyle.accent)
                if customer.busy { ProgressView("Bitte warten …") }
                if !customer.message.isEmpty { Text(customer.message).textSelection(.enabled) }
                if !customer.cloudMessage.isEmpty { Text(customer.cloudMessage).foregroundStyle(.secondary) }
            }.frame(maxWidth: 580, alignment: .leading).padding(36).frame(maxWidth: .infinity, alignment: .leading)
        }.disabled(customer.busy)
        .sheet(isPresented: $deletionPresented) {
            MacScaledPresentation { MacAccountDeletionView() }
        }
        .onDisappear { customer.password = ""; customer.passwordConfirmation = "" }
    }
    private func login() { Task { await customer.signInWithPassword() } }
}

private struct MacAccountDeletionReceiptView: View {
    let receipt: CustomerAccountDeletionReceipt
    var body: some View {
        GroupBox("Löschanfrage eingegangen") {
            VStack(alignment: .leading, spacing: 12) {
                Label("Deine Anfrage ist gespeichert", systemImage: "checkmark.circle")
                Text(receipt.message)
                LabeledContent("Bearbeitung bis", value: Date(timeIntervalSince1970: TimeInterval(receipt.complete_by)).formatted(date: .abbreviated, time: .omitted))
                Text("Anfragenummer: \(receipt.request_id)").font(.footnote).textSelection(.enabled)
            }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
        }
    }
}

private struct MacAccountDeletionView: View {
    @EnvironmentObject private var phone: PhoneStore
    @EnvironmentObject private var customer: CustomerAccount
    @Environment(\.dismiss) private var dismiss
    @State private var confirmation = ""
    @State private var showConfirmation = false
    private var canSubmit: Bool {
        !customer.busy && !phone.busy && !customer.accountDeletionPending
            && confirmation.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() == customer.email.lowercased()
            && !customer.email.isEmpty
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Konto löschen").font(.title.bold())
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    if let receipt = customer.accountDeletionReceipt {
                        MacAccountDeletionReceiptView(receipt: receipt)
                    } else if customer.accountDeletionPending {
                        Text("Deine Anfrage wurde noch nicht eindeutig bestätigt. Prüfe den Eingang erneut. Dabei wird dieselbe Anfrage verwendet.")
                        Button("Erneut versuchen") { Task { await customer.requestAccountDeletion(confirmation: "") } }
                    } else {
                        Text(customer.email).font(.headline)
                        Text("Mit deiner Anfrage werden dein persönliches Konto und die zugehörigen personenbezogenen Daten zur Löschung vorgemerkt. Dein Zugang wird nach Eingang gesperrt und du wirst abgemeldet.")
                        Text("Wir bearbeiten die Löschung innerhalb von 30 Tagen. Du erhältst eine Bestätigung an deine E-Mail-Adresse, sobald die Bearbeitung abgeschlossen ist.")
                        GroupBox("Firmendaten und Verträge") {
                            VStack(alignment: .leading, spacing: 12) {
                                Text("Gemeinsam genutzte Firmendaten und Verträge werden durch diese Anfrage nicht gelöscht oder gekündigt. Daten, die wir aufgrund gesetzlicher Pflichten aufbewahren müssen, bleiben nur für diesen Zweck erhalten.")
                                Text("Wenn du eine Firma verwaltest, stimmen wir die Übergabe oder Schließung mit dir ab. Die Anfrage betrifft dein persönliches Konto und löscht keine Konten anderer Personen.")
                            }.frame(maxWidth: .infinity, alignment: .leading).padding(8)
                        }
                        Text("Gib zur Bestätigung die E-Mail-Adresse deines angemeldeten Kontos ein.")
                        TextField("E-Mail-Adresse", text: $confirmation)
                            .textContentType(.emailAddress).textFieldStyle(.roundedBorder)
                        if phone.busy { Text("Bitte zuerst das Gespräch beenden.").foregroundStyle(.secondary) }
                        Button("Kontolöschung beantragen", role: .destructive) { showConfirmation = true }
                            .disabled(!canSubmit)
                    }
                    if customer.accountDeletionReceipt != nil && customer.accountDeletionPending {
                        Text("Die Anfrage ist eingegangen. Die lokale Bereinigung muss noch abgeschlossen werden.")
                        Button("Erneut versuchen") { Task { await customer.requestAccountDeletion(confirmation: "") } }
                    }
                    if customer.busy { ProgressView("Anfrage wird übermittelt …") }
                    if !customer.message.isEmpty { Text(customer.message).textSelection(.enabled) }
                    Link("Datenschutzerklärung", destination: URL(string: "https://fonado.ai/datenschutz/")!)
                        .foregroundStyle(MacStyle.accent)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }
            HStack {
                Spacer()
                Button("Schließen") { dismiss() }.keyboardShortcut(.cancelAction)
            }
        }
        .padding(28).frame(width: 560, height: 640)
        .disabled(customer.busy)
        .confirmationDialog("Löschung deines Fonado-Kontos beantragen?", isPresented: $showConfirmation, titleVisibility: .visible) {
            Button("Kontolöschung verbindlich beantragen", role: .destructive) {
                Task { await customer.requestAccountDeletion(confirmation: confirmation) }
            }
            Button("Abbrechen", role: .cancel) {}
        } message: {
            Text("Dein Zugang wird gesperrt. Die Anfrage betrifft \(customer.email). Firmenverträge bleiben bestehen.")
        }
    }
}

struct MacDialView: View {
    @EnvironmentObject private var phone: PhoneStore
    @Binding var number: String
    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "*", "0", "#"]
    var body: some View {
        VStack(spacing: 22) {
            Spacer(minLength: 10)
            Image(systemName: "phone.bubble").font(.system(size: 32)).foregroundStyle(MacStyle.accent)
            Text("Wen möchtest du anrufen?").font(.title2.bold())
            HStack {
                TextField("Nummer oder Nebenstelle", text: $number)
                    .textFieldStyle(.plain).font(.title2).onSubmit { dial() }
                if !number.isEmpty {
                    Button { number.removeLast() } label: { Image(systemName: "delete.left") }
                        .buttonStyle(.plain).help("Letzte Ziffer löschen")
                }
            }.padding(14).background(.quaternary, in: RoundedRectangle(cornerRadius: 12))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 10) {
                ForEach(keys, id: \.self) { key in
                    Button {
                        number += key
                        if !phone.busy { MacDialpadFeedback.shared.play(key) }
                    } label: {
                        Text(key).font(.title2).frame(maxWidth: .infinity, minHeight: 34)
                    }.controlSize(.large)
                }
            }
            Button(action: dial) {
                Label("Anrufen", systemImage: "phone.fill").frame(maxWidth: .infinity)
            }.buttonStyle(MacPrimaryButtonStyle()).controlSize(.large)
                .disabled(number.trimmingCharacters(in: .whitespaces).isEmpty || phone.busy || phone.registration != .registered)
            Spacer(minLength: 10)
        }.frame(maxWidth: 340).padding(24).frame(maxWidth: .infinity, maxHeight: .infinity)
    }
    private func dial() { phone.dial(number) }
}

struct MacContactRow: View {
    @EnvironmentObject private var customer: CustomerAccount
    let contact: Contact
    var body: some View {
        HStack(spacing: 12) {
            ProfilePortrait(thumbnail: customer.presenceMember(for: contact)?.picture, initials: contact.initials, size: 38)
            VStack(alignment: .leading, spacing: 4) {
                Text(contact.name).font(.headline)
                Text(contact.number).foregroundStyle(.secondary)
                if let member = customer.presenceMember(for:contact) { PresenceStatusView(userID:member.id) }
            }
            Spacer()
            MacContactActions(contact: contact)
        }.padding(.vertical, 5)
    }
}

struct MacContactActions: View {
    @EnvironmentObject private var phone: PhoneStore
    let contact: Contact
    var phoneLabel = "Telefon"

    var body: some View {
        let isFavorite = phone.favorites.contains { $0.id == contact.id }
        Button {
            phone.toggleFavorite(contact)
        } label: {
            Image(systemName: isFavorite ? "star.fill" : "star")
        }
        .buttonStyle(.borderless)
        .help(isFavorite ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen")
        .accessibilityLabel(isFavorite ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen")
        .accessibilityValue("\(phoneLabel) \(contact.number)")

        Button {
            phone.start(contact)
        } label: {
            Image(systemName: "phone.fill")
        }
        .disabled(phone.busy || phone.registration != .registered)
        .help("Anrufen")
        .accessibilityLabel("\(phoneLabel) anrufen")
        .accessibilityValue(contact.number)
    }
}

struct MacFavoritesView: View {
    @EnvironmentObject private var phone: PhoneStore
    @State private var groupsPresented = false
    var body: some View {
        Group {
            if phone.favorites.isEmpty && phone.favoriteGroups.count == 1 {
                ContentUnavailableView("Deine Favoriten", systemImage: "star", description: Text("Markiere Kontakte mit einem Stern, um sie hier schnell anzurufen. Eigene Gruppen kannst du oben anlegen."))
            } else {
                List {
                    ForEach(phone.favoriteGroups) { group in
                        Section(group.name) {
                            ForEach(group.contacts) { contact in
                                MacContactRow(contact: contact)
                                    .contextMenu {
                                        Menu("In Gruppe verschieben") {
                                            ForEach(phone.favoriteGroups) { destination in
                                                Button(destination.name) { phone.assignFavorite(contact.id, to: destination.id) }
                                                    .disabled(destination.id == group.id)
                                            }
                                        }
                                    }
                            }.onMove { phone.moveFavorites(in: group.id, from: $0, to: $1) }
                            if group.contacts.isEmpty { Text("Noch keine Favoriten in dieser Gruppe.").foregroundStyle(.secondary) }
                        }
                    }
                }
            }
        }
        .toolbar {
            ToolbarItem {
                Button { groupsPresented = true } label: { Label("Gruppen verwalten", systemImage: "folder.badge.plus") }
            }
        }
        .safeAreaInset(edge: .bottom) { MacFavoriteSyncNotice().padding(12) }
        .sheet(isPresented: $groupsPresented) { MacScaledPresentation { MacFavoriteGroupEditor() } }
    }
}

private struct MacFavoriteSyncNotice: View {
    @EnvironmentObject private var phone: PhoneStore
    @State private var importing = false
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if !phone.favoriteSyncStatus.isEmpty { Text(phone.favoriteSyncStatus).font(.caption).foregroundStyle(.secondary) }
            HStack {
                if phone.canImportLegacyFavorites {
                    Button("Vorhandene Favoriten übernehmen") { importing = true }
                }
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
        .alert("Vorhandene Favoriten übernehmen?", isPresented: $importing) {
            Button("Übernehmen") { phone.importLegacyFavorites() }
            Button("Abbrechen", role: .cancel) {}
        } message: { Text("Auf diesem Gerät gibt es ältere Favoriten ohne bestätigte Kontozuordnung. Übernimm sie in das angemeldete Konto, wenn es deine eigenen Favoriten sind. Die ursprüngliche Datei bleibt erhalten.") }
    }
}

private struct MacFavoriteGroupEditor: View {
    private static let dragPrefix = "fonado-favorite-group:"
    @EnvironmentObject private var phone: PhoneStore
    @Environment(\.dismiss) private var dismiss
    @State private var newName = ""
    @State private var rename = false
    @State private var remove = false
    @State private var name = ""
    @State private var selectedGroup: FavoriteGroup?
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Deine Favoritengruppen").font(.title2.bold())
            Text("Ziehe Gruppen nach oben oder unten oder verwende die Pfeile. Favoriten verschiebst du über das Kontextmenü im Hauptfenster.")
                .font(.callout).foregroundStyle(.secondary)
            HStack {
                TextField("Name der neuen Gruppe", text: $newName).textFieldStyle(.roundedBorder).onSubmit { create() }
                Button("Anlegen", action: create).disabled(newName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
            ScrollView {
              LazyVStack(alignment: .leading, spacing: 0) {
                ForEach(phone.favoriteGroups) { group in
                    HStack {
                        Image(systemName: "line.3.horizontal").foregroundStyle(.tertiary).accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(group.name).font(.headline)
                            Text("\(group.contacts.count) Favoriten").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        let index = phone.favoriteGroups.firstIndex(where: { $0.id == group.id }) ?? 0
                        Button { phone.moveFavoriteGroups(from: IndexSet(integer: index), to: index - 1) } label: { Image(systemName: "arrow.up") }
                            .disabled(index == 0).help("Gruppe nach oben verschieben")
                            .accessibilityLabel("\(group.name) nach oben verschieben")
                        Button { phone.moveFavoriteGroups(from: IndexSet(integer: index), to: index + 2) } label: { Image(systemName: "arrow.down") }
                            .disabled(index == phone.favoriteGroups.count - 1).help("Gruppe nach unten verschieben")
                            .accessibilityLabel("\(group.name) nach unten verschieben")
                        if !group.isGeneral {
                            Menu {
                                Button("Umbenennen") { selectedGroup = group; name = group.name; rename = true }
                                Button("Gruppe löschen", role: .destructive) { selectedGroup = group; remove = true }
                            } label: { Image(systemName: "ellipsis") }.menuStyle(.borderlessButton).fixedSize()
                                .accessibilityLabel("Gruppe \(group.name) bearbeiten")
                        }
                    }.buttonStyle(.borderless).padding(.vertical, 10)
                        .contentShape(Rectangle())
                        .draggable(Self.dragPrefix + group.id)
                        .dropDestination(for: String.self) { items, _ in
                            guard items.count == 1, let item = items.first, item.hasPrefix(Self.dragPrefix),
                                  let source = phone.favoriteGroups.firstIndex(where: { $0.id == String(item.dropFirst(Self.dragPrefix.count)) }),
                                  let target = phone.favoriteGroups.firstIndex(where: { $0.id == group.id }),
                                  source != target else { return false }
                            phone.moveFavoriteGroups(from: IndexSet(integer: source), to: source < target ? target + 1 : target)
                            return true
                        }
                    Divider()
                }
              }.padding(.horizontal, 12)
            }.frame(minHeight: 220)
            if let error = phone.favoriteEditingError { Text(error).foregroundStyle(.red) }
            MacFavoriteSyncNotice()
            HStack { Spacer(); Button("Fertig") { dismiss() }.keyboardShortcut(.defaultAction) }
        }.padding(24).frame(width: 580, height: 520)
        .alert("Gruppe umbenennen", isPresented: $rename) {
            TextField("Gruppenname", text: $name)
            Button("Speichern") { if let group = selectedGroup { phone.renameFavoriteGroup(group.id, name: name) } }
            Button("Abbrechen", role: .cancel) {}
        }
        .alert("Gruppe löschen?", isPresented: $remove) {
            Button("Löschen", role: .destructive) { if let group = selectedGroup { phone.deleteFavoriteGroup(group.id) } }
            Button("Abbrechen", role: .cancel) {}
        } message: { Text("Ihre Favoriten werden nach Allgemein verschoben.") }
    }
    private func create() {
        phone.createFavoriteGroup(newName)
        if phone.favoriteEditingError == nil { newName = "" }
    }
}

struct MacRecentsView: View {
    @EnvironmentObject private var phone: PhoneStore
    @EnvironmentObject private var customer: CustomerAccount
    @StateObject private var addressBook = RecentCallAddressBook()
    @State private var lookupRefresh = UUID()
    @State private var detailCall: RecentCall?
    @State private var deleteCandidate: RecentCall?
    @State private var deleteConfirmation = false

    private struct LookupKey: Equatable {
        let scope: RecentCallAddressBook.Scope?
        let contact: Contact
        let refresh: UUID
    }

    var body: some View {
        let scope = customer.recentAddressBookScope
        Group {
            if phone.recents.isEmpty {
                ContentUnavailableView("Noch keine Anrufe", systemImage: "clock", description: Text(phone.manager.historyStatus.isEmpty ? "Deine Gespräche erscheinen hier." : phone.manager.historyStatus))
            } else {
                List(phone.recents) { recent in
                    VStack(alignment: .leading, spacing: 4) {
                        MacContactRow(contact: addressBook.displayContact(recent.contact, scope: scope))
                        HStack {
                            Text(recent.missed ? "Verpasst" : recent.detail).foregroundStyle(recent.missed ? .red : .secondary)
                            if let duration = recent.duration, duration > 0 {
                                Text("\(Int(duration) / 60) Min. \(Int(duration) % 60) Sek.")
                            }
                            Spacer()
                            Text(recent.date, format: .dateTime.day().month().hour().minute())
                            Menu {
                                actions(for: recent)
                            } label: {
                                Image(systemName: "ellipsis")
                            }.menuStyle(.borderlessButton).fixedSize()
                                .accessibilityLabel("Anrufaktionen")
                                .help("Anrufdetails, Rückrufbitte und Löschen")
                        }.font(.caption).foregroundStyle(.secondary)
                    }.padding(.vertical, 4)
                        .contextMenu { actions(for: recent) }
                        .task(id: LookupKey(scope: scope, contact: recent.contact, refresh: lookupRefresh)) {
                            guard !Task.isCancelled, let scope, customer.recentAddressBookScope == scope else { return }
                            addressBook.enqueue(recent.contact, scope: scope) { number in
                                try await customer.lookupRecentAddressBook(number, scope: scope)
                            }
                        }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !phone.manager.historyStatus.isEmpty {
                Text(phone.manager.historyStatus).font(.caption).foregroundStyle(.secondary).padding(8)
            }
        }
        .onAppear { phone.manager.onHistoryRefresh?() }
        .onChange(of: scope) { _, updated in
            addressBook.setScope(updated)
            detailCall = nil
            deleteCandidate = nil
            deleteConfirmation = false
        }
        .onDisappear { addressBook.setScope(nil) }
        .toolbar {
            ToolbarItem {
                Button {
                    addressBook.setScope(scope, reload: true)
                    lookupRefresh = UUID()
                    phone.manager.onHistoryRefresh?()
                } label: {
                    Label("Anrufliste aktualisieren", systemImage: "arrow.clockwise")
                }.disabled(phone.manager.onHistoryRefresh == nil)
            }
        }
        .sheet(item: $detailCall) { recent in
            MacScaledPresentation { MacRecentCallDetails(recent: recent, addressBook: addressBook) }
        }
        .alert("Anruf löschen?", isPresented: $deleteConfirmation, presenting: deleteCandidate) { recent in
            Button("Abbrechen", role: .cancel) { deleteCandidate = nil }
            Button("Löschen", role: .destructive) {
                phone.manager.deleteRecents(ids: [recent.id])
                deleteCandidate = nil
            }
        } message: { _ in
            Text(phone.manager.historyStatus.isEmpty
                 ? "Dieser Eintrag wird aus der Anrufliste auf diesem Mac gelöscht."
                 : "Dieser Eintrag wird für dein Fonado-Konto in dieser Firma auf allen Geräten gelöscht. Die Anruflisten anderer Teammitglieder bleiben erhalten.")
        }
    }
    @ViewBuilder private func actions(for recent: RecentCall) -> some View {
        Button("Anrufdetails", systemImage: "info.circle") { detailCall = recent }
        CallbackRequestButton(recent: recent)
        Divider()
        Button("Anruf löschen", systemImage: "trash", role: .destructive) {
            deleteCandidate = recent
            deleteConfirmation = true
        }
    }
}

private struct MacRecentCallDetails: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var customer: CustomerAccount
    let recent: RecentCall
    @ObservedObject var addressBook: RecentCallAddressBook
    private var durationText: String {
        guard let duration = recent.duration else { return "Nicht erfasst" }
        let seconds = Int(duration)
        return "\(seconds / 60) Min. \(seconds % 60) Sek."
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("Anrufdetails").font(.title2.bold())
            Text(addressBook.displayContact(recent.contact, scope: customer.recentAddressBookScope).name).font(.headline)
            if recent.contact.number != "anonymous" {
                LabeledContent("Rufnummer", value: recent.contact.number).textSelection(.enabled)
            }
            LabeledContent("Zeitpunkt", value: recent.date.formatted(date: .abbreviated, time: .standard))
            LabeledContent("Ergebnis", value: recent.detail)
            if let incoming = recent.incoming {
                LabeledContent("Richtung", value: incoming ? "Eingehend" : "Ausgehend")
            }
            LabeledContent("Gesprächsdauer", value: durationText)
            CallbackRequestButton(recent: recent)
            HStack {
                Spacer()
                Button("Fertig") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }.padding(24).frame(width: 420)
    }
}

struct MacContactsView: View {
    @EnvironmentObject private var customer: CustomerAccount
    @StateObject private var directory = ContactsDirectory()
    @State private var query = ""
    var body: some View {
        VStack {
            List {
                TeamAddressBookSection(directory: customer.teamDirectory, query: query)
                if directory.canRead {
                    Section("Mac-Kontakte") {
                        ForEach(directory.contacts.filter { query.isEmpty || $0.matches(query) }) { contact in
                            ForEach(contact.numbers) { number in MacContactRow(contact: contact.callContact(for: number)) }
                        }
                    }
            } else {
                ContentUnavailableView {
                    Label("Kontakte auf deinem Mac", systemImage: "person.crop.rectangle")
                } description: {
                    Text("Namen und Telefonnummern bleiben auf deinem Gerät.")
                } actions: {
                    if directory.access == .notRequested {
                        Button("Kontakte freigeben") { Task { await directory.requestAccess() } }
                    } else {
                        Link("Datenschutzeinstellungen öffnen", destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Contacts")!)
                    }
                }
                }
            }.searchable(text: $query, prompt: "Name, Position oder Telefonnummer")
            if directory.isLoading { ProgressView() }
            if let error = directory.errorMessage { Text(error).padding() }
        }.task { await directory.refresh() }
            .task(id: customer.activeCloudMembership?.id) { await customer.refreshTeam() }
    }
}

struct MacAudioMenu: View {
    @Binding var isPresented: Bool
    var body: some View {
        Button { isPresented.toggle() } label: { Label("Audio", systemImage: "headphones") }
            .accessibilityLabel("Audioeinstellungen")
            .help("Mikrofon und Lautsprecher auswählen")
    }
}

private struct MacAudioSettingsView: View {
    @EnvironmentObject private var phone: PhoneStore
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(MacDialpadFeedback.preferenceKey) private var dialpadSounds = true
    @ObservedObject private var meter = MacMicrophoneMeter.shared
    @State private var hardware = MacAudioHardware()
    @State private var permissionRequest = 0
    @State private var routeSelection = 0
    @State private var detectedDeviceUIDs: [String] = []
    let dismiss: () -> Void
    private let refresh = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var inputs: [AudioDeviceOption] { devices(prefix: "input:") }
    private var outputs: [AudioDeviceOption] { devices(prefix: "output:") }
    private var selectedInput: AudioDeviceOption? { inputs.first(where: \.isSelected) }
    private var selectedOutput: AudioDeviceOption? { outputs.first(where: \.isSelected) }
    private struct MonitorRequest: Hashable {
        let inputID: String?
        let uid: String?
        let busy: Bool
        let active: Bool
        let permission: Int
        let selection: Int
    }
    private var monitorRequest: MonitorRequest {
        MonitorRequest(inputID: selectedInput?.id, uid: selectedInput.flatMap { hardware.uid(for: $0) },
            busy: phone.busy, active: scenePhase == .active, permission: permissionRequest, selection: routeSelection)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack {
                Text("Dein Audio").font(.title3.bold())
                Spacer()
                Button(action: dismiss) { Image(systemName: "xmark") }
                    .buttonStyle(.plain).foregroundStyle(.secondary)
                    .accessibilityLabel("Audioeinstellungen schließen")
                    .help("Schließen")
            }

            VStack(alignment: .leading, spacing: 10) {
                Label("Mikrofon", systemImage: "mic").font(.headline)
                devicePicker("Mikrofon", options: inputs, selected: selectedInput)
                if let input = selectedInput, let name = hardware.systemName(for: input) {
                    Text("Aktuell: " + name).font(.caption).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("Mikrofonpegel").font(.caption.weight(.medium))
                        Spacer()
                        if meter.status == .listening {
                            Text("Live").font(.caption).foregroundStyle(.secondary)
                        }
                    }
                    MacMicrophoneLevelView(level: meter.level, muted: meter.status == .muted)
                    Text(meter.message).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    if meter.status == .needsPermission {
                        Button("Mikrofon testen") { permissionRequest += 1 }
                            .buttonStyle(MacPrimaryButtonStyle())
                    } else if meter.status == .denied {
                        Link("Mikrofon freigeben", destination: URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
                    }
                }.padding(14).frame(maxWidth: .infinity, alignment: .leading)
                    .background(MacStyle.action.opacity(0.06), in: RoundedRectangle(cornerRadius: 12))
            }

            VStack(alignment: .leading, spacing: 10) {
                Label("Lautsprecher", systemImage: "speaker.wave.2").font(.headline)
                devicePicker("Lautsprecher oder Kopfhörer", options: outputs, selected: selectedOutput)
                if let output = selectedOutput, let name = hardware.systemName(for: output) {
                    Text("Aktuell: " + name).font(.caption).foregroundStyle(.secondary)
                }
            }
            Text(phone.busy ? "Die Anzeige zeigt den Mikrofonpegel deines Gesprächs." : "Der Mikrofontest läuft nur in diesem Fenster. Es wird nichts aufgenommen.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Divider()
            Toggle("Tastentöne beim Wählen", isOn: $dialpadSounds)
        }.padding(22).frame(width: 360)
        .onAppear { refreshHardware() }
        .onReceive(refresh) { _ in refreshHardware() }
        .task(id: monitorRequest) {
            if monitorRequest.active {
                await meter.monitor(input: selectedInput, hardware: hardware, manager: phone.manager, requestPermission: permissionRequest > 0)
            } else { meter.stop() }
        }
        .onDisappear { meter.stop() }
    }
    private func devicePicker(_ title: String, options: [AudioDeviceOption], selected: AudioDeviceOption?) -> some View {
        Picker(title, selection: Binding(get: { selected?.id ?? "" }, set: { id in
            guard !id.isEmpty, selected?.id != id else { return }
            meter.suspendLocalCapture()
            phone.setAudio(id)
            routeSelection += 1
        })) {
            if selected == nil { Text(options.isEmpty ? "Kein Gerät verfügbar" : "Bitte auswählen").tag("") }
            ForEach(options) { device in Text(hardware.name(for: device)).tag(device.id) }
        }.labelsHidden().pickerStyle(.menu).controlSize(.large).frame(maxWidth: .infinity)
            .disabled(options.isEmpty)
            .accessibilityLabel(title)
    }
    private func devices(prefix: String) -> [AudioDeviceOption] {
        phone.audioDevices.filter { $0.id.hasPrefix(prefix) }.sorted { lhs, rhs in
            let leftDefault = MacAudioHardware.isSystemDefault(lhs)
            let rightDefault = MacAudioHardware.isSystemDefault(rhs)
            if leftDefault != rightDefault { return leftDefault }
            return hardware.name(for: lhs).localizedStandardCompare(hardware.name(for: rhs)) == .orderedAscending
        }
    }
    private func refreshHardware() {
        let current = MacAudioHardware()
        let uids = current.devices.map(\.uid).sorted()
        if !phone.busy, detectedDeviceUIDs != uids {
            phone.manager.reloadAudioDevices()
            detectedDeviceUIDs = uids
        } else { phone.manager.refreshAudioDevices() }
        hardware = current
    }
}

private struct MacMicrophoneLevelView: View {
    let level: Double
    let muted: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    var body: some View {
        HStack(spacing: 4) {
            ForEach(0..<20, id: \.self) { index in
                Capsule().fill(level > Double(index) / 20 && !muted ? MacStyle.accent : Color.secondary.opacity(0.15))
                    .frame(maxWidth: .infinity).frame(height: 14)
            }
        }
        .animation(reduceMotion ? nil : .easeOut(duration: 0.08), value: level)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Mikrofonpegel")
        .accessibilityValue(muted ? "Stummgeschaltet" : "\(Int(level * 100)) Prozent")
    }
}

/// One deliberate click starts the takeover. No feature code is shown in the dialer.
private struct MacCallPullBar: View {
    @EnvironmentObject private var customer: CustomerAccount
    @EnvironmentObject private var phone: PhoneStore

    var body: some View {
        if phone.manager.preparingPull {
            HStack(spacing: 12) {
                ProgressView().controlSize(.small)
                Text("Übernahme wird vorbereitet …")
                Spacer(minLength: 8)
                Button("Abbrechen") { phone.manager.cancelCallPull() }
            }.padding(.horizontal, 20).padding(.vertical, 12).background(MacStyle.action.opacity(0.07))
        } else if let offer = customer.callPullOffer {
            HStack(spacing: 12) {
                Label("Gespräch am \(offer.deviceName)", systemImage: "iphone")
                    .font(.callout.weight(.semibold))
                Spacer(minLength: 8)
                Button("Hier übernehmen") { customer.takeCallHere(offer) }
                    .buttonStyle(MacPrimaryButtonStyle()).fixedSize()
            }.padding(.horizontal, 20).padding(.vertical, 12).background(MacStyle.action.opacity(0.07))
        }
    }
}

/// Keeps a call reachable while looking up contacts or recent calls.
private struct MacCallReturnBar: View {
    @EnvironmentObject private var activity: MacCallActivity
    let returnToCall: () -> Void
    var body: some View {
        Button(action: returnToCall) {
            HStack(spacing: 12) {
                MacCallWaveform(snapshot: activity.snapshot)
                VStack(alignment: .leading, spacing: 2) {
                    Text(activity.snapshot.contact).font(.callout.weight(.semibold)).lineLimit(1)
                    Text(activity.snapshot.label).font(.caption).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if !activity.snapshot.elapsed.isEmpty {
                    Text(activity.snapshot.elapsed).monospacedDigit().foregroundStyle(.secondary)
                }
                Text("Zum Gespräch").font(.callout.weight(.medium))
                Image(systemName: "chevron.right").font(.caption)
            }.padding(.horizontal, 20).padding(.vertical, 12)
                .contentShape(Rectangle())
        }.buttonStyle(.plain).background(MacStyle.action.opacity(0.07))
            .accessibilityLabel("Zum Gespräch mit " + activity.snapshot.contact)
    }
}

struct MacCallView: View {
    @EnvironmentObject private var phone: PhoneStore
    @EnvironmentObject private var activity: MacCallActivity
    @EnvironmentObject private var customer: CustomerAccount
    private struct TransferSource: Identifiable { let id: UUID }
    @State private var transferSource: TransferSource?
    @State private var showTones = false
    private let columns = Array(repeating: GridItem(.flexible(), spacing: 12), count: 2)
    var body: some View {
        if let original = phone.call, let call = phone.manager.controlledCall {
            GeometryReader { viewport in
                ScrollView {
                    VStack(spacing: 24) {
                        VStack(spacing: 8) {
                            if phone.manager.consultation != nil {
                                Text("Rückfrage").font(.callout).foregroundStyle(.secondary)
                            }
                            Text(call.displayedContact.name)
                                .font(.system(size: 28, weight: .semibold))
                                .multilineTextAlignment(.center).textSelection(.enabled)
                            if call.displayedContact.number != call.displayedContact.name {
                                Text(call.displayedContact.number).font(.title3).foregroundStyle(.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                        HStack(spacing: 10) {
                            MacCallWaveform(snapshot: activity.snapshot)
                            Text(activity.snapshot.label)
                            if !activity.snapshot.elapsed.isEmpty {
                                Text("·").foregroundStyle(.tertiary)
                                Text(activity.snapshot.elapsed).monospacedDigit()
                            }
                        }.font(.callout).foregroundStyle(.secondary)
                            .padding(.horizontal, 14).padding(.vertical, 8)
                            .background(.quaternary.opacity(0.5), in: Capsule())

                        if original.phase == .incoming {
                            HStack(spacing: 16) {
                                endButton(incoming: true)
                                Button("Annehmen", systemImage: "phone.fill") { phone.answer() }
                                    .buttonStyle(.borderedProminent).tint(.green).controlSize(.large)
                                    .disabled(phone.manager.acceptingCall)
                            }
                        } else {
                            LazyVGrid(columns: columns, spacing: 12) {
                                Button { phone.toggleMute() } label: {
                                    controlLabel(call.isMuted ? "Mikrofon an" : "Stumm", symbol: call.isMuted ? "mic.slash.fill" : "mic.fill")
                                }.buttonStyle(MacCallControlStyle(selected: call.isMuted))
                                    .disabled(call.phase != .active)
                                    .help(call.isMuted ? "Mikrofon einschalten" : "Mikrofon stummschalten")
                                Button { showTones.toggle() } label: {
                                    controlLabel("Ziffern", symbol: "circle.grid.3x3.fill")
                                }.buttonStyle(MacCallControlStyle(selected: showTones))
                                    .disabled(!canSendTones(call))
                                    .popover(isPresented: $showTones, arrowEdge: .bottom) { MacScaledPresentation { tonePad(call: call) } }

                                if phone.manager.consultation == nil {
                                    Button { phone.toggleHold() } label: {
                                        controlLabel(call.isHeld ? "Fortsetzen" : "Halten", symbol: call.isHeld ? "play.fill" : "pause.fill")
                                    }.buttonStyle(MacCallControlStyle(selected: call.isHeld))
                                        .disabled(call.phase != .active || call.holdPending || call.isRemoteHeld || phone.manager.consultationPending || phone.manager.transferPending)
                                    Button { transferSource = TransferSource(id: original.id) } label: {
                                        controlLabel("Vermitteln", symbol: "arrow.triangle.branch")
                                    }.buttonStyle(MacCallControlStyle(selected: transferSource != nil))
                                        .disabled(!phone.manager.canTransfer)
                                        .sheet(item: $transferSource) { source in
                                            MacScaledPresentation {
                                                TransferControls(directory: customer.teamDirectory, sourceID: source.id) {
                                                    transferSource = nil
                                                }
                                            }
                                        }
                                } else {
                                    Button { phone.manager.returnToOriginal() } label: {
                                        controlLabel("Zurück", symbol: "arrow.uturn.backward")
                                    }.buttonStyle(MacCallControlStyle())
                                        .disabled(phone.manager.transferPending)
                                        .help("Zum ursprünglichen Gespräch zurückkehren")
                                    Button { phone.manager.completeConsultation() } label: {
                                        controlLabel("Verbinden", symbol: "arrow.triangle.branch")
                                    }.buttonStyle(MacCallControlStyle())
                                        .disabled(!phone.manager.canCompleteConsultation)
                                }
                            }
                            if phone.manager.consultationPending {
                                Button("Rückfrage abbrechen") { phone.manager.returnToOriginal() }
                            } else if let consultation = phone.manager.consultation {
                                Text("\(original.displayedContact.name) wartet")
                                    .font(.caption).foregroundStyle(.secondary)
                                    .accessibilityLabel("Ursprüngliches Gespräch mit \(original.displayedContact.name) wartet. Rückfrage bei \(consultation.displayedContact.name).")
                            }
                            endButton(incoming: false).disabled(original.phase == .ending)
                        }
                    }.frame(maxWidth: 400).padding(28)
                        .frame(maxWidth: .infinity, minHeight: viewport.size.height)
                }
            }
            .onChange(of: canSendTones(call)) { _, enabled in if !enabled { showTones = false } }
            .onChange(of: phone.manager.canTransfer) { _, enabled in if !enabled { transferSource = nil } }
            .onChange(of: original.id) { _, _ in transferSource = nil; showTones = false }
        }
    }
    private func controlLabel(_ title: String, symbol: String) -> some View {
        VStack(spacing: 9) {
            Image(systemName: symbol).font(.system(size: 21, weight: .medium))
            Text(title).font(.callout.weight(.medium))
        }.frame(maxWidth: .infinity, minHeight: 78)
    }
    private func endButton(incoming: Bool) -> some View {
        Button { phone.end() } label: {
            Label(incoming ? "Ablehnen" : "Auflegen", systemImage: "phone.down.fill")
                .frame(minWidth: 112)
        }.buttonStyle(.borderedProminent).tint(.red).controlSize(.large)
    }
    private func canSendTones(_ call: CallSession) -> Bool {
        call.phase == .active && !call.isHeld && !call.isRemoteHeld && !call.holdPending
    }
    private func tonePad(call: CallSession) -> some View {
        VStack(spacing: 12) {
            Text("Ziffern senden").font(.headline)
            if !call.tones.isEmpty {
                Text(call.tones).font(.callout.monospaced()).lineLimit(1).truncationMode(.head)
                    .foregroundStyle(.secondary).accessibilityLabel("Gesendete Ziffern: " + call.tones)
            }
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 3), spacing: 8) {
                ForEach(Array("123456789*0#"), id: \.self) { digit in
                    Button { phone.sendTone(String(digit)) } label: {
                        Text(String(digit)).font(.title3).frame(maxWidth: .infinity, minHeight: 30)
                    }.controlSize(.large).disabled(!canSendTones(call))
                }
            }
        }.padding(18).frame(width: 232)
    }
}

private struct MacCallControlStyle: ButtonStyle {
    var selected = false
    @Environment(\.isEnabled) private var enabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(selected ? AnyShapeStyle(MacStyle.accent) : AnyShapeStyle(.primary))
            .background(selected ? MacStyle.action.opacity(0.13) : Color.primary.opacity(configuration.isPressed ? 0.09 : 0.045),
                in: RoundedRectangle(cornerRadius: 14))
            .overlay {
                RoundedRectangle(cornerRadius: 14)
                    .strokeBorder(selected ? MacStyle.action.opacity(0.28) : Color.primary.opacity(0.07))
            }
            .opacity(enabled ? (configuration.isPressed ? 0.7 : 1) : 0.4)
            .contentShape(RoundedRectangle(cornerRadius: 14))
    }
}
