import simd

/// Launch each shot once, then replay it independently with the real net and table bounds.
@main enum FeedChecks {
    typealias V = SIMD3<Float>
    static func main() {
        let fallback = PracticeFeed(blade: [.nan, 0, 0], scale: 0)
        precondition(fallback.target == [-1.20, 0.32, 0])
        precondition(fallback.bot(from: [.nan, 0.28, 0]) == nil)
        precondition(fallback.bot(from: [-0.92, 0.28, 0]) == nil)
        precondition(PracticeFeed(blade: [-2, 2, 3], scale: 1).target == [-1.34, 0.66, 0.62])
        precondition(PracticeFeed(blade: [1, -2, -3], scale: 1).target == [-0.82, 0.18, -0.62])
        var count = 0
        var maxError: Float = 0
        func check(_ label: String, _ target: V, _ start: V, _ velocity: V, _ spin: V) {
            count += 1
            var court = LocalMatch.court
            if label == "wall" {
                court.hasNet = false
                court.practiceWallX = 0
            }
            var ball = TableTennisPhysicsController(configuration: court, position: start,
                                                     velocity: velocity, angularVelocity: spin)
            var contacts = [Float]()
            for tick in 1...210 {
                let old = ball.position
                let changes = ball.step(dt: LocalMatch.dt)
                for contact in changes.contacts {
                    precondition(contact.kind == .table, "\(label) hit \(contact.kind)")
                    contacts.append(ball.position.x)
                }
                let p = ball.position
                if old.x > 0 && p.x <= 0 {
                    precondition(p.y > court.netHeight + court.radius + 0.04, "Low \(label)")
                }
                if p.x <= target.x {
                    let impact = old + (p-old) * ((target.x-old.x)/(p.x-old.x))
                    let error = distance(impact, target)
                    maxError = max(maxError, error)
                    if label == "serve" {
                        precondition(contacts.count == 2 && contacts[0] > 0 && contacts[1] < 0)
                    } else {
                        precondition(contacts.count == 1 && contacts[0] < 0)
                    }
                    precondition(tick >= 48 && ball.velocity.x < 0 && ball.velocity.y > 0)
                    precondition(error < 0.005, "\(label) from \(start) missed \(target) by \(error) m")
                    return
                }
            }
            preconditionFailure("\(label) from \(start) never reached \(target)")
        }
        for scale: Float in [0.42, 0.65, 0.85, 1] {
            for z: Float in [-0.18, 0, 0.18] {
                let blade = V(-1.37, 0.24 / scale, z / scale)
                let target = PracticeFeed(blade: blade, scale: scale).target
                let movement = (target - blade) * scale
                precondition(distance(movement, [0.08, 0, 0]) < 0.0001)
                // Sphere touches a flat blade before its center reaches the intercept.
                let stroke = movement.x - (LocalMatch.court.radius + 0.008) * scale
                precondition((0.05...0.07).contains(stroke))
            }
            for x: Float in [-1.6, -1.37, -1.18, -0.86] {
                for y: Float in [0.09, 0.2, 0.24, 0.28, 0.35, 0.4, 0.46, 0.52, 0.58, 0.62, 0.70] {
                    for side: Float in [-1, 1] {
                        let blade = V(x, y, side * 0.28 / scale)
                        let feed = PracticeFeed(blade: blade, scale: scale)
                        let wall = feed.wall(), serve = feed.serve()
                        check("wall", feed.target, wall.position, wall.velocity, .zero)
                        check("serve", feed.target, serve.position, serve.velocity, serve.spin)
                        for h: Float in [0.025, 0.22, 0.44, 0.67, 1.10] {
                            for z: Float in [-0.6, 0.6] {
                                for depth: Float in [0.82, 1.35, 1.65] {
                                    let start = V(depth, h, z)
                                    let bot = feed.bot(from: start)!
                                    check("bot", feed.target, start, bot.velocity, bot.spin)
                                }
                            }
                        }
                    }
                }
            }
        }
        print("Feed checks passed:", count, "legal arrivals, worst error", maxError * 1000, "mm")
    }
}
