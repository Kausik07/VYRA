import Foundation
import Security

enum SignInProblem: LocalizedError, Equatable {
    case unauthorized, grantExpired, noOfflineAccess, keychain(OSStatus), invalidClient
    var errorDescription:String? {
        switch self {
        case .unauthorized: return "Google rejected the access token. Reconnect Google in Data sources."
        case .grantExpired: return "Google needs your consent again. Choose Reconnect Google. Testing projects expire after seven days."
        case .noOfflineAccess: return "Google did not grant offline access. Sign in again and approve access to keep VYRA connected."
        case .invalidClient: return "Choose a Desktop OAuth client JSON from Google Cloud."
        case .keychain(let status): return "VYRA could not access your sign-in in the login Keychain (\(status)). Unlock your Keychain and retry."
        }
    }
}

struct DesktopClient: Codable, Equatable, Sendable {
    let clientID:String
    let secret:String?
    init(_ json:Object) throws {
        guard let id=json["client_id"] as? String, id.hasSuffix(".apps.googleusercontent.com") else {throw SignInProblem.invalidClient}
        clientID=id
        secret=json["client_secret"] as? String
    }
    func form(_ fields:[String:String])->Data {
        var form=fields
        form["client_id"]=clientID
        form["client_secret"]=secret
        return Data(query(form).utf8)
    }
}

// Only the desktop client and long-lived grant are kept between launches.
// Never persist readings, browser codes, or access tokens in application files.
struct GoogleGrant: Codable, Equatable, Sendable {
    let client:DesktopClient
    let refresh:String
    let validUntil:Date?
}

struct GoogleSession: Sendable {
    let grant:GoogleGrant
    let access:String
    let expires:Date
    init(client:DesktopClient, reply:Object, previous:GoogleGrant?=nil, now:Date=Date()) throws {
        guard let access=reply["access_token"] as? String,!access.isEmpty else {throw Failure("Google did not return an access token.")}
        let prior=previous?.client==client ? previous:nil
        let next=reply["refresh_token"] as? String
        guard let refresh=next ?? prior?.refresh,!refresh.isEmpty else {throw SignInProblem.noOfflineAccess}
        let limit=number(reply["refresh_token_expires_in"]).map{now.addingTimeInterval($0)} ?? prior?.validUntil
        self.grant=GoogleGrant(client:client,refresh:refresh,validUntil:limit)
        self.access=access
        self.expires=now.addingTimeInterval(number(reply["expires_in"]) ?? 3600)
    }
    func usable(at date:Date=Date())->Bool {expires.timeIntervalSince(date)>90}
}

func tokenExchange(client:DesktopClient, fields:[String:String], request:(URLRequest) async throws -> Object = fetch) async throws -> GoogleSession {
    var req=URLRequest(url:URL(string:"https://oauth2.googleapis.com/token")!,timeoutInterval:30)
    req.httpMethod="POST"
    req.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type")
    req.httpBody=client.form(fields)
    let reply=try await request(req)
    return try GoogleSession(client:client,reply:reply)
}

func renewSession(_ grant:GoogleGrant,request:(URLRequest) async throws -> Object = fetch) async throws -> GoogleSession {
    var req=URLRequest(url:URL(string:"https://oauth2.googleapis.com/token")!,timeoutInterval:30)
    req.httpMethod="POST"
    req.setValue("application/x-www-form-urlencoded",forHTTPHeaderField:"Content-Type")
    req.httpBody=grant.client.form(["grant_type":"refresh_token","refresh_token":grant.refresh])
    let reply=try await request(req)
    return try GoogleSession(client:grant.client,reply:reply,previous:grant)
}

// Use the macOS login Keychain for this locally signed, non-sandboxed app.
// A separate actor keeps the Keychain's blocking calls off the UI thread.
actor VYRAKeychain {
    private let service:String
    init(service:String="local.vyra.community.google-health.v1"){self.service=service}
    private var key:[String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:service,
         kSecAttrAccount as String:"Google Health"]
    }
    func load() throws -> GoogleGrant? {
        var q=key
        q[kSecReturnData as String]=true
        q[kSecMatchLimit as String]=kSecMatchLimitOne
        var value:CFTypeRef?
        let status=SecItemCopyMatching(q as CFDictionary,&value)
        if status==errSecItemNotFound {return nil}
        guard status==errSecSuccess else {throw SignInProblem.keychain(status)}
        guard let data=value as? Data,let grant=try? JSONDecoder().decode(GoogleGrant.self,from:data),!grant.refresh.isEmpty else {
            throw SignInProblem.keychain(errSecDecode)
        }
        return grant
    }
    func save(_ grant:GoogleGrant) throws {
        let data=try JSONEncoder().encode(grant)
        var q=key
        q[kSecAttrLabel as String]="VYRA • Google Health sign-in"
        q[kSecValueData as String]=data
        var status=SecItemAdd(q as CFDictionary,nil)
        if status==errSecDuplicateItem {
            status=SecItemUpdate(key as CFDictionary,[kSecValueData as String:data] as CFDictionary)
        }
        guard status==errSecSuccess else {throw SignInProblem.keychain(status)}
        guard try load()==grant else {throw SignInProblem.keychain(errSecDecode)}
    }
    func clear() throws {
        let status=SecItemDelete(key as CFDictionary)
        guard status==errSecSuccess || status==errSecItemNotFound else {throw SignInProblem.keychain(status)}
    }
}
