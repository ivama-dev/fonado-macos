import Foundation

@MainActor
final class FakeSIPCore: SIPCore {
    var onEvent: ((SIPEvent) -> Void)?
    var lastID: UUID?
    var invited: [String] = []
    var pulls: [UUID] = []
    var onPull: (() -> Void)?
    func invitePull(_ grant: CallPullGrant, account: SIPAccount, id: UUID) throws {
        onPull?()
        if throwOnInvite { throw PhoneError.message(grant.token) }
        precondition(grant.token == String(repeating: "a", count: 32))
        lastID = id; pulls.append(id)
    }
    var answered: [UUID] = []
    var ended: [UUID] = []
    var directTransfers: [(UUID, String)] = []
    var attendedTransfers: [(UUID, UUID)] = []
    func transfer(id: UUID, number: String) throws { directTransfers.append((id, number)) }
    func transfer(id: UUID, destinationID: UUID) throws { attendedTransfers.append((id, destinationID)) }
    var tones: [String] = []
    var holds: [Bool] = []
    var muted = false
    var systemAudio = false
    var audioActivations: [Bool] = []
    func setSystemCallAudio(_ enabled: Bool) { systemAudio = enabled }
    func systemAudioActivated(_ active: Bool) { audioActivations.append(active) }
    var throwOnInvite = false
    var throwOnAnswer = false
    var throwOnHold = false
    var throwOnRegister = false
    var silentRegister = false
    var receivedTURNPassword = ""
    func setSIPTracing(_ enabled: Bool) {}
    func register(account: SIPAccount, password: String, turnPassword: String) throws {
        if throwOnRegister { throw PhoneError.message("Local registration failure") }
        receivedTURNPassword = turnPassword
        if !silentRegister { onEvent?(.registration(.registering)) }
    }
    func unregister() throws { onEvent?(.registration(.offline)) }
    func invite(number: String, id: UUID) throws {
        lastID = id; invited.append(number)
        if throwOnInvite { throw PhoneError.message("Test failure") }
    }
    func answer(id: UUID) throws {
        if throwOnAnswer { throw PhoneError.message("Answer test failure") }
        answered.append(id)
    }
    func end(id: UUID) throws { ended.append(id) }
    func setMuted(_ value: Bool, id: UUID) throws { muted = value }
    func setHeld(_ held: Bool, id: UUID) throws {
        if throwOnHold { throw PhoneError.message("Hold test failure") }
        holds.append(held)
    }
    func sendDTMF(_ digit: String, id: UUID) throws { tones.append(digit) }
    func selectAudioDevice(id: String) throws {}
    func refreshAudioDevices() {}
    func setNetworkAvailable(_ available: Bool) {}
    func refreshRegistration() {}
    func emit(_ id: UUID, _ state: SIPCallState) {
        onEvent?(.call(SIPCallEvent(id: id, number: "500", displayName: "Test", state: state)))
    }
}

@MainActor
final class FakeAudio: CallAudio {
    var permitted = true
    var waitForPermission = false
    var continuation: CheckedContinuation<Bool, Never>?
    var managed = false
    var releasedWhileManaged: [Bool] = []
    func setSystemManaged(_ enabled: Bool) { managed = enabled }
    var prepared = 0
    var released = 0
    func requestPermission() async -> Bool {
        if waitForPermission { return await withCheckedContinuation { continuation = $0 } }
        return permitted
    }
    func prepare() throws { prepared += 1 }
    func release() { released += 1; releasedWhileManaged.append(managed) }
}

@MainActor
final class FakeOutgoingReporter: OutgoingCallReporting {
    var requests: [UUID] = []
    var connections: [UUID] = []
    var ends: [UUID] = []
    var failure: (() -> Void)?
    func startOutgoing(id: UUID, contact: Contact, failed: @escaping () -> Void) { requests.append(id); failure = failed }
    func outgoingConnected(id: UUID) { connections.append(id) }
    func endOutgoing(id: UUID, failed: Bool) { ends.append(id) }
}

@MainActor
final class FakeSystemControls: SystemCallControlling {
    var ended: [UUID] = []
    var held: [(UUID, Bool)] = []
    var tones: [(UUID, String)] = []
    var muted: [(UUID, Bool)] = []
    func requestEnd(id: UUID) { ended.append(id) }
    func requestHold(id: UUID, held: Bool) { self.held.append((id, held)) }
    func requestTones(id: UUID, digits: String) { tones.append((id, digits)) }
    func requestMute(id: UUID, muted: Bool) { self.muted.append((id, muted)) }
}

