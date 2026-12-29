import Foundation
import simd
import BouncyBallCore

@main @MainActor
enum WallChecks {
    typealias V = SIMD3<Float>

    static func feed() -> PracticeSession {
        let s = PracticeSession(mode:.wall)
        s.setHandAccess(true)
        return s
    }

    static func main() {
        let s = feed()
        var bounces = 0
        var later = false
        var frozen = 0
        var end: LocalMatch.Snapshot?
        for _ in 0..<600 {
            let f = s.step(waitForSwing:true)
            if f.events.contains("table") {
                precondition(s.impacts.contains { $0.kind == .table && abs($0.position.y) < 0.001 && $0.impactSpeed > 0 })
                bounces += 1
                print("bounce",bounces,"tick",f.tick,"x",f.position.x,"ready",f.ready == .left)
                if bounces > 1 { later = f.ready == .left }
            }
            if f.events.contains("settled") {
                end = f
                print("miss tick",f.tick,"position",f.position)
                for _ in 0..<120 {
                    let next = s.step()
                    if next.events.contains("serve-right") { break }
                    if next.tick == f.tick || next.position == f.position { frozen += 1 }
                }
                break
            }
        }
        print("frozen ticks",frozen)
        let left = wallHit(yaw:-12), center = wallHit(yaw:0), right = wallHit(yaw:12)
        print("wall lateral range",right.z-left.z,"m, center",center.z)
        let low = wallHit(yaw:0,pitch:-6), high = wallHit(yaw:0,pitch:6)
        print("wall height range",high.y-low.y)
        #if !OLD_WALL
        precondition(bounces >= 2 && later && frozen == 0)
        precondition(end != nil && end!.position.x < -1.37)
        precondition(left.z < -0.08 && abs(center.z) < 0.001 && right.z > 0.08)
        precondition(high.y-low.y > 0.06)
        let nearLeft = wallHit(yaw:-6), nearRight = wallHit(yaw:6)
        precondition(left.z < nearLeft.z && nearLeft.z < center.z && center.z < nearRight.z && nearRight.z < right.z)
        let rawLeft = wallHit(yaw:-12,assisted:false), rawRight = wallHit(yaw:12,assisted:false)
        precondition(rawLeft.z < -0.09 && rawRight.z > 0.09)
        lateReturn()
        softShot()
        angleAndSpin()
        sensorAndRollingContact()
        print("Wall checks passed")
        #endif
    }

    static func wallHit(yaw:Float,pitch:Float = 0,assisted:Bool = true) -> V {
        let s = feed()
        var returned = false
        for _ in 0..<400 {
            let f = s.step()
            if !returned, f.ready == .left, f.position.x <= -0.80 {
                #if OLD_WALL
                // The pre-fix RallySpace passed exactly these arguments for every guided hit.
                let z = f.position.z
                returned = s.strike(lateral:z,aim:max(-0.5,min(0.5,-z*0.6)),pace:1.05)
                #else
                let face = normalize(V(1,tan(pitch * .pi/180),tan(yaw * .pi/180)))
                let orientation = simd_quatf(from:[0,0,-1],to:face)
                let stroke = WallStroke(orientation:orientation, velocity:[1.4,0,0])
                returned = s.strikeWall(lateral:f.position.z,stroke:stroke,speedAssist:assisted)
                #endif
                precondition(returned)
                print("stroke",yaw,pitch,"velocity",s.snapshot.velocity,"spin",s.snapshot.spin)
            }
            if f.events.contains("practiceWall") {
                precondition(returned && f.velocity.x < 0)
                precondition(s.impacts.contains { $0.kind == .practiceWall && abs($0.position.x) < 0.001 && $0.impactSpeed > 0 })
                return f.position
            }
            if f.events.contains("settled") { break }
        }
        preconditionFailure("No board contact at yaw \(yaw), pitch \(pitch)")
    }

