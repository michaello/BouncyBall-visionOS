import Foundation
import simd

struct Input: Codable {
    var time: Double
    var tracked: Bool
    var position: SIMD3<Float>
    var yaw: Float
}

@main
struct Tracking {
    static func main() throws {
        let samples = try JSONDecoder().decode([Input].self, from: Data(contentsOf:URL(fileURLWithPath:CommandLine.arguments[1])))
        var filter = CurrentFilter()
        var alternate = OneEuroFilter3D(minimumCutoff:5, beta:0.5)
        var rotations = OneEuroQuaternionFilter(minimumCutoff:5,beta:0.5)
        var results = [[Input]]()
        for input in samples {
            guard input.tracked else {
                filter = CurrentFilter()
                alternate.reset()
                rotations.reset()
                results.append([])
                continue
            }
            let raw = Pose(position: input.position, orientation:simd_quatf(angle:input.yaw,axis:[0,1,0]))
            let current = filter.apply(rawTablePose:raw,timestamp:input.time)
            let fast = Pose(position:alternate.update(input.position,timestamp:input.time),
                            orientation:rotations.update(raw.orientation,timestamp:input.time))
            results.append([current,fast].map { pose in
                Input(time:input.time,tracked:true,position:pose.position,yaw:2*atan2(pose.orientation.imag.y,pose.orientation.real))
            })
        }
        try JSONEncoder().encode(results).write(to:URL(fileURLWithPath:CommandLine.arguments[2]))
    }
}
