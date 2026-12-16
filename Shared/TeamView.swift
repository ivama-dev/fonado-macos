import SwiftUI

private enum TeamStyle {
    static var accent: Color {
        #if os(iOS)
        FonadoStyle.accent
        #else
        MacStyle.accent
        #endif
    }
    static var action: Color {
        #if os(iOS)
        FonadoStyle.accent
        #else
        MacStyle.action
        #endif
    }
    static var background: Color {
        #if os(iOS)
        FonadoStyle.background
        #else
        Color(nsColor: .windowBackgroundColor)
        #endif
    }
}

private extension View {
    @ViewBuilder func teamPrimaryButtonStyle() -> some View {
        #if os(macOS)
        self.buttonStyle(MacPrimaryButtonStyle())
        #else
        self.buttonStyle(.borderedProminent).tint(TeamStyle.action)
        #endif
    }
}

private struct TeamRoute: Hashable {
    let context: TeamContext
    let memberID: String
}

struct TeamView: View {
    @EnvironmentObject private var customer: CustomerAccount
    var body: some View { TeamContent(directory: customer.teamDirectory) }
}

private struct TeamContent: View {
    @EnvironmentObject private var customer: CustomerAccount
    @EnvironmentObject private var phone: PhoneStore
    @Environment(\.scenePhase) private var scenePhase
    @ObservedObject var directory: TeamDirectory
    @State private var query = ""
    @State private var selection: TeamRoute?
    @State private var visible = false
    @State private var expiredDeviceStatus: Date?
    @State private var showAvailability = false

    private struct LoadRequest: Equatable {
        let context: TeamContext?
        let active: Bool
    }

    var body: some View {
        VStack(spacing: 0) {
            companyHeader
            #if os(macOS)
            // The outer app owns the sidebar. Bound Team to its detail column so
            // an inner split view or a long search prompt cannot widen the window.
            GeometryReader { geometry in
                if geometry.size.width >= 640 {
                    HStack(spacing: 0) {
                        teamList.frame(width: min(340, geometry.size.width * 0.44))
                        Divider()
                        memberDetails.frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                } else if let selection {
                    VStack(alignment: .leading, spacing: 0) {
                        Button { self.selection = nil } label: {
                            Label("Zurück zum Team", systemImage: "chevron.left")
                        }.buttonStyle(.plain).padding(16)
                        TeamDetailView(directory: directory, route: selection)
                    }
                } else {
                    teamList
                }
            }
            #else
            teamList
                .navigationDestination(for: TeamRoute.self) { route in
                    TeamDetailView(directory: directory, route: route)
                }
            #endif
        }
        .background(TeamStyle.background)
        #if os(iOS)
        .searchable(text: $query, prompt: "Name, E-Mail oder interne Nummer")
        #endif
        .toolbar {
            #if os(macOS)
            ToolbarItem {
                Button { Task { await customer.refreshTeam() } } label: { Label("Team aktualisieren", systemImage: "arrow.clockwise") }
                    .disabled(directory.context == nil || directory.isLoading || directory.isSavingName)
            }
            #endif
        }
        .onAppear { visible = true }
        .onDisappear { visible = false }
        .task(id: LoadRequest(context: customer.teamContext, active: visible && scenePhase == .active)) {
            if visible && scenePhase == .active { await customer.refreshTeam() }
        }
        .onChange(of: customer.teamContext) { _, _ in selection = nil; query = "" }
        .sheet(isPresented: $showAvailability) {
                #if os(macOS)
                MacScaledPresentation { AvailabilityView() }
                #else
                AvailabilityView()
                #endif
            }
    }

    #if os(macOS)
    private var memberDetails: some View {
        Group {
            if let selection { TeamDetailView(directory: directory, route: selection) }
            else {
                ContentUnavailableView("Dein Team", systemImage: "person.2",
                    description: Text("Wähle einen Mitarbeiter, um Kontaktdaten und die interne Nummer zu sehen."))
            }
        }
    }
    #endif

    private var companyHeader: some View {
        VStack(alignment: .leading, spacing: 8) {
            if customer.cloudMemberships.count > 1 {
                Picker("Firma", selection: Binding<String?>(get: { customer.teamContext?.tenantID }, set: { customer.selectTeamTenant($0) })) {
                    Text("Firma auswählen").tag(String?.none)
                    ForEach(customer.cloudMemberships) { Text($0.name).tag(Optional($0.id)) }
                }
            } else if let membership = customer.cloudMemberships.first {
                Text(membership.name).font(.headline)
            }
            Text("Internes Firmenadressbuch").font(.subheadline).foregroundStyle(.secondary)
            Button { showAvailability = true } label: {
                Label("Anrufprofile & Rufteams", systemImage: "person.crop.circle.badge.clock")
            }
            #if os(macOS)
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Team durchsuchen", text: $query).textFieldStyle(.plain)
                    .accessibilityLabel("Name, E-Mail oder interne Nummer")
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.plain).foregroundStyle(.secondary).help("Suche löschen")
                }
            }.padding(9).background(.quaternary, in: RoundedRectangle(cornerRadius: 8))
            #endif
        }.frame(maxWidth: .infinity, alignment: .leading).padding(.horizontal, 20).padding(.vertical, 12)
    }

    private var teamList: some View {
        List {
            Section("Benutzer") {
                if directory.context == nil {
                    ContentUnavailableView(customer.cloudMemberships.isEmpty ? "Noch kein Team" : "Firma auswählen",
                        systemImage: "person.2", description: Text(customer.cloudMemberships.isEmpty
                            ? "Dein Team erscheint, sobald du im Kundenbereich einer Firma angehörst."
                            : "Wähle oben die Firma, deren Team du sehen möchtest."))
                } else if let error = directory.errorMessage {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Team konnte nicht geladen werden").font(.headline)
                        Text(error).foregroundStyle(.secondary)
                        Button("Erneut versuchen") { Task { await customer.refreshTeam() } }
                    }.padding(.vertical, 8)
                } else {
                    if directory.isLoading { ProgressView("Team laden …") }
                    if directory.snapshot != nil {
                        let members = directory.members(matching: query)
                        if members.isEmpty {
                            ContentUnavailableView(query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? "Noch keine Mitarbeiter" : "Kein Mitarbeiter gefunden",
                                systemImage: "person.crop.circle.badge.questionmark",
                                description: Text("Suche nach Name, E-Mail oder interner Nummer."))
                        }
                        ForEach(members) { member in
                            if let context = directory.context {
                                let route = TeamRoute(context: context, memberID: member.id)
                                #if os(macOS)
                                HStack(spacing: 8) {
                                    Button { selection = route } label: {
                                        TeamMemberRow(member: member, isSelf: member.id == context.accountID)
                                            .frame(maxWidth: .infinity, alignment: .leading)
                                            .contentShape(Rectangle())
                                    }.buttonStyle(.plain)
                                    if member.id != context.accountID, let number = member.number {
                                        Button { customer.callTeamMember(member) } label: {
                                            Image(systemName: "phone.fill").padding(5)
                                        }.buttonStyle(.bordered).tint(TeamStyle.accent)
                                            .help("\(member.name) anrufen · \(number)")
                                            .accessibilityLabel("\(member.name) anrufen, Nebenstelle \(number)")
                                            .disabled(!customer.canCallTeamMember(member))
                                    }
                                }.padding(6)
                                    .background(selection == route ? TeamStyle.action.opacity(0.10) : .clear,
                                                in: RoundedRectangle(cornerRadius: 10))
                                #else
                                NavigationLink(value: route) { TeamMemberRow(member: member, isSelf: member.id == context.accountID) }
                                #endif
                            }
                        }
                    }
                }
            }
            Section("Endgeräte") {
                if let availability = customer.availability, !availability.standaloneDevices.isEmpty {
                    let expiry = availability.deviceStatusWindow.end
                    let current = customer.availabilityMessage.isEmpty && expiredDeviceStatus != expiry && Date() < expiry
                    ForEach(availability.standaloneDevices) { device in
                        TeamDeviceRow(device: device, status: device.reachability(current: current))
                    }
                } else {
                    Text("Noch keine eigenständigen Geräte eingerichtet. Persönliche Geräte bleiben beim Benutzer.").foregroundStyle(.secondary)
                }
            }
        }
        .scrollContentBackground(.hidden)
        .refreshable { await customer.refreshTeam() }
        .task(id: customer.availability?.deviceStatusWindow.end) {
            guard let snapshot = customer.availability, !snapshot.standaloneDevices.isEmpty else { return }
            // A new snapshot cancels this task. One deadline covers the entire list.
            let expiry = snapshot.deviceStatusWindow.end
            do { try await Task.sleep(for: .seconds(max(0, expiry.timeIntervalSinceNow))) }
            catch { return }
            if !Task.isCancelled { expiredDeviceStatus = expiry }
        }
    }
}

