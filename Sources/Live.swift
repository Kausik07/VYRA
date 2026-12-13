import SwiftUI
import CoreBluetooth

// Bluetooth Heart Rate Measurement. Never infer interbeat intervals from BPM.
struct HeartSample {
    let bpm:Int
    let intervals:[Double]
    init?(_ data:Data){
        let b=Array(data)
        guard let flags=b.first,flags & 6 != 4 else{return nil}
        let wide=flags & 1 != 0
        var cursor=wide ? 3:2
        guard b.count>=cursor else{return nil}
        func word(_ i:Int)->Int {Int(b[i])+256*Int(b[i+1])}
        bpm=wide ? word(1):Int(b[1])
        guard bpm>0 else{return nil}
        if flags & 8 != 0 {cursor+=2}
        guard cursor<=b.count else{return nil}
        if flags & 16 == 0 {intervals=[];return}
        guard cursor<b.count,(b.count-cursor).isMultiple(of:2) else{return nil}
        let ticks=stride(from:cursor,to:b.count,by:2).map(word)
        intervals=ticks.contains(0) ? []:ticks.map{Double($0)*1000/1024}
    }
}
struct IntervalWindow {
    private(set) var beats:[Double]=[]
    mutating func receive(_ sample:HeartSample?){
        guard let sample,!sample.intervals.isEmpty else {beats=[];return}
        beats=Array((beats+sample.intervals).suffix(60))
    }
    var rmssd:Double? {
        guard beats.count>=30 else{return nil}
        var sum=0.0
        for i in 1..<beats.count {
            let delta=beats[i]-beats[i-1]
            sum+=delta*delta
        }
        return sqrt(sum/Double(beats.count-1))
    }
}

