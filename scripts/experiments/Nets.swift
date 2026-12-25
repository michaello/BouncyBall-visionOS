import Foundation
import simd

@main
struct Nets {
    typealias Ball = TableTennisPhysicsController
    typealias V = SIMD3<Float>
    enum Mode: String, CaseIterable, Codable { case plane, analytic, cloth }

    static let dt: Float = 1 / 1920
    static let height: Float = 0.1525
    static let width: Float = 1.83
    static let columns = 61
    static let rows = 6
    static let halfWidth = width / 2
    static let radius: Float = 0.02
    static let mass: Float = 0.0027
    static let clearance: Float = radius + 0.009

    struct Shot: Codable {
        let label: String
        let position, velocity, spin: V
    }

    static func shots() -> [Shot] {
        var inputs: [Shot] = []
        for d: Float in [-1, 1] {
            func add(_ name: String, _ speed: Float, _ y: Float, _ z: Float, _ vy: Float = 0, _ roll: Float = 0) {
                inputs.append(Shot(label: name, position: [-0.06 * d, y, z * d],
                                   velocity: [speed * d, vy, 0], spin: [0, 0, roll * d]))
            }
            add("centre", 5, 0.08, 0)
            add("post", 6, 0.075, 0.912)
            add("tape", 7, 0.15, 0.3, -1)
            add("roll", 1.4, 0.161, 0.2, -0.1, -70)
            add("graze", 8, 0.172, -0.4)
            add("fast", 40, 0.08, -0.1)
            add("clear", 10, 0.21, 0)
            add("wide", 12, 0.12, 0.95)
        }
        return inputs
    }

    // Linearized cloth with transverse degrees of freedom and fixed ends.
    // Effective node mass represents a patch including adjacent weave.
    struct Mesh {
        static let nodeMass: Float = 0.005
        static let tension: Float = 160
        var x = [Float](repeating: 0, count: rows * columns)
        var vx = [Float](repeating: 0, count: rows * columns)

        func node(_ p: V) -> Int {
            let i = Int((p.y / height * Float(rows-1)).rounded())
            let j = Int(((p.z + halfWidth) / width * Float(columns-1)).rounded())
            return min(rows-1,max(0,i))*columns + min(columns-1,max(0,j))
        }

        mutating func step() {
            for r in 0..<rows {
                for c in 1..<(columns-1) {
                    let i = r*columns + c
                    let neighbors = x[i-1] + x[i+1] + x[max(c, i-columns)] + x[min((rows-1)*columns+c, i+columns)]
                    let force = Self.tension * (neighbors - 4*x[i])
                    vx[i] += dt * (force / Self.nodeMass - 50*vx[i])
                }
            }
            for i in x.indices { x[i] += dt * vx[i] }
        }

        // Cosmetic displacement only. The production analytic impulse never
        // reads this mesh, so a different animation cannot change scoring.
        mutating func animate(_ hit: V, speed: Float, elapsed: Float) {
            let amplitude = min(0.035, abs(speed)*0.004) * (speed < 0 ? -1 : 1)
            let wave = amplitude * sin(elapsed * 125) * exp(-elapsed * 34)
            for r in 0..<rows {
                for c in 1..<(columns-1) {
                    let dy = Float(r)*height/Float(rows-1)-hit.y
                    let dz = Float(c)*width/Float(columns-1)-halfWidth-hit.z
                    x[r*columns+c] = wave * exp(-55*(dy*dy+dz*dz))
                }
            }
        }

        mutating func collide(_ ball: inout Ball, node: Int, side: Float, cloth: Bool) -> Float {
            let pinned = !cloth || node % columns == 0 || node % columns == columns-1
            let inverse = pinned ? 0 : 1 / Self.nodeMass
            let relative = ball.velocity.x - vx[node]
            let before = mass * ball.velocity.x * ball.velocity.x + Self.nodeMass * vx[node] * vx[node]
            let impulse = -1.16 * relative / (1/mass + inverse)
            ball.velocity.x += impulse / mass
            vx[node] -= impulse * inverse
            ball.position.x = x[node] + side * clearance
            let after = mass * ball.velocity.x * ball.velocity.x + Self.nodeMass * vx[node] * vx[node]
            return after / before
        }
    }

    struct Trial: Codable {
        let mode: Mode
        let input: Shot
        var eventTicks: [Int] = []
        var impulsesEnergyRatio: [Float] = []
        var peakM: Float = 0
        var peakMesh: [Float] = []
        var positions: [V] = []
        var velocities: [V] = []
        var cpuUS: Double = 0

        var expected: Int { ["clear","wide"].contains(input.label) ? 0 : 1 }
        var crossed: Bool { positions.last!.x * input.position.x < 0 }
    }