private struct TeamDeviceRow: View {
    let device: AvailabilitySnapshot.Device
    let status: AvailabilitySnapshot.Device.Reachability

    private var tint: Color {
        switch status {
        case .reachable: .green
        case .unreachable: .red
        case .disabled, .unknown: .secondary
        }
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "phone").foregroundStyle(TeamStyle.accent)
                .frame(width: 42, height: 42).background(TeamStyle.accent.opacity(0.10), in: Circle())
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 5) {
                Text(device.name).font(.headline)
                Text(device.extensionLabel).foregroundStyle(.secondary)
                HStack(spacing: 6) {
                    Circle().fill(tint).frame(width: 7, height: 7).accessibilityHidden(true)
                    Text(status.rawValue)
                }
            }.font(.caption)
        }
        .padding(.vertical, 5)
        .accessibilityElement(children: .combine)
    }
}

private struct TeamMemberRow: View {
    let member: TeamMember
    let isSelf: Bool
    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            TeamAvatar(member: member)
            VStack(alignment: .leading, spacing: 5) {
                Text(member.name).font(.headline).foregroundStyle(.primary)
                    .labelStyle(.titleAndIcon).lineLimit(1).truncationMode(.tail)
                if let position = member.position, !position.isEmpty {
                    Text(position).font(.subheadline).foregroundStyle(.secondary)
                }
                if let mobile = member.mobileNumber, !mobile.isEmpty {
                    Text("Mobil \(mobile)").font(.caption).foregroundStyle(.secondary).textSelection(.enabled)
                }
                PresenceStatusView(userID:member.id)
                if let availability = member.availability {
                    if availability.state != "available" { Text("Status: " + availability.label).font(.caption).foregroundStyle(.secondary) }
                    if !availability.description.isEmpty { Text(availability.description).font(.caption).foregroundStyle(.secondary) }
                }
                if member.name != member.email {
                    Text(member.email).font(.subheadline).foregroundStyle(.secondary)
                        .lineLimit(1).truncationMode(.middle)
                }
                Text((member.number.map { "Intern \($0)" } ?? "Keine interne Nummer") + (isSelf ? " · Du" : ""))
                    .font(.caption).foregroundStyle(.secondary)
            }
        }.padding(.vertical, 5)
    }
}

