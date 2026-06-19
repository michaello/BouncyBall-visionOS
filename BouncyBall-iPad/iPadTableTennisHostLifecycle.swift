#if !os(visionOS)
import RealityKit
import SwiftUI
import simd

extension iPadTableTennisHostModel {
    func setupScene(in content: RealityViewCameraContent) {
        rootEntity?.removeFromParent()
        let root = Entity()
        root.name = "iPad Table Tennis Root"

        let camera = PerspectiveCamera()
        camera.position = SIMD3<Float>(0, 1.08, 2.65)
        camera.look(at: SIMD3<Float>(0, 0.12, 0), from: camera.position, relativeTo: nil)
        content.add(camera)

        buildLighting(into: root)
        buildTable(into: root)
        buildBall(into: root)
        buildPaddle(into: root)

        rootEntity = root
        content.add(root)
        resetBall()
        startLoop()
    }

    func activateCurrentInputMode() {
        handleInputModeChanged()
    }

}
#endif
