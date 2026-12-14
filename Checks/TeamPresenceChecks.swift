import Foundation

@main
struct TeamPresenceChecks {
    static func main() throws {
        let now = Date().timeIntervalSince1970
        let context = TeamContext(tenantID:"alpha",accountID:"owner",sessionID:UUID())
        let json = """
        {"schema_version":1,"tenant_id":"alpha","self_user_id":"owner","collector_available":true,
         "observed_at":\(now),"expires_at":\(now+15),"members":[
          {"user_id":"owner","state":"idle","call_count":0,"peer_number":null,"peer_user_id":null,"direction":null},
          {"user_id":"paul","state":"busy","call_count":1,"peer_number":"+436761234567","peer_user_id":null,"direction":"incoming"}]}
        """
        let snapshot = try JSONDecoder().decode(TeamPresenceSnapshot.self,from:Data(json.utf8)).validated(for:context)
        let pullContext = TeamContext(tenantID: "alpha", accountID: "paul", sessionID: UUID())
        let ownerBusy = json.replacingOccurrences(of: #""self_user_id":"owner""#, with: #""self_user_id":"paul""#)
        let pullID = String(repeating: "f", count: 32)
        func pull(_ platform: String, id: String = pullID) throws -> TeamPresenceSnapshot {
            let raw = String(ownerBusy.dropLast()) + """
            ,"call_pull":{"call_id":"\(id)","platform":"\(platform)","peer_number":null}}
            """
            return try JSONDecoder().decode(TeamPresenceSnapshot.self, from: Data(raw.utf8)).validated(for: pullContext)
        }
        precondition(snapshot.availableCallPull(for:context) == nil)
        for (platform, device) in [("ios","iPhone"), ("android","Android-Gerät"), ("mobile","Smartphone")] {
            var result = try pull(platform)
            precondition(result.availableCallPull(for: pullContext)?.deviceName == device)
            precondition(result.availableCallPull(for: context) == nil)
            precondition(result.availableCallPull(for: pullContext, at: Date(timeIntervalSince1970: now + 16)) == nil)
            var idle = snapshot; idle.callPull = result.callPull
            precondition(idle.availableCallPull(for: context) == nil)
            result.callPull = nil
            precondition(result.availableCallPull(for: pullContext) == nil)
        }
        for bad in try [pull("macos"), pull("ios", id: "1"), pull("ios", id: pullID.uppercased())] {
            precondition(bad.availableCallPull(for: pullContext) == nil)
        }
        print("PASS: call pull only for a fresh single busy self, supported mobile platform and exact call id")
        precondition(snapshot.presence(for:"paul").label == "Telefoniert")
        precondition(snapshot.presence(for:"paul",at:Date(timeIntervalSince1970:now+16)).state == "unknown")
        precondition(snapshot.presence(for:"absent").state == "unknown")
        for bad in [json.replacingOccurrences(of:"\"alpha\"",with:"\"beta\""),
            json.replacingOccurrences(of:"\"+436761234567\"",with:"\"sip:secret@host\""),
            json.replacingOccurrences(of:"\"state\":\"busy\"",with:"\"state\":\"idle\""),
            json.replacingOccurrences(of:"\"collector_available\":true",with:"\"collector_available\":false") ] {
            do { _ = try JSONDecoder().decode(TeamPresenceSnapshot.self,from:Data(bad.utf8)).validated(for:context); preconditionFailure("Invalid presence accepted") }
            catch { }
        }
        let member = TeamMember(id:"paul",name:"Paul",email:"paul@example.invalid",number:"505",personalDeviceCount:1,personalDevices:[])
        let idle = snapshot.presence(for: "owner")
        precondition(idle.transferStatus(for: member) == "Frei")
        precondition(snapshot.presence(for: "paul").transferStatus(for: member) == "Telefoniert")
        let expired = snapshot.presence(for: "owner", at: Date(timeIntervalSince1970: now + 16))
        precondition(expired.transferStatus(for: member) == "Telefonstatus unbekannt")
        var unavailable = member
        unavailable.availability = PersonalAvailability(state: "do_not_disturb", description: "", workMode: "office",
                                                       validUntil: now + 10, nextAvailableAt: nil)
        precondition(idle.transferStatus(for: unavailable) == "Nicht stören")
        precondition(idle.transferStatus(for: unavailable, at: Date(timeIntervalSince1970: now + 11)) == "Frei")
        let team = TeamSnapshot(schemaVersion:1,tenantID:"alpha",tenantName:"Alpha",revision:1,selfUserID:"owner",members:[member])
        precondition(team.presenceMember(for:member.callContact(tenantID:"alpha")!)?.id == "paul")
        precondition(team.presenceMember(for:member.callContact(tenantID:"beta")!) == nil)
        precondition(team.presenceMember(for:Contact(id:"local",name:"Paul",role:"Intern",number:"505"))?.id == "paul")
        precondition(team.presenceMember(for:Contact(id:"external",name:"External",role:"Mobil",number:"+43505")) == nil)
        let contacts = [DeviceContact(id:"one",name:"Alex",numbers:[.init(id:"n",label:"Mobil",value:"0676 1234567")])]
        precondition(DeviceContact.resolvedContact(in:contacts,number:"+436761234567")?.name == "Alex")
        precondition(DeviceContact.resolvedContact(in:contacts,number:"00436761234567")?.name == "Alex")
        precondition(DeviceContact.resolvedContact(in:contacts,number:"567") == nil)
        precondition(DeviceContact.resolvedContact(in:contacts+contacts,number:"+436761234567") == nil)
        print("PASS: telephone presence expiry/schema, company-bound favorites and exact Austrian contact resolution")
    }
}
