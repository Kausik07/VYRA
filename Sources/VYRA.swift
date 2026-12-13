import SwiftUI
import Charts
import UniformTypeIdentifiers

func demo()->[Day] {
    dates().enumerated().map { i,d in
        let x=Double(i)
        let minutes=419+41*sin(x*1.36)
        var item=Day(date:d.date,sleep:minutes,hrv:62+14*sin(x*1.1),pulse:56-4*cos(x*1.3),active:40+19*cos(x*1.1),steps:8500+3100*cos(x*1.1))
        item.metrics=["daily-oxygen-saturation":97+sin(x),"daily-respiratory-rate":14.3+cos(x),"daily-sleep-temperature-derivations":33.5+0.3*sin(x),"delta":0.3*sin(x),"total-calories":2100+320*cos(x),"distance":6.8+2.2*cos(x),"low":46,"high":152,"heart-rate":76,"period":minutes+31,"efficiency":100*minutes/(minutes+31),"AWAKE":31,"DEEP":82,"REM":103,"LIGHT":minutes-185,"wakes":4,"start":1390+23*sin(x),"end":(1390+23*sin(x)+minutes+31).truncatingRemainder(dividingBy:1440),"FatBurn":18,"Cardio":22,"Peak":6,"active-zone-minutes":46]
        if i%3==2 {item.workouts=[("Strength training",38),("Walking",19)];item.metrics["strength"]=38}
        else {item.workouts=[("Walking",30)]}
        item.metrics["exercise"]=Double(item.workouts.count)
        return item
    }
}
func scores(_ days:[Day],_ i:Int)->[Double?] {
    let d = days[i]
    let prev = days[max(0,i-14)..<i]
    let h = prev.compactMap{$0.hrv}, r = prev.compactMap{$0.pulse}
    let sleep = d.sleep.map{min(100,$0/4.8)}
    var recovery:Double?
    if h.count>=7,r.count>=7,let v=d.hrv,let p=d.pulse,let s=sleep {
        let baseline = h.reduce(0,+)/Double(h.count)
        let change = r.reduce(0,+)/Double(r.count)-p
        if baseline>0 {recovery = min(100,max(0,70+70*(v/baseline-1)+2*change+0.4*(s-90)))}
    }
    return [sleep,recovery,d.active.map{21*(1-exp(-$0/55))},d.hrv,d.pulse,d.steps]
}
let labels = ["Sleep","Recovery","Strain","HRV","Resting heart rate","Steps"]
let colors = [0xA4C7FF,0x35EE91,0x24ADFF,0xBC9BFF,0xFF718B,0x5BE0C7].map(rgb)
let units = ["%","%",""," ms"," bpm",""]
func value(_ x:Double?,_ k:Int)->String {
    guard let x else {return "—"}
    return (k==2 ? String(format:"%.1f",x) : Int(x.rounded()).formatted())+units[k]
}
extension View {
    func panel()->some View {padding(16).background(rgb(0x191E27),in:RoundedRectangle(cornerRadius:16)).overlay(RoundedRectangle(cornerRadius:16).strokeBorder(rgb(0x292F39)))}
}
@MainActor final class Model:ObservableObject {
    @Published var entries:[Date:SpanEntry]=[:]
    @Published var rating:[Date:Int]=[:]
    @Published var spanEditor=false
    @Published var ageText=""
    @Published var paceText=""
    @Published var massText=""
    @Published var tab = CommandLine.arguments.contains("--fitbit") ? 6 : 0
    @Published var detailMetric = false
    @Published var adding = false
    @Published var notes:[Date:String] = [:]
    @Published var draft = ""
    @Published var local=false
    @Published var days = demo()
    @Published var index = 29
    @Published var metric = 1
    @Published var period = 14
    @Published var airIndex=0
    @Published var issues:[String:String]=[:]
    @Published var progress=""
    @Published var updated:Date?
    @Published var busy = false
    @Published var setup = CommandLine.arguments.contains("--setup")
    @Published var copied=false
    @Published var error = ""
    private var reviewed=false
    private var grant:GoogleGrant?
    private var current:GoogleSession?
    private var lastStart:Date?
    private let keychain=VYRAKeychain()
    @Published var saved=false
    @Published var needsConsent=false
    @Published var accessLimit:Date?
    @Published var pendingRestore=false
    @Published var warning=""
    var accountActive:Bool { saved && !local }
    var actionTitle:String {needsConsent ? "Reconnect Google" : pendingRestore ? "Retry sign-in" : saved ? "Sync now":"Connect Google account"}

