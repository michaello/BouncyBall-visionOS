import simd
import Testing
@testable import BouncyBallCore

@Suite("Practice reach")
struct SwingAssistTests {
    private func stroke(fps: Int = 90) -> SwingAssist {
        var assist = SwingAssist()
        for index in 0...(fps / 10) {
            let t = Double(index) / Double(fps)
            assist.observe(time:t,position:[Float(t),0,0])
        }
        return assist
    }

    @Test(arguments: [30,60,90,100,120])
    func legalWindowOnly(fps: Int) {
        var assist = stroke(fps:fps)
        #expect(assist.shouldReturn(time:0.12,incoming:true,x:-1,velocityX:-2))
        #expect(!assist.shouldReturn(time:0.12,incoming:true,x:-1,velocityX:2))
        #expect(!assist.shouldReturn(time:0.12,incoming:false,x:-1,velocityX:-2))
        #expect(!assist.shouldReturn(time:0.12,incoming:true,x:-0.6,velocityX:-2))
        #expect(!assist.shouldReturn(time:0.12,incoming:true,x:-1.66,velocityX:-2))
        #expect(!assist.armed(at:0.53))
        assist.consume()
        #expect(!assist.armed(at:0.12))
    }

    @Test func rejectDiscontinuities() {
        for (time,x) in [(0.1,Float(0.1)), (0.11,1.0), (0.31,0.1), (0.11,Float.nan)] {
            var assist = stroke()
            assist.observe(time:time,position:[x,0,0])
            #expect(!assist.armed(at:time))
        }
    }

    @Test func idleAndSlowMovement() {
        var assist = SwingAssist()
        for index in 0...600 {
            let t = Double(index) / 90
            let noise: Float = index.isMultiple(of:2) ? 0.002 : -0.002
            assist.observe(time:t,position:[Float(t)*0.1,0,noise])
            #expect(!assist.armed(at:t))
        }
    }

    @Test func limitBladeSpeedAndReach() {
        let ball = SIMD3<Float>(-1,0.2,0)
        for gap: Float in [0.18,0.62,0.89,1.6773,2.1864] {
            var assist = stroke()
            let blade = ball + SIMD3<Float>(0,0,gap)
            var previous = blade
            var hit = false
            for i in 0..<22 {
                let t = 0.11+Double(i)/120
                let guide = assist.guide(time:t,incoming:true,ball:ball,velocityX:-1,blade:blade,scale:1)
                #expect(distance(guide.position,previous) <= 7.501/120)
                if guide.hit {
                    #expect(distance(ball,guide.position) <= 0.0441)
                    hit = true
                    break
                }
                previous = guide.position
            }
            #expect(hit == (gap <= 0.9))
        }
    }
}