    #if !OLD_WALL
    static func lateReturn() {
        let s = feed()
        var n = 0
        for _ in 0..<105 {
            let f = s.step(waitForSwing:true)
            if f.events.contains("table") { n += 1 }
            precondition(f.phase == .playing && !s.waitingForSwing)
        }
        precondition(n == 2 && s.snapshot.ready == .left)
        let flat = WallStroke(orientation:simd_quatf(from:[0,0,-1],to:[1,0,0]),velocity:[1,0,0])
        precondition(s.strikeWall(lateral:0,stroke:flat,speedAssist:true))
        precondition(!s.strikeWall(lateral:0,stroke:flat,speedAssist:true))
        for _ in 0..<140 {
            let f = s.step()
            precondition(!f.events.contains("settled"))
            if f.events.contains("practiceWall") {
                precondition(f.score.leftPoints == 1 && f.score.rightPoints == 0)
                print("Late hit at tick 105 reached wall at",f.tick)
                return
            }
        }
        preconditionFailure("Late hit failed")
    }

    static func softShot() {
        let s = feed()
        for _ in 0..<55 { _ = s.step() }
        precondition(s.applyWallHit(lateral:0,velocity:[0.45,0,0],spin:.zero))
        var count = 0
        for _ in 0..<720 {
            let f = s.step()
            if f.events.contains("table") { count += 1 }
            if f.events.contains("practiceWall") { break }
            precondition(!f.events.contains("settled"),"Outbound tabletop bounce cancelled the shot")
        }
        precondition(count > 2 && s.snapshot.score.leftPoints == 1)
        print("Table bounces before soft shot reached wall",count)
        s.restart()
        for _ in 0..<55 { _ = s.step() }
        precondition(s.applyWallHit(lateral:0,velocity:[1,0,4],spin:.zero))
        for _ in 0..<75 {
            let f = s.step()
            if f.events.contains("settled") {
                precondition(abs(f.position.z) > 0.7625 && f.score.leftPoints == 0 && f.score.rightPoints == 1)
                precondition(s.step().events.contains("serve-right"))
                return
            }
        }
        preconditionFailure("Wide shot never ended")
    }

    static func angleAndSpin() {
        let face = normalize(V(1,0.05,0.14))
        func hit(_ velocity: V, _ sign: Float = 1) -> (velocity:V,angularVelocity:V) {
            let stroke = WallStroke(orientation:simd_quatf(from:[0,0,-1],to:face*sign),velocity:velocity)
            return stroke.rebound(incoming:[-1,0,0],spin:[0,2,1],radius:0.02,speedAssist:false)!
        }
        let slow = hit([0.5,0,0]), fast = hit([2,0,0]), back = hit([2,0,0],-1)
        precondition(fast.velocity.x > slow.velocity.x+1)
        precondition(distance(fast.velocity,back.velocity) < 0.0001)
        let left = hit([1.5,0,-1.5]), right = hit([1.5,0,1.5])
        precondition(left.velocity.z < right.velocity.z && left.angularVelocity.y*right.angularVelocity.y < 0)
        precondition(length(right.angularVelocity) > 10)
        print("Forward speed",slow.velocity.x,fast.velocity.x,"brush spin",left.angularVelocity.y,right.angularVelocity.y)
    }

    static func sensorAndRollingContact() {
        var motion = WallStroke.Motion()
        for i in 0...18 { motion.sample(time:Double(i)/90,blade:[Float(i)/90,0,0]) }
        precondition(abs(motion.velocity.x-1) < 0.01)
        motion.sample(time:0.5,blade:[3,1,0])
        precondition(motion.velocity == .zero)
        motion.sample(time:0.51,blade:[0,0,0])
        precondition(motion.velocity == .zero)
        var config = LocalMatch.court
        config.hasNet = false
        config.practiceWallX = 0
        var ball = TableTennisPhysicsController(configuration:config,position:[-0.021,0.02,0],velocity:[0.4,0,0])
        ball.supportedSurface = .table
        let changes = ball.step(dt:LocalMatch.dt)
        precondition(changes.contacts.map(\.kind) == [.practiceWall] && ball.velocity.x < 0)
        print("Rejected stale and discontinuous samples, reflected rolling approach")
    }
    #endif
}