@main
struct CallFlowChecks {
    @MainActor
    static func settle() async { for _ in 0..<12 { await Task.yield() } }
    @MainActor
    static func checkCallPull() async throws {
        let secret = String(repeating: "a", count: 32)
        func grant(_ token: String, peer: String? = "531", ttl: Int = 15) throws -> CallPullGrant {
            let body: [String: Any] = ["pull_token": token, "peer_number": peer ?? NSNull() as Any, "expires_in": ttl]
            return try JSONDecoder().decode(CallPullGrant.self, from: JSONSerialization.data(withJSONObject: body))
        }
        let good = try grant(secret)
        let hidden = try grant(secret, peer: nil)
        precondition(good.isValid(since: .now) && !good.isValid(since: .now.advanced(by: .seconds(-16))))
        let core = FakeSIPCore(), audio = FakeAudio(), diagnostics = Diagnostics()
        let manager = CallManager(core: core, audio: audio, diagnostics: diagnostics)
        manager.resolveConnectedExtension = { Contact(id: $0, name: "Team", role: "", number: $0) }
        var account = SIPAccount()
        account.server = "pbx.example.test"; account.domain = account.server
        account.username = "test"; account.mediaEncryption = .srtp
        manager.pullCall(account: account) { preconditionFailure("Unregistered") }
        core.onEvent?(.registration(.registered))
        var insecure = account; insecure.transport = .udp
        manager.pullCall(account: insecure) { preconditionFailure("Plain SIP") }
        insecure = account; insecure.mediaEncryption = .none
        manager.pullCall(account: insecure) { preconditionFailure("Plain RTP") }
        audio.permitted = false
        manager.pullCall(account: account) { preconditionFailure("Missing microphone permission") }
        await settle()
        precondition(!manager.busy && manager.notice?.contains("Mikrofon") == true)
        audio.permitted = true
        for bad in try [grant(secret.uppercased()), grant(secret + "\r\nX-Test: injected"),
                        grant(""), grant(secret, ttl: 16), grant(secret, ttl: 0), grant(secret, peer: "*89")] {
            manager.pullCall(account: account) { bad }
            await settle()
            precondition(!manager.busy && manager.notice != nil && core.pulls.isEmpty && audio.prepared == 0)
        }
        manager.pullCall(account: account) { throw CallPullError.unavailable }
        await settle()
        precondition(!manager.busy && manager.notice?.contains("nicht mehr") == true && core.pulls.isEmpty)
        var waiting: CheckedContinuation<CallPullGrant, Never>?
        manager.pullCall(account: account) { await withCheckedContinuation { waiting = $0 } }
        await settle()
        precondition(manager.busy && manager.preparingPull)
        manager.cancelCallPull()
        waiting!.resume(returning: good)
        await settle()
        precondition(!manager.busy && core.pulls.isEmpty)
        manager.pullCall(account: account) { await withCheckedContinuation { waiting = $0 } }
        await settle()
        let incoming = UUID()
        core.emit(incoming, .incoming)
        waiting!.resume(returning: good)
        await settle()
        precondition(manager.call?.id == incoming && !manager.preparingPull && core.pulls.isEmpty)
        core.emit(incoming, .ended)
        let originalRecents = manager.recents.count, releases = audio.released
        manager.pullCall(account: account) { core.onEvent?(.registration(.offline)); return good }
        await settle()
        precondition(!manager.busy && core.pulls.isEmpty)
        core.onEvent?(.registration(.registered))
        core.throwOnInvite = true
        manager.pullCall(account: account) { good }
        await settle()
        precondition(!manager.busy && !manager.notice!.contains(secret) && audio.released == releases + 1)
        core.throwOnInvite = false
        core.onPull = { precondition(audio.prepared == 2) }
        manager.pullCall(account: account) { good }
        manager.pullCall(account: account) { preconditionFailure("Double click") }
        manager.dial("555")
        await settle()
        core.onPull = nil
        let first = manager.call!.id
        precondition(core.pulls == [first] && core.invited.isEmpty && manager.call?.displayedContact.name == "Team")
        core.onEvent?(.call(SIPCallEvent(id: first, number: "*89", displayName: "*89", state: .active)))
        precondition(manager.call?.displayedContact.number == "531" && !manager.preparingPull)
        manager.pullCall(account: account) { preconditionFailure("Already in a call") }
        manager.toggleMute(); precondition(core.muted)
        manager.end(); precondition(core.ended == [first])
        core.emit(first, .ended)
        precondition(!manager.busy && audio.released == releases + 2)
        manager.pullCall(account: account) { hidden }
        await settle()
        let second = manager.call!.id
        core.emit(second, .active)
        core.onEvent?(.connectedLine(second, .number("123")))
        precondition(manager.call?.displayedContact.name == "Anonym")
        core.emit(second, .ended)
        manager.pullCall(account: account) { good }
        await settle()
        core.emit(manager.call!.id, .failed(403))
        precondition(!manager.busy && manager.notice?.contains("SIP 403") == true && audio.released == releases + 4)
        precondition(manager.recents.count == originalRecents && diagnostics.entries.allSatisfy {
            !$0.message.contains(secret) && !$0.message.contains("*89")
        })
        let trace = "channel sent\r\nINVITE sip:102@pbx SIP/2.0\r\nx-FonAdo-PulL: " + secret + "\r\n\r\n"
        precondition(SIPTracePacket.sanitized(trace) == nil)
        precondition(SIPTracePacket.sanitized("channel sent\r\nINVITE sip:*89@pbx SIP/2.0\r\n\r\n") == nil)
        print("PASS: call pull authorization, expiry, TLS/SRTP, audio, cancellation, privacy and no ordinary dial fallback")
    }

