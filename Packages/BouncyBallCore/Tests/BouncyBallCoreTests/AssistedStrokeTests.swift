import simd
import Testing
import BouncyBallCore

@Test func controlledStroke() {
    for z: Float in [-0.68,-0.1,0,0.68] {
        let impact = SIMD3<Float>(-0.81,0.35,z)
        #expect(distance(AssistedStroke.path(through:impact, offset:0),impact) < 0.0001)
        var last = AssistedStroke.ready
        for i in -54...54 {
            let p = AssistedStroke.path(through:impact,offset:Float(i))
            #expect(p.y >= 0.20)
            #expect(distance(p,last)*120 < 8)
            last = p
        }
        #expect(last == AssistedStroke.ready)
    }
}

@Test func lateButtonAndReset() {
    var stroke = AssistedStroke()
    var last = stroke.position
    for i in 0..<120 {
        let p = stroke.update(tick:i,ball:[-0.79,0.03,-0.70],velocity:[3,0,0],didReturn:i==4)
        #expect(distance(p,last)*120 < 8)
        #expect(p.y >= 0.20)
        last = p
    }
    #expect(distance(last,AssistedStroke.ready) < 0.0001)
    _ = stroke.update(tick:123,ball:[-0.78,0.4,0],velocity:[-3,0,0],didReturn:true)
    let p = stroke.update(tick:0,ball:[1,0.6,0],velocity:.zero,didReturn:false)
    #expect(p == AssistedStroke.ready)
}
