import Foundation

@main
struct TeamDirectoryChecks {
    @MainActor
    static func main() async throws {
        let context = TeamContext(tenantID: "alpha", accountID: "owner", sessionID: UUID())
        let json = #"{"schema_version":1,"tenant_id":"alpha","tenant_name":"Alpha GmbH","revision":3,"self_user_id":"owner","members":[{"id":"anna","name":"Anna Müller","email":"anna@example.at","extension":"101","personal_device_count":2,"personal_devices":[]},{"id":"owner","name":"owner@example.at","email":"owner@example.at","extension":null,"personal_device_count":0,"personal_devices":[]}]}"#
        let snapshot = try JSONDecoder().decode(TeamSnapshot.self, from: Data(json.utf8)).validated(for: context)
        let enrichedJSON = json.replacingOccurrences(of: "\"extension\":\"101\"", with: "\"extension\":\"101\",\"position\":\"Vertrieb\",\"mobile_number\":\"+43 664 1234567\"")
        let enriched = try JSONDecoder().decode(TeamSnapshot.self, from: Data(enrichedJSON.utf8)).validated(for: context)
        precondition(enriched.members[0].position == "Vertrieb")
        precondition(enriched.members[0].mobileNumber == "+43 664 1234567")
        precondition(enriched.members[0].matches("Vertrieb 664"))
        precondition(enriched.members[0].callContact(tenantID: "alpha")?.role == "Vertrieb")
        precondition(snapshot.members[0].position == nil && snapshot.members[0].mobileNumber == nil)
        let anna = snapshot.members[0]
        precondition(anna.matches("MULLER"))
        precondition(anna.matches("  Anna 101 "))
        precondition(anna.matches("EXAMPLE.AT"))
        precondition(anna.matches(" "))
        precondition(!anna.matches("Anna 999"))
        precondition(anna.callContact(tenantID: "alpha")?.number == "101")
        precondition(anna.callContact(tenantID: "alpha")?.id != anna.callContact(tenantID: "beta")?.id)
        precondition(snapshot.members[1].callContact(tenantID: "alpha") == nil)
        precondition(snapshot.resolvedContact(number: "101")?.name == "Anna Müller")
        precondition(snapshot.resolvedContact(number: "1") == nil)
        precondition(snapshot.resolvedContact(number: "+43101") == nil)
        precondition(snapshot.members.count == 2) // Two personal devices are never two extra people.
        for malformed in [
            json.replacingOccurrences(of: "\"alpha\"", with: "\"beta\""),
            json.replacingOccurrences(of: "\"self_user_id\":\"owner\"", with: "\"self_user_id\":\"other\""),
            json.replacingOccurrences(of: "\"schema_version\":1", with: "\"schema_version\":2"),
            json.replacingOccurrences(of: "\"extension\":\"101\"", with: "\"extension\":\"sip:secret@host\""),
            json.replacingOccurrences(of: "\"extension\":\"101\"", with: "\"extension\":\"0101\""),
            json.replacingOccurrences(of: "\"id\":\"anna\"", with: "\"id\":\"owner\""),
            json.replacingOccurrences(of: "\"personal_devices\":[]", with: "\"personal_devices\":[{\"id\":\"private\",\"name\":\"Mac\"}]")
        ] {
            do {
                _ = try JSONDecoder().decode(TeamSnapshot.self, from: Data(malformed.utf8)).validated(for: context)
                preconditionFailure("Unsafe response accepted")
            } catch { }
        }
        let directory = TeamDirectory()
        directory.setContext(context)
        await directory.refresh { snapshot }
        precondition(directory.members(matching: "101").map(\.id) == ["anna"])
        precondition(!directory.isLoading && directory.errorMessage == nil)

        let david = TeamMember(id: "d", name: "Dávid Berger", email: "d@example.at", number: "510", personalDeviceCount: 1, personalDevices: [])
        let selfMember = TeamMember(id: "owner", name: "David Owner", email: "o@example.at", number: "511", personalDeviceCount: 1, personalDevices: [])
        let noNumber = TeamMember(id: "n", name: "David Other", email: "n@example.at", number: nil, personalDeviceCount: 0, personalDevices: [])
        let team = TeamSnapshot(schemaVersion: 1, tenantID: "alpha", tenantName: "Alpha", revision: 4, selfUserID: "owner",
                                members: [selfMember, noNumber, david, anna])
        await directory.refresh { team }
        for query in ["dav", "DÁV", "51", "berg 510", "  David  "] {
            precondition(directory.transferMembers(matching: query, tenantID: "alpha") == [david])
        }
        precondition(directory.transferMembers(matching: "dav", tenantID: "beta").isEmpty)
        precondition(directory.transferMembers(matching: "", tenantID: "alpha").isEmpty)
        let available = directory.transferMembers(matching: "  ", tenantID: "alpha", showOnEmpty: true)
        precondition(available.map(\.id) == [anna.id, david.id])
        precondition(directory.transferMembers(matching: "", tenantID: nil, showOnEmpty: true).isEmpty)
        precondition(directory.transferMembers(matching: "", tenantID: "beta", showOnEmpty: true).isEmpty)
        precondition(directory.transferMembers(matching: "Dav", tenantID: "alpha", showOnEmpty: true) == [david])
        precondition(directory.transferMembers(matching: "999", tenantID: "alpha", showOnEmpty: true).isEmpty)
        print("PASS: transfer picker lists only other team extensions, filters dav, and protects active company")
        let selected = david.callContact(tenantID: "alpha")!
        precondition(directory.transferMember(for: selected, tenantID: "alpha") == david)
        precondition(directory.transferMember(for: selected, tenantID: "beta") == nil)
        precondition(directory.transferMember(for: selfMember.callContact(tenantID: "alpha")!, tenantID: "alpha") == nil)
        let stale = Contact(id: selected.id, name: selected.name, role: selected.role, number: "512")
        precondition(directory.transferMember(for: stale, tenantID: "alpha") == nil)
        let replacement = TeamMember(id: "new", name: "Anna David", email: "other@example.invalid",
                                     number: "510", personalDeviceCount: 0, personalDevices: [])
        let similar = TeamMember(id: "similar", name: "David Mayer", email: "similar@example.invalid",
                                 number: "5100", personalDeviceCount: 0, personalDevices: [])
        let updated = TeamSnapshot(schemaVersion: 1, tenantID: "alpha", tenantName: "Alpha", revision: 5,
                                   selfUserID: "owner", members: [selfMember, replacement, similar])
        await directory.refresh { updated }
        precondition(directory.transferMembers(matching: "dav", tenantID: "alpha") == [similar, replacement])
        precondition(directory.transferMembers(matching: "510", tenantID: "alpha") == [replacement, similar])
        precondition(directory.transferMember(for: selected, tenantID: "alpha") == nil,
                     "Reassigning an extension must invalidate the old selection")
        await directory.refresh { snapshot }
        precondition(directory.transferMember(for: selected, tenantID: "alpha") == nil)

        // A different tenant/login invalidates rows synchronously, including delayed old responses.
        var reply: CheckedContinuation<TeamSnapshot, Error>?
        let oldRequest = Task { @MainActor in
            await directory.refresh { try await withCheckedThrowingContinuation { reply = $0 } }
        }
        while reply == nil { await Task.yield() }
        directory.setContext(TeamContext(tenantID: "beta", accountID: "owner", sessionID: UUID()))
        precondition(directory.snapshot == nil && !directory.isLoading)
        reply?.resume(returning: snapshot)
        await oldRequest.value
        precondition(directory.snapshot == nil)

        directory.setContext(context)
        reply = nil
        let firstRefresh = Task { @MainActor in
            await directory.refresh { try await withCheckedThrowingContinuation { reply = $0 } }
        }
        while reply == nil { await Task.yield() }
        await directory.refresh { snapshot }
        reply?.resume(throwing: TeamDirectoryError.invalidResponse)
        await firstRefresh.value
        precondition(directory.snapshot == snapshot && directory.errorMessage == nil)

        await directory.refresh { throw TeamDirectoryError.invalidResponse }
        precondition(directory.snapshot == nil && directory.errorMessage != nil && !directory.isLoading)
        await directory.refresh { throw CancellationError() }
        precondition(!directory.isLoading)
        await directory.refresh { snapshot }
        var writes = 0
        await directory.saveName { writes += 1; throw TeamDirectoryError.invalidResponse }
        precondition(writes == 1 && directory.nameError != nil && !directory.isSavingName)
        directory.setContext(nil)
        precondition(directory.snapshot == nil && directory.nameError == nil)
        await directory.refresh { preconditionFailure("Signed-out request") }
        print("PASS: shared Team decoding/search, user-owned devices, extension calls, tenant/login isolation, response races, cancellation and name errors")
    }
}