    static func trial(_ shot: Shot, _ mode: Mode) -> Trial {
        let config = Ball.Configuration.tableTennis(radius: radius, hasWalls: false, wallHalfExtent: 2,
            hasNet: mode == .analytic, netHeight: height, netHalfWidth: halfWidth,
            tableHalfLength: 1.37, tableHalfWidth: 0.7625)
        var ball = Ball(configuration: config, position: shot.position, velocity: shot.velocity, angularVelocity: shot.spin)
        var mesh = Mesh()
        var result = Trial(mode: mode, input: shot)
        result.peakMesh = mesh.x
        var hit: V?
        let side: Float = shot.position.x < 0 ? -1 : 1
        let begin = clock()
        for tick in 1...144 {
            let p = ball.position
            let v = ball.velocity
            let spin = ball.angularVelocity
            let events = ball.step(dt: dt)
            if mode == .analytic {
                for event in events.contacts where event.kind == .net {
                    result.eventTicks.append(tick)
                    hit = ball.position
                    let inertia = config.inertia / mass
                    let initial = length_squared(v) + inertia * length_squared(spin)
                    let final = length_squared(ball.velocity) + inertia * length_squared(ball.angularVelocity)
                    result.impulsesEnergyRatio.append(final / initial)
                }
                if let hit, let start = result.eventTicks.last {
                    mesh.animate(hit, speed: shot.velocity.x, elapsed: Float(tick-start)*dt)
                }
            } else {
                let i = mesh.node(p)
                let old = mesh.x[i]
                if mode == .cloth { mesh.step() }
                if side*(p.x-old) >= clearance-1e-6,
                   side*(ball.position.x-mesh.x[i]) < clearance,
                   side*(ball.velocity.x-mesh.vx[i]) < 0,
                   abs(ball.position.z) <= halfWidth+radius,
                   (-radius...height+radius).contains(ball.position.y) {
                    result.eventTicks.append(tick)
                    result.impulsesEnergyRatio.append(mesh.collide(&ball, node: i, side: side, cloth: mode == .cloth))
                }
            }
            if mode != .plane {
                let peak = mesh.x.reduce(Float.zero) { max($0, abs($1)) }
                if peak > result.peakM { result.peakM = peak; result.peakMesh = mesh.x }
            }
            result.positions.append(ball.position)
            result.velocities.append(ball.velocity)
        }
        result.cpuUS = Double(clock()-begin) * 1e6 / Double(CLOCKS_PER_SEC)
        return result
    }

    static func drawing(_ results: [Trial]) -> String {
        var svg = """
        <svg xmlns="http://www.w3.org/2000/svg" width="1000" height="660">
        <rect width="100%" height="100%" fill="white"/>
        <text x="20" y="30">Centre hit | peak mesh displacement | depth magnified 3x</text>
        """
        for (index, mode) in Mode.allCases.enumerated() {
            let trial = results.first { $0.input.label == "centre" && $0.mode == mode }!
            let base = 190 + index*200
            svg += "<text x=\"20\" y=\"\(base-128)\">\(mode.rawValue)  \(String(format: "%.2f", trial.peakM*1000)) mm</text>"
            func line(_ indices: [Int]) {
                let path = indices.map { i in
                    let x = 45 + (i % columns)*15
                    let y = Float(base - (i / columns)*15) + trial.peakMesh[i]*1500
                    return "\(x),\(y)"
                }.joined(separator: " ")
                svg += "<polyline fill=\"none\" stroke=\"#184c66\" points=\"\(path)\"/>"
            }
            for r in 0..<rows { line((0..<columns).map { r*columns+$0 }) }
            for c in 0..<columns { line((0..<rows).map { $0*columns+c }) }
        }
        return svg + "</svg>"
    }

    static func main() throws {
        let folder = URL(fileURLWithPath: CommandLine.arguments[1])
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        var trials: [Trial] = []
        var summary: [String:Any] = [:]
        var failures = 0
        for mode in Mode.allCases {
            var cpu: [Double] = []
            var mismatch = 0, unstable = 0, gains = 0
            var crossed: [String:Int] = [:]
            for shot in shots() {
                let reference = trial(shot,mode)
                for _ in 0..<3 {
                    let run = trial(shot,mode)
                    trials.append(run)
                    if run.eventTicks != reference.eventTicks || run.positions != reference.positions { unstable += 1 }
                    if run.eventTicks.count != run.expected { mismatch += 1 }
                    if run.impulsesEnergyRatio.contains(where: { $0 > 1.0001 }) { gains += 1 }
                    if run.crossed { crossed[shot.label, default:0] += 1 }
                    cpu.append(run.cpuUS)
                }
            }
            cpu.sort()
            let center = trials.first { $0.mode == mode && $0.input.label == "centre" }!
            summary[mode.rawValue] = ["trials": cpu.count, "medianCPUus":cpu[cpu.count/2],
                "p95CPUus":cpu[Int(ceil(Double(cpu.count)*0.95))-1], "eventMismatches":mismatch,
                "repeatDifferences":unstable, "energyGains":gains, "crossedByCase":crossed,
                "centrePeakM":center.peakM] as [String: Any]
            failures += unstable+gains
            if mode != .cloth { failures += mismatch }
            if (mode == .plane) != (center.peakM == 0) { failures += 1 }
        }
        var broken = trials[0]
        broken.eventTicks.append(1)
        guard broken.eventTicks.count != broken.expected else { fatalError("Duplicate event accepted") }
        summary["dtS"] = dt
        summary["ticks"] = 144
        summary["limits"] = "Synthetic 75 ms window. Analytic uses production events and a cosmetic mesh. Plane and cloth use sampled projected contact. Cloth uses nearest-node transverse springs with pinned posts. No fabric calibration. Ratios use normal kinetic energy for plane and cloth, full ball kinetic energy across the contact tick for analytic. CPU includes trace capture and peak scan."
        try encoder.encode(trials).write(to: folder.appendingPathComponent("net-traces.json"))
        try drawing(trials).write(to: folder.appendingPathComponent("net-mesh.svg"), atomically:true, encoding:.utf8)
        let data = try JSONSerialization.data(withJSONObject: summary, options:[.prettyPrinted,.sortedKeys])
        try data.write(to: folder.appendingPathComponent("nets.json"))
        print(String(decoding:data, as:UTF8.self))
        if failures != 0 { exit(1) }
    }
}
