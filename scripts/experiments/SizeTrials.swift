import Foundation
import RealityKit

@MainActor
enum SizeTrials {
    typealias V = SIMD3<Float>

    static func run(_ dest: URL, _ capture: Capture, _ table: Entity, _ ball: Entity,
                    _ paddle: Entity, _ top: Entity, _ material: PhysicallyBasedMaterial) async throws {
        var model = top.components[ModelComponent.self]!
        model.materials = [material]
        top.components.set(model)
        let tape = Materials.find(table,"Net_tape")[0]
        let paddleOrigin = paddle.position
        let config = TableTennisPhysicsController.Configuration.tableTennis(
            radius:0.02,hasWalls:false,wallHalfExtent:2,hasNet:true,
            tableHalfLength:1.37,tableHalfWidth:0.7625,tableSurfaceY:0.76,floorY:0)
        var simulation = TableTennisPhysicsController(configuration:config,position:[0.39,1.08,0.3])
        var replay = [V]()
        for _ in 0..<80 {
            let events = simulation.step(dt:1/120)
            replay.append(simulation.position)
            if !events.contacts.isEmpty { precondition(events.contacts.first!.kind == .table) }
        }
        try JSONEncoder().encode(replay).write(to:dest.appendingPathComponent("replay.json"))
        var data = [String:Any]()
        for percent in [100,85,65,42] {
            let scale = Float(percent)/100
            let size = V(repeating:scale)
            table.scale = size
            ball.scale = size
            paddle.scale = size*0.48
            paddle.position = paddleOrigin*scale
            let surface = top.visualBounds(relativeTo:nil)
            let net = tape.visualBounds(relativeTo:nil)
            let blade = paddle.visualBounds(relativeTo:nil)
            var measured = [V]()
            for p in replay {
                ball.position = p*scale
                measured.append(ball.visualBounds(relativeTo:nil).center/scale)
            }
            let maxError = zip(measured,replay).map { distance($0,$1) }.max()!
            ball.position = V(0.39,0.78,0.30)*scale
            let sphere = ball.visualBounds(relativeTo:nil)
            let contact = sphere.min.y - surface.max.y
            let errors = [maxError, abs(contact)/scale,abs(surface.max.y/scale-0.76),
                          abs(sphere.extents.x/scale-0.04),abs(net.max.y/scale-0.9125)]
            precondition(errors.max()! < 0.001)
            let reach = try analyzeReach(scale)
            var times = [String:Double]()
            for (view,position,target,lens) in Materials.shots {
                capture.camera.camera.fieldOfViewInDegrees = 360 / Float.pi * atan(13.5/lens)
                for offset:Float in [0,0.004] {
                    let shift = V(offset,0,0)
                    let center = target*scale+shift
                    capture.camera.look(at:center,from:position-target+center,relativeTo:nil)
                    let name = view + (offset==0 ? "" : "-motion")
                    _ = try await capture.render()
                    times[name] = try await capture.save(dest.appendingPathComponent("\(percent)-"+name+".png"))
                }
            }
            func xyz(_ v: V) -> [Float] { [v.x,v.y,v.z] }
            data[String(percent)] = ["topM":surface.max.y,"lengthM":surface.extents.x,
                "widthM":surface.extents.z,"netM":net.max.y-surface.max.y,"diameterM":sphere.extents.x,
                "paddleMin":xyz(blade.min),"paddleMax":xyz(blade.max),"contactErrorM":contact,
                "maxReplayErrorM":maxError,"reach":reach,"timesMs":times]
        }
        try JSONSerialization.data(withJSONObject:data,options:[.prettyPrinted,.sortedKeys]).write(to:dest.appendingPathComponent("sizes.json"))
    }

    static func analyzeReach(_ scale: Float) throws -> [String:Any] {
        var probe = MappingProbe()
        let transform = Transform(scale:.init(repeating:scale),
            rotation:simd_quatf(angle:.pi/2,axis:[0,1,0]),translation:[0,-0.50,0])
        probe.tableTransformCalibration.update(worldFromTable:transform.matrix)
        var results = [String:Any]()
        for (label,height,forward,lateral) in [("seated",Float(0.95),Float(0.25),Float(0.28)),("standing",1.25,0.38,0.45)] {
            let neutral = V(0,height,0)
            let start = probe.tablePointFromWorld(neutral)
            var positions = [[Float]]()
            for side: Float in [-1,0,1] {
                let target = neutral+V(side*lateral,-0.05,-forward)
                let mapped = probe.mapMountedHandPointToTable(target,neutral:start)
                let expected = V(min(0.14,-1.18+forward*3.1/scale),max(1,1.12-0.05*1.7/scale),
                                 min(1.1825,max(-1.1825,side*lateral*2/scale)))
                precondition(distance(expected,mapped)<0.0001)
                positions.append([mapped.x,mapped.y,mapped.z])
            }
            results[label] = ["neutralHeightM":height,"forwardM":forward,"lateralM":lateral,
                              "mappedPositions":positions,"fullWidth":abs(positions[0][2])>=0.7625]
        }
        return results
    }
}
