import SwiftUI
func rgb(_ x:Int)->Color {Color(red:Double(x>>16)/255,green:Double(x>>8 & 255)/255,blue:Double(x & 255)/255)}
struct Spark:View {
    let series:[Double?]
    let tint:Color
    var body:some View {
        Canvas{context,size in
            let a=series.compactMap{$0}
            guard let lo=a.min(),let hi=a.max() else{return}
            var last:CGPoint?
            for (i,v) in series.enumerated(){
                guard let v else{last=nil;continue}
                let x=3+(size.width-6)*Double(i+14-series.count)/13
                let y=3+(size.height-6)*(hi==lo ? 0.5:(hi-v)/(hi-lo))
                let pt=CGPoint(x:x,y:y)
                if let p=last {
                    var line=Path();line.move(to:p)
                    line.addCurve(to:pt,control1:CGPoint(x:(p.x+x)/2,y:p.y),control2:CGPoint(x:(p.x+x)/2,y:y))
                    context.stroke(line,with:.color(tint),style:StrokeStyle(lineWidth:1.8,lineCap:.round))
                    line.addLine(to:CGPoint(x:x,y:size.height));line.addLine(to:CGPoint(x:p.x,y:size.height));line.closeSubpath()
                    context.fill(line,with:.linearGradient(Gradient(colors:[tint.opacity(0.22),.clear]),startPoint:.zero,endPoint:CGPoint(x:0,y:size.height)))
                }
                if last==nil || i==series.count-1 || series[i+1]==nil {
                    context.fill(Path(ellipseIn:CGRect(x:x-2.5,y:y-2.5,width:5,height:5)),with:.color(tint))
                }
                last=pt
            }
        }
    }
}
