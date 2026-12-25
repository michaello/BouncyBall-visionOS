import Foundation

@main
struct Replay {
    static func main() throws {
        let result = MatchFixture.replay(seed:UInt64(CommandLine.arguments[1])!)
        try JSONEncoder().encode(result).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
        print("ticks",result.frames.count,"returns",result.strokes.count,"final",result.frames.last!)
    }
}
