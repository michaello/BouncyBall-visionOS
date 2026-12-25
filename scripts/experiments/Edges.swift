import Foundation
import simd

@main
struct Edges {
    typealias Ball = TableTennisPhysicsController
    typealias V = SIMD3<Float>

    static func main() throws {
        let config = Ball.Configuration.tableTennis(radius: 0.02, hasWalls: false, wallHalfExtent: 2,
            tableHalfLength: 1.37, tableHalfWidth: 0.7625, floorY: -0.76)
        var rows = [[String:Any]]()
        var failures = 0
        func test(_ position: V, _ velocity: V, _ outward: V, _ expected: String, _ mm: Int) {
            var ball = Ball(configuration: config, position: position, velocity: velocity)
            let energy: (Ball) -> Float = { b in
                length_squared(b.velocity) + config.inertiaFactor * 0.0004 * length_squared(b.angularVelocity)
                    + 19.6 * b.position.y
            }
            var events = Ball.StepEvents()
            for _ in 0..<120 {
                events = ball.step(dt: 1/120)
                if !events.contacts.isEmpty { break }
            }
            let first = events.contacts.first
            let kind = first?.kind.rawValue ?? "none"
            let normal = first?.normal ?? .zero
            let gain = energy(ball) - (length_squared(velocity) + 19.6 * position.y)
            let deflection = dot(outward, ball.velocity)
            let valid = kind == expected && events.contacts.count == 1 &&
                abs(length(normal)-1) < 0.0001 && gain <= 0.002 &&
                (expected == "edge" || expected == "side" ? deflection > 0 && dot(outward,normal)>0 : normal.y == 1) &&
                ball.tableBounceCount == (["edge","table"].contains(expected) ? 1 : 0)
            if !valid { failures += 1 }
            rows.append(["mm":mm, "start":[position.x,position.y,position.z], "v":[velocity.x,velocity.y,velocity.z],
                         "expected":expected, "observed":kind,"normal":[normal.x,normal.y,normal.z],
                         "outwardMps":deflection, "verticalMps":ball.velocity.y, "gainTwiceJPerKg":gain, "valid":valid])
        }
        for direction in [V(1,0,0),V(0,0,1),V(1,0,1),V(1,0,-1)] {
            for sign: Float in [-1,1] {
                let axis = direction * sign
                let base = axis * V(1.37,0,0.7625)
                for mm in [-10,0,5,15,19,21,30] {
                    let offset = Float(mm)/1000
                    let expected = mm <= 0 ? "table" : (length(axis)*offset < 0.02 ? "edge" : "floor")
                    for speed: Float in [0, 35] {
                        test(base + axis*offset + V(0,0.32,0), V(0,-speed,0), normalize(axis), expected, mm)
                    }
                }
                test(base + normalize(axis)*0.12 + V(0,-0.01,0), -normalize(axis)*35, normalize(axis), "side", 120)
            }
        }
        try JSONSerialization.data(withJSONObject:rows,options:[.sortedKeys]).write(to: URL(fileURLWithPath:CommandLine.arguments[1]))
        print(rows.count,"impacts,",failures,"failures")
        if failures != 0 { exit(1) }
    }
}