    @MainActor
    static func checkConnectedLine() async {
        let header = #""Untrusted name" <sip:530@192.0.2.1:5061>"#
        let update = SIPConnectedLine.parse(header)!
        precondition(update == .number("530"))
        precondition(SIPConnectedLine.parse("<sips:+4322222222@pbx.example.test;user=phone>") == .number("+4322222222"))
        precondition(SIPConnectedLine.parse(header, privacy: "none") == update)
        precondition(SIPConnectedLine.parse(header, privacy: "id;critical") == .hidden)
        precondition(SIPConnectedLine.parse(header, mask: 8) == .hidden)
        precondition(SIPConnectedLine.parse("<sip:anonymous@anonymous.invalid>") == .hidden)
        precondition(SIPConnectedLine.parse("<sip:anonymous@192.0.2.1>") == .hidden)
        precondition(SIPConnectedLine.parse("<sip:530@anonymous.invalid>") == .hidden)
        precondition(SIPConnectedLine.parse(#""Private" <sip:530@pbx.example.test>"#) == .hidden)
        for malformed in ["", "530", "sip:ext530@pbx", "<sip:530@pbx>,<sip:540@pbx>",
                          "<sip:530@pbx>\r\nPrivacy: none", "<sip:530:pw@pbx>", "sip:530@pbx?to=evil"] {
            precondition(SIPConnectedLine.parse(malformed) == nil)
        }
        let core = FakeSIPCore()
        let manager = CallManager(core: core, audio: FakeAudio(), diagnostics: Diagnostics())
        var resolved: [String] = []
        manager.resolveConnectedExtension = { number in
            resolved.append(number)
            return Contact(id: number, name: "Team member", role: "Team", number: number)
        }
        core.onEvent?(.registration(.registered))
        manager.start(Contact(id: "source", name: "Original", role: "Team", number: "510"))
        await settle()
        let id = manager.call!.id
        core.onEvent?(.connectedLine(id, update))
        core.emit(id, .active)
        core.onEvent?(.connectedLine(UUID(), update))
        core.onEvent?(.connectedLine(id, .number("510")))
        precondition(manager.call?.displayedContact.name == "Original" && resolved.isEmpty)
        core.emit(id, .remoteHeld)
        core.onEvent?(.connectedLine(id, update))
        precondition(manager.call?.isRemoteHeld == true && manager.call?.displayedContact.name == "Team member")
        core.emit(id, .active)
        core.onEvent?(.connectedLine(id, update))
        precondition(resolved == ["530"] && manager.call?.displayedContact.number == "530")
        precondition(manager.call?.original.number == "510" && manager.call?.original.name == "Original")
        manager.beginConsultation("540")
        core.emit(id, .held)
        let second = manager.consultation!.id
        core.emit(second, .active)
        core.onEvent?(.connectedLine(second, .number("560")))
        core.onEvent?(.connectedLine(id, .number("570")))
        precondition(manager.controlledCall?.displayedContact.number == "540" && manager.call?.displayedContact.number == "530")
        manager.returnToOriginal()
        core.emit(second, .ended)
        core.emit(id, .active)
        core.onEvent?(.connectedLine(id, .number("+4322222222")))
        precondition(manager.call?.displayedContact.name == "+4322222222")
        core.onEvent?(.connectedLine(id, .hidden))
        core.onEvent?(.connectedLine(id, update))
        precondition(manager.call?.displayedContact.name == "Anonym" && resolved == ["530"])
        core.emit(id, .ended)
        precondition(manager.recents.first?.contact.name == "Original" && manager.recents.first?.contact.number == "510")

        // Re-INVITEs retain the dialog's original From. Only the new asserted
        // identity may change the live display, even on an ordinary host IP.
        let leg = UUID()
        func originalFrom(_ state: SIPCallState) {
            core.onEvent?(.call(SIPCallEvent(id: leg, number: "100", displayName: "Original", state: state)))
        }
        originalFrom(.incoming)
        originalFrom(.active)
        core.onEvent?(.connectedLine(leg, SIPConnectedLine.parse("<sip:102@127.0.0.1>")!))
        originalFrom(.active)
        precondition(manager.call?.displayedContact.number == "102" && manager.call?.displayedContact.name == "Team member")
        let hidden = SIPConnectedLine.parse("<sip:anonymous@127.0.0.1>")
        precondition(hidden == .hidden)
        core.onEvent?(.connectedLine(leg, hidden!))
        originalFrom(.active)
        precondition(manager.call?.displayedContact.name == "Anonym" && resolved == ["530", "102"])
        core.emit(leg, .ended)
        precondition(manager.recents.first?.contact.number == "100")
        resolved.removeAll()

        let incoming = UUID()
        manager.resolveContact = { _ in preconditionFailure("Never resolve a withheld number") }
        core.onEvent?(.call(SIPCallEvent(id: incoming, number: "anonymous", displayName: "Anonym", state: .incoming)))
        core.emit(incoming, .active)
        core.onEvent?(.connectedLine(incoming, update))
        await settle()
        precondition(manager.call?.displayedContact.name == "Anonym" && resolved.isEmpty)
        core.emit(incoming, .ended)
        print("PASS: live connected line only, restricted identities, exact team match, separate consultation and original history")
    }

    @MainActor
    static func checkCallFailureMessages() async {
        for (code, message) in [(486, "Der Anschluss ist besetzt."), (600, "Der Anschluss ist besetzt."),
                                (603, "Der Anruf wurde abgewiesen."), (403, "Anruf fehlgeschlagen (SIP 403).")] {
            let core = FakeSIPCore()
            let manager = CallManager(core: core, audio: FakeAudio(), diagnostics: Diagnostics())
            core.onEvent?(.registration(.registered))
            manager.dial("510")
            await settle()
            core.emit(manager.call!.id, .failed(code))
            precondition(!manager.busy && manager.notice == message)

            let caller = UUID()
            core.emit(caller, .incoming)
            core.emit(caller, .active)
            manager.beginConsultation("510")
            core.emit(caller, .held)
            core.emit(manager.consultation!.id, .failed(code))
            let reason = code == 403 ? "Rückfrage fehlgeschlagen (SIP 403)." : message
            precondition(manager.notice == reason + " Das ursprüngliche Gespräch wird fortgesetzt.")
            precondition(manager.consultation == nil && manager.call?.id == caller && core.holds == [true, false])
            core.emit(caller, .active)
            core.emit(caller, .ended)
        }
        print("PASS: busy, declined and neutral SIP failure messages for calls and consultations, including return to original")
    }

    @MainActor
    static func checkTransferRecovery() async {
        for result in ["failure", "timeout", "timeout-with-consult", "late-success"] {
            let core = FakeSIPCore()
            let manager = CallManager(core: core, audio: FakeAudio(), diagnostics: Diagnostics(),
                                      transferDeadline: result == "failure" ? .seconds(25) : .zero)
            let caller = UUID()
            core.emit(caller, .incoming)
            core.emit(caller, .active)
            manager.beginConsultation("dav 42")
            manager.transferDirect("dav 42")
            precondition(core.holds.isEmpty && core.directTransfers.isEmpty && core.invited.isEmpty)
            manager.beginConsultation("510")
            core.emit(caller, .held)
            let destination = manager.consultation!.id
            core.emit(destination, .active)
            core.emit(destination, .remoteHeld)
            manager.completeConsultation()
            precondition(core.attendedTransfers.isEmpty)
            core.emit(destination, .active)
            manager.completeConsultation()
            precondition(core.attendedTransfers.first?.0 == caller && core.attendedTransfers.first?.1 == destination)
            if result != "timeout-with-consult" { core.emit(destination, .ended) }
            precondition(core.holds == [true] && manager.transferPending, "A pending transfer must not resume early")
            if result == "failure" {
                core.onEvent?(.transfer(caller, .failed(403)))
            } else {
                for _ in 0..<100 where manager.transferPending { try? await Task.sleep(for: .milliseconds(1)) }
                precondition(!manager.transferPending && !manager.canTransfer && !manager.canCompleteConsultation)
                manager.completeConsultation()
                if result == "timeout-with-consult" {
                    manager.returnToOriginal()
                    precondition(core.ended == [destination])
                    core.emit(destination, .ended)
                }
            }
            precondition(core.holds == [true, false] && !core.ended.contains(caller))
            core.emit(caller, .active)
            if result != "failure" {
                manager.transferDirect("511")
                precondition(core.directTransfers.isEmpty && core.attendedTransfers.count == 1, "Do not resend an unresolved REFER")
                core.onEvent?(.transfer(caller, result == "late-success" ? .succeeded : .failed(408)))
            }
            if result == "late-success" { precondition(core.ended == [caller]) }
            else { precondition(manager.canTransfer && !core.ended.contains(caller)) }
            core.emit(caller, .ended)
            precondition(!manager.busy)
        }
        print("PASS: incoming transfer recovery for failed REFER, lost or late confirmation, closed/open consultation and invalid queries")
    }

    @MainActor
    static func checkTransfers() async {
        let core = FakeSIPCore(), audio = FakeAudio()
        let manager = CallManager(core: core, audio: audio, diagnostics: Diagnostics())
        core.onEvent?(.registration(.registered))
        manager.dial("500"); await settle()
        let first = manager.call!.id
        core.emit(first, .active)
        manager.beginConsultation("510")
        precondition(manager.consultation == nil && manager.consultationPending)
        precondition(core.invited == ["500"], "Consultation must wait for confirmed hold")
        manager.beginConsultation("520")
        core.emit(first, .held)
        let second = manager.consultation!.id
        precondition(core.invited == ["500", "510"])
        manager.completeConsultation()
        precondition(core.attendedTransfers.isEmpty, "Cannot connect a ringing consultation")
        core.emit(second, .active)
        manager.completeConsultation(); manager.completeConsultation()
        precondition(core.attendedTransfers.count == 1 && manager.transferPending)
        core.onEvent?(.transfer(first, .failed(403)))
        precondition(!manager.transferPending && manager.call != nil && manager.consultation != nil)
        manager.returnToOriginal()
        core.emit(second, .active)
        precondition(manager.consultation?.phase == .ending, "Late media must not undo hangup")
        core.emit(second, .ended)
        precondition(manager.consultation == nil && core.holds.last == false && audio.released == 0)
        core.emit(first, .active)
        manager.transferDirect("bad uri")
        precondition(core.directTransfers.isEmpty)
        manager.transferDirect("520"); manager.transferDirect("530")
        precondition(core.directTransfers.count == 1 && core.ended == [second])
        core.onEvent?(.transfer(UUID(), .succeeded))
        precondition(manager.call?.phase == .active)
        core.onEvent?(.transfer(first, .succeeded))
        precondition(manager.call?.phase == .ending && core.ended.last == first)
        core.emit(first, .ended)
        precondition(manager.call == nil && !manager.transferPending && audio.released == 1)

        manager.dial("500"); await settle()
        let original = manager.call!.id
        core.emit(original, .active)
        precondition(!manager.canTransfer(from: first) && manager.canTransfer(from: original),
                     "A transfer sheet belongs to the call it was opened for")
        manager.beginConsultation("510"); core.emit(original, .held)
        let consultation = manager.consultation!.id
        core.emit(original, .ended)
        precondition(manager.busy && core.ended.contains(consultation), "No orphaned second call")
        core.emit(consultation, .ended)
        precondition(!manager.busy && manager.consultation == nil)

        manager.dial("500"); await settle()
        let transferSource = manager.call!.id
        core.emit(transferSource, .active)
        manager.beginConsultation("510")
        manager.returnToOriginal()
        core.emit(transferSource, .held)
        precondition(manager.consultation == nil && core.holds.last == false)
        core.emit(transferSource, .active)
        manager.beginConsultation("510"); core.emit(transferSource, .held)
        let destination = manager.consultation!.id
        core.emit(destination, .active); manager.completeConsultation()
        core.onEvent?(.transfer(transferSource, .succeeded))
        precondition(core.ended.contains(destination) && core.ended.contains(transferSource))
        core.emit(destination, .ended); core.emit(transferSource, .ended)
        precondition(!manager.busy)

        let incoming = UUID()
        manager.resolveContact = { number in Contact(id: "local", name: "Lokaler Kontakt", role: "Mobil", number: number) }
        core.emit(incoming, .incoming); await settle()
        precondition(manager.call?.original.name == "Lokaler Kontakt")
        core.emit(incoming, .ended)
        precondition(manager.recents.first?.contact.name == "Lokaler Kontakt")
        print("PASS: consultation hold gate, answer gate, transfer failure/success, duplicate/stale events, return, orphan cleanup and caller name")
    }
    @MainActor
    static func checkNativeControls() async {
        let core = FakeSIPCore(), audio = FakeAudio(), reporter = FakeOutgoingReporter(), controls = FakeSystemControls()
        let manager = CallManager(core: core, audio: audio, diagnostics: Diagnostics())
        manager.outgoingReporter = reporter; manager.systemControls = controls
        core.onEvent?(.registration(.registered))
        manager.dial("101"); await settle()
        let id = reporter.requests[0]
        precondition(core.invited.isEmpty, "Normal app dialing must wait for native authorization")
        precondition(manager.beginSystemOutgoing(id: id))
        core.emit(id, .active)
        manager.toggleMute(); manager.toggleHold(); manager.sendTone("5")
        precondition(!core.muted && core.holds.isEmpty && core.tones.isEmpty)
        precondition(controls.muted[0].0 == id && controls.held[0].0 == id && controls.tones[0].0 == id)
        core.throwOnHold = true
        var failedHold: [Bool] = []
        manager.setSystemHeld(id: id, held: true) { failedHold.append($0) }
        precondition(failedHold == [false] && !manager.call!.holdPending && core.holds.isEmpty)
        core.throwOnHold = false
        var results: [Bool] = []
        manager.setSystemHeld(id: UUID(), held: true) { results.append($0) }
        precondition(results == [false] && core.holds.isEmpty)
        results = []
        manager.setSystemHeld(id: id, held: true) { results.append($0) }
        precondition(results.isEmpty && manager.call!.holdPending && core.holds == [true])
        precondition(!manager.sendSystemTones(id: id, digits: "2"))
        var duplicate: [Bool] = []
        manager.setSystemHeld(id: id, held: true) { duplicate.append($0) }
        precondition(duplicate == [false] && core.holds == [true])
        core.emit(id, .held); core.emit(id, .held)
        precondition(results == [true] && manager.call!.isHeld)
        precondition(!manager.sendSystemTones(id: id, digits: "3"))
        manager.setSystemHeld(id: id, held: false) { results.append($0) }
        precondition(results == [true] && core.holds == [true, false])
        core.emit(id, .active)
        precondition(results == [true, true] && !manager.call!.isHeld)
        for digits in ["", "1x", "1,2", String(repeating: "1", count: 33)] {
            precondition(!manager.sendSystemTones(id: id, digits: digits))
        }
        precondition(!manager.sendSystemTones(id: UUID(), digits: "4"))
        precondition(manager.sendSystemTones(id: id, digits: "12*#") && core.tones == ["1", "2", "*", "#"])
        manager.setSystemHeld(id: id, held: true) { results.append($0) }
        manager.cancelSystemHold(id: id)
        precondition(results == [true, true, false])
        core.emit(id, .held)
        precondition(results.count == 3, "Late SIP confirmation must not fulfill an expired action")
        manager.setSystemHeld(id: id, held: false) { results.append($0) }
        manager.end()
        precondition(controls.ended == [id] && core.ended.isEmpty)
        precondition(manager.endSystemOutgoing(id: id))
        core.emit(id, .ended)
        precondition(results == [true, true, false, false] && !manager.busy)
        precondition(!manager.sendSystemTones(id: id, digits: "5"))
        print("PASS: in-app native dialing, shared controls, hold acknowledgement, duplicate/stale actions, cancellation, end during hold and validated DTMF")
    }

    @MainActor
    static func checkNativeOutgoing() async {
        let contact = Contact(id: "101", name: "Test", role: "", number: "101")
        do {
            let core = FakeSIPCore(), audio = FakeAudio(), reporter = FakeOutgoingReporter()
            let manager = CallManager(core: core, audio: audio, diagnostics: Diagnostics())
            manager.outgoingReporter = reporter
            core.onEvent?(.registration(.registered))
            var results: [Bool] = []
            manager.startSystemCall(contact) { results.append($0) }; await settle()
            let id = reporter.requests[0]
            precondition(manager.busy && core.invited.isEmpty && audio.managed && core.systemAudio)
            manager.dial("102"); await settle()
            precondition(core.invited.isEmpty, "No competing call before OS authorizes start")
            precondition(manager.beginSystemOutgoing(id: id))
            precondition(!manager.beginSystemOutgoing(id: id), "Duplicate Start cannot invite twice")
            precondition(results == [true] && core.invited == ["101"])
            core.emit(id, .active); core.emit(id, .active)
            precondition(reporter.connections == [id])
            precondition(manager.endSystemOutgoing(id: id))
            precondition(audio.managed && manager.call != nil, "Audio remains system-owned until SDK ends")
            core.emit(id, .ended)
            precondition(reporter.ends == [id] && !manager.busy && !audio.managed && !core.systemAudio)
            precondition(results == [true], "Start completion runs once")
        }
        do {
            let core = FakeSIPCore(), audio = FakeAudio(), reporter = FakeOutgoingReporter()
            let manager = CallManager(core: core, audio: audio, diagnostics: Diagnostics())
            manager.outgoingReporter = reporter; core.onEvent?(.registration(.registered))
            var results: [Bool] = []
            manager.startSystemCall(contact) { results.append($0) }; await settle()
            let id = reporter.requests[0]
            manager.end()
            precondition(results == [false] && !manager.busy && !audio.managed)
            precondition(!manager.beginSystemOutgoing(id: id) && core.invited.isEmpty, "Cancelled native start stays cancelled")
            reporter.failure?()
            precondition(results == [false], "Late OS failure cannot complete twice")
        }
        for failInvite in [false, true] {
            let core = FakeSIPCore(), audio = FakeAudio(), reporter = FakeOutgoingReporter()
            let manager = CallManager(core: core, audio: audio, diagnostics: Diagnostics())
            manager.outgoingReporter = reporter; core.onEvent?(.registration(.registered))
            var results: [Bool] = []
            manager.startSystemCall(contact) { results.append($0) }; await settle()
            if failInvite { core.throwOnInvite = true; precondition(!manager.beginSystemOutgoing(id: reporter.requests[0])) }
            else { reporter.failure?() }
            precondition(results == [false] && !manager.busy && !audio.managed)
        }
        print("PASS: native outgoing authorization, duplicate/stale actions, early cancel, request/invite failure, audio ownership and one-shot completion")
    }
    @MainActor
    static func main() async throws {
        do {
            let directory = FileManager.default.temporaryDirectory.appendingPathComponent("Fonado-history-isolation-" + UUID().uuidString, isDirectory: true)
            defer { try? FileManager.default.removeItem(at: directory) }
            let store = CallHistoryStore(url: directory.appendingPathComponent("call-history.json"))
            let legacy = RecentCall(contact: Contact(id: "legacy", name: "Legacy local call", role: "", number: "500"),
                                    date: Date(), detail: "Ausgehend", missed: false)
            try store.save([legacy])
            let original = try Data(contentsOf: store.url)
            let manager = CallManager(core: FakeSIPCore(), audio: FakeAudio(), diagnostics: Diagnostics(), history: store)
            precondition(manager.recents.map(\.id) == [legacy.id], "Fixture must load the legacy local history")
            manager.setCloudHistoryContext(false)
            precondition(manager.recents.isEmpty, "Account history reset must hide unscoped local history without an active cloud context")
            manager.setCloudHistoryContext(false)
            precondition(manager.recents.isEmpty, "Repeated empty-context resets must stay empty")
            let afterReset = try Data(contentsOf: store.url)
            precondition(afterReset == original, "Account history reset must preserve the legacy history file")
            manager.setCloudHistoryContext(true)
            manager.applyCloudHistory([legacy], status: "Fixture account")
            manager.setCloudHistoryContext(false)
            precondition(manager.recents.isEmpty && manager.historyStatus.isEmpty, "Leaving an account history context must clear its visible rows")
            let afterContextChanges = try Data(contentsOf: store.url)
            precondition(afterContextChanges == original, "Account history changes must not overwrite the legacy history file")
        }
        do {
            let core = FakeSIPCore(), manager = CallManager(core: core, audio: FakeAudio(), diagnostics: Diagnostics())
            var account = SIPAccount(); account.server = "127.0.0.1"; account.domain = "127.0.0.1"; account.username = "fixture"
            core.silentRegister = true
            core.onEvent?(.registration(.registered))
            try manager.restoreIncomingConnection(account: account, password: "fixture", turnPassword: "")
            precondition(manager.registration == .registering, "Push readiness must not inherit a previous registration before the SDK callback")
            core.onEvent?(.registration(.registered))
            precondition(manager.registration == .registered)
            core.throwOnRegister = true
            do { try manager.restoreIncomingConnection(account: account, password: "fixture", turnPassword: ""); preconditionFailure("Expected local failure") } catch {}
            precondition(manager.registration == .failed(0), "Failed push restore must not announce ready")
        }
        await checkNativeOutgoing()
        await checkNativeControls()
        await checkTransfers()
        await checkTransferRecovery()
        await checkCallFailureMessages()
        await checkConnectedLine()
        try await checkCallPull()
        checkForegroundRegistrationRecovery()
        await checkSystemIncomingIntegration()
        let core = FakeSIPCore(), audio = FakeAudio()
        let manager = CallManager(core: core, audio: audio, diagnostics: Diagnostics())
        let person = Contact(id: "500", name: "Test", role: "", number: "500")
        manager.start(person)
        await settle()
        precondition(core.invited.isEmpty, "Unregistered calls must not reach the engine")
        core.onEvent?(.registration(.registered))
        audio.permitted = false
        manager.start(person); await settle()
        precondition(core.invited.isEmpty && manager.call == nil, "Microphone refusal must prevent outgoing calls")
        audio.permitted = true
        manager.dial("+43 (123) 45"); await settle()
        let first = manager.call!.id
        precondition(core.invited == ["+4312345"] && manager.call?.phase == .connecting)
        manager.sendTone("1")
        precondition(core.tones.isEmpty, "No DTMF before answer")
        core.emit(UUID(), .active)
        precondition(manager.call?.phase == .connecting, "Stale call events cannot connect current call")
        core.emit(first, .ringing)
        precondition(manager.call?.phase == .ringing)
        core.emit(first, .active)
        manager.toggleMute()
        precondition(core.muted && manager.call!.isMuted)
        manager.toggleHold(); manager.toggleHold()
        precondition(core.holds == [true] && !manager.call!.isHeld, "Hold must await SDK acknowledgement and coalesce taps")
        core.emit(first, .held)
        manager.sendTone("5")
        precondition(core.tones.isEmpty, "Held call cannot send DTMF")
        manager.toggleHold()
        precondition(core.holds == [true, false])
        core.emit(first, .active)
        manager.sendTone("#"); manager.sendTone("x"); manager.sendTone("12")
        precondition(core.tones == ["#"])
        manager.end(); manager.end()
        precondition(core.ended == [first] && manager.call?.phase == .ending)
        core.emit(first, .active)
        precondition(manager.call?.phase == .ending, "Late connection event cannot undo hangup")
        core.emit(first, .ended); core.emit(first, .ended)
        precondition(manager.call == nil && manager.recents.count == 1 && audio.released == 1)

        precondition(manager.recents.first!.incoming == false && manager.recents.first!.duration != nil)
        let missed = UUID()
        core.emit(missed, .incoming); core.emit(missed, .ended)
        precondition(manager.recents.first!.missed && manager.recents.count == 2)
        let declined = UUID()
        core.emit(declined, .incoming); manager.end(); core.emit(declined, .ended)
        precondition(!manager.recents.first!.missed && manager.recents.first!.detail == "Abgelehnt")
        manager.doNotDisturb = true
        let rejected = UUID()
        core.emit(rejected, .incoming)
        precondition(core.ended.contains(rejected) && manager.call == nil)
        manager.doNotDisturb = false

        audio.waitForPermission = true
        let cancelled = UUID()
        core.emit(cancelled, .incoming); manager.answer(); await settle()
        precondition(audio.continuation != nil)
        core.emit(cancelled, .ended)
        audio.continuation?.resume(returning: true); audio.continuation = nil
        await settle()
        precondition(core.answered.isEmpty && manager.call == nil && !manager.preparingCall,
                     "CANCEL while permission is pending must never answer a dead call")
        audio.waitForPermission = false
        let incoming = UUID()
        core.emit(incoming, .incoming); manager.answer(); await settle()
        precondition(core.answered == [incoming] && manager.acceptingCall)
        manager.answer(); await settle()
        precondition(core.answered == [incoming], "Accept must not be submitted again while ICE is pending")
        core.emit(incoming, .incoming)
        precondition(!core.ended.contains(incoming), "Early media/repeated incoming notifications cannot decline the current call")
        core.emit(incoming, .active)
        precondition(!manager.acceptingCall)
        core.emit(incoming, .ended)
        let answerFailure = UUID()
        core.throwOnAnswer = true
        core.emit(answerFailure, .incoming); manager.answer(); await settle()
        precondition(!manager.acceptingCall && !manager.preparingCall && manager.notice == "Answer test failure")
        core.throwOnAnswer = false
        manager.answer(); await settle()
        precondition(manager.acceptingCall && core.answered.last == answerFailure)
        manager.end(); core.emit(answerFailure, .ended)
        precondition(!manager.acceptingCall)
        precondition(manager.recents.contains { $0.detail == "Eingehend" })

        audio.waitForPermission = true
        manager.start(person); await settle()
        let wins = UUID()
        core.emit(wins, .incoming)
        audio.continuation?.resume(returning: true); audio.continuation = nil
        await settle()
        precondition(manager.call?.id == wins && core.invited.count == 1,
                     "Incoming call takes precedence over outbound microphone request")
        core.emit(wins, .ended)
        audio.waitForPermission = false
        core.throwOnInvite = true
        manager.start(person); await settle()
        precondition(manager.call == nil && manager.recents.first!.detail == "Fehlgeschlagen")

        var account = SIPAccount()
        account.server = "pbx.example.com"; account.username = "500"
        _ = try account.validated()
        try manager.register(account: account, password: "test-sip-secret", turnPassword: "test-turn-secret")
        precondition(core.receivedTURNPassword == "test-turn-secret")
        precondition(!manager.diagnostics.registrationEntries.contains { $0.message.contains("test-turn-secret") })
        account.server = "https://pbx.example.com/path"
        do { _ = try account.validated(); preconditionFailure("Reject web URLs") } catch {}
        account.server = "pbx.example.com"; account.username = "500@domain"
        do { _ = try account.validated(); preconditionFailure("Reject injected identity domain") } catch {}
        for invalid in ["sip:500@evil.example", "1\r\nHeader: x", "+", "1+2", ""] {
            do { _ = try SIPAccount.normalizedNumber(invalid); preconditionFailure("Reject invalid dial string") } catch {}
        }
        precondition(MediaTrace.sanitized("ice: Recv TURN allocate success response: secret-address") == "TURN: Relay-Zuweisung vom Server bestätigt.")
        precondition(MediaTrace.sanitized("password=private-turn-secret") == nil)
        precondition(MediaTrace.sanitized("ice: Gathering timeout for checklist secret")?.contains("secret") == false)
        let log = Diagnostics()
        for index in 0..<305 { log.recordRegistration("Step \(index)") }
        precondition(log.registrationEntries.count == 300)
        precondition(log.registrationEntries.first?.message == "Step 5")
        precondition(log.registrationEntries.last?.message == "Step 304")
        core.onEvent?(.registrationTrace("Engine ready"))
        precondition(manager.diagnostics.registrationEntries.last?.message == "Engine ready")
        core.onEvent?(.registration(.failed(403)))
        precondition(manager.diagnostics.registrationEntries.last?.message.contains("403") == true)
        let outgoing = "channel [test]: message sent to [UDP://pbx.example.com:5060], size: [400] bytes\nREGISTER sip:user:secret@pbx.example.com SIP/2.0\r\nVia: SIP/2.0/UDP 192.0.2.1:5060\r\nCSeq: 2 REGISTER\r\nAuthorization: Digest username=hidden,\r\n response=supersecret\r\nProxy-Authorization: token-secret\r\nX-API-Key: api-secret\r\nContent-Length: 0\r\n\r\n"
        let packet = SIPTracePacket.sanitized(outgoing)!
        precondition(packet.direction == "GESENDET" && packet.text.contains("CSeq: 2 REGISTER"))
        for secret in ["secret", "hidden", "supersecret", "token-secret", "api-secret"] {
            precondition(!packet.text.contains(secret), "Credentials must be removed before storage")
        }
        let incomingDump = "channel [test]: received [200] new bytes from [UDP://pbx.example.com:5060]:\nSIP/2.0 401 Unauthorized\nWWW-Authenticate: Digest nonce=private-nonce\nCSeq: 1 REGISTER\nContent-Length: 0\n\n"
        let response = SIPTracePacket.sanitized(incomingDump)!
        precondition(response.direction == "EMPFANGEN" && response.text.contains("401 Unauthorized"))
        precondition(!response.text.contains("private-nonce"))
        let sdp = "channel [test]: message sent to [UDP://pbx.example.com:5060]\nINVITE sip:500@pbx.example.com SIP/2.0\nContent-Type: application/sdp\n\nv=0\nm=audio 7078 RTP/SAVP 0\na=rtpmap:0 PCMU/8000\na=crypto:1 AES_CM_128_HMAC_SHA1_80 inline:private-key\na=ice-pwd:private-ice\na=candidate:1 1 UDP 123 203.0.113.1 45000 typ relay ufrag private-ufrag\n"
        let mediaDump = SIPTracePacket.sanitized(sdp)!.text
        precondition(mediaDump.contains("PCMU/8000") && !mediaDump.contains("private-key") && !mediaDump.contains("private-ice"))
        precondition(mediaDump.contains("203.0.113.1 45000 typ relay") && !mediaDump.contains("private-ufrag"))
        let info = "channel [test]: message sent to [UDP://pbx.example.com:5060]\nINFO sip:500@pbx.example.com SIP/2.0\nContent-Type: application/dtmf-relay\n\nSignal=7\nDuration=160\n"
        precondition(!SIPTracePacket.sanitized(info)!.text.contains("Signal=7"))
        precondition(SIPTracePacket.sanitized("Authentication password=secret") == nil)
        precondition(SIPTracePacket.sanitized(String(repeating: "x", count: 65_537)) == nil)
        for _ in 0..<155 { log.recordSIP(packet) }
        precondition(log.sipPackets.count == 150)
        log.clearSIP(); precondition(log.sipPackets.isEmpty)
        print("PASS: SIP dump direction, folded authentication headers, URI passwords, SDP keys, DTMF bodies, size limit and retention")
        let toDelete = manager.recents[0].id
        manager.deleteRecents(ids: [toDelete])
        precondition(!manager.recents.contains { $0.id == toDelete })
        manager.deleteRecents(ids: Set(manager.recents.map(\.id)))
        precondition(manager.recents.isEmpty)
        print("PASS: registration and microphone gates, SDK-driven call state, stale events, hold acknowledgement, DTMF, mute, hangup races, history, DND, incoming cancellation, call collision and input validation")
    }

    @MainActor
    static func checkSystemIncomingIntegration() async {
        let core = FakeSIPCore(), audio = FakeAudio(), reporter = IntegrationReporter()
        let manager = CallManager(core: core, audio: audio, diagnostics: Diagnostics())
        let incoming = IncomingCallCoordinator(reporter: reporter)
        manager.attachIncomingCalls(incoming)
        incoming.canReceive = { manager.canReceiveSystemCall }
        let systemID = UUID(), sipID = UUID()
        let payload: [AnyHashable: Any] = ["fonado": ["version": 1, "type": "incoming_call", "event_id": "e1",
            "call_id": "dialog-1", "call_uuid": systemID.uuidString, "expires_at": Date().timeIntervalSince1970 + 60]]
        incoming.receivePush(payload) {}
        precondition(manager.busy && core.systemAudio && audio.managed)
        core.onEvent?(.registration(.registered))
        manager.dial("500"); await settle()
        precondition(core.invited.isEmpty, "Waiting system call blocks outgoing dial")
        var result: [Bool] = []
        incoming.answer(id: systemID) { result.append($0) }
        core.onEvent?(.call(SIPCallEvent(id: sipID, number: "500", displayName: "Test", state: .incoming, signalingID: "dialog-1")))
        await settle()
        precondition(core.answered == [sipID] && result == [true] && manager.call?.id == sipID)
        core.emit(sipID, .active)
        var holds: [Bool] = []
        manager.setSystemHeld(id: sipID, held: true) { holds.append($0) }
        precondition(holds == [false])
        manager.setSystemHeld(id: systemID, held: true) { holds.append($0) }
        core.emit(sipID, .held)
        manager.setSystemHeld(id: systemID, held: false) { holds.append($0) }
        core.emit(sipID, .active)
        precondition(holds == [false, true, true])
        precondition(manager.sendSystemTones(id: systemID, digits: "9"))
        precondition(!manager.sendSystemTones(id: sipID, digits: "9"))
        manager.systemAudioActivated(true)
        manager.toggleMute()
        precondition(reporter.mutes == [true] && !core.muted, "App controls request CallKit transactions")
        precondition(manager.setSystemMuted(true) && core.muted)
        manager.end()
        precondition(reporter.endsRequested == [systemID] && core.ended.isEmpty)
        precondition(incoming.end(id: systemID))
        precondition(core.ended == [sipID] && audio.managed, "Keep audio owned by CallKit until SDK confirms end")
        core.emit(sipID, .ended)
        precondition(manager.call == nil && !manager.busy && !audio.managed && !core.systemAudio)
        precondition(audio.releasedWhileManaged == [true] && core.audioActivations == [true, false])

        incoming.receivePush(["fonado": ["version": 1, "type": "incoming_call", "event_id": "e2",
            "call_id": "dialog-2", "call_uuid": UUID().uuidString, "expires_at": Date().timeIntervalSince1970 + 60]]) {}
        manager.doNotDisturb = true
        precondition(!manager.busy && !incoming.busy, "DND cancels an unconnected waiting call")
        print("PASS: CallManager integration, early native answer, pending-call exclusion, CallKit control transactions, SDK-confirmed hangup and audio ownership")
    }

    @MainActor
    static func checkForegroundRegistrationRecovery() {
        let recovery = ForegroundRegistrationRecovery()
        var attempts = 0
        var busy = false
        recovery.isBusy = { busy }
        recovery.restore = { attempts += 1; recovery.becameActive() }
        recovery.becameActive()
        precondition(attempts == 0, "Cold start must wait for network availability")
        recovery.networkChanged(available: true)
        precondition(attempts == 1, "Cold start restores once, including reentrant callbacks")
        recovery.becameActive(); recovery.networkChanged(available: true)
        recovery.becameInactive(background: false); recovery.becameActive()
        precondition(attempts == 1, "Duplicate events and temporary inactive phases must not replace the account")
        recovery.becameInactive(background: true)
        recovery.networkChanged(available: true)
        precondition(attempts == 1, "Never restore credentials while backgrounded")
        recovery.becameActive()
        precondition(attempts == 2, "Returning from background starts a fresh registration")
        recovery.becameInactive(background: true)
        recovery.networkChanged(available: false); recovery.becameActive()
        precondition(attempts == 2)
        recovery.networkChanged(available: true)
        precondition(attempts == 3, "An offline foreground entry resumes when connectivity returns")
        recovery.enabled = false
        recovery.becameInactive(background: true); recovery.becameActive()
        recovery.networkChanged(available: true)
        precondition(attempts == 3, "Explicit sign-out must suppress automatic registration")
        recovery.enabled = true
        recovery.manualRegistrationStarted(); recovery.networkChanged(available: true)
        precondition(attempts == 3, "Manual registration consumes the pending automatic attempt")
        busy = true
        recovery.becameInactive(background: true); recovery.becameActive()
        busy = false
        recovery.networkChanged(available: true)
        precondition(attempts == 3, "Returning during a call must preserve its account and transport")
        recovery.becameInactive(background: true); recovery.becameActive()
        precondition(attempts == 4, "Recovery resumes on the next foreground entry after a call")
        recovery.restore = {}
        print("PASS: foreground registration, cold start, offline recovery, background suppression, explicit sign-out, duplicate events and active-call protection")
    }
}

@MainActor
final class IntegrationReporter: IncomingCallReporting {
    var mutes: [Bool] = []
    var endsRequested: [UUID] = []
    func report(id: UUID, contact: Contact?, completion: @escaping (Bool) -> Void) { completion(true) }
    func update(id: UUID, contact: Contact) {}
    func end(id: UUID, reason: SystemCallEnd) {}
    func requestAnswer(id: UUID) {}
    func requestEnd(id: UUID) { endsRequested.append(id) }
    func requestMute(id: UUID, muted: Bool) { mutes.append(muted) }
}
