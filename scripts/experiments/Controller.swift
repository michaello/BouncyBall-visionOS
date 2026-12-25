import Foundation
import simd

@main
struct ControllerRun {
    typealias Ball = TableTennisPhysicsController

    // The controller has no paddle shape. Isolate its rigid contact law in
    // the frame of a translating face, separate from assisted rally planning.
    static func advance(_ ball: inout Ball, _ shot: Fixture, _ t: Float, _ dt: Float) {
        let speed = shot.paddleSpeed
        let gap = ball.position.x - speed * t - ball.configuration.radius
        if shot.obstacle == "paddle", gap > 0, ball.velocity.x < speed {
            var predicted = ball
            _ = predicted.step(dt: dt)
            let end = predicted.position.x - speed * (t + dt) - ball.configuration.radius
            if end <= 0 {
                let elapsed = dt * gap / (gap - end)
                _ = ball.step(dt: elapsed)
                let center = ball.position
                ball.velocity.x -= speed
                _ = ball.resolveContact(normal: SIMD3(1, 0, 0), kind: .wallX)
                ball.velocity.x += speed
                ball.position = center
                _ = ball.step(dt: dt - elapsed)
                return
            }
        }
        _ = ball.step(dt: dt)
    }

    static func simulate(_ shot: Fixture, hz: Int) -> Trace {
        var config = Ball.Configuration.tableTennis(radius: 0.02, hasWalls: false,
            wallHalfExtent: 2, hasNet: shot.obstacle == "net", netHalfWidth: 0.915,
            tableHalfLength: 1.37, tableHalfWidth: 0.7625)
        config.wall = config.table
        if shot.obstacle == "gravity" { config.dragFactor = 0 }
        if ["gravity", "drag"].contains(shot.obstacle) { config.magnusFactor = 0 }
        var ball = Ball(configuration: config, position: shot.p, velocity: shot.v, angularVelocity: shot.w)
        let count = Int(ceil(shot.duration * Double(hz)))
        var samples = [Sample(t: 0, p: shot.p, v: shot.v, w: shot.w)]
        samples.reserveCapacity(count + 1)
        let start = clock()
        for i in 0..<count {
            advance(&ball, shot, Float(i) / Float(hz), 1 / Float(hz))
            samples.append(Sample(t: Double(i + 1) / Double(hz),
                                  p: ball.position, v: ball.velocity, w: ball.angularVelocity))
        }
        return Trace(id: shot.id, hz: Double(hz), cpuSeconds: Double(clock() - start) / Double(CLOCKS_PER_SEC), samples: samples)
    }

    static func main() throws {
        let input = try Data(contentsOf: URL(fileURLWithPath: CommandLine.arguments[1]))
        let shots = try JSONDecoder().decode([Fixture].self, from: input)
        let traces = [60, 120, 240, 480, 960].flatMap { hz in shots.map { simulate($0, hz: hz) } }
        try JSONEncoder().encode(traces).write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
    }
}