/// Both call screens use the active phone's validated team directory. A tap
/// selects an extension. Only a separate action can start a call or send REFER.
struct TransferControls: View {
    @EnvironmentObject private var customer: CustomerAccount
    @EnvironmentObject private var phone: PhoneStore
    @ObservedObject var directory: TeamDirectory
    #if os(macOS)
    let sourceID: UUID
    #endif
    let close: () -> Void
    @State private var query = ""
    @State private var selected: Contact?
    #if os(macOS)
    @State private var highlightedID: String?
    @State private var hoveredID: String?
    #else
    @State private var showAll = false
    #endif
    @FocusState private var editing: Bool

    private var tenantID: String? { customer.activeCloudMembership?.id }
    private var target: String? {
        #if os(macOS)
        guard phone.manager.canTransfer(from: sourceID) else { return nil }
        #endif
        if let selected {
            guard !directory.isLoading, directory.transferMember(for: selected, tenantID: tenantID) != nil else { return nil }
            return selected.number
        }
        return try? SIPAccount.normalizedNumber(query.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    var body: some View {
        #if os(iOS)
        Section("Ziel") {
            field
            suggestions
            if !phone.favorites.isEmpty {
                Menu("Favorit auswählen") {
                    ForEach(phone.favorites) { contact in
                        Button("\(contact.name) · \(contact.number)") {
                            selected = contact.id.hasPrefix("team:") ? contact : nil
                            query = contact.number
                            editing = false
                        }
                    }
                }
            }
        }
        Section {
            Button("Erst Rücksprache halten") { start(consult: true) }
            Button("Direkt vermitteln") { start(consult: false) }
        } footer: {
            Text("Bei Rücksprache wird dein bisheriges Gespräch gehalten. Danach kannst du verbinden oder zum ursprünglichen Gespräch zurückkehren.")
        }.disabled(target == nil || !phone.manager.canTransfer)
        #else
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Gespräch vermitteln").font(.headline)
                Spacer()
                Button(action: close) { Image(systemName: "xmark").frame(width: 20, height: 20) }
                    .buttonStyle(.plain).keyboardShortcut(.cancelAction)
                    .help("Schließen").accessibilityLabel("Schließen")
            }
            macPicker
            Divider()
            Button { start(consult: true) } label: {
                Text("Rückfrage starten").frame(maxWidth: .infinity)
            }.buttonStyle(MacPrimaryButtonStyle()).controlSize(.large)
                .disabled(target == nil || !phone.manager.canTransfer)
            Button { start(consult: false) } label: {
                Text("Direkt vermitteln").frame(maxWidth: .infinity)
            }.controlSize(.large)
                .disabled(target == nil || !phone.manager.canTransfer)
        }.padding(18).frame(width: 364)
        #endif
    }

