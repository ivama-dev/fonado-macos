import AppKit
import SwiftUI

struct MacAddressBookView: View {
    @EnvironmentObject private var customer: CustomerAccount
    var body: some View { MacLDAPSearchView(directory: customer.addressBook) }
}

private struct MacLDAPSearchView: View {
    @EnvironmentObject private var customer: CustomerAccount
    @ObservedObject var directory: LDAPAddressBook
    @State private var query = ""
    var body: some View {
        VStack(spacing: 0) {
            if let company = customer.cloudMemberships.first(where: { $0.id == directory.context?.tenantID }) {
                HStack {
                    Label(company.name, systemImage: "building.2").font(.headline)
                    Spacer()
                }.padding()
                Divider()
            }
            if !directory.enabled {
                ContentUnavailableView("Adressbuch deaktiviert", systemImage: "book.closed",
                                       description: Text("Das Adressbuch ist für diese Firma nicht aktiviert."))
            } else if !directory.configured {
                ContentUnavailableView("Adressbuch wird eingerichtet", systemImage: "book.closed",
                                       description: Text("Die Verbindung zum Adressbuch muss in der Kundenverwaltung eingerichtet werden."))
            } else if directory.loading {
                ProgressView("Kontakte suchen …").frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let error = directory.error {
                ContentUnavailableView {
                    Label("Suche fehlgeschlagen", systemImage: "exclamationmark.magnifyingglass")
                } description: { Text(error) } actions: {
                    Button("Erneut suchen") { Task { await customer.searchAddressBook(query) } }
                }
            } else if directory.contacts.isEmpty {
                ContentUnavailableView(directory.searched ? "Keine Kontakte gefunden" : "Firmenadressbuch durchsuchen",
                                       systemImage: "magnifyingglass",
                                       description: Text(directory.searched ? "Versuche einen anderen Namen oder eine andere Telefonnummer." : "Gib mindestens zwei Zeichen eines Namens, einer E-Mail-Adresse oder einer Telefonnummer ein."))
            } else {
                MacAddressBookGrid(contacts: directory.contacts, truncated: directory.truncated)
            }
        }
        .searchable(text: $query, prompt: "Name, E-Mail oder Telefonnummer")
        .task(id: query) {
            directory.clear()
            do { try await Task.sleep(for: .milliseconds(350)) } catch { return }
            await customer.searchAddressBook(query)
        }
        .onChange(of: directory.context) { _, _ in query = "" }
        .onDisappear { directory.clear() }
    }
}

struct MacAddressBookGrid: View {
    let contacts: [LDAPContact]
    let truncated: Bool
    private let minimumCardWidth: CGFloat = 288
    private let spacing: CGFloat = 14
    private let inset: CGFloat = 18

    var body: some View {
        GeometryReader { viewport in
            // Bound the column widths before laying out results inside the scaled scroll view.
            let width = max(0, viewport.size.width - 2 * inset)
            let columns = max(1, Int((width + spacing) / (minimumCardWidth + spacing)))
            let cardWidth = (width - spacing * CGFloat(columns - 1)) / CGFloat(columns)
            let rowStarts = Array(stride(from: 0, to: contacts.count, by: columns))

            ScrollView {
                VStack(alignment: .leading, spacing: spacing) {
                    ForEach(rowStarts, id: \.self) { start in
                        HStack(alignment: .top, spacing: spacing) {
                            ForEach(contacts[start..<min(start + columns, contacts.count)]) { contact in
                                MacAddressBookCard(contact: contact)
                                    .frame(width: cardWidth)
                            }
                        }
                    }
                    if truncated {
                        Text("Weitere Treffer vorhanden. Bitte die Suche eingrenzen.")
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(inset)
            }
        }
    }
}

private struct MacAddressBookCard: View {
    let contact: LDAPContact
    private let outline = RoundedRectangle(cornerRadius: 12)

    private var initials: String {
        contact.cardName.split(whereSeparator: \.isWhitespace).prefix(2)
            .compactMap(\.first).map(String.init).joined().uppercased()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .top, spacing: 10) {
                ProfilePortrait(thumbnail: contact.thumbnail, initials: initials, size: 44)
                VStack(alignment: .leading, spacing: 3) {
                    Text(contact.cardName)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                    if let company = contact.cardCompany {
                        Text(company).font(.callout).foregroundStyle(.secondary)
                    }
                    if let position = contact.position, !position.isEmpty {
                        Text(position).font(.callout).foregroundStyle(.secondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 6) {
                if let email = contact.emailURL {
                    Link(destination: email) {
                        Label(contact.email, systemImage: "envelope")
                    }
                    .foregroundStyle(MacStyle.contactLink)
                    .accessibilityLabel("Neue E-Mail an \(contact.email)")
                    .help("Neue E-Mail im Standard-Mailprogramm öffnen")
                } else if !contact.email.isEmpty {
                    Label(contact.email, systemImage: "envelope")
                        .accessibilityLabel("E-Mail: \(contact.email)")
                }
                if !contact.addressLines.isEmpty {
                    Label(contact.addressLines.joined(separator: "\n"), systemImage: "mappin")
                }
                if let website = contact.websiteURL {
                    Link(destination: website) {
                        Label(website.path.hasPrefix("/odoo/contacts/") ? "In Odoo öffnen" : (website.host ?? website.absoluteString),
                              systemImage: "arrow.up.right.square")
                    }
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .help(website.absoluteString)
                }
            }
            .labelStyle(.titleAndIcon)
            .font(.callout)
            .foregroundStyle(.secondary)

            if !contact.phones.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 8) {
                    ForEach(contact.phones, id: \.self) { phone in
                        HStack(spacing: 8) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text(phone.displayLabel).font(.caption).foregroundStyle(.secondary)
                                Text(phone.value).font(.callout).monospacedDigit()
                            }
                            Spacer(minLength: 4)
                            MacContactActions(contact: contact.callContact(phone), phoneLabel: phone.displayLabel)
                        }
                    }
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .topLeading)
        .background(.background, in: outline)
        .overlay {
            outline.strokeBorder(.quaternary)
                .allowsHitTesting(false)
        }
        .contextMenu {
            copyButton("Name kopieren", contact.cardName)
            if !contact.email.isEmpty {
                copyButton("E-Mail-Adresse kopieren", contact.email)
            }
            if !contact.addressLines.isEmpty {
                copyButton("Anschrift kopieren", contact.addressLines.joined(separator: "\n"))
            }
            ForEach(contact.phones, id: \.self) { phone in
                copyButton("\(phone.displayLabel) kopieren (\(phone.value))", phone.value)
            }
        }
    }

    private func copyButton(_ title: String, _ text: String) -> some View {
        Button(title) {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(text, forType: .string)
        }
    }
}