    func resetPrivateData(){
        notes=[:];entries=[:];rating=[:];draft="";ageText="";paceText="";massText=""
        index=29;issues=[:];updated=nil;airIndex=0
    }
    func openVYRA(){
        guard !reviewed else{return}
        reviewed=true
        if !setup {restore()}
    }
    func restore(){
        guard !busy else{return}
        busy=true
        pendingRestore=true
        progress="Checking Keychain…"
        days=dates()
        Task {
            do{
                let previous=try await keychain.load()
                pendingRestore=false
                guard let previous else {
                    busy=false;days=demo();warning=""
                    return
                }
                remember(previous)
                busy=false
                sync()
            } catch {
                busy=false
                warning=error.localizedDescription
            }
        }
    }
    func reopen(){
        guard reviewed,!busy,!setup,!local,!needsConsent,!adding,!spanEditor,!detailMetric else{return}
        if let lastStart,Date().timeIntervalSince(lastStart)<2 {return}
        if pendingRestore {restore()}
        else if saved {sync()}
    }
    private func remember(_ item:GoogleGrant) {
        grant=item;saved=true;accessLimit=item.validUntil
        needsConsent=false;pendingRestore=false
    }
    private func accept(_ session:GoogleSession) async throws {
        if grant != session.grant {
            progress="Saving sign-in in Keychain…"
            try await keychain.save(session.grant)
        }
        remember(session.grant)
        current=session
    }
    func connect(_ file:URL?){
        guard !busy else{return}
        if let file {
            do {
                let json=try JSONSerialization.jsonObject(with:Data(contentsOf:file)) as? Object
                guard let desktop=json?["installed"] as? Object else {throw SignInProblem.invalidClient}
                sync(authorization:try DesktopClient(desktop))
            }catch{self.error=error.localizedDescription}
        } else if pendingRestore {restore()}
        else if needsConsent,let grant {sync(authorization:grant.client)}
        else if saved {sync()}
        else {setup=true}
    }
    private func sync(authorization:DesktopClient?=nil){
        guard !busy else{return}
        lastStart=Date()
        busy=true;warning=""
        progress=authorization==nil ? "Connecting to Google…":"Waiting for Google…"
        let switching=local || !saved || authorization != nil
        if !local && !saved {days=dates()}
        Task {
            defer{busy=false;progress=""}
            do{
                if let authorization {
                    let session=try await signIn(authorization)
                    try await accept(session)
                }
                guard let existing=grant else {throw SignInProblem.noOfflineAccess}
                if switching {
                    resetPrivateData()
                    days=dates()
                    local=false
                }
                if current?.usable() != true {
                    try await accept(try await renewSession(existing))
                }
                guard let access=current?.access else {throw SignInProblem.grantExpired}
                let report:SyncReport
                do {
                    report=try await syncHealth(access){self.progress=$0}
                }catch SignInProblem.unauthorized {
                    guard let stored=grant else {throw SignInProblem.grantExpired}
                    current=nil
                    let next=try await renewSession(stored)
                    try await accept(next)
                    report=try await syncHealth(next.access){self.progress=$0}
                }
                let chosenDate=days[index].date
                let latest=index==29
                days=report.days
                index=latest ? 29:(days.firstIndex(where:{$0.date==chosenDate}) ?? 29)
                issues=report.issues;updated=Date()
                if days.allSatisfy({$0.metrics.isEmpty}) {warning="No readings returned. Check phone sync and Google permissions."}
                else if !issues.isEmpty {warning="Some metrics could not sync. Open Fitbit Air to see which readings need attention."}
            } catch {
                if !saved && !local {days=demo()}
                if let problem=error as? SignInProblem, saved, problem == .grantExpired || problem == .unauthorized {
                    current=nil;needsConsent=true
                }
                warning=error.localizedDescription
            }
        }
    }
    func disconnect(){
        guard !busy else{return}
        busy=true;progress="Removing sign-in…"
        Task {
            defer{busy=false;progress=""}
            do {
                try await keychain.clear()
                grant=nil;current=nil;saved=false;accessLimit=nil;needsConsent=false;pendingRestore=false
                warning=""
                if !local {resetPrivateData();days=demo()}
            } catch {self.error=error.localizedDescription}
        }
    }

}
struct Dashboard:View {
    @StateObject var model = Model()
    var day:Day {model.days[model.index]}
    var values:[Double?] { scores(model.days,model.index) }
    @AppStorage("vyra.goal") private var goal = 8000
    var accent:Color { (values[1] ?? 80) < 34 ? .red : (values[1] ?? 80) < 67 ? .yellow : colors[1] }
    func show(_ k:Int){ model.metric=k;model.detailMetric=true }
    var source:String {model.local ? "Local CSV" : model.pendingRestore ? "Keychain" : model.needsConsent ? "Reconnect" : model.saved ? "Google Health":"Sample data"}
    var body:some View {
        HStack(spacing:0){
            VStack(alignment:.leading,spacing:6){
                HStack(spacing:9){
                    VYRAMark().frame(width:32,height:28)
                    Text("VYRA").font(.system(size:20,weight:.heavy,design:.rounded)).tracking(2.5)
                }.padding(.leading,10).padding(.bottom,30)
                nav(0,"house.fill","Home")
                nav(7,"heart.text.square.fill","Health")
                nav(8,"moon.stars.fill","Sleep")
                nav(9,"hourglass","Healthspan")
                nav(1,"chart.xyaxis.line","Trends")
                nav(2,"scope","My Plan")
                nav(4,"book.closed","Journal")
                Spacer()
                nav(5,"waveform.path.ecg","Live pulse")
                nav(6,"applewatch","Fitbit Air")
                nav(3,"slider.horizontal.3","Data sources")
                Divider().padding(.vertical,8)
                HStack{Circle().fill(model.accountActive ? colors[1]:colors[0]).frame(width:7,height:7);Text(model.busy && !model.local ? "Syncing…":source).font(.callout.weight(.medium))}.padding(.leading,12)
            }.padding(.horizontal,14).padding(.vertical,24).frame(width:184).background(rgb(0x10131A))
            Divider()
            VStack(spacing:18){
                HStack {
                    Text(["Overview","Trends","My Plan","Data sources","Journal","Live pulse","Fitbit Air","Health Monitor","Sleep","Healthspan"][model.tab]).font(.system(size:25,weight:.bold))
                    Spacer()
                    if model.tab != 5 {
                        HStack(spacing:10){
                            Button{model.index-=1} label:{Image(systemName:"chevron.left")}.disabled(model.index==0)
                            Button{model.index=29} label:{Text(cal.isDateInToday(day.date) ? "TODAY" : day.date.formatted(.dateTime.month(.abbreviated).day().year()).uppercased()).font(.system(size:12,weight:.bold)).tracking(1.1).frame(width:126)}.help("Latest day")
                            Button{model.index+=1} label:{Image(systemName:"chevron.right")}.disabled(model.index==29)
                        }.padding(.horizontal,14).padding(.vertical,9).background(.white.opacity(0.06),in:Capsule())
                    }
                    Spacer()
                    if model.busy {ProgressView().controlSize(.small);Text(model.progress).font(.caption)}
                    else if model.needsConsent || model.pendingRestore {
                        Button(model.actionTitle){model.connect(nil)}.foregroundStyle(colors[0])
                    } else if model.accountActive {
                        Button{model.connect(nil)} label:{Label(model.updated?.formatted(date:.omitted,time:.shortened) ?? "Sync",systemImage:"arrow.triangle.2.circlepath").foregroundStyle(colors[1])}.help("Refresh Google Health")
                    } else {Button{model.connect(nil)} label:{Label(model.saved ? "Sync Fitbit Air":"Connect Fitbit Air",systemImage:"link").foregroundStyle(colors[0])}}
                }
                if !model.warning.isEmpty {
                    HStack {
                        Image(systemName:"exclamationmark.triangle.fill").foregroundStyle(.orange)
                        Text(model.warning).fixedSize(horizontal:false,vertical:true)
                        Spacer()
                        Button(model.needsConsent ? "Reconnect Google":"Retry"){model.connect(nil)}.buttonStyle(.bordered).disabled(model.busy)
                    }.panel()
                }
                ScrollView {
                    if model.busy && model.updated==nil && !model.local {
                        VStack(spacing:18) {
                            ProgressView()
                            Text(model.progress).font(.title3.bold())
                            Text("Your 30-day dashboard will appear when the sync finishes.").foregroundStyle(.secondary)
                        }.frame(maxWidth:.infinity).padding(.top,120)
                    }else{content}
                }.id(model.tab)
            }.padding(.horizontal,26).padding(.top,22).padding(.bottom,12)
        }.buttonStyle(.plain).frame(minWidth:1000,minHeight:710).background(LinearGradient(colors:[rgb(0x19212C),rgb(0x0C0F15),rgb(0x090C11)],startPoint:.top,endPoint:.bottom)).preferredColorScheme(.dark)
        .sheet(isPresented:$model.spanEditor){spanForm}
        .sheet(isPresented:$model.adding){
            VStack(alignment:.leading,spacing:16){
                Text("Daily note").font(.title.bold())
                Text("Notes stay in memory for this session.").foregroundStyle(.secondary)
                TextEditor(text:$model.draft).frame(width:320,height:100)
                HStack{Button("Cancel"){model.adding=false};Spacer();Button("Save"){model.notes[day.date]=model.draft;model.adding=false}.keyboardShortcut(.defaultAction)}
            }.padding(24)
        }
        .sheet(isPresented:$model.detailMetric){
            VStack(spacing:22){
                HStack{Text(labels[model.metric].uppercased()).font(.title2.bold());Spacer();Button("Done"){model.detailMetric=false}.keyboardShortcut(.defaultAction)}
                Text(value(values[model.metric],model.metric)).font(.system(size:48,weight:.bold)).foregroundStyle(colors[model.metric])
                Text(day.date.formatted(.dateTime.weekday(.wide).month().day())).foregroundStyle(.secondary)
                trend
            }.padding(24).frame(width:520,height:490)
        }
        .alert("VYRA",isPresented:Binding(get:{!model.error.isEmpty},set:{_ in model.error=""})){Button("OK"){model.error=""}} message:{Text(model.error)}
        .sheet(isPresented:$model.setup){
            googleSetup
        }
        .onAppear {model.openVYRA()}
        .onReceive(NotificationCenter.default.publisher(for:.vyraReopened)){_ in model.reopen()}
    }
    var googleSetup:some View {
        VStack(alignment:.leading,spacing:16){
            Label("Connect Fitbit Air",systemImage:"heart.text.square.fill").font(.title.bold()).foregroundStyle(colors[1])
            Text("Use the same Google Cloud project throughout. If you already have your Desktop app JSON, skip to the last step.").fixedSize(horizontal:false,vertical:true)
            setupStep("1","Enable Google Health API","apis/library/health.googleapis.com","Select or create a project named VYRA, then click Enable.")
            setupStep("2","Configure Google Auth Platform","auth/overview","Choose Get started if prompted. Enter VYRA, your support and contact email, and External as the audience. Review Google’s terms before creating.")
            setupStep("3","Add your test account","auth/audience","Keep the app in Testing. Under Test users, add the Google account connected to your Fitbit Air and save.")
            setupStep("4","Set read-only permissions","auth/scopes","Choose Add or remove scopes. Paste the four scopes below into Manually add scopes, then add, update and save.")
            HStack{
                Text("Activity, sleep, health metrics and irregular rhythm notifications").font(.caption).foregroundStyle(.secondary)
                Spacer()
                Button(model.copied ? "Copy scopes again":"Copy four scopes"){
                    let paste=NSPasteboard.general
                    paste.clearContents()
                    model.copied=paste.setString(healthScopes.joined(separator:"\n"),forType:.string)
                }.buttonStyle(.bordered)
            }.padding(.leading,36)
            setupStep("5","Create Desktop app client","auth/clients/create","Select Desktop app, name it VYRA for Mac, then create it and download the JSON. Keep this file private.")
            Divider()
            Text("Select your JSON below. Sign in with your Fitbit account in the browser and approve access to start a 30-day sync. Your sign-in stays in Keychain for automatic sync on launch. Readings stay in memory. Other Google wearables on the account may be included.").font(.callout).fixedSize(horizontal:false,vertical:true)
            HStack{
                Button("Cancel"){model.setup=false}.buttonStyle(.bordered)
                Spacer()
                Button("Choose client JSON and sign in…"){
                    model.setup=false
                    DispatchQueue.main.async {
                        let panel=NSOpenPanel()
                        panel.title="Choose VYRA’s Desktop OAuth client JSON"
                        panel.allowedContentTypes=[.json]
                        panel.directoryURL=FileManager.default.urls(for:.downloadsDirectory,in:.userDomainMask).first
                        if panel.runModal() == .OK,let url=panel.url {model.connect(url)}
                    }
                }.buttonStyle(.borderedProminent)
            }
        }.padding(24).frame(width:570).background(rgb(0x191E27)).preferredColorScheme(.dark)
    }
    func setupStep(_ number:String,_ name:String,_ path:String,_ hint:String)->some View {
        HStack(alignment:.top,spacing:12){
            Text(number).font(.headline).foregroundStyle(colors[1]).frame(width:24,height:24).background(colors[1].opacity(0.12),in:Circle())
            VStack(alignment:.leading,spacing:4){
                Button{NSWorkspace.shared.open(URL(string:"https://console.cloud.google.com/"+path)!)} label:{Label(name,systemImage:"arrow.up.right.square").font(.headline).foregroundStyle(colors[0])}.buttonStyle(.plain)
                Text(hint).font(.callout).fixedSize(horizontal:false,vertical:true)
            }
        }
    }
    var trend:some View {
            VStack {
                HStack {
                    Text(labels[model.metric]+" trend").font(.title2.bold())
                    Spacer()
                    Picker("Range",selection:$model.period){ForEach([7,14,30],id:\.self){p in Text("\(p) days").tag(p)}}.labelsHidden().pickerStyle(.segmented).frame(width:230)
                }
                Chart {
                    ForEach(max(0,model.index-model.period+1) ... model.index,id:\.self){i in
                        if let y = scores(model.days,i)[model.metric] {
                            BarMark(x:.value("Day",model.days[i].date,unit:.day),y:.value(labels[model.metric],y),width:.ratio(0.58))
                                .foregroundStyle(colors[model.metric].gradient).cornerRadius(4)
                                .annotation(position:.top){if model.period<=14 {Text(value(y,model.metric)).font(.caption2)}}
                        }
                    }
                }.chartXScale(domain:model.days[max(0,model.index-model.period+1)].date...dayOffset(day.date,1)).frame(minHeight:130).padding(.top,15)
                Text(["Time asleep as a percentage of an 8-hour goal.","Estimate using sleep, HRV and resting pulse. Requires 7 prior readings within 14 days.","Estimated from active minutes on a 0–21 scale.","Overnight heart rate variability in milliseconds.","Daily resting pulse in beats per minute.","Steps recorded by your wearable."][model.metric]).foregroundStyle(.secondary).font(.callout)
            }.panel()
    }
    func nav(_ i:Int,_ icon:String,_ title:String)->some View {
        Button{model.tab=i} label:{
            HStack(spacing:11){Image(systemName:icon).frame(width:18);Text(title).font(.headline).lineLimit(1).minimumScaleFactor(0.85);Spacer(minLength:0)}
                .padding(12).background(model.tab==i ? colors[1].opacity(0.12):.clear,in:RoundedRectangle(cornerRadius:10))
                .foregroundStyle(model.tab==i ? colors[1]:rgb(0xACB5C6)).contentShape(Rectangle())
        }
    }
    var content:some View {
        VStack(alignment:.leading,spacing:16){
            switch model.tab {
            case 1:
                Picker("Metric",selection:$model.metric){ForEach(0..<6,id:\.self){k in Text(labels[k]).tag(k)}}.pickerStyle(.segmented).labelsHidden()
                trend.frame(height:340)
                metrics
            case 2:plan
            case 3:settings
            case 6:fitbit
            case 5: LivePulse()
            case 4:
                Text("Perceived stress • self-reported").font(.headline)
                stressButtons
                Button("Add or edit note"){edit()}.buttonStyle(.borderedProminent)
                Text("Notes stay in memory for this session.").foregroundStyle(.secondary)
                ForEach(model.notes.keys.sorted(by:>),id:\.self){d in
                    if let note=model.notes[d],!note.isEmpty {
                        Button{if let i=model.days.firstIndex(where:{$0.date==d}){model.index=i;edit()}} label:{
                            VStack(alignment:.leading,spacing:8){Text(d.formatted(date:.long,time:.omitted)).foregroundStyle(colors[1]);Text(note)}.frame(maxWidth:.infinity,alignment:.leading).panel()
                        }
                    }
                }
            case 7:healthPage
            case 8:sleepPage
            case 9:spanPage
            default:homePage
            }
        }.frame(maxWidth:.infinity,alignment:.leading).padding(.bottom,16)
    }
    func edit(){model.draft=model.notes[day.date] ?? "";model.adding=true}
    var metrics:some View {
        VStack(spacing:12){
            ForEach(0..<2,id:\.self){r in
                HStack(spacing:12){ForEach(0..<3,id:\.self){c in tile([1,2,0,3,4,5][3*r+c])}}
            }
        }
    }
    func tile(_ k:Int)->some View {
        let tint=k==1 ? accent:colors[k]
        let series=(max(0,model.index-13)...model.index).map{scores(model.days,$0)[k]}
        return Button{show(k)} label:{
            VStack(alignment:.leading,spacing:9){
                HStack{
                    Image(systemName:["moon.fill","arrow.triangle.2.circlepath","bolt.fill","waveform.path.ecg","heart.fill","shoeprints.fill"][k]).foregroundStyle(tint)
                    Text(labels[k]).font(.headline).foregroundStyle(rgb(0xB6BECC))
                    Spacer()
                    Image(systemName:"chevron.right").font(.caption2).foregroundStyle(.secondary)
                }
                Text(value(values[k],k)).font(.system(size:27,weight:.semibold,design:.rounded)).monospacedDigit()
                Spark(series:series,tint:tint).frame(height:30)
            }.frame(maxWidth:.infinity).panel()
        }
    }
    func loadCSV(){
        let panel=NSOpenPanel()
        panel.allowedContentTypes=[.commaSeparatedText,.plainText]
        guard panel.runModal() == .OK,let url=panel.url else {return}
        do{
            let fresh=try localDays(String(contentsOf:url,encoding:.utf8))
            model.resetPrivateData();model.days=fresh;model.local=true;model.warning="";model.tab=0
        }catch{model.error=error.localizedDescription}
    }
    func heading(_ s:String)->some View {Text(s).font(.title2.bold()).frame(maxWidth:.infinity,alignment:.leading).padding(.top,6)}
    func row(_ icon:String,_ title:String,_ subtitle:String,_ k:Int)->some View {
        Button{show(k)} label:{
            HStack(spacing:13){
                Image(systemName:icon).font(.title3).foregroundStyle(colors[k]).frame(width:24)
                Text(title).font(.headline)
                Spacer()
                Text(subtitle).font(.body.bold())
                Image(systemName:"chevron.right").font(.caption).foregroundStyle(.secondary)
            }.contentShape(Rectangle())
        }
    }
    var outlook:String {
        guard let score=values[1] else {return "Recovery needs sleep data and seven previous HRV and resting pulse readings."}
        return "Estimated recovery is \(Int(score.rounded()))%. "+(day.sleep.map{ $0>=480 ? "You met your 8-hour sleep goal." : "You slept \(480-Int($0)) minutes less than your 8-hour goal." } ?? "")
    }
    var goalCard:some View {
        Button{if model.tab==2 {show(5)} else {model.tab=2}} label:{
            VStack(spacing:12){
                HStack{Text("Steps").font(.headline);Spacer();Text(value(day.steps,5)+" / "+goal.formatted());Image(systemName:"chevron.right").font(.caption)}
                GeometryReader { geo in Capsule().fill(.white.opacity(0.1)).overlay(alignment:.leading){ Capsule().fill(colors[2]).frame(width:geo.size.width*min(1,(day.steps ?? 0)/Double(goal))) } }.frame(height:5)
            }.panel()
        }
    }
    var plan:some View {
        Group{
            heading("Step goal")
            goalCard
            Stepper("Daily goal   \(goal.formatted()) steps",value:$goal,in:500...50000,step:500).panel()
            row("moon.fill","Sleep goal","8 hours",0).panel()
        }
    }
    var fitbit:some View {
        VStack(alignment:.leading,spacing:14) {
            HStack{
                Label("Google Health",systemImage:"heart.text.square.fill").font(.title3.bold()).foregroundStyle(colors[1])
                Spacer()
                if model.busy {ProgressView().controlSize(.small);Text(model.progress)}
                else {Button(model.actionTitle){model.connect(nil)}.buttonStyle(.borderedProminent)}
            }
            if model.accountActive && model.updated==nil {
                Text("Waiting for your first successful sync.").foregroundStyle(.secondary)
            } else if !model.accountActive {
                Text("Sync your Air with the Google Health app on your phone first. VYRA can then read up to 30 days of data from Fitbit and Pixel wearables on that account.").fixedSize(horizontal:false,vertical:true)
                Text("After connecting, select any metric to explore its history.").foregroundStyle(.secondary)
            } else {
                let available=airMetrics.filter{m in model.days.contains{$0.metrics[m.key] != nil} && model.issues[m.key]==nil}.count
                HStack(spacing:12){
                    ForEach(0..<3,id:\.self){n in
                        VStack(alignment:.leading,spacing:6){
                            Text(["With readings","No readings","Sync issues"][n]).foregroundStyle(.secondary)
                            Text(String([available,airMetrics.count-available-model.issues.count,model.issues.count][n])).font(.title.bold()).foregroundStyle([colors[1],colors[0],Color.orange][n])
                        }.frame(maxWidth:.infinity,alignment:.leading).panel()
                    }
                }
                Text("Auto-sync on open   •   Last refreshed "+(model.updated?.formatted(date:.abbreviated,time:.shortened) ?? "—")+"   •   30 days   •   Google and Fitbit wearables").foregroundStyle(.secondary)
            }
            if model.accountActive {
                let item=airMetrics[model.airIndex]
                VStack(alignment:.leading,spacing:10){
                    Picker("Trend",selection:$model.airIndex){
                        ForEach(airMetrics.indices,id:\.self){i in Text(airMetrics[i].title).tag(i)}
                    }
                    Text("Daily values in "+item.unit+" through the selected date").foregroundStyle(.secondary)
                    if model.days.prefix(model.index+1).contains(where:{$0.metrics[item.key] != nil}) {
                        Chart {
                            ForEach(0...model.index,id:\.self){i in
                                if let y=model.days[i].metrics[item.key] {
                                    PointMark(x:.value("Day",model.days[i].date),y:.value(item.title,y)).foregroundStyle(colors[1])
                                }
                            }
                        }.chartXScale(domain:dayOffset(model.days[0].date,-1)...dayOffset(day.date,1)).frame(height:135)
                    }else{Text("No values for these dates.").foregroundStyle(.secondary)}
                    if let message=model.issues[item.key] {Text(message).foregroundStyle(.orange).fixedSize(horizontal:false,vertical:true)}
                }.panel()
            }
            HStack{Text("Daily readings").font(.title2.bold());Spacer();Text("\(airMetrics.count) data types").foregroundStyle(.secondary)}
            Text("Rows show the selected day. Mini charts cover the latest 14 days through that date. A dash means no reading for the day.").foregroundStyle(.secondary)
            ForEach(airMetrics.indices,id:\.self){i in
                let m=airMetrics[i]
                Button{model.airIndex=i} label:{
                    HStack{
                        Text(m.title).foregroundStyle(model.airIndex==i ? colors[1]:.white)
                        Spacer()
                        if model.accountActive && model.issues[m.key] != nil {Text("Sync issue").foregroundStyle(.orange)}
                        if model.accountActive {
                            Spark(series:model.days[max(0,model.index-13)...model.index].map{$0.metrics[m.key]},tint:colors[2]).frame(width:84,height:22)
                        }
                        Text(m.display(day.metrics[m.key])).bold().frame(minWidth:125,alignment:.trailing)
                        Image(systemName:"chart.xyaxis.line").foregroundStyle(.secondary)
                    }.contentShape(Rectangle())
                }.disabled(!model.accountActive)
                Divider()
            }
        }
    }
    var accountUI:some View {
        VStack(alignment:.leading,spacing:12){
            HStack {
                Label(savedTitle,systemImage:model.needsConsent ? "exclamationmark.triangle":"key.fill").font(.headline)
                Spacer()
                if model.busy {ProgressView().controlSize(.small);Text(model.progress)}
                else {
                    Button(model.actionTitle){model.connect(nil)}.buttonStyle(.borderedProminent)
                    if model.saved {Button("Disconnect",role:.destructive){model.disconnect()}.buttonStyle(.bordered)}
                }
            }
            if model.saved {
                Text("VYRA uses your login Keychain to sync the latest 30 days each time you open it. Disconnect removes the saved sign-in from this Mac.").fixedSize(horizontal:false,vertical:true)
                if let limit=model.accessLimit {
                    Text("Google access until "+limit.formatted(date:.long,time:.shortened)+". Reconnect when prompted.").foregroundStyle(.secondary)
                }else{
                    Text("If your Google project is in Testing, you’ll need to sign in again after seven days.").foregroundStyle(.secondary)
                }
                if model.local {Text("Local CSV is active for this session. Sync now or reopen VYRA to return to Google Health.")}
            }else{
                Text("Approve read-only access in your browser. VYRA saves the Google refresh token and desktop client in your Mac’s login Keychain.").foregroundStyle(.secondary)
            }
        }
    }
    var savedTitle:String {model.needsConsent ? "Google consent needed":model.saved ? "Auto-sync on open":"Google Health"}
    var settings:some View {
        VStack(alignment:.leading,spacing:18){
            heading("Fitbit Air")
            Text(source).font(.headline)
            Text("Import up to 30 days of daily readings from a CSV file. The most recent date becomes the last day on the dashboard. Switching sources clears notes, stress ratings and manual Healthspan entries.")
            Button("Import local CSV"){loadCSV()}.buttonStyle(.borderedProminent).disabled(model.busy)
            if model.local && !model.saved {Button("Return to sample data"){model.local=false;model.days=demo();model.resetPrivateData()}.buttonStyle(.bordered).disabled(model.busy)}
            Divider()
            accountUI
            Text("Sleep uses an 8-hour goal. Recovery compares HRV and resting pulse with your recent readings and includes sleep. Strain uses active minutes. These experimental scores are independent of WHOOP.").foregroundStyle(.secondary)
        }.panel()
    }
}
extension Notification.Name {
    static let vyraReopened=Notification.Name("local.vyra.community.reopen")
}
final class VYRADelegate:NSObject,NSApplicationDelegate {
    func applicationShouldHandleReopen(_ sender:NSApplication,hasVisibleWindows flag:Bool)->Bool {
        NotificationCenter.default.post(name:.vyraReopened,object:nil)
        return true
    }
}
@main struct VYRA:App {
    @NSApplicationDelegateAdaptor(VYRADelegate.self) var appDelegate
    var body:some Scene {Window("VYRA",id:"vyra"){Dashboard()}.defaultSize(width:1160,height:850)}
}