    #if os(macOS)
    private var macPicker: some View {
        let matches = selected == nil ? directory.transferMembers(matching: query, tenantID: tenantID, showOnEmpty: true) : []
        return VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary).accessibilityHidden(true)
                TextField("Name, Durchwahl oder Rufnummer", text: Binding(get: { query }, set: {
                    // AppKit writes the submitted text back when editing ends.
                    // Keep the confirmed choice until the text really changes.
                    guard $0 != query else { return }
                    selected = nil
                    highlightedID = nil
                    hoveredID = nil
                    query = $0
                }))
                .textFieldStyle(.plain)
                .focused($editing)
                .task {
                    await Task.yield()
                    editing = true
                }
                .onKeyPress(.downArrow) { move(in: matches, by: 1) }
                .onKeyPress(.upArrow) { move(in: matches, by: -1) }
                .onSubmit {
                    // Return only accepts a suggestion. The two call actions stay explicit.
                    guard selected == nil else { return }
                    if let highlightedID, let member = matches.first(where: { $0.id == highlightedID }) {
                        choose(member)
                    } else if matches.count == 1, !query.isEmpty {
                        choose(matches[0])
                    }
                }
                if !query.isEmpty { clearButton }
            }
            .padding(.horizontal, 10).frame(height: 36)
            .background(.background, in: RoundedRectangle(cornerRadius: 8))
            .overlay {
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(editing ? MacStyle.accent : Color.secondary.opacity(0.4), lineWidth: editing ? 2 : 1)
                    .allowsHitTesting(false)
            }
            VStack(alignment: .leading, spacing: 8) {
                if let selected {
                    if let member = directory.transferMember(for: selected, tenantID: tenantID) {
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle.fill").foregroundStyle(MacStyle.accent).accessibilityLabel("Ausgewählt")
                            row(member)
                        }
                        .padding(.horizontal, 9)
                        .background(MacStyle.accent.opacity(0.08), in: RoundedRectangle(cornerRadius: 7))
                    } else {
                        Text("Durchwahl nicht mehr verfügbar. Bitte erneut auswählen.").foregroundStyle(.secondary)
                    }
                } else if let tenantID, directory.context?.tenantID != tenantID {
                    Button("Zum Team der aktiven Firma wechseln") { customer.selectTeamTenant(nil) }
                } else if tenantID == nil {
                    Text("Für die Teamsuche fehlt die aktive Cloud-Nebenstelle. Du kannst eine Nummer eingeben.")
                        .foregroundStyle(.secondary)
                } else if directory.isLoading && directory.snapshot == nil {
                    ProgressView("Team laden …").controlSize(.small)
                } else if directory.snapshot == nil {
                    Text("Team ist gerade nicht verfügbar. Du kannst eine Nummer eingeben.").foregroundStyle(.secondary)
                    Button("Team erneut laden") { Task { await customer.refreshTeam() } }
                } else if !matches.isEmpty {
                    macResults(matches)
                } else if target == nil {
                    Text(query.isEmpty ? "Keine weiteren Durchwahlen im Team." : "Kein Teammitglied mit dieser Durchwahl oder diesem Namen.")
                        .foregroundStyle(.secondary)
                } else {
                    Text("Manuell eingegebene Nummer").foregroundStyle(.secondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .onChange(of: directory.context) { _, _ in clearSearch() }
        .task(id: directory.context) {
            guard let tenantID, directory.context?.tenantID == tenantID,
                  directory.snapshot == nil, !directory.isLoading else { return }
            await customer.refreshTeam()
        }
    }

    private var clearButton: some View {
        Button(action: clearSearch) { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
            .buttonStyle(.plain).help("Ziel löschen").accessibilityLabel("Ziel löschen")
    }

    private func clearSearch() {
        query = ""
        selected = nil
        hoveredID = nil
        highlightedID = nil
        editing = true
    }

    private func choose(_ member: TeamMember) {
        guard !directory.isLoading, let tenantID, let contact = member.callContact(tenantID: tenantID),
              directory.transferMember(for: contact, tenantID: tenantID) != nil else { return }
        query = member.name
        selected = contact
        highlightedID = nil
        hoveredID = nil
    }

    private func move(in matches: [TeamMember], by offset: Int) -> KeyPress.Result {
        guard selected == nil, !matches.isEmpty else { return .ignored }
        let current = matches.firstIndex(where: { $0.id == highlightedID }) ?? (offset > 0 ? -1 : matches.count)
        highlightedID = matches[min(max(0, current + offset), matches.count - 1)].id
        hoveredID = nil
        return .handled
    }

    private func macResults(_ matches: [TeamMember]) -> some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(matches) { member in
                        Button { choose(member) } label: {
                            row(member)
                                .padding(.horizontal, 9)
                                .background((hoveredID ?? highlightedID) == member.id ? MacStyle.accent.opacity(0.12) : Color.clear,
                                            in: RoundedRectangle(cornerRadius: 7))
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).disabled(directory.isLoading)
                        .onHover { inside in
                            if inside { hoveredID = member.id }
                            else if hoveredID == member.id { hoveredID = nil }
                        }
                    }
                }
            }
            .frame(height: CGFloat(min(4, matches.count) * 46 - 2))
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: highlightedID) { _, id in if let id { proxy.scrollTo(id) } }
            .onChange(of: query) { _, _ in if let first = matches.first { proxy.scrollTo(first.id, anchor: .top) } }
        }
    }
    #else
    private var field: some View {
        TextField("Name, Durchwahl oder Rufnummer", text: Binding(get: { query }, set: {
            selected = nil
            showAll = false
            query = $0
        }))
        .focused($editing)
        .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.done)
        .onAppear { editing = true }
        .onChange(of: directory.context) { _, _ in query = ""; selected = nil }
        .task(id: directory.context) {
            guard let tenantID, directory.context?.tenantID == tenantID,
                  directory.snapshot == nil, !directory.isLoading else { return }
            await customer.refreshTeam()
        }
    }

    @ViewBuilder private var suggestions: some View {
        if let selected {
            if let member = directory.transferMember(for: selected, tenantID: tenantID) {
                row(member)
            } else {
                Text("Durchwahl nicht mehr verfügbar. Bitte erneut auswählen.").foregroundStyle(.secondary)
            }
        } else if !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let matches = directory.transferMembers(matching: query, tenantID: tenantID)
            let rows = ForEach(matches.prefix(showAll ? matches.count : 5)) { member in
                Button {
                    guard let tenantID, let contact = member.callContact(tenantID: tenantID),
                          directory.transferMember(for: contact, tenantID: tenantID) != nil else { return }
                    selected = contact
                    query = contact.number
                    editing = false
                } label: { row(member) }
                    .buttonStyle(.plain)
                    .disabled(directory.isLoading)
            }
            rows
            if !showAll && matches.count > 5 {
                Button("Alle \(matches.count) Treffer anzeigen") { showAll = true }
            } else if matches.isEmpty && target == nil {
                if let tenantID, directory.context?.tenantID != tenantID {
                    Button("Zum Team der aktiven Firma wechseln") { customer.selectTeamTenant(nil) }
                } else if directory.isLoading { ProgressView("Team laden …") }
                else if directory.snapshot == nil {
                    Text("Team nicht verfügbar. Du kannst eine Nummer eingeben.").foregroundStyle(.secondary)
                } else {
                    Text("Kein Teammitglied mit Durchwahl gefunden.").foregroundStyle(.secondary)
                }
            }
        }
    }

    #endif

    private func row(_ member: TeamMember) -> some View {
        let presence = customer.telephonePresence(for: member.id)
        let status = presence.transferStatus(for: member)
        let tint: Color = presence.state == "busy" ? .red : presence.state == "unknown" ? .secondary
            : presence.state == "idle" && status == presence.label ? .green : .orange
        return HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text(member.name).font(.body.weight(.medium)).lineLimit(1)
                HStack(spacing: 5) {
                    Circle().fill(tint).frame(width: 7, height: 7).accessibilityHidden(true)
                    Text(status).font(.caption).foregroundStyle(.secondary)
                }
            }
            Spacer(minLength: 8)
            Text("DW " + (member.number ?? "")).monospacedDigit().fixedSize()
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }

    private func start(consult: Bool) {
        guard let target, phone.manager.canTransfer else { return }
        if consult { phone.manager.beginConsultation(target) }
        else { phone.manager.transferDirect(target) }
        close()
    }
}

