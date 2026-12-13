import Foundation

struct Reading {
    let key:String
    let title:String
    let unit:String
    let field:String
    var json:String {
        let pieces=key.split(separator:"-")
        return String(pieces[0])+pieces.dropFirst().map{$0.capitalized}.joined()
    }
    init(_ key:String,_ title:String,_ unit:String,_ field:String=""){
        self.key=key;self.title=title;self.unit=unit;self.field=field
    }
    var roll:Bool {["active-minutes","active-zone-minutes","distance","steps","floors","heart-rate","swim-lengths-data","total-calories","sedentary-period"].contains(key)}
    func display(_ n:Double?)->String {
        guard let n else{return "—"}
        return n.formatted(.number.precision(.fractionLength(0...2)))+" "+unit
    }
}
let airMetrics=[
    Reading("daily-heart-rate-variability","Overnight HRV","ms","averageHeartRateVariabilityMilliseconds"),
    Reading("daily-resting-heart-rate","Resting heart rate","bpm","beatsPerMinute"),
    Reading("heart-rate","Average heart rate","bpm","beatsPerMinuteAvg"),
    Reading("daily-oxygen-saturation","Average SpO₂","%","averagePercentage"),
    Reading("daily-respiratory-rate","Respiratory rate","breaths/min","breathsPerMinute"),
    Reading("daily-sleep-temperature-derivations","Nightly skin temperature","°C","nightlyTemperatureCelsius"),
    Reading("sleep","Main sleep","min"),
    Reading("steps","Steps","steps","countSum"),
    Reading("active-minutes","Active minutes","min"),
    Reading("active-zone-minutes","Active Zone Minutes","min"),
    Reading("total-calories","Total calories","kcal","kcalSum"),
    Reading("distance","Distance","km","millimetersSum"),
    Reading("floors","Floors climbed","floors","countSum"),
    Reading("exercise","Workouts","sessions"),
    Reading("sedentary-period","Sedentary time","min"),
    Reading("swim-lengths-data","Swim strokes","strokes","strokeCountSum"),
    Reading("respiratory-rate-sleep-summary","Sleep breathing rate","breaths/min"),
    Reading("oxygen-saturation","Latest SpO₂ sample","%","percentage"),
    Reading("heart-rate-variability","Latest HRV sample","ms","rootMeanSquareOfSuccessiveDifferencesMilliseconds"),
    Reading("irregular-rhythm-notification","Irregular rhythm notifications","notifications")
]
struct SyncReport {
    var days=dates()
    var issues:[String:String]=[:]
    var newest:[String:Date]=[:]
    var succeeded=0
    var formatter:ISO8601DateFormatter = ISO8601DateFormatter()
    mutating func ingest(_ p:Object,_ m:Reading){
        guard let data=p[m.json] as? Object else{return}
        let interval=data["interval"] as? Object
        let sample=data["sampleTime"] as? Object
        let civil=(p["civilStartTime"] ?? sample?["civilTime"] ?? interval?[m.key=="sleep" ? "civilEndTime":"civilStartTime"]) as? Object
        let timestamp=(sample?["physicalTime"] ?? interval?[m.key=="sleep" ? "endTime":"startTime"]) as? String
        var time:Date?
        if let t=timestamp {
            time=formatter.date(from:t)
            if time==nil {let f=ISO8601DateFormatter();f.formatOptions=[.withInternetDateTime,.withFractionalSeconds];time=f.date(from:t)}
        }
        var date=time
        if let d=(civil?["date"] ?? data["date"]) as? [String:Int],let y=d["year"],let mo=d["month"],let n=d["day"] {
            date=cal.date(from:DateComponents(year:y,month:mo,day:n))
        }
        guard let date,let i=days.firstIndex(where:{cal.isDate($0.date,inSameDayAs:date)}) else{return}
        var v=number(data[m.field])
        switch m.key {
        case "sleep":
            if (data["metadata"] as? Object)?["mainSleep"] as? Bool == false {return}
            let summary=data["summary"] as? Object ?? [:]
            for stage in summary["stagesSummary"] as? [Object] ?? [] {
                if let kind=stage["type"] as? String {
                    days[i].metrics[kind]=number(stage["minutes"])
                    if kind=="AWAKE" {days[i].metrics["wakes"]=number(stage["count"])}
                }
            }
            if let a=number(summary["minutesAwake"]) {days[i].metrics["AWAKE"]=a}
            if let period=number(summary["minutesInSleepPeriod"]),period>0,let asleep=number(summary["minutesAsleep"]) {
                days[i].metrics["efficiency"]=min(100,100*asleep/period)
                days[i].metrics["period"]=period
            }
            for part in ["start","end"] {
                let key=part=="start" ? "civilStartTime":"civilEndTime"
                if let t=(interval?[key] as? Object)?["time"] as? Object {
                    days[i].metrics[part]=(number(t["hours"]) ?? 0)*60+(number(t["minutes"]) ?? 0)
                } else if let raw=interval?[part+"Time"] as? String,let instant=formatter.date(from:raw) {
                    days[i].metrics[part]=Double(cal.component(.hour,from:instant)*60+cal.component(.minute,from:instant))
                }
            }
        case "heart-rate":
            days[i].metrics["low"]=number(data["beatsPerMinuteMin"])
            days[i].metrics["high"]=number(data["beatsPerMinuteMax"])
        case "active-zone-minutes":
            for zone in ["FatBurn","Cardio","Peak"] { days[i].metrics[zone]=number(data["sumIn"+zone+"HeartZone"]) }
        case "exercise":
            let kind=data["exerciseType"] as? String ?? "EXERCISE"
            let name=(data["displayName"] as? String) ?? kind.replacingOccurrences(of:"_",with:" ").capitalized
            let minutes=(data["activeDuration"] as? String).flatMap{Double($0.dropLast())}.map{$0/60}
            days[i].workouts.append((name,minutes))
            if let minutes,["BODY_WEIGHT","FREE_WEIGHTS","FUNCTIONAL_STRENGTH_TRAINING","OLYMPIC_WEIGHTLIFTING","STRENGTH_TRAINING","WEIGHTLIFTING","WEIGHT_MACHINES","WEIGHTS"].contains(kind) {
                days[i].metrics["strength",default:0]+=minutes
            }
        case "daily-sleep-temperature-derivations":
            if let t=v,let baseline=number(data["baselineTemperatureCelsius"]) {days[i].metrics["delta"]=t-baseline}
        default:break
        }

        switch m.key {
        case "sleep":
            if (data["metadata"] as? Object)?["mainSleep"] as? Bool == false {return}
            v=number((data["summary"] as? Object)?["minutesAsleep"])
        case "distance":v=v.map{$0/1_000_000}
        case "active-minutes":
            let all=(data["activeMinutesRollupByActivityLevel"] as? [Object] ?? []).compactMap{number($0["activeMinutesSum"])}
            v=all.isEmpty ? number(data["activeMinutesSum"]):all.reduce(0,+)
        case "active-zone-minutes":
            let all=["sumInCardioHeartZone","sumInFatBurnHeartZone","sumInPeakHeartZone"].compactMap{number(data[$0])}
            v=all.isEmpty ? nil:all.reduce(0,+)
        case "sedentary-period":
            if let sec=data["durationSum"] as? String,sec.hasSuffix("s"){v=Double(sec.dropLast()).map{$0/60}}
        case "respiratory-rate-sleep-summary":v=number((data["fullSleepStats"] as? Object)?["breathsPerMinute"])
        case "exercise","irregular-rhythm-notification":v=(days[i].metrics[m.key] ?? 0)+1
        default:break
        }
        guard let value=v,value.isFinite else{return}
        if sample != nil,let time {
            let id=m.key+String(i)
            if let prior=newest[id],prior>=time {return}
            newest[id]=time
        }
        days[i].metrics[m.key]=value
        switch m.key {
        case "sleep": days[i].sleep=value
        case "steps": days[i].steps=value
        case "daily-heart-rate-variability": days[i].hrv=value
        case "daily-resting-heart-rate": days[i].pulse=value
        case "active-minutes": days[i].active=value
        default:break
        }
    }
}
func healthRequest(_ m:Reading,_ token:String,_ from:Date,_ until:Date,_ page:String?) throws -> URLRequest {
    let suffix=m.roll ? ":dailyRollUp" : m.key=="sleep" ? ":reconcile":""
    let base="https://health.googleapis.com/v4/users/me/dataTypes/"+m.key+"/dataPoints"+suffix
    let family="users/me/dataSourceFamilies/google-wearables"
    var url=base
    if !m.roll {
        let fmt=DateFormatter()
        fmt.locale=Locale(identifier:"en_US_POSIX");fmt.dateFormat="yyyy-MM-dd"
        let attr:String
        switch m.key {
        case "sleep":attr="interval.civil_end_time"
        case "exercise","irregular-rhythm-notification":attr="interval.civil_start_time"
        default:attr=m.key.hasPrefix("daily-") ? "date":"sample_time.civil_time"
        }
        let field=m.key.replacingOccurrences(of:"-",with:"_")+"."+attr
        var params=["filter":"\(field) >= \"\(fmt.string(from:from))\" AND \(field) < \"\(fmt.string(from:until))\"","dataSourceFamily":family]
        if ["heart-rate-variability","oxygen-saturation"].contains(m.key) {params["pageSize"]="10000"}
        params["pageToken"]=page
        url+="?"+query(params)
    }
    guard let target=URL(string:url) else {throw Failure("Invalid Google Health request.")}
    var req=URLRequest(url:target,timeoutInterval:30)
    req.setValue("Bearer "+token,forHTTPHeaderField:"Authorization")
    if m.roll {
        req.httpMethod="POST"
        req.setValue("application/json",forHTTPHeaderField:"Content-Type")
        let range:Object=["start":["date":dateObject(from),"time":["hours":0]],"end":["date":dateObject(until),"time":["hours":0]]]
        var payload:Object=["range":range,"windowSizeDays":1,"dataSourceFamily":family]
        payload["pageToken"]=page
        req.httpBody=try JSONSerialization.data(withJSONObject:payload)
    }
    return req
}
func syncHealth(_ token:String,request:(URLRequest) async throws -> Object = fetch,progress:@MainActor (String)->Void) async throws -> SyncReport {
    var report=SyncReport()
    let start=report.days[0].date
    for m in airMetrics {
        await progress(m.title)
        do {
            let size=["active-minutes","heart-rate","total-calories"].contains(m.key) ? 14:30
            for offset in stride(from:0,to:30,by:size) {
                var page:String?
                repeat {
                    try Task.checkCancellation()
                    let req=try healthRequest(m,token,dayOffset(start,offset),dayOffset(start,min(offset+size,30)),page)
                    let result=try await request(req)
                    for point in result[m.roll ? "rollupDataPoints":"dataPoints"] as? [Object] ?? [] {report.ingest(point,m)}
                    let next=result["nextPageToken"] as? String
                    if page != nil && page==next {throw Failure("Repeated page token.")}
                    page=next
                } while page?.isEmpty == false
            }
            report.succeeded+=1
        }catch is CancellationError {throw CancellationError()}
        catch let e as SignInProblem {throw e}
        catch let e as URLError where [.notConnectedToInternet,.cannotFindHost,.dnsLookupFailed,.networkConnectionLost,.cancelled].contains(e.code) {throw e}
        catch {report.issues[m.key]=error.localizedDescription}
    }
    guard report.succeeded>0 else {throw Failure(report.issues.values.first ?? "No Google Health requests succeeded.")}
    return report
}
