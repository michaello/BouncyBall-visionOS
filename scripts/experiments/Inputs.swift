import Foundation

@main
struct Inputs {
    static func main() throws {
        var report = [[String:Any]]()
        for mode in TouchStroke.allCases {
            var contacts = 0
            var points = 0
            var examples = [[String:Float]]()
            for i in 0..<24 {
                var host = MatchAuthority(seed:20261225+UInt64(i))
                _ = host.join(UUID())
                var triggered = false
                for _ in 0..<450 {
                    let frame = host.advance()
                    if !triggered && frame.ready == .right && frame.position.x>0.79 {
                        triggered = true
                        // Normalized touch track and attitude replay in receiver coordinates.
                        let x = mode == .motion ? sin(Float(i)*0.83) : Float(i%7-3)/3
                        let input = mode.resolve(horizontal:x,vertical:0.2,speed:0.6,ballZ:frame.position.z)
                        examples.append(["horizontal":x,"lateral":input.lateral,"aim":input.aim,"pace":input.pace])
                        if host.receive(StrokeInput(sequence:1,tick:frame.tick,point:0,timestamp:Double(frame.tick)/120,
                            lateral:input.lateral,aim:input.aim,pace:input.pace)) { contacts += 1 }
                    }
                    if frame.point==1 {
                        points += frame.score.rightPoints
                        break
                    }
                }
                guard triggered && host.game.point==1 else { exit(1) }
            }
            report.append(["mode":mode.rawValue,"attempts":examples,"contacts":contacts,"points":points])
            print(mode.rawValue,contacts,points)
        }
        try JSONSerialization.data(withJSONObject:report).write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
    }
}
