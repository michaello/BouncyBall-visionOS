import Foundation
import simd

// Sensor fixtures are synthetic. Transform each grip's measured pivot to the
// blade centre before sending samples through the production pose history.
private enum Grip: String, CaseIterable {
    case bare, passive, phoneFusion, spatialController, realPaddle

    func blade(_ pivot: SIMD3<Float>) -> SIMD3<Float> {
        let up = SIMD3<Float>(0,1,0)
        let forward = SIMD3<Float>(1,0,0)
        switch self {
        case .bare: return pivot + up * 0.12
        case .passive: return pivot + up * 0.14 + forward * 0.008
        case .phoneFusion:
            let hand = pivot + up * 0.12
            let device = pivot + up * 0.105 + forward * 0.01
            return hand * 0.6 + device * 0.4
        case .spatialController: return pivot + up * 0.087 + forward * 0.026
        case .realPaddle: return pivot + up * 0.03
        }
    }

    var initial: SIMD3<Float> {
        switch self {
        case .bare: return [-0.90,1,0]
        case .passive: return [-0.908,0.98,0]
        case .phoneFusion: return [-0.904,1.006,0]
        case .spatialController: return [-0.926,1.033,0]
        case .realPaddle: return [-0.90,1.09,0]
        }
    }
}

private struct Stroke {
    let name: String
    let speed: Float
    let expected: Bool
    var lateral: Float = 0
    var incoming: Float = -4
    var feedTick: Int = 108
    var loss: Range<Int> = 0..<0
    var stride = 1
    var spin = SIMD3<Float>.zero

    // Head-on centre crossings are predetermined from the launch and stroke.
    // The clear-miss boundary is 84 mm blade half-width plus 20 mm ball.
    static let all = [
        Stroke(name:"block",speed:0,expected:true),
        Stroke(name:"forehand",speed:1.2,expected:true),
        Stroke(name:"smash",speed:6,expected:true),
        Stroke(name:"inside",speed:0,expected:true,lateral:0.102),
        Stroke(name:"nearMiss",speed:1.2,expected:false,lateral:0.106),
        Stroke(name:"negativeMiss",speed:0,expected:false,lateral:-0.106),
        Stroke(name:"spinningBlock",speed:0,expected:true,spin:[0,35,-90]),
        Stroke(name:"belowEnergy",speed:0.61,expected:false,incoming:0,stride:2),
        Stroke(name:"aboveEnergy",speed:0.63,expected:true,incoming:0,stride:2),
        Stroke(name:"weak",speed:0.55,expected:false,incoming:0),
        Stroke(name:"belowStep",speed:0.70,expected:false,incoming:0),
        Stroke(name:"aboveStep",speed:0.75,expected:true,incoming:0),
        Stroke(name:"notArmed",speed:0,expected:false,feedTick:15),
        Stroke(name:"trackingLost",speed:0,expected:false,loss:105..<140),
        Stroke(name:"reacquiring",speed:0,expected:false,loss:85..<99),
        Stroke(name:"recovered",speed:0,expected:true,feedTick:198,loss:85..<99)
    ]
}

@main
struct FrameLoop {
    typealias V = SIMD3<Float>
    var simulation: TableTennisPhysicsController
    var handAssist: PaddleAssist
    var mountedHandPaddlePosition, previousMountedHandPaddlePosition, lastMountedHandPaddlePosition: V?
    var mountedHandPaddleOrientation = simd_quatf(angle: -Float.pi/2, axis:[0,1,0])
    var previousMountedHandPaddleOrientation, lastMountedHandPaddleOrientation: simd_quatf?
    var mountedHandPaddleFaceNormal = V(1,0,0)
    var mountedHandPaddleVelocity = V.zero
    var mountedHandPaddleAngularSpeed: Float = 0
    var lastMountedHandHitTestBallPosition: V?
    var lastMountedHandPaddleTime: TimeInterval?
    var mountedHandPoseCountSinceNeutral = 0
    var mountedHandHitArmedAt: TimeInterval = .infinity
    var lastMountedHandHitTime: TimeInterval = -.infinity
    var mountedHandHitArmedLogged = false
    var handPaddleMounted = false
    let activeBallRadius: Float = 0.02
    let tableStrikePaddleScale: Float = 0.48
    var topSpin: Float = 34
    var sideSpin: Float = 8
    var rejection = ""
    var events = [[String:Any]]()

    mutating func accept(velocity: V, spin: V, now: TimeInterval) {
        lastMountedHandHitTime = now
        events.append(["time":now, "velocity":[velocity.x,velocity.y,velocity.z],
                       "spin":[spin.x,spin.y,spin.z],"paddleSpeed":length(mountedHandPaddleVelocity)])
        simulation.setPostHitState(velocity:velocity,spin:spin)
    }

