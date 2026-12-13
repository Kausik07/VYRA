import Foundation
@main struct Test {
 static func main() async throws {
    var calls=0
    let date=dateObject(Date())
    let sample:Object=["civilTime":["date":date],"physicalTime":"2026-01-01T08:00:00Z"]
    func mock(_ req:URLRequest) async throws -> Object {
        calls+=1
        let key=req.url!.deletingLastPathComponent().lastPathComponent
        let m=airMetrics.first{$0.key==key}!
        var body:Object=["date":date,"sampleTime":sample,"interval":["civilEndTime":["date":date],"civilStartTime":["date":date]],"summary":["minutesAsleep":"431"],"activeMinutesRollupByActivityLevel":[["activeMinutesSum":"15"],["activeMinutesSum":"19"]],"sumInCardioHeartZone":"12","durationSum":"600s","fullSleepStats":["breathsPerMinute":14]]
        if !m.field.isEmpty {body[m.field]=42.8}
        var obj:Object=[m.json:body]
        if m.roll {
            let payload=try JSONSerialization.jsonObject(with:req.httpBody!) as! Object
            precondition(payload["windowSizeDays"] as? Int==1)
            obj["civilStartTime"]=["date":date]
            if key=="steps" && payload["pageToken"]==nil {return ["nextPageToken":"page2"]}
        }
        return [m.roll ? "rollupDataPoints":"dataPoints":[obj]]
    }
    let r=try await syncHealth("test",request:mock){_ in}
    let d=r.days.last!
    print(calls,r.succeeded,d.metrics.count)
    precondition(calls==27 && r.succeeded==20 && airMetrics.allSatisfy {d.metrics[$0.key] != nil})
    precondition(d.active==34 && d.sleep==431)
    let partial=try await syncHealth("test",request:{req in
        if req.url!.path.contains("irregular-rhythm"){throw Failure("Denied")}
        return try await mock(req)
    }){_ in}
    precondition(partial.succeeded==19 && partial.issues.count==1)
    print("All metric mapping, pagination and partial failure tests passed")
 }
}
