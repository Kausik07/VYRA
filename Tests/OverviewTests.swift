import Foundation
@main struct Tests {
    static func main() async throws {
        var r=SyncReport()
        let date=dateObject(Date())
        let interval:Object=["civilEndTime":["date":date,"time":["hours":7]],"civilStartTime":["date":date,"time":["hours":23,"minutes":14]]]
        func put(_ key:String,_ object:Object){
            let m=airMetrics.first{$0.key==key}!
            r.ingest([m.json:object,"civilStartTime":["date":date]],m)
        }
        let summary:Object=["minutesInSleepPeriod":"480","minutesAsleep":"432","minutesAwake":"48","stagesSummary":[["type":"AWAKE","count":"6","minutes":"48"],["type":"REM","minutes":"85"],["type":"DEEP","minutes":"83"]]]
        put("sleep",["interval":interval,"summary":summary])
        put("sleep",["interval":interval,"metadata":["mainSleep":false],"summary":["minutesAsleep":"15"]])
        put("exercise",["interval":interval,"exerciseType":"STRENGTH_TRAINING","activeDuration":"1800s"])
        put("exercise",["interval":interval,"exerciseType":"WALKING","activeDuration":"900s"])
        put("heart-rate",["beatsPerMinuteMin":52,"beatsPerMinuteMax":172,"beatsPerMinuteAvg":81])
        put("active-zone-minutes",["sumInFatBurnHeartZone":"11","sumInCardioHeartZone":"20","sumInPeakHeartZone":"2"])
        put("daily-sleep-temperature-derivations",["date":date,"nightlyTemperatureCelsius":33.5,"baselineTemperatureCelsius":33])
        let day=r.days.last!,a=day.metrics
        precondition(day.sleep==432 && a["wakes"]==6 && a["DEEP"]==83 && a["efficiency"]==90 && a["start"]==1394)
        precondition(day.workouts.count==2 && a["strength"]==30 && a["exercise"]==2)
        precondition(a["low"]==52 && a["high"]==172 && a["Peak"]==2 && a["active-zone-minutes"]==33 && a["delta"]==0.5)
        precondition(timingSpread([1430,10,30])==20 && timingSpread([])==nil)
        precondition(average([])==nil && scores(dates(),29).allSatisfy{$0==nil})
        print("Sleep, naps, overnight boundaries, workout, HR range, zones, temperature and missing data tests passed")
    }
}
