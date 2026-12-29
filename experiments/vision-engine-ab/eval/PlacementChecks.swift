import Foundation
import simd

@main enum PlacementChecks {
    static func main() {
        var cases = 0
        for angle:Float in [0,.pi/2,-.pi/2,.pi,-0.62] {
            let direction = SIMD3<Float>(-sin(angle),0,-cos(angle))
            let head = SIMD3<Float>(1.3,1.6,-0.8)
            let feet = SIMD3<Float>(head.x,0,head.z)
            for size in stride(from:40,through:110,by:5) {
                for offset: Float in [-0.1,0,0.16,0.52,1.3] {
                    var court = CourtPlacement(percent:size,offset:offset)
                    court.align(head:head,forward:direction)
                    let near = feet + direction*court.nearEdge + [0,0.76,0]
                    precondition(distance(court.local(near),[-1.37,0,0]) < 0.0001)
                    for side:Float in [-1,1] {
                        let palm = feet + direction*0.52 + SIMD3<Float>(0,1,0) +
                            court.facing.act([side*0.18,0,0])
                        let short = court.paddle(grip:palm-direction*0.18,direction:[0,1,0])
                        precondition(abs((short.x+1.37)*court.scale+court.nearEdge-0.34)<0.0001)
                        var fitted = court
                        _ = fitted.fitReach(blade:short)
                        let hand = fitted.paddle(grip:palm-direction*0.18,direction:[0,1,0])
                        let before = court.center + court.rotation.act(short*court.scale)
                        let after = fitted.center + fitted.rotation.act(hand*fitted.scale)
                        precondition(distance(before,after) < 0.0001 && fitted.nearEdge >= 0.34)
                        let expected = max(0.34,0.38 + offset)
                        precondition(abs(fitted.nearEdge-expected) < 0.0001)
                        if offset <= 0 { precondition((hand.x+1.37)*fitted.scale >= -0.041) }
                        precondition(!fitted.fitReach(blade:hand))
                        fitted.resetFit()
                        precondition(fitted.nearEdge == court.nearEdge)
                        let blade = court.paddle(grip:palm,direction:[0,1,0])
                        precondition(abs((blade.x+1.37)*court.scale+court.nearEdge-0.52)<0.0001 && abs(blade.z*court.scale-0.18*side)<0.0001)
                        for axis: SIMD3<Float> in [[0,1,0], direction, normalize(direction + [side,1,0])] {
                            let pivot = court.paddle(grip:palm,direction:axis)
                            let grip = court.center + court.rotation.act(pivot*court.scale)
                                - axis * PracticeBlade.gripToCenter*court.scale
                            precondition(distance(grip,palm)<0.00001,"Distance slider detached the handle")
                        }
                        let moved = court.paddle(grip:palm+0.1*direction,direction:[0,1,0])
                        precondition(abs((moved.x-blade.x)*court.scale-0.1)<0.0001)
                        cases += 1
                    }
                    let center=court.center
                    court.align(head:head,forward:[0,-1,0])
                    precondition(center==court.center)
                }
            }
        }
        var recovery = CourtRecovery()
        for i in 0...15 {
            precondition(!recovery.update(time:Double(i),displacement:[0.2,0.15]))
        }
        precondition(!recovery.update(time:16,displacement:[1.1,1.0]))
        precondition(!recovery.update(time:17,displacement:[1.4,1.4]))
        precondition(!recovery.update(time:17.9,displacement:[1.4,1.4]))
        precondition(recovery.update(time:18,displacement:[1.4,1.4]))
        precondition(!recovery.update(time:19,displacement:[0.01,0.04]))
        print("Placement, grip and reachable edge checks passed:",cases)
    }
}
