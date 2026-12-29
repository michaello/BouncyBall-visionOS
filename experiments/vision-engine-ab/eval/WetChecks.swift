import Foundation
import Metal
import RealityKit
import TableTennisPresentation

@main @MainActor enum WetChecks {
    struct SceneData: Decodable {
        struct Box: Decodable { let id,phase:String; let center: SIMD3<Float> }
        let boxes: [Box]
    }
    static func main() async throws {
        let root = URL(fileURLWithPath:CommandLine.arguments[1])
        let boxes = try JSONDecoder().decode(SceneData.self,
            from:Data(contentsOf:root.appendingPathComponent("street/scene.json"))).boxes
        let drops = boxes.enumerated().filter { $0.element.phase == "C" && $0.element.id.hasPrefix("rain") }
            .map { ($0.offset,$0.element.center) }
        let rain = try StreetRain(drops:drops)
        precondition(rain.count == 225)
        if #available(macOS 26,*) {
            precondition(rain.root.children.count <= 8)
            for t:Float in [0,100,132,150,200,300,500,599.99,600] {
                rain.apply(t)
                var count = 0
                for child in rain.root.children {
                    let instances = child.components[MeshInstancesComponent.self]!
                    instances[partIndex:0]!.data.withTransforms { matrices in
                        for m in matrices {
                            precondition((0.099...5.101).contains(m.columns.3.y))
                            count += 1
                        }
                    }
                }
                precondition(count == drops.count)
            }
            print("Rain checks:",rain.count,"streaks in",rain.root.children.count,"batches, 9 phases above ground")
        }
        guard #available(macOS 27,*), MTLCreateSystemDefaultDevice()?.supportsRaytracing == true else {
            print("Skipping live rays on unsupported hardware")
            return
        }
        let wet = try await WetRay(directory:root.appendingPathComponent("market"))
        let eye = SIMD3<Float>(-2.7,1.59,0)
        _ = try await wet.update(eye:eye,time:0)
        let strict = try await wet.diagnostics()
        func live(_ eye: SIMD3<Float>) async throws -> Double {
            try await withCheckedThrowingContinuation { result in
                do {
                    let submitted = try wet.enqueue(eye:eye,time:0) { result.resume(with:$0) }
                    precondition(submitted && wet.inFlight)
                    let duplicate = try wet.enqueue(eye:eye,time:0) { _ in preconditionFailure("Queued duplicate") }
                    precondition(!duplicate)
                } catch { result.resume(throwing:error) }
            }
        }
        let elapsed = try await live(eye)
        precondition(!wet.inFlight && elapsed >= 0)
        let first = try await wet.diagnostics()
        let same = strict.components(separatedBy:" gpu_ms=")[0] == first.components(separatedBy:" gpu_ms=")[0]
        precondition(same)
        _ = try await live(eye+[0,0,0.28])
        let second = try await wet.diagnostics()
        precondition(first.components(separatedBy:" gpu_ms=")[0] != second.components(separatedBy:" gpu_ms=")[0])
        print(first)
        print(second)
        print("Wet checks: reflection output agrees with strict capture, eye shift responds, busy submissions skipped")
    }
}
