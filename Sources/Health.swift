import os
import Cocoa
import CryptoKit
import Network

let healthScopes = ["activity_and_fitness","health_metrics_and_measurements","sleep","irn"].map{"https://www.googleapis.com/auth/googlehealth.\($0).readonly"}
typealias Object = [String:Any]
struct Failure: LocalizedError {
    let errorDescription: String?
    init(_ message:String){errorDescription = message}
}
func query(_ values:[String:String])->String {
    var c = URLComponents()
    c.queryItems = values.map{URLQueryItem(name:$0.key,value:$0.value)}
    return (c.percentEncodedQuery ?? "").replacingOccurrences(of:"+",with:"%2B")
}
private let googleTransport:URLSession = {
    let config=URLSessionConfiguration.ephemeral
    config.urlCache=nil
    config.httpCookieStorage=nil
    config.urlCredentialStorage=nil
    config.timeoutIntervalForRequest=30
    return URLSession(configuration:config)
}()
func fetch(_ req:URLRequest) async throws -> Object {
    let (data,res) = try await googleTransport.data(for:req)
    if (res as? HTTPURLResponse)?.statusCode==401 {throw SignInProblem.unauthorized}
    let obj = try JSONSerialization.jsonObject(with:data) as? Object ?? [:]
    guard (res as? HTTPURLResponse)?.statusCode == 200 else {
        if obj["error"] as? String == "invalid_grant" && req.url?.host=="oauth2.googleapis.com" {throw SignInProblem.grantExpired}
        throw Failure((obj["error"] as? Object)?["message"] as? String ?? obj["error_description"] as? String ?? "Google request failed.")
    }
    return obj
}
@MainActor
func signIn(_ client:DesktopClient) async throws -> GoogleSession {
    let id=client.clientID
    let params = NWParameters.tcp
    params.requiredLocalEndpoint = .hostPort(host:"127.0.0.1", port:.any)
    let server = try NWListener(using:params)
    defer {server.cancel()}
    let state = UUID().uuidString
    let verifier = UUID().uuidString + UUID().uuidString
    let challenge = Data(SHA256.hash(data:Data(verifier.utf8))).base64EncodedString().replacingOccurrences(of:"/",with:"_").replacingOccurrences(of:"+",with:"-").replacingOccurrences(of:"=",with:"")
    let scopes = healthScopes.joined(separator:" ")

    let code:String = try await withCheckedThrowingContinuation { continuation in
        let lock = OSAllocatedUnfairLock(initialState:false)
        @Sendable func finish(_ result:Result<String,Error>){
            lock.withLock { done in if !done { done = true; continuation.resume(with:result) } }
        }
        server.stateUpdateHandler = { status in
            if case .failed(let e) = status {finish(.failure(e))}
            if case .ready = status, let port = server.port {
                let redirect = "http://127.0.0.1:\(port)/"
                let q = query(["client_id":id,"redirect_uri":redirect,"response_type":"code","access_type":"offline","prompt":"consent","scope":scopes,"state":state,"code_challenge":challenge,"code_challenge_method":"S256"])
                if !NSWorkspace.shared.open(URL(string:"https://accounts.google.com/o/oauth2/v2/auth?"+q)!) {finish(.failure(Failure("Could not open your browser.")))}
            }
        }
        server.newConnectionHandler = { c in
            c.start(queue:.main)
            c.receive(minimumIncompleteLength:1,maximumLength:16384){ data,_,_,_ in
                guard let data, let path = String(decoding:data,as:UTF8.self).split(separator:" ").dropFirst().first,
                      let items = URLComponents(string:String(path))?.queryItems,
                      items.first(where:{$0.name=="state"})?.value == state else {c.cancel();return}
                let code = items.first(where:{$0.name=="code"})?.value
                c.send(content:Data("HTTP/1.1 200 OK\r\nConnection: close\r\nContent-Type: text/plain\r\n\r\nReturn to VYRA to see your connection status.".utf8),completion:.contentProcessed{_ in c.cancel()})
                if let code {finish(.success(code))} else {finish(.failure(Failure("Access declined.")))}
            }
        }
        server.start(queue:.main)
        DispatchQueue.main.asyncAfter(deadline:.now()+300){finish(.failure(Failure("Sign-in timed out.")))}
    }
    guard let port = server.port else {throw Failure("Sign-in ended.")}
    let redirect = "http://127.0.0.1:\(port)/"
    return try await tokenExchange(client:client,fields:["redirect_uri":redirect,"grant_type":"authorization_code","code":code,"code_verifier":verifier])
}

let cal = Calendar(identifier:.gregorian)
func dayOffset(_ d:Date,_ n:Int)->Date {cal.date(byAdding:.day,value:n,to:d)!}
func dateObject(_ d:Date)->Object {["year":cal.component(.year,from:d),"month":cal.component(.month,from:d),"day":cal.component(.day,from:d)]}
func number(_ v:Any?)->Double? {v.flatMap{Double(String(describing:$0))}}
struct Day {
    var date:Date
    var sleep:Double?, hrv:Double?, pulse:Double?, active:Double?, steps:Double?
    var metrics:[String:Double]=[:]
    var workouts:[(String,Double?)]=[]
}
func dates()->[Day] {
    let today = cal.startOfDay(for:Date())
    return (-29...0).map{Day(date:dayOffset(today,$0))}
}
