import SwiftUI

func average(_ a:[Double])->Double? {a.isEmpty ? nil:a.reduce(0,+)/Double(a.count)}
func timingSpread(_ times:[Double])->Double? {
    guard times.count>=3 else{return nil}
    let diffs=zip(times,times.dropFirst()).map{a,b in min(abs(b-a),1440-abs(b-a))}
    return average(diffs)
}
extension Dashboard {
    var stages:[String]{["DEEP","LIGHT","REM","AWAKE"]}
    var stageColors:[Color]{[rgb(0x6678FF),rgb(0x99C5FF),rgb(0xCC99FE),rgb(0xFF8B81)]}
    var sleepBar:some View {
        let amounts=stages.map{readings[$0] ?? 0}
        let total=amounts.reduce(0,+)
        return GeometryReader{g in
            HStack(spacing:0){
                if total==0 {Color.white.opacity(0.08)}
                else {ForEach(0..<4,id:\.self){i in stageColors[i].frame(width:g.size.width*amounts[i]/total)}}
            }.clipShape(Capsule())
        }.frame(height:10)
    }
    var sleepPage:some View {
        VStack(alignment:.leading,spacing:18){
            HStack(spacing:26){
                Button{show(0)}label:{Dial(k:0,score:values[0],tint:colors[0],detail:"8-hour target")}
                VStack(alignment:.leading,spacing:13){
                    Text("Main sleep").font(.title2.bold())
                    line("Bedtime → wake",clockText(readings["start"])+" → "+clockText(readings["end"]))
                    line("Time asleep",duration(day.sleep))
                    line("Sleep period",duration(readings["period"]))
                    line("Efficiency",formatted(readings["efficiency"],"%"))
                    line("Awake periods",formatted(readings["wakes"]))
                    line("Shortfall to goal",duration(day.sleep.map{max(0,480-$0)}))
                }.frame(minWidth:390)
            }.panel()
            VStack(alignment:.leading,spacing:16){
                Text("Sleep stages").font(.title2.bold())
                sleepBar
                HStack{
                    ForEach(0..<4,id:\.self){i in
                        VStack(alignment:.leading,spacing:6){
                            Text(stages[i]).font(.caption.bold()).tracking(1).foregroundStyle(stageColors[i])
                            Text(duration(readings[stages[i]])).font(.title2.bold())
                        }.frame(maxWidth:.infinity,alignment:.leading)
                    }
                }
                if let deep=readings["DEEP"],let rem=readings["REM"] {line("Restorative sleep • Deep + REM",duration(deep+rem))}
            }.panel()
            VStack(alignment:.leading,spacing:12){
                Text("Sleep consistency • 7 days").font(.headline)
                line("Average sleep",duration(average(week.compactMap{$0.sleep})))
                line("Average bedtime change",duration(timingSpread(week.compactMap{$0.metrics["start"]})))
                line("Average wake time change",duration(timingSpread(week.compactMap{$0.metrics["end"]})))
                Text("Timing compares successive recorded nights. At least three recorded times are needed.").foregroundStyle(.secondary)
            }.panel()
        }
    }
    func openSpan(){
        model.ageText=lastEntry?.age.map{String($0)} ?? ""
        model.paceText=lastEntry?.pace.map{String($0)} ?? ""
        model.massText=lastEntry?.lean.map{String($0)} ?? ""
        model.spanEditor=true
    }
    var spanForm:some View {
        let a=Double(model.ageText),p=Double(model.paceText),l=Double(model.massText)
        let valid=(model.ageText.isEmpty || (0.1...150).contains(a ?? -1)) && (model.paceText.isEmpty || (-1...3).contains(p ?? -2)) && (model.massText.isEmpty || (0.1...100).contains(l ?? -1))
        return VStack(alignment:.leading,spacing:16){
            Text("Log Healthspan").font(.title.bold())
            Text(day.date.formatted(date:.long,time:.omitted))
            Text("Enter only readings you already have. Leave fields blank to clear them. Entries last for this session.").fixedSize(horizontal:false,vertical:true)
            HStack{Text("WHOOP Age");Spacer();TextField("Years",text:$model.ageText).frame(width:130)}
            HStack{Text("Pace of Aging");Spacer();TextField("−1 to 3",text:$model.paceText).frame(width:130)}
            HStack{Text("Lean body mass");Spacer();TextField("Percentage",text:$model.massText).frame(width:130)}
            if !valid {Text("Check the numeric ranges and use a decimal point.").foregroundStyle(.orange)}
            HStack{
                Button("Cancel"){model.spanEditor=false}
                Spacer()
                Button("Save entry"){
                    model.entries[day.date]=(a==nil && p==nil && l==nil) ? nil:SpanEntry(age:a,pace:p,lean:l)
                    model.spanEditor=false
                }.buttonStyle(.borderedProminent).disabled(!valid)
            }
        }.padding(26).frame(width:420)
    }
    var spanPage:some View {
        VStack(alignment:.leading,spacing:16){
            HStack{
                Text("WHOOP readings").font(.title2.bold())
                Text("MANUAL").font(.caption.bold()).tracking(1).foregroundStyle(colors[3])
                Spacer()
                Button(lastEntry==nil ? "Log readings":"Edit readings"){openSpan()}.buttonStyle(.borderedProminent)
            }
            HStack(spacing:14){
                ForEach(0..<3,id:\.self){i in
                    VStack(alignment:.leading,spacing:10){
                        Text(["WHOOP Age","Pace of Aging","Lean body mass"][i]).font(.headline)
                        Text(formatted([lastEntry?.age,lastEntry?.pace,lastEntry?.lean][i],[" yr","×","%"][i])).font(.largeTitle.bold()).foregroundStyle([colors[3],colors[2],colors[0]][i])
                    }.frame(maxWidth:.infinity,alignment:.leading).panel()
                }
            }
            Text("Fitbit Air does not supply WHOOP’s age scores. Enter them from your WHOOP report if available. Manual entries clear when you switch sources or quit.").foregroundStyle(.secondary).fixedSize(horizontal:false,vertical:true)
            Text("Your week").font(.title2.bold())
            Text("Based on available readings through the selected date. No missing days are counted as zero.").foregroundStyle(.secondary)
            HStack(alignment:.top,spacing:14){
                VStack(alignment:.leading,spacing:14){
                    Text("Sleep & recovery").font(.headline).foregroundStyle(colors[0])
                    line("Average sleep",duration(average(week.compactMap{$0.sleep})))
                    line("Bedtime change",duration(timingSpread(week.compactMap{$0.metrics["start"]})))
                    line("Resting heart rate",formatted(average(week.compactMap{$0.pulse})," bpm"))
                    line("Average HRV",formatted(average(week.compactMap{$0.hrv})," ms"))
                }.panel()
                VStack(alignment:.leading,spacing:14){
                    Text("Movement").font(.headline).foregroundStyle(colors[1])
                    line("Average daily steps",formatted(average(week.compactMap{$0.steps})?.rounded()))
                    line("Strength training",duration(weekSum("strength")))
                    line("Active Zone Minutes",formatted(weekSum("active-zone-minutes")))
                    line("Peak zone minutes",formatted(weekSum("Peak")))
                }.panel()
            }
            if !model.entries.isEmpty {
                Text("Manual history").font(.headline)
                ForEach(model.entries.keys.sorted(by:>),id:\.self){date in
                    if let entry=model.entries[date] {
                        Button{if let i=model.days.firstIndex(where:{$0.date==date}){model.index=i}} label:{
                            line(date.formatted(date:.abbreviated,time:.omitted),"Age "+formatted(entry.age)+"   ·   Pace "+formatted(entry.pace,"×")+"   ·   Lean "+formatted(entry.lean,"%")).panel()
                        }
                    }
                }
            }
        }
    }
    func weekSum(_ key:String)->Double? {
        let a=week.compactMap{$0.metrics[key]}
        return a.isEmpty ? nil:a.reduce(0,+)
    }
}