/// Shared telephone-presence presentation for Team and both apps' favorites.
struct PresenceStatusView: View {
    @EnvironmentObject private var customer: CustomerAccount
    let userID: String
    private var presence: CallPresence { customer.telephonePresence(for:userID) }
    private var tint: Color {
        switch presence.state {
        case "idle": .green
        case "busy": .red
        case "ringing", "dialing": .orange
        default: .secondary
        }
    }
    private var counterpart: String? {
        guard presence.state == "busy" else { return nil }
        if presence.callCount > 1 { return "\(presence.callCount) Gespräche" }
        return customer.presencePeerName(presence).map { "Mit " + $0 } ?? "Rufnummer nicht verfügbar"
    }
    var body: some View {
        VStack(alignment:.leading,spacing:3) {
            HStack(spacing:6) {
                Circle().fill(tint).frame(width:7,height:7).accessibilityHidden(true)
                Text(presence.label).foregroundStyle(tint).lineLimit(1)
            }
            if let counterpart { Text(counterpart).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail) }
        }.font(.caption)
        .accessibilityElement(children:.combine)
    }
}


/// The authenticated team snapshot contains a bounded JPEG thumbnail, never a remote URL.
struct ProfilePortrait: View {
    let thumbnail: String?
    let initials: String
    var size: CGFloat = 48
    @State private var decoded: Image?
    @State private var decodedThumbnail: String?
    var body: some View {
        ZStack {
            Circle().fill(TeamStyle.action.opacity(0.10))
            Text(initials).font(size > 60 ? .largeTitle : .headline).foregroundStyle(TeamStyle.accent)
            if decodedThumbnail == thumbnail, let decoded { decoded.resizable().scaledToFill() }
        }
        .frame(width: size, height: size).clipShape(Circle())
        .accessibilityHidden(true)
        .task(id: thumbnail) {
            decoded = nil; decodedThumbnail = nil
            guard let thumbnail, thumbnail.utf8.count <= 40000, let data = Data(base64Encoded: thumbnail) else { return }
            #if os(iOS)
            guard let native = UIImage(data: data) else { return }
            decoded = Image(uiImage: native)
            #else
            guard let native = NSImage(data: data) else { return }
            decoded = Image(nsImage: native)
            #endif
            decodedThumbnail = thumbnail
        }
    }
}

private struct TeamAvatar: View {
    let member: TeamMember
    var large = false
    var body: some View {
        ProfilePortrait(thumbnail: member.picture, initials: member.initials, size: large ? 88 : 42)
            .accessibilityHidden(true)
    }
}

private struct TeamDetailView: View {
    @EnvironmentObject private var customer: CustomerAccount
    @EnvironmentObject private var phone: PhoneStore
    @ObservedObject var directory: TeamDirectory
    let route: TeamRoute
    @State private var draftName = ""
    @State private var editingName = false

    private var member: TeamMember? {
        guard directory.context == route.context else { return nil }
        return directory.snapshot?.members.first { $0.id == route.memberID }
    }

