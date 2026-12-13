import SwiftUI

// The same vector mark is used in the sidebar and at every Dock resolution.
struct VYRAMark: View {
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width/640, y: size.height/560)
            func ribbon(_ points: [(CGFloat,CGFloat)], _ hues:[Int], _ start:CGPoint, _ end:CGPoint) {
                var p=Path()
                p.addLines(points.map {CGPoint(x:$0.0,y:$0.1)})
                p.closeSubpath()
                context.fill(p,with:.linearGradient(Gradient(colors:hues.map(rgb)),startPoint:start,endPoint:end))
            }
            ribbon([(8,54),(168,54),(363,410),(305,528),(266,528)],
                   [0xBCEFFF,0x44A8FF,0x2962E0,0x143692],CGPoint(x:75,y:48),CGPoint(x:302,y:457))
            ribbon([(214,54),(293,54),(353,165),(314,238)],
                   [0x7AFFD3,0x1DC8D7],CGPoint(x:218,y:54),CGPoint(x:343,y:218))
            ribbon([(266,528),(458,54),(632,54),(373,528)],
                   [0x9BFFD2,0x32FAC0,0x15DDE2,0x28A5FF],CGPoint(x:541,y:54),CGPoint(x:302,y:528))
        }.aspectRatio(640/560, contentMode:.fit)
    }
}
