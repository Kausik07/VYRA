import SwiftUI

struct SpanEntry {
    var age:Double?
    var pace:Double?
    var lean:Double?
}
func duration(_ n:Double?)->String {
    guard let n,n.isFinite else{return "—"}
    let t=Int(n.rounded())
    return t<60 ? "\(t)m":"\(t/60)h \(t%60)m"
}
func clockText(_ n:Double?)->String {
    guard let n else{return "—"}
    let t=Int(n)%1440
    return String(format:"%02d:%02d",t/60,t%60)
}
func formatted(_ n:Double?,_ unit:String="")->String {
    guard let n else{return "—"}
    return n.formatted(.number.precision(.fractionLength(0...1)))+unit
}
struct Dial:View {
    var k:Int
    var score:Double?
    var tint:Color
    var detail:String
    var body:some View {
        VStack(spacing:9){
            ZStack{
                ForEach(0..<60,id:\.self){i in
                    Capsule().fill(.white.opacity(i%5==0 ? 0.42:0.16)).frame(width:1.3,height:i%5==0 ? 6:3).offset(y:-83).rotationEffect(.degrees(Double(i)*6))
                }
                Circle().stroke(tint.opacity(0.13),lineWidth:10).frame(width:143,height:143)
                Circle().trim(from:0,to:min(1,max(0,(score ?? 0)/(k==2 ? 21:100))))
                    .stroke(tint,style:StrokeStyle(lineWidth:10,lineCap:.butt)).rotationEffect(.degrees(-90)).frame(width:143,height:143).shadow(color:tint.opacity(0.24),radius:7)
                VStack(spacing:3){
                    Image(systemName:["moon.fill","heart.fill","bolt.fill"][k]).foregroundStyle(tint).font(.headline)
                    Text(value(score,k)).font(.system(size:34,weight:.bold,design:.rounded)).monospacedDigit()
                }
            }.frame(width:175,height:175)
            Text(labels[k].uppercased()).font(.system(size:12,weight:.bold)).tracking(1.7).foregroundStyle(tint)
            Text(detail).foregroundStyle(.secondary).font(.callout).lineLimit(1).minimumScaleFactor(0.8)
        }.frame(maxWidth:.infinity).contentShape(Rectangle())
    }
}
extension Dashboard {
    var readings:[String:Double]{day.metrics}
    var week:[Day]{Array(model.days[max(0,model.index-6)...model.index])}
    var lastEntry:SpanEntry? {model.entries[day.date]}
    func sectionTitle(_ title:String,_ tab:Int)->some View {
        Button{model.tab=tab}label:{
            HStack{Text(title).font(.title2.bold());Spacer();Image(systemName:"chevron.right").foregroundStyle(.secondary)}.contentShape(Rectangle())
        }
    }
    var homePage:some View {
        VStack(spacing:16){
            HStack(spacing:12){
                ForEach(0..<3,id:\.self){k in
                    Button{show(k)}label:{
                        Dial(k:k,score:values[k],tint:k==1 ? accent:colors[k],detail:[duration(day.sleep)+" asleep",values[1]==nil ? "Building baseline":"Estimated recovery",duration(day.active)+" active"][k])
                    }
                }
            }.padding(.top,2)
            Button{model.tab=8}label:{
                HStack(spacing:12){
                    Image(systemName:"waveform.path.ecg").font(.title2).foregroundStyle(colors[0])
                    Text(outlook).font(.body.weight(.medium)).fixedSize(horizontal:false,vertical:true)
                    Spacer()
                    Image(systemName:"chevron.right").foregroundStyle(.secondary)
                }.panel()
            }
            HStack(alignment:.top,spacing:15){
                VStack(spacing:12){
                    HStack{Text("My Day").font(.title2.bold());Spacer();Button{edit()}label:{Label("Add note",systemImage:"plus.circle.fill").foregroundStyle(colors[0])}}
                    VStack(spacing:14){
                        row("bed.double.fill","Sleep",duration(day.sleep),0)
                        sleepBar
                        HStack{Text("Deep  "+duration(readings["DEEP"]));Spacer();Text("REM  "+duration(readings["REM"]));Spacer();Text("Awake  "+duration(readings["AWAKE"]))}.font(.caption).foregroundStyle(.secondary)
                        Divider()
                        if day.workouts.isEmpty {row("figure.run","Active time",duration(day.active),2)}
                        ForEach(day.workouts.indices,id:\.self){i in row("figure.run",day.workouts[i].0,duration(day.workouts[i].1),2)}
                        if let note=model.notes[day.date],!note.isEmpty {Text(note).frame(maxWidth:.infinity,alignment:.leading)}
                    }.panel()
                    goalCard
                    HStack{Button("Stress check-in"){model.tab=4}.font(.headline);Spacer();stressButtons}.panel()
                }.frame(maxWidth:.infinity)
                VStack(spacing:12){
                    sectionTitle("Health Monitor",7)
                    VStack(spacing:11){
                        ForEach(0..<5,id:\.self){i in vital(i)}
                    }.panel()
                    Button{model.tab=9}label:{
                        VStack(alignment:.leading,spacing:9){
                            HStack{Image(systemName:"hourglass").foregroundStyle(colors[3]);Text("Healthspan").font(.headline);Spacer();Image(systemName:"chevron.right")}
                            Text(lastEntry?.age == nil ? "View contributors and log WHOOP Age" : "WHOOP Age  "+formatted(lastEntry?.age," yr")+"   ·   Logged manually").font(.callout).foregroundStyle(.secondary)
                        }.panel()
                    }
                }.frame(maxWidth:.infinity)
            }
            Text("VYRA estimates sleep performance, recovery and strain from available readings.").font(.caption).foregroundStyle(.secondary)
        }
    }
    var stressButtons:some View {
        HStack(spacing:6){
            ForEach(1...5,id:\.self){n in
                Button{model.rating[day.date]=model.rating[day.date]==n ? nil:n}label:{
                    Text("\(n)").font(.headline).frame(width:28,height:28).background(model.rating[day.date]==n ? colors[0].opacity(0.45):.white.opacity(0.06),in:Circle())
                }.help("Self-reported stress from 1 (low) to 5 (high)")
            }
        }
    }
    func vital(_ i:Int)->some View {
        let key=["daily-heart-rate-variability","daily-resting-heart-rate","daily-respiratory-rate","daily-oxygen-saturation","daily-sleep-temperature-derivations"][i]
        let tint=[colors[3],colors[4],colors[2],colors[5],Color.orange][i]
        func reading(_ d:Day)->Double? {i==0 ? d.hrv:i==1 ? d.pulse:d.metrics[key]}
        let series=model.days[max(0,model.index-13)...model.index].map(reading)
        return Button{
            if i<2 {show(i+3)}
            else {model.airIndex=airMetrics.firstIndex(where:{$0.key==key}) ?? 0;model.tab=6}
        }label:{
            HStack(spacing:9){
                Image(systemName:["waveform.path.ecg","heart.fill","lungs.fill","drop.fill","thermometer.medium"][i]).foregroundStyle(tint).frame(width:19)
                Text(["HRV","Resting HR","Respiratory rate","Blood oxygen","Skin temperature"][i]).font(.body.weight(.medium))
                Spacer()
                Spark(series:series,tint:tint).frame(width:65,height:22)
                Text(formatted(reading(day),[" ms"," bpm"," /min","%"," °C"][i])).monospacedDigit().bold().frame(minWidth:83,alignment:.trailing)
            }.contentShape(Rectangle())
        }
    }
    func line(_ name:String,_ val:String)->some View {
        HStack{Text(name).foregroundStyle(.secondary);Spacer();Text(val).bold().monospacedDigit()}
    }
    var healthPage:some View {
        VStack(alignment:.leading,spacing:16){
            Text("Daily vitals").font(.title2.bold())
            VStack(spacing:15){ForEach(0..<5,id:\.self){i in vital(i)}}.panel()
            HStack(alignment:.top,spacing:16){
                VStack(alignment:.leading,spacing:13){
                    Text("Heart rate").font(.headline)
                    line("Average",formatted(readings["heart-rate"]," bpm"))
                    line("Lowest",formatted(readings["low"]," bpm"))
                    line("Highest",formatted(readings["high"]," bpm"))
                    line("Skin temperature vs baseline",formatted(readings["delta"]," °C"))
                    line("Rhythm notifications",formatted(readings["irregular-rhythm-notification"]))
                }.panel()
                VStack(alignment:.leading,spacing:13){
                    Text("Activity").font(.headline)
                    line("Calories",formatted(readings["total-calories"]," kcal"))
                    line("Distance",formatted(readings["distance"]," km"))
                    line("Active Zone Minutes",formatted(readings["active-zone-minutes"]))
                    line("Fat burn / cardio / peak",["FatBurn","Cardio","Peak"].map{formatted(readings[$0])}.joined(separator:" / "))
                    line("Strength training",duration(readings["strength"]))
                }.panel()
            }
            HStack{Button("All Fitbit metrics"){model.tab=6};Button("Live heart rate"){model.tab=5};Button("Log stress"){model.tab=4}}.buttonStyle(.bordered)
            Text("A dash means no reading. Stress is self-reported. VYRA has no continuous stress, ECG or blood pressure reading from Fitbit Air.").foregroundStyle(.secondary)
        }
    }
}