    var body: some View {
        Group {
            if let member {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        VStack(spacing: 12) {
                            TeamAvatar(member: member, large: true)
                            Text(member.name).font(.title2.bold()).multilineTextAlignment(.center)
                            if member.id == route.context.accountID { Text("Du").font(.subheadline).foregroundStyle(.secondary) }
                        }.frame(maxWidth: .infinity)
                        VStack(alignment: .leading, spacing: 16) {
                            if let position = member.position, !position.isEmpty { detail("Position", value: position) }
                            detail("E-Mail", value: member.email)
                            if let mobile = member.mobileNumber, !mobile.isEmpty { detail("Mobilnummer", value: mobile) }
                            PresenceStatusView(userID:member.id)
                            if let peer = customer.telephonePresence(for:member.id).peerNumber,
                               customer.presencePeerName(customer.telephonePresence(for:member.id)) != peer {
                                detail("Gesprächspartner",value:peer)
                            }
                            if let availability = member.availability {
                                if availability.state != "available" { detail("Persönlicher Status", value:availability.label) }
                                if !availability.description.isEmpty { detail("Statustext",value:availability.description) }
                                if let until = availability.validUntil { detail("Gültig bis",value:Date(timeIntervalSince1970:until).formatted(date:.abbreviated,time:.shortened)) }
                            }
                            detail("Interne Nummer", value: member.number ?? "Noch nicht zugewiesen")
                        }
                        if member.id != route.context.accountID {
                            Button { customer.callTeamMember(member) } label: {
                                Label("Anrufen", systemImage: "phone.fill").frame(maxWidth: .infinity).padding(.vertical, 8)
                            }
                            .teamPrimaryButtonStyle()
                            .disabled(!customer.canCallTeamMember(member))
                            if let reason = callUnavailableReason(member) {
                                Text(reason).font(.footnote).foregroundStyle(.secondary)
                            }
                            if let contact = member.callContact(tenantID:route.context.tenantID),
                               customer.activeCloudMembership?.id == route.context.tenantID {
                                Button { phone.toggleFavorite(contact) } label: {
                                    Label(phone.favorites.contains(where:{$0.id == contact.id}) ? "Aus Favoriten entfernen" : "Zu Favoriten hinzufügen",
                                          systemImage:phone.favorites.contains(where:{$0.id == contact.id}) ? "star.fill" : "star")
                                }.buttonStyle(.bordered)
                            }
                        }
                        if member.personalDeviceCount > 0 {
                            DisclosureGroup("Persönliche Geräte (\(member.personalDeviceCount))") {
                                VStack(alignment: .leading, spacing: 10) {
                                    ForEach(member.personalDevices) { device in Label(device.name, systemImage: "phone") }
                                    Text("Diese Geräte gehören zur Person. Anrufe gehen an die interne Nummer.")
                                        .font(.footnote).foregroundStyle(.secondary)
                                }.frame(maxWidth: .infinity, alignment: .leading).padding(.top, 10)
                            }
                        }
                        if member.id == route.context.accountID {
                            if member.name == member.email {
                                Text("Ergänze deinen Namen, damit dein Team dich leichter findet.")
                                    .font(.footnote).foregroundStyle(.secondary)
                            }
                            DisclosureGroup("Deinen Namen bearbeiten", isExpanded: $editingName) {
                                VStack(alignment: .leading, spacing: 12) {
                                    TextField("Vor- und Nachname", text: $draftName).textFieldStyle(.roundedBorder)
                                    Button("Namen speichern") { Task { await customer.saveTeamName(draftName) } }
                                        .disabled(directory.isSavingName || directory.isLoading ||
                                            draftName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || draftName.count > 120)
                                    if directory.isSavingName { ProgressView("Speichern …") }
                                    if let error = directory.nameError {
                                        Text(error).font(.footnote).foregroundStyle(.secondary)
                                        Button("Team aktualisieren") { Task { await customer.refreshTeam() } }
                                            .disabled(directory.isLoading)
                                    }
                                }.padding(.top, 10)
                            }
                            .onChange(of: editingName) { _, open in if open { draftName = member.name == member.email ? "" : member.name } }
                        }
                    }.padding(24).frame(maxWidth: 540).frame(maxWidth: .infinity)
                }
            } else if directory.isLoading {
                ProgressView("Team laden …").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(spacing: 12) {
                    ContentUnavailableView("Mitarbeiter nicht verfügbar", systemImage: "person.crop.circle.badge.questionmark",
                        description: Text("Der Team-Stand hat sich geändert. Bitte öffne den Mitarbeiter erneut aus der Liste."))
                    Button("Team aktualisieren") { Task { await customer.refreshTeam() } }
                        .disabled(directory.context == nil)
                }
            }
        }
        .background(TeamStyle.background)
        #if os(iOS)
        .navigationTitle("Mitarbeiter").navigationBarTitleDisplayMode(.inline)
        #endif
    }

    private func detail(_ label: String, value: String) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(label).font(.caption).foregroundStyle(.secondary)
            Text(value).textSelection(.enabled)
        }
    }

    private func callUnavailableReason(_ member: TeamMember) -> String? {
        if member.number == nil { return "Für diesen Mitarbeiter ist noch keine interne Nummer hinterlegt." }
        if customer.activeCloudMembership?.id != route.context.tenantID {
            return "Wähle diese Firma in deinem Konto zum Telefonieren aus."
        }
        if phone.busy { return "Bitte beende zuerst das laufende Gespräch." }
        if phone.registration != .registered { return "Verbinde deine Telefonie, um einen Anruf zu starten." }
        return nil
    }
}

struct AvailabilityProfileMenu: View {
    @EnvironmentObject private var customer: CustomerAccount
    @State private var presented = false
    var body: some View {
        if let snapshot = customer.availability {
            Menu {
                ForEach(snapshot.settings.profiles) { profile in
                    Button {
                        Task { await customer.saveAvailability(["active_profile_id":profile.id]) }
                    } label: {
                        Label(profile.name,systemImage:profile.id == snapshot.settings.activeProfile.id ? "checkmark.circle.fill" : "circle")
                    }
                }
                Divider()
                Button("Profile verwalten") { presented = true }
            } label: {
                Label(snapshot.settings.activeProfile.name,systemImage:"rectangle.stack")
                    .lineLimit(1).truncationMode(.tail)
            }
            .disabled(customer.availabilitySaving)
            .accessibilityLabel("Anrufprofil: " + snapshot.settings.activeProfile.name)
            .accessibilityHint("Geräte für eingehende Anrufe auswählen")
            .sheet(isPresented:$presented) {
                #if os(macOS)
                MacScaledPresentation { AvailabilityView() }
                #else
                AvailabilityView()
                #endif
            }
        }
    }
}

