#if !os(visionOS)
import SwiftUI
import RealityKit
import UIKit
import os
import simd

extension iPadTableTennisHostModel {
    func buildLighting(into root: Entity) {
        let light = DirectionalLight()
        light.light.intensity = 6500
        light.orientation = simd_quatf(angle: -.pi / 4, axis: SIMD3<Float>(1, 0, 0))
        root.addChild(light)
    }

    func buildTable(into root: Entity) {
        let tableMaterial = SimpleMaterial(color: UIColor(red: 0.05, green: 0.32, blue: 0.25, alpha: 1), roughness: 0.38, isMetallic: false)
        let lineMaterial = SimpleMaterial(color: .white, roughness: 0.2, isMetallic: false)
        let netMaterial = SimpleMaterial(color: UIColor(white: 0.05, alpha: 0.84), roughness: 0.3, isMetallic: false)

        let tabletop = ModelEntity(mesh: .generateBox(width: Self.tableLength, height: Self.tableThickness, depth: Self.tableWidth), materials: [tableMaterial])
        tabletop.position = SIMD3<Float>(0, -Self.tableThickness * 0.5, 0)
        root.addChild(tabletop)

        addLine(width: Self.tableLength, depth: 0.018, position: SIMD3<Float>(0, 0.006, 0), root: root, material: lineMaterial)
        addLine(width: 0.018, depth: Self.tableWidth, position: SIMD3<Float>(-Self.tableLength * 0.5 + 0.012, 0.008, 0), root: root, material: lineMaterial)
        addLine(width: 0.018, depth: Self.tableWidth, position: SIMD3<Float>(Self.tableLength * 0.5 - 0.012, 0.008, 0), root: root, material: lineMaterial)
        addLine(width: Self.tableLength, depth: 0.018, position: SIMD3<Float>(0, 0.008, -Self.tableWidth * 0.5 + 0.012), root: root, material: lineMaterial)
        addLine(width: Self.tableLength, depth: 0.018, position: SIMD3<Float>(0, 0.008, Self.tableWidth * 0.5 - 0.012), root: root, material: lineMaterial)

        var netMat = netMaterial
        netMat.faceCulling = .none
        let net = ModelEntity(mesh: .generateBox(width: 0.018, height: Self.netHeight, depth: Self.tableWidth + 0.08), materials: [netMat])
        net.position = SIMD3<Float>(0, Self.netHeight * 0.5, 0)
        root.addChild(net)

        for x in [-0.98, 0.98] {
            for z in [-0.52, 0.52] {
                let leg = ModelEntity(mesh: .generateBox(width: 0.045, height: 0.62, depth: 0.045), materials: [SimpleMaterial(color: .brown, roughness: 0.6, isMetallic: false)])
                leg.position = SIMD3<Float>(Float(x), -0.33, Float(z))
                root.addChild(leg)
            }
        }
    }

    func addLine(width: Float, depth: Float, position: SIMD3<Float>, root: Entity, material: SimpleMaterial) {
        let line = ModelEntity(mesh: .generateBox(width: width, height: 0.006, depth: depth), materials: [material])
        line.position = position
        root.addChild(line)
    }

    func buildBall(into root: Entity) {
        let ball = ModelEntity(
            mesh: .generateSphere(radius: Self.ballRadius),
            materials: [SimpleMaterial(color: UIColor(red: 1.0, green: 0.54, blue: 0.20, alpha: 1), roughness: 0.24, isMetallic: false)]
        )
        ball.name = "iPad table tennis ball"
        ballEntity = ball
        root.addChild(ball)
    }

    func buildPaddle(into root: Entity) {
        let paddle = Entity()
        paddle.name = "iPad paddle"
        let blade = ModelEntity(mesh: .generateSphere(radius: 1), materials: [SimpleMaterial(color: UIColor(red: 0.82, green: 0.12, blue: 0.07, alpha: 1), roughness: 0.28, isMetallic: false)])
        blade.scale = SIMD3<Float>(0.15, 0.13, 0.012)
        paddle.addChild(blade)

        let handle = ModelEntity(mesh: .generateBox(width: 0.052, height: 0.18, depth: 0.032), materials: [SimpleMaterial(color: UIColor(red: 0.40, green: 0.22, blue: 0.10, alpha: 1), roughness: 0.6, isMetallic: false)])
        handle.position = SIMD3<Float>(0, -0.20, 0)
        paddle.addChild(handle)

        paddle.position = SIMD3<Float>(-1.0, 0.28, 0)
        paddle.orientation = simd_quatf(angle: Float.pi * 0.5, axis: SIMD3<Float>(0, 1, 0))
        paddleEntity = paddle
        root.addChild(paddle)
    }
}
#endif
