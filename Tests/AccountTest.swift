import Foundation
@main struct AccountTest {
    static func main() async throws {
        let client=try DesktopClient(["client_id":"fixture.apps.googleusercontent.com","client_secret":"a+b&c"])
        let session=try await tokenExchange(client:client,fields:["code":"fixture"]){ request in
            let body=String(decoding:request.httpBody!,as:UTF8.self)
            precondition(body.contains("a%2Bb%26c"))
            return ["access_token":"ephemeral","expires_in":3600,"refresh_token":"original","refresh_token_expires_in":604800]
        }
        precondition(session.usable() && !session.usable(at:Date().addingTimeInterval(3599)))
        let renewed=try await renewSession(session.grant){ request in
            let body=String(decoding:request.httpBody!,as:UTF8.self)
            precondition(body.contains("grant_type=refresh_token") && body.contains("refresh_token=original"))
            return ["access_token":"new"]
        }
        precondition(renewed.grant==session.grant)
        let rotated=try await renewSession(renewed.grant){_ in ["refresh_token":"changed","access_token":"newer"]}
        precondition(rotated.grant.refresh=="changed")
        do {
            _=try GoogleSession(client:client,reply:["access_token":"abc"])
            fatalError("missing refresh was accepted")
        } catch SignInProblem.noOfflineAccess {}
        print("Offline grant, expiry, renewal, rotation, encoding and missing-grant tests passed.")
        guard CommandLine.arguments.contains("--fixture") else{return}
        let store=VYRAKeychain(service:"local.vyra.community.test."+UUID().uuidString)
        do {
            let empty=try await store.load()
            precondition(empty==nil)
            try await store.save(session.grant)
            let one=try await store.load()
            precondition(one==session.grant)
            try await store.save(rotated.grant)
            let two=try await store.load()
            precondition(two==rotated.grant)
            try await store.clear()
            let gone=try await store.load()
            precondition(gone==nil)
            print("Temporary Keychain item successfully added, read, replaced and removed.")
        }catch{
            try? await store.clear()
            print("Keychain test failed: "+error.localizedDescription)
            exit(1)
        }
    }
}