struct AvailabilityView: View {
    @EnvironmentObject private var customer: CustomerAccount
    @Environment(\.dismiss) private var dismiss
    @State private var editor: ProfileEditContext?
    @State private var state = "available"
    @State private var description = ""
    @State private var expiration = 3600
    private let statuses = ["available","busy","away","off_duty","vacation","do_not_disturb"]
    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:20) {
                    if let snapshot = customer.availability {
                        VStack(alignment:.leading,spacing:8) {
                            Label("Deine Anrufprofile",systemImage:"rectangle.stack.fill").font(.title2.bold())
                            Text("Wähle, auf welchen Geräten eingehende Anrufe klingeln. Dein Profil gilt auf allen Geräten dieser Firma.")
                                .foregroundStyle(.secondary)
                        }
                        if snapshot.profilesAvailable != true {
                            Label("Der Telefonieserver hat die Profilsteuerung noch nicht bestätigt.",systemImage:"info.circle")
                                .font(.callout).foregroundStyle(.secondary)
                        }
                        VStack(spacing:12) {
                            ForEach(snapshot.settings.profiles) { profile in
                                profileRow(profile,snapshot:snapshot)
                            }
                        }
                        Button {
                            editor = ProfileEditContext(snapshot:snapshot,profile:.init(id:"p"+UUID().uuidString.replacingOccurrences(of:"-",with:"").lowercased(),name:"",deviceIDs:snapshot.ownDevices.map(\.id)),isNew:true)
                        } label: { Label("Profil anlegen",systemImage:"plus.circle.fill") }
                        .teamPrimaryButtonStyle()
                        .disabled(snapshot.settings.profiles.count >= 20)
                        DisclosureGroup("Status, Arbeitszeiten und Rufteams") {
                            advanced(snapshot).padding(.top,12)
                        }
                        .font(.subheadline)
                    } else { ProgressView("Profile laden …") }
                    if !customer.availabilityMessage.isEmpty {
                        Text(customer.availabilityMessage).foregroundStyle(.red).font(.callout)
                    }
                }.padding(24).frame(maxWidth:640,alignment:.leading).frame(maxWidth:.infinity)
            }
            .background(TeamStyle.background)
            .disabled(customer.availabilitySaving)
            .navigationTitle("Anrufprofile")
            .toolbar { ToolbarItem(placement:.confirmationAction) { Button("Fertig") { dismiss() } } }
            .task(id:customer.teamContext) { await customer.refreshAvailability() }
            .sheet(item:$editor) { context in
                #if os(macOS)
                MacScaledPresentation { ProfileEditorView(context:context) }
                #else
                ProfileEditorView(context:context)
                #endif
            }
        }
        #if os(macOS)
        .frame(minWidth:540,idealWidth:600,minHeight:540)
        #endif
    }
    private func profileRow(_ profile:AvailabilitySnapshot.DeviceProfile,snapshot:AvailabilitySnapshot)->some View {
        let active = snapshot.settings.activeProfile.id == profile.id
        let devices = snapshot.ownDevices.filter { profile.deviceIDs?.contains($0.id) ?? true }
        return VStack(alignment:.leading,spacing:10) {
            HStack(spacing:12) {
                Button { Task { await customer.saveAvailability(["active_profile_id":profile.id]) } } label: {
                    HStack(spacing:12) {
                        Image(systemName:active ? "checkmark.circle.fill" : "circle").font(.title2).foregroundStyle(TeamStyle.accent)
                        VStack(alignment:.leading,spacing:4) {
                            Text(profile.name).font(.headline).foregroundStyle(.primary)
                            Text(profile.isStandard ? "Alle Geräte · auch neue Geräte" : "\(devices.count) Geräte ausgewählt")
                                .font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                    }.contentShape(Rectangle())
                }.buttonStyle(.plain).accessibilityLabel(profile.name + (active ? ", aktiv" : ", aktivieren"))
                if !profile.isStandard {
                    Button("Bearbeiten") { editor = ProfileEditContext(snapshot:snapshot,profile:profile,isNew:false) }
                        .buttonStyle(.borderless)
                }
            }
            if !devices.isEmpty {
                Text(devices.map(\.name).joined(separator:" · ")).font(.callout).foregroundStyle(.secondary)
            } else { Text("Keine Geräte ausgewählt – eingehende Anrufe klingeln hier nicht.").font(.callout).foregroundStyle(.secondary) }
            if profile.isStandard {
                Text("Deaktivierte oder abgemeldete Geräte bleiben ausgeschlossen.").font(.caption).foregroundStyle(.secondary)
            }
        }.padding(16).background(.background,in:RoundedRectangle(cornerRadius:16))
            .overlay(RoundedRectangle(cornerRadius:16).stroke(active ? TeamStyle.action.opacity(0.6) : Color.secondary.opacity(0.15),lineWidth:active ? 2 : 1))
    }
    @ViewBuilder private func advanced(_ snapshot:AvailabilitySnapshot)->some View {
        VStack(alignment:.leading,spacing:16) {
            if !snapshot.company.routingEnabled {
                Text("Status, Zeitpläne und Rufteams sind vorbereitet und benötigen die Freigabe eurer Administration. Deine Anrufprofile funktionieren unabhängig davon.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            GroupBox("Mein Status") {
                VStack(alignment:.leading,spacing:12) {
                    Text(PersonalAvailability.statusNames[snapshot.effective.presence?.state ?? "available"] ?? "Verfügbar").font(.headline)
                    Picker("Status",selection:$state) { ForEach(statuses,id:\.self) { Text(PersonalAvailability.statusNames[$0] ?? $0).tag($0) } }
                    TextField("Statustext",text:$description)
                    Picker("Gültig",selection:$expiration) {
                        Text("30 Minuten").tag(1800); Text("1 Stunde").tag(3600)
                        Text("Bis morgen").tag(86400); Text("Bis zur nächsten Änderung").tag(0)
                    }
                    Button("Status übernehmen") {
                        let until:Any = expiration == 0 ? NSNull() : Int(Date().addingTimeInterval(Double(expiration)).timeIntervalSince1970)
                        Task { await customer.saveAvailability(["presence":["state":state,"description":description,"valid_until":until],"override_schedule_until":state == "available" ? until : NSNull()]) }
                    }
                    Button("Automatisch nach Zeitplan") { Task { await customer.saveAvailability(["presence":NSNull(),"override_schedule_until":NSNull()]) } }
                }.frame(maxWidth:.infinity,alignment:.leading).padding(8)
            }
            if let schedule = snapshot.schedules.first(where: { $0.id == snapshot.settings.scheduleID }) {
                Label(schedule.name + " · " + schedule.definition.timezone,systemImage:"calendar")
            }
            ForEach(snapshot.callTeams) { team in
                if let member = team.members.first(where:{ $0.targetType == "user" && $0.targetID == snapshot.selfUserID }) {
                    GroupBox(team.name) {
                        VStack(alignment:.leading,spacing:8) {
                            Text(member.effective.reasonText)
                            if team.allowSelfPause {
                                Button("Für eine Stunde pausieren") { Task { await customer.pauseCallTeam(team,until:Date().addingTimeInterval(3600)) } }
                                Button("Pause beenden") { Task { await customer.pauseCallTeam(team,until:nil) } }
                            }
                        }.frame(maxWidth:.infinity,alignment:.leading).padding(8)
                    }
                }
            }
            Link("Zeitpläne und Rufteams im Kundenbereich",destination:URL(string:"https://app.fonado.ai/kunden/?tenant_id="+snapshot.tenantID+"&section=availability")!)
        }.onAppear { if let presence = snapshot.settings.presence { state=presence.state; description=presence.description } }
    }
}

private struct ProfileEditContext: Identifiable {
    let snapshot:AvailabilitySnapshot
    let profile:AvailabilitySnapshot.DeviceProfile
    let isNew:Bool
    var id:String { snapshot.tenantID + profile.id }
}
private struct ProfileEditorView:View {
    let context:ProfileEditContext
    @EnvironmentObject private var customer:CustomerAccount
    @Environment(\.dismiss) private var dismiss
    @State private var name:String
    @State private var selected:Set<String>
    @State private var deleting = false
    init(context:ProfileEditContext) {
        self.context=context
        _name=State(initialValue:context.profile.name)
        _selected=State(initialValue:Set(context.profile.deviceIDs ?? []))
    }
    var body:some View {
        NavigationStack {
            ScrollView {
                VStack(alignment:.leading,spacing:16) {
                    Text("Profilname").font(.headline)
                    TextField("Zum Beispiel Büro oder Unterwegs",text:$name)
                        .labelsHidden().textFieldStyle(.roundedBorder)
                    Text("Hier sollen Anrufe klingeln").font(.headline).padding(.top,8)
                    ForEach(context.snapshot.ownDevices) { device in
                        Toggle(device.name + (device.enabled == false ? " · Deaktiviert" : ""),isOn:Binding(get:{selected.contains(device.id)},set:{enabled in
                            if enabled { selected.insert(device.id) } else { selected.remove(device.id) }
                        }))
                    }
                    Text("Ein neues Gerät wird automatisch im Profil Standard aktiviert. In diesem Profil wählst du es bei Bedarf dazu.")
                        .font(.caption).foregroundStyle(.secondary)
                    if selected.isEmpty { Text("Ohne ausgewählte Geräte klingeln keine eingehenden Anrufe.").font(.caption) }
                    if !context.isNew { Divider(); Button("Profil löschen",role:.destructive) { deleting=true } }
                    if !customer.availabilityMessage.isEmpty { Text(customer.availabilityMessage).foregroundStyle(.red) }
                }.padding(24).frame(maxWidth:540,alignment:.leading).frame(maxWidth:.infinity)
            }
            .navigationTitle(context.isNew ? "Neues Profil" : "Profil bearbeiten")
            .toolbar {
                ToolbarItem(placement:.cancellationAction) { Button("Abbrechen") { dismiss() } }
                ToolbarItem(placement:.confirmationAction) { Button("Speichern") { Task { await save(delete:false) } }
                    .disabled(name.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty || name.count > 50 || customer.availabilitySaving) }
            }
            .confirmationDialog("Profil „\(context.profile.name)“ löschen?",isPresented:$deleting,titleVisibility:.visible) {
                Button("Profil löschen",role:.destructive) { Task { await save(delete:true) } }
            } message: { Text("Ist dieses Profil aktiv, wird auf Standard mit allen Geräten umgeschaltet.") }
            .disabled(customer.availabilitySaving)
            .onChange(of:customer.teamContext) { _, _ in dismiss() }
        }
        #if os(macOS)
        .frame(minWidth:500,idealWidth:540,minHeight:400)
        #endif
    }
    private func save(delete:Bool) async {
        guard customer.teamContext?.tenantID == context.snapshot.tenantID,
              customer.teamContext?.accountID == context.snapshot.userID else { return }
        var profiles=context.snapshot.settings.profiles.filter { $0.id != context.profile.id }
        if !delete { profiles.append(.init(id:context.profile.id,name:name.trimmingCharacters(in:.whitespacesAndNewlines),deviceIDs:selected.sorted())) }
        let active = delete && context.snapshot.settings.activeProfile.id == context.profile.id ? "standard" : context.snapshot.settings.activeProfile.id
        if await customer.saveAvailability(["device_profiles":profiles.map(\.requestValue),"active_profile_id":active],expectedRevision:context.snapshot.revision) { dismiss() }
    }
}


/// The company's directory remains available without permission to read device contacts.
struct TeamAddressBookSection: View {
    @EnvironmentObject private var customer: CustomerAccount
    @ObservedObject var directory: TeamDirectory
    let query: String
    var body: some View {
        if let context = directory.context {
            Section(directory.snapshot?.tenantName ?? "Firmenadressbuch") {
                if directory.isLoading && directory.snapshot == nil {
                    ProgressView("Firmenadressbuch laden …")
                } else if let error = directory.errorMessage {
                    Text(error).font(.footnote).foregroundStyle(.secondary)
                    Button("Firmenadressbuch aktualisieren") { Task { await customer.refreshTeam() } }
                } else {
                    ForEach(directory.members(matching: query)) { member in
                        VStack(alignment: .leading, spacing: 8) {
                            TeamMemberRow(member: member, isSelf: member.id == context.accountID)
                            if member.id != context.accountID, member.number != nil {
                                Button { customer.callTeamMember(member) } label: {
                                    Label("Intern anrufen", systemImage: "phone")
                                }.buttonStyle(.borderless).disabled(!customer.canCallTeamMember(member))
                            }
                        }
                    }
                }
            }
        }
    }
}