final class PulseReceiver:NSObject,ObservableObject,CBCentralManagerDelegate,CBPeripheralDelegate {
    private let service=CBUUID(string:"180D")
    private let measure=CBUUID(string:"2A37")
    private var manager:CBCentralManager?
    private var selected:CBPeripheral?
    private var timeout:DispatchWorkItem?
    @Published var devices:[CBPeripheral]=[]
    @Published var status="Ready to scan"
    @Published var active=false
    @Published var bpm:Int?
    @Published var window=IntervalWindow()
    @Published var history:[Double]=[]
    private var lastPacket:TimeInterval?
    var intervalStatus:String {
        if bpm==nil {return "Waiting for a heart rate signal"}
        if window.beats.isEmpty {return "No beat intervals in this reading"}
        if window.beats.count<30 {return "Collecting beat intervals • \(window.beats.count) of 30"}
        return "Last \(window.beats.count) beat intervals"
    }
    func scan(){
        stop()
        active=true
        status="Checking Bluetooth…"
        if manager==nil {manager=CBCentralManager(delegate:self,queue:.main)}
        else if let manager {centralManagerDidUpdateState(manager)}
    }
    private func expire(_ seconds:Double,_ action:@escaping (PulseReceiver)->Void){
        timeout?.cancel()
        let item=DispatchWorkItem{[weak self] in if let self {action(self)}}
        timeout=item
        DispatchQueue.main.asyncAfter(deadline:.now()+seconds,execute:item)
    }
    func stop(_ message:String="Disconnected"){
        timeout?.cancel()
        active=false
        if manager?.state == .poweredOn {
            manager?.stopScan()
            if let selected {manager?.cancelPeripheralConnection(selected)}
        }
        selected?.delegate=nil
        selected=nil
        devices=[]
        window=IntervalWindow()
        history=[]
        lastPacket=nil
        bpm=nil
        status=message
    }
    func centralManagerDidUpdateState(_ central:CBCentralManager){
        guard active else{return}
        switch central.state {
        case .poweredOn:
            guard selected==nil else{return}
            status="Searching for heart rate sensors…"
            central.scanForPeripherals(withServices:[service])
            expire(25){receiver in
                central.stopScan()
                if receiver.devices.isEmpty {receiver.stop("No sensor found. Start sharing and scan again.")}
                else {receiver.status="Select your sensor"}
            }
        case .unauthorized: stop("Allow VYRA in System Settings → Privacy & Security → Bluetooth.")
        case .poweredOff: stop("Turn on Bluetooth, then scan again.")
        case .unsupported: stop("Bluetooth Low Energy is unavailable.")
        default: status="Waiting for Bluetooth…"
        }
    }
    func centralManager(_ central:CBCentralManager,didDiscover peripheral:CBPeripheral,advertisementData:[String:Any],rssi RSSI:NSNumber){
        guard active,selected==nil,!devices.contains(where:{$0.identifier==peripheral.identifier}) else{return}
        devices.append(peripheral)
        status="Select your sensor"
    }
    func connect(_ sensor:CBPeripheral){
        guard active,manager?.state == .poweredOn else{return}
        manager?.stopScan()
        selected=sensor
        devices=[]
        sensor.delegate=self
        status="Connecting to \(sensor.name ?? "sensor")…"
        expire(25){$0.stop("No readings received. Check sharing and try again.")}
        manager?.connect(sensor)
    }
    func centralManager(_ central:CBCentralManager,didConnect peripheral:CBPeripheral){
        guard peripheral===selected else{return}
        peripheral.discoverServices([service])
    }
    func centralManager(_ central:CBCentralManager,didFailToConnect peripheral:CBPeripheral,error:Error?){
        if peripheral===selected {stop(error?.localizedDescription ?? "Could not connect.")}
    }
    func centralManager(_ central:CBCentralManager,didDisconnectPeripheral peripheral:CBPeripheral,error:Error?){
        if peripheral===selected {stop("Sensor disconnected.")}
    }
    func peripheral(_ peripheral:CBPeripheral,didDiscoverServices error:Error?){
        guard peripheral===selected else{return}
        guard let s=peripheral.services?.first(where:{$0.uuid==service}) else {stop("Heart rate service unavailable.");return}
        peripheral.discoverCharacteristics([measure],for:s)
    }
    func peripheral(_ peripheral:CBPeripheral,didDiscoverCharacteristicsFor service:CBService,error:Error?){
        guard peripheral===selected else{return}
        guard let c=service.characteristics?.first(where:{$0.uuid==measure}) else {stop("Heart rate measurements unavailable.");return}
        peripheral.setNotifyValue(true,for:c)
        status="Waiting for your pulse…"
    }
    func peripheral(_ peripheral:CBPeripheral,didUpdateNotificationStateFor characteristic:CBCharacteristic,error:Error?){
        if peripheral===selected && !characteristic.isNotifying {stop(error?.localizedDescription ?? "Sharing stopped.")}
    }
    func peripheral(_ peripheral:CBPeripheral,didUpdateValueFor characteristic:CBCharacteristic,error:Error?){
        guard peripheral===selected,characteristic.uuid==measure else{return}
        guard error==nil,let data=characteristic.value else {stop("Could not read heart rate.");return}
        let now=ProcessInfo.processInfo.systemUptime
        if let lastPacket,now-lastPacket>5 {window=IntervalWindow();history=[]}
        lastPacket=now
        let sample=HeartSample(data)
        window.receive(sample)
        bpm=sample?.bpm
        if let bpm {history=Array((history+[Double(bpm)]).suffix(14))}
        else {history=[]}
        status=bpm==nil ? "Waiting for skin contact…":"Live • "+(peripheral.name ?? "Heart rate sensor")
        expire(10){$0.stop("Signal lost. Restart sharing and scan again.")}
    }
}
struct LivePulse:View {
    @StateObject private var sensor=PulseReceiver()
    var body:some View {
        VStack(alignment:.leading,spacing:20){
            HStack(spacing:18){
                Image(systemName:"heart.fill").font(.largeTitle).foregroundStyle(colors[4])
                Text(sensor.bpm.map{String($0)} ?? "—").font(.system(size:54,weight:.bold,design:.rounded)).monospacedDigit()
                Text("bpm").foregroundStyle(.secondary)
                Spacer()
                Button(sensor.active ? "Stop":"Scan for sensors"){
                    if sensor.active {sensor.stop()} else {sensor.scan()}
                }.buttonStyle(.borderedProminent).tint(colors[1])
            }
            Text(sensor.status).font(.headline)
            if !sensor.history.isEmpty {
                Spark(series:sensor.history.map{Optional($0)},tint:colors[4]).frame(height:42)
            }
            Divider()
            HStack {
                VStack(alignment:.leading,spacing:6){
                    Text("Live HRV • RMSSD").font(.headline)
                    Text(sensor.intervalStatus).foregroundStyle(.secondary)
                }
                Spacer()
                Text(sensor.window.rmssd.map{String(format:"%.1f ms",$0)} ?? "—").font(.title.bold()).foregroundStyle(colors[3])
            }
            Text("This session estimate uses consecutive beat intervals when available. It cannot replace an overnight reading.").foregroundStyle(.secondary)
            ForEach(sensor.devices,id:\.identifier){device in
                HStack{
                    Text(device.name ?? "Heart rate sensor")
                    Text(String(device.identifier.uuidString.prefix(6))).foregroundStyle(.secondary)
                    Spacer()
                    Button("Connect"){sensor.connect(device)}.buttonStyle(.bordered)
                }
            }
            Divider()
            Text("Share heart rate from Fitbit Air").font(.title2.bold())
            Text("On a configured Air, open Google Health on your phone and select Connections → Fitbit Air → Share heart rate → Get started. Bring the band near your Mac, scan, then select your sensor.")
            Text("This Bluetooth stream carries live pulse and optional beat intervals. Steps, sleep and historical readings are unavailable here. Leaving this tab clears the session. Daily scores stay separate.").foregroundStyle(.secondary)
        }.panel().onDisappear{sensor.stop()}
    }
}
