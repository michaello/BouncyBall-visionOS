#if os(visionOS)
import SwiftUI
import RealityKit
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    func buildTable(into root: Entity) {
        let tableMaterial = SimpleMaterial(color: UIColor(red: 0.08, green: 0.34, blue: 0.27, alpha: 1), roughness: 0.36, isMetallic: false)
        let lineMaterial = SimpleMaterial(color: .white, roughness: 0.2, isMetallic: false)
        let woodMaterial = SimpleMaterial(color: UIColor(red: 0.46, green: 0.34, blue: 0.22, alpha: 1), roughness: 0.72, isMetallic: false)
        var netMaterial = SimpleMaterial(color: UIColor(red: 0.02, green: 0.03, blue: 0.03, alpha: 0.82), roughness: 0.18, isMetallic: false)
        netMaterial.faceCulling = .none

        let tabletop = ModelEntity(
            mesh: .generateBox(
                width: TableTennisMatchSimulation.tableLength,
                height: TableTennisMatchSimulation.tableThickness,
                depth: TableTennisMatchSimulation.tableWidth
            ),
            materials: [tableMaterial]
        )
        tabletop.name = "Table Top"
        tabletop.position = SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight - TableTennisMatchSimulation.tableThickness * 0.5, 0)
        root.addChild(tabletop)

        addLine(width: TableTennisMatchSimulation.tableLength, depth: 0.018, position: SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + 0.003, 0), root: root, material: lineMaterial)
        addLine(width: 0.018, depth: TableTennisMatchSimulation.tableWidth, position: SIMD3<Float>(-TableTennisMatchSimulation.tableLength * 0.5 + 0.012, TableTennisMatchSimulation.tableHeight + 0.004, 0), root: root, material: lineMaterial)
        addLine(width: 0.018, depth: TableTennisMatchSimulation.tableWidth, position: SIMD3<Float>(TableTennisMatchSimulation.tableLength * 0.5 - 0.012, TableTennisMatchSimulation.tableHeight + 0.004, 0), root: root, material: lineMaterial)
        addLine(width: TableTennisMatchSimulation.tableLength, depth: 0.018, position: SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + 0.004, -TableTennisMatchSimulation.tableWidth * 0.5 + 0.012), root: root, material: lineMaterial)
        addLine(width: TableTennisMatchSimulation.tableLength, depth: 0.018, position: SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + 0.004, TableTennisMatchSimulation.tableWidth * 0.5 - 0.012), root: root, material: lineMaterial)

        buildTightNet(into: root, fallbackMaterial: netMaterial)

        for z in [-TableTennisMatchSimulation.tableWidth * 0.5 - 0.05, TableTennisMatchSimulation.tableWidth * 0.5 + 0.05] {
            let post = ModelEntity(
                mesh: .generateBox(width: 0.035, height: TableTennisMatchSimulation.netHeight + 0.06, depth: 0.035),
                materials: [lineMaterial]
            )
            post.position = SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + (TableTennisMatchSimulation.netHeight + 0.06) * 0.5, z)
            root.addChild(post)
        }

        for x in [-0.98, 0.98] {
            for z in [-0.52, 0.52] {
                let leg = ModelEntity(mesh: .generateBox(width: 0.055, height: TableTennisMatchSimulation.tableHeight, depth: 0.055), materials: [woodMaterial])
                leg.position = SIMD3<Float>(Float(x), TableTennisMatchSimulation.tableHeight * 0.5, Float(z))
                root.addChild(leg)
            }
        }

        // The simulation still has floor collision; rendering it here reads like a second table in a volumetric window.
    }

    func addLine(width: Float, depth: Float, position: SIMD3<Float>, root: Entity, material: SimpleMaterial) {
        let line = ModelEntity(mesh: .generateBox(width: width, height: 0.006, depth: depth), materials: [material])
        line.position = position
        root.addChild(line)
    }

    func buildBall(into root: Entity) {
        let material = SimpleMaterial(color: UIColor(red: 1.0, green: 0.42, blue: 0.12, alpha: 1), roughness: 0.18, isMetallic: false)
        let ball = ModelEntity(mesh: .generateSphere(radius: TableTennisMatchSimulation.ballRadius), materials: [material])
        ball.name = "Table Tennis Ball"
        ballEntity = ball
        root.addChild(ball)
    }

    func buildPaddleProxy(into root: Entity) {
        let leftPaddle = TableTennisPaddleFactory.makePaddle(
            name: "Left Paddle",
            frontColor: UIColor(red: 0.82, green: 0.05, blue: 0.035, alpha: 1),
            backColor: UIColor(red: 0.03, green: 0.035, blue: 0.04, alpha: 1),
            accentColor: UIColor(red: 0.70, green: 0.11, blue: 0.08, alpha: 1),
            enablesManipulation: true
        )
        leftPaddle.position = SIMD3<Float>(-1.22, TableTennisMatchSimulation.tableHeight + 0.24, -0.62)
        leftPaddle.scale = SIMD3<Float>(repeating: 1.55)
        leftPaddle.look(at: SIMD3<Float>(-0.82, TableTennisMatchSimulation.tableHeight + 0.15, -1.24), from: leftPaddle.position, relativeTo: root)
        leftIdlePaddleEntity = leftPaddle
        root.addChild(leftPaddle)

        let rightPaddle = TableTennisPaddleFactory.makePaddle(
            name: "Right Paddle",
            frontColor: UIColor(red: 0.04, green: 0.09, blue: 0.82, alpha: 1),
            backColor: UIColor(red: 0.025, green: 0.028, blue: 0.035, alpha: 1),
            accentColor: UIColor(red: 0.08, green: 0.18, blue: 0.70, alpha: 1),
            enablesManipulation: true
        )
        rightPaddle.position = SIMD3<Float>(1.22, TableTennisMatchSimulation.tableHeight + 0.24, -0.62)
        rightPaddle.scale = SIMD3<Float>(repeating: 1.55)
        rightPaddle.look(at: SIMD3<Float>(0.82, TableTennisMatchSimulation.tableHeight + 0.15, -1.24), from: rightPaddle.position, relativeTo: root)
        rightIdlePaddleEntity = rightPaddle
        root.addChild(rightPaddle)

        let paddle = TableTennisPaddleFactory.makePaddle(
            name: "Strike Paddle",
            frontColor: UIColor(red: 1.0, green: 0.20, blue: 0.04, alpha: 1),
            backColor: UIColor(red: 0.08, green: 0.025, blue: 0.018, alpha: 1),
            accentColor: UIColor(red: 1.0, green: 0.48, blue: 0.10, alpha: 1),
            enablesManipulation: false
        )
        paddle.isEnabled = false
        paddle.scale = SIMD3<Float>(repeating: 1.34)
        paddleProxyEntity = paddle
        root.addChild(paddle)
    }

    func buildHandDebugVisuals(into root: Entity) {
        let material = SimpleMaterial(color: UIColor.systemCyan.withAlphaComponent(0.82), roughness: 0.25, isMetallic: false)
        for jointName in mountedHandJointNames {
            let marker = ModelEntity(mesh: .generateSphere(radius: 0.014), materials: [material])
            marker.name = "Right Hand \(jointName)"
            marker.isEnabled = false
            marker.position = SIMD3<Float>(0, -0.30, 0)
            handDebugJointEntities[jointName] = marker
            root.addChild(marker)
        }
    }

    func buildImmersiveHandDebugVisuals(into root: Entity) {
        let material = SimpleMaterial(color: UIColor.systemYellow.withAlphaComponent(0.88), roughness: 0.18, isMetallic: false)
        for jointName in mountedHandJointNames {
            let marker = ModelEntity(mesh: .generateSphere(radius: 0.018), materials: [material])
            marker.name = "Immersive Hand \(jointName)"
            marker.isEnabled = false
            marker.position = SIMD3<Float>(0, -0.30, 0)
            immersiveHandDebugJointEntities[jointName] = marker
            root.addChild(marker)
        }
    }

    func hideHandDebugVisuals() {
        for marker in handDebugJointEntities.values {
            marker.isEnabled = false
        }
        for marker in immersiveHandDebugJointEntities.values {
            marker.isEnabled = false
        }
        immersiveHandPaddleEntity?.isEnabled = false
    }

    func buildTrajectoryMarkers(into root: Entity) {
        trajectoryMarkers.removeAll()
        let material = SimpleMaterial(color: UIColor.white.withAlphaComponent(0.62), roughness: 0.25, isMetallic: false)
        for _ in 0..<28 {
            let marker = ModelEntity(mesh: .generateSphere(radius: 0.006), materials: [material])
            marker.isEnabled = false
            marker.position = SIMD3<Float>(0, -0.3, 0)
            trajectoryMarkers.append(marker)
            root.addChild(marker)
        }
    }
}
#endif
