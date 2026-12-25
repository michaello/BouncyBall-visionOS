import Foundation
import RealityKit

@main
@MainActor
struct Native {
    static func main() throws {
        let path = CommandLine.arguments
        let data = try Data(contentsOf: URL(fileURLWithPath: path[1]))
        let fixtures = try JSONDecoder().decode([Fixture].self, from: data)
        let renderer = try RealityRenderer()
        var output = [Trace]()
        for fixture in fixtures {
            output.append(try autoreleasepool { try simulate(fixture, renderer) })
        }
        try JSONEncoder().encode(output).write(to: URL(fileURLWithPath: path[2]))
    }

    static func simulate(_ f: Fixture, _ renderer: RealityRenderer) throws -> Trace {
        let world = Entity()
        var physics = PhysicsSimulationComponent()
        physics.gravity = [0, -9.8, 0]
        world.components.set(physics)
        let rubber = PhysicsMaterialResource.generate(friction: 0.25, restitution: 0.92)
        var paddle: Entity?
        func box(_ size: SIMD3<Float>, _ position: SIMD3<Float>, speed: Float = 0, net: Bool = false) {
            let body = Entity()
            body.position = position
            let shape = ShapeResource.generateBox(size: size)
            let surface = net ? PhysicsMaterialResource.generate(friction: 0.52, restitution: 0.16) : rubber
            body.components.set(CollisionComponent(shapes: [shape]))
            body.components.set(PhysicsBodyComponent(shapes: [shape], mass: 1, material: surface,
                                                      mode: speed == 0 ? .static : .kinematic))
            if speed != 0 {
                paddle = body
                body.components.set(PhysicsMotionComponent(linearVelocity: [speed, 0, 0]))
            }
            world.addChild(body)
        }
        box([2.74, 0.025, 1.525], [0, -0.0125, 0])
        if f.obstacle == "net" {
            box([0.018, 0.1525, 1.83], [0, 0.07625, 0], net: true)
        } else if f.obstacle == "paddle" {
            box([0.012, 0.17, 0.15], [-0.006, 0.25, 0], speed: f.paddleSpeed)
        }

        let ball = Entity()
        ball.position = f.p
        let mass = PhysicsMassProperties(mass: 0.0027, inertia: .init(repeating: 0.00000072))
        var dynamicBody = PhysicsBodyComponent(massProperties: mass, material: rubber, mode: .dynamic)
        dynamicBody.isContinuousCollisionDetectionEnabled = true
        dynamicBody.linearDamping = 0
        dynamicBody.angularDamping = 0
        ball.components.set(CollisionComponent(shapes: [.generateSphere(radius: 0.02)]))
        ball.components.set(dynamicBody)
        ball.components.set(PhysicsMotionComponent(linearVelocity: f.v, angularVelocity: f.w))
        world.addChild(ball)
        renderer.entities.append(world)
        defer { renderer.entities.remove(world) }

        // With a fresh simulation the first renderer update may already advance one
        // whole physics tick. Infer the clock from the spacing of observed changes.
        let dt = 1.0 / 240.0
        var observed = [Int]()
        var samples = [Sample(t: 0, p: f.p, v: f.v, w: f.w)]
        let start = clock()
        for i in 1...Int(ceil(f.duration / dt)) {
            try renderer.update(dt)
            let motion = ball.components[PhysicsMotionComponent.self]!
            if motion.linearVelocity != samples.last!.v || ball.position != samples.last!.p {
                observed.append(i)
            }
            samples.append(Sample(t: Double(i) * dt, p: ball.position,
                                  v: motion.linearVelocity, w: motion.angularVelocity))
        }
        let seconds = Double(clock() - start) / Double(CLOCKS_PER_SEC)
        precondition(observed.count > 1, "Native physics did not advance")
        let gaps = zip(observed.dropFirst(), observed).map { $0 - $1 }.sorted()
        let cadence = Double(gaps[gaps.count / 2]) * dt
        let ticks = [samples[0]] + observed.map { index in
            let value = samples[index]
            let t = Double(index - observed[0]) * dt + cadence
            return Sample(t: t, p: value.p, v: value.v, w: value.w)
        }
        if let paddle {
            let travel = paddle.position.x + 0.006
            precondition(abs(travel - f.paddleSpeed * Float(ticks.last!.t)) < 0.0001,
                         "The kinematic paddle did not travel at the requested speed")
        }
        print(f.id, "updates", samples.count - 1, "native changes", observed.count,
              "median tick seconds", cadence, "first change", observed[0])
        return Trace(id: f.id, hz: 1 / cadence, cpuSeconds: seconds, samples: ticks)
    }
}