    private static func run(_ stroke: Stroke, _ grip: Grip, _ assist: PaddleAssist) -> [String:Any] {
        let config = TableTennisPhysicsController.Configuration.tableTennis(
            radius:0.02,hasWalls:false,wallHalfExtent:2,hasNet:true,netBaseY:0.76,netHalfWidth:0.915,
            tableHalfLength:1.37,tableHalfWidth:0.7625,tableSurfaceY:0.76,floorY:0)
        let start = V(stroke.incoming == 0 ? -0.79 : -0.4,1.12,stroke.lateral)
        let ball = TableTennisPhysicsController(configuration:config,position:start,velocity:[stroke.incoming,0.60,0],angularVelocity:stroke.spin)
        var loop = FrameLoop(simulation:ball,handAssist:assist)
        var log = [[String:Any]]()
        var reasons = [String:Int]()
        var crossed = false, legal = false, landed = false
        var contacts = [String]()
        for tick in 0..<(stroke.feedTick+180) {
            let frame = tick-stroke.feedTick
            let t = Double(tick)/120
            let delta = Float(max(0,min(25,frame)))/120
            let pivot = grip.initial + V(stroke.speed*delta,0,0)
            let visible = !stroke.loss.contains(tick) && frame <= 36
            if tick.isMultiple(of:stroke.stride) {
                loop.updatePose(visible ? grip.blade(pivot) : nil, at:t)
            }
            let before = loop.simulation.position
            if frame <= 36 && (frame >= 0 || !stroke.loss.isEmpty) {
                log.append(["t":t,"tracked":visible,"pivot":[pivot.x,pivot.y,pivot.z],
                            "poses":loop.mountedHandPoseCountSinceNeutral,"ball":[before.x,before.y,before.z]])
            }
            if frame < 0 { continue }
            // Run the pre-step and post-step contact passes at the same timestamp.
            loop.rejection = ""
            loop.detectMountedHandPaddleHit(now:t)
            if !loop.rejection.isEmpty { reasons[loop.rejection,default:0] += 1 }
            let step = loop.simulation.step(dt:1/120)
            if !loop.events.isEmpty && !landed {
                if before.x <= 0 && loop.simulation.position.x > 0 && loop.simulation.position.y > 0.9325 {
                    crossed = true
                }
                for hit in step.contacts {
                    contacts.append(hit.kind.rawValue)
                    if hit.kind == .table || hit.kind == .edge {
                        legal = crossed && loop.simulation.position.x > 0
                        landed = true
                    } else if hit.kind == .side || hit.kind == .floor {
                        landed = true
                    }
                }
            }
            loop.rejection = ""
            loop.detectMountedHandPaddleHit(now:t)
            if !loop.rejection.isEmpty { reasons[loop.rejection,default:0] += 1 }
        }
        let thresholdChecked = !["weak","belowStep","belowEnergy"].contains(stroke.name) || reasons["energy"] != nil
        let valid = loop.events.count == (stroke.expected ? 1 : 0) && thresholdChecked
        return ["grip":grip.rawValue,"assist":String(describing:assist),"label":stroke.name,
                "expected":stroke.expected,"valid":valid,"events":loop.events,"legal":legal,
                "contacts":contacts,"rejections":reasons,"frames":log,"feedTick":stroke.feedTick]
    }

    static func main() throws {
        var records = [[String:Any]](), failures = [String]()
        var duplicates = 0, contacts = 0, legalReturns = 0
        var byAssist = [String:Any]()
        for assist in PaddleAssist.allCases {
            var hits = 0, legal = 0
            for grip in Grip.allCases {
                for stroke in Stroke.all {
                    let record = run(stroke,grip,assist)
                    records.append(record)
                    if record["valid"] as? Bool != true {
                        failures.append("\(assist)/\(grip)/\(stroke.name)")
                    }
                    let count = (record["events"] as! [[String:Any]]).count
                    hits += count
                    duplicates += max(count-1,0)
                    if record["legal"] as? Bool == true { legal += 1 }
                }
            }
            contacts += hits
            legalReturns += legal
            byAssist[String(describing:assist)] = ["contacts":hits,"legalReturns":legal]
        }
        let report: [String:Any] = ["trials":records.count,"failures":failures.count,"failedCases":failures,
            "contacts":contacts,"legalReturns":legalReturns,"duplicates":duplicates,"byAssist":byAssist,
            "records":records,"source":"synthetic pivot mappings to a matched blade trajectory, 120 Hz, table coordinates in metres"]
        try JSONSerialization.data(withJSONObject:report,options:[.sortedKeys])
            .write(to:URL(fileURLWithPath:CommandLine.arguments[1]))
        print(records.count,"trials",contacts,"contacts",legalReturns,"legal returns",duplicates,"duplicates",failures)
        if !failures.isEmpty || duplicates>0 || byAssist.count != 3 { exit(1) }
    }
}
