import Foundation
func localDays(_ text:String) throws -> [Day] {
    let rows = text.split(whereSeparator:{$0.isNewline})
    guard rows.first?.lowercased().replacingOccurrences(of:"\u{feff}",with:"") == "date,sleep_minutes,hrv_ms,resting_bpm,active_minutes,steps" else {throw Failure("Use the six columns in VYRA’s CSV template, in the same order.")}
    let fmt = DateFormatter()
    fmt.locale = Locale(identifier:"en_US_POSIX")
    fmt.dateFormat = "yyyy-MM-dd"
    var records:[Date:Day]=[:]
    for (i,row) in rows.dropFirst().enumerated(){
        let parts=row.split(separator:",",omittingEmptySubsequences:false).map{$0.trimmingCharacters(in:.whitespaces)}
        let invalid=Failure("Check CSV row \(i+2). Use a unique yyyy-MM-dd date and numeric readings. Leave missing readings blank.")
        guard parts.count==6,let date=fmt.date(from:parts[0]),fmt.string(from:date)==parts[0],records[date]==nil,date<=Date() else {throw invalid}
        let numbers=try parts.dropFirst().enumerated().map{j,str -> Double? in
            if str.isEmpty {return nil}
            guard let x=Double(str),x.isFinite,x>=0,x<=[1440,5000,400,1440,1000000][j] else {throw invalid}
            return x
        }
        guard numbers.contains(where:{$0 != nil}) else {throw invalid}
        records[date]=Day(date:date,sleep:numbers[0],hrv:numbers[1],pulse:numbers[2],active:numbers[3],steps:numbers[4])
    }
    guard let last=records.keys.max() else {throw Failure("The CSV has no readings.")}
    return (-29...0).map{n in let date=dayOffset(last,n);return records[date] ?? Day(date:date)}
}
