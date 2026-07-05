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

    @MainActor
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

        buildTightNet(into: root, fallbackMaterial: netMaterial)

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

    @MainActor
    func buildTightNet(into root: Entity, fallbackMaterial: SimpleMaterial) {
        #if compiler(>=6.4)
        if #available(iOS 27.0, *) {
            do {
                try buildClothNet(into: root)
                return
            } catch {
                logger.error("iPad cloth net failed \(error.localizedDescription, privacy: .public)")
            }
        }
        #endif

        buildStaticNet(into: root, material: fallbackMaterial)
    }

    func buildStaticNet(into root: Entity, material: SimpleMaterial) {
        var netMat = material
        netMat.faceCulling = .none
        let net = ModelEntity(mesh: .generateBox(width: 0.018, height: Self.netHeight, depth: Self.tableWidth + 0.08), materials: [netMat])
        net.name = "iPad Static Net"
        net.position = SIMD3<Float>(0, Self.netHeight * 0.5, 0)
        root.addChild(net)
        addVisibleNetGrid(into: root, width: Self.tableWidth + 0.08, height: Self.netHeight)
        addNetTape(into: root, width: Self.tableWidth + 0.08, height: Self.netHeight)
    }

    #if compiler(>=6.4)
    @MainActor
    @available(iOS 27.0, *)
    func buildClothNet(into root: Entity) throws {
        var simulation = ClothSimulationComponent(solver: .gaussSeidel(iterationCount: 24))
        simulation.gravity = SIMD3<Float>(0, -0.35, 0)
        simulation.wind = SIMD3<Float>.zero
        simulation.dampingFactor = 0.58
        simulation.timeStep = 1.0 / 120.0
        simulation.maximumStepsPerUpdate = .fixed(steps: 2)
        simulation.speedLimit = .automatic

        var netBodyMaterial = ClothBodyMaterial()
        netBodyMaterial.springStiffness = 0.995
        netBodyMaterial.bendStiffness = 0.94
        netBodyMaterial.crossTetherStiffness = 1.0
        netBodyMaterial.laplacianDamping = 0.58
        netBodyMaterial.staticFriction = 0.16
        netBodyMaterial.kineticFriction = 0.12
        simulation.materials["ipad-tight-net-body", ClothBodyMaterial.self] = netBodyMaterial

        var ballColliderMaterial = ClothColliderMaterial()
        ballColliderMaterial.staticFriction = 0.06
        ballColliderMaterial.kineticFriction = 0.04
        simulation.materials["ipad-table-tennis-ball", ClothColliderMaterial.self] = ballColliderMaterial

        root.components.set(simulation)

        let netWidth = Self.tableWidth + 0.08
        let columns = 80
        let rows = 8
        let meshData = makeNetMesh(width: netWidth, height: Self.netHeight, columns: columns, rows: rows)
        let clothMesh = try ClothMeshResource(positions: meshData.positions, triangleIndices: meshData.indices)
        let visualMesh = MeshResource(from: clothMesh)
        var netMaterial = SimpleMaterial(color: UIColor(red: 0.02, green: 0.03, blue: 0.03, alpha: 0.72), roughness: 0.42, isMetallic: false)
        netMaterial.faceCulling = .none

        let net = ModelEntity(mesh: visualMesh, materials: [netMaterial])
        net.name = "iPad Tight Cloth Net"
        net.position = SIMD3<Float>(0, 0, 0)

        var body = ClothBodyComponent(mesh: clothMesh)
        body.mass = 0.006
        body.materialNames = ["ipad-tight-net-body"]
        body.motionTypes.setAll(value: .dynamic)
        body.motionTypes.set(vertexIndices: pinnedNetVertexIndices(columns: columns, rows: rows), value: .kinematic)
        body.enableCollisions(towards: .defaultColliders)
        net.components.set(body)
        root.addChild(net)

        addVisibleNetGrid(into: root, width: netWidth, height: Self.netHeight)
        addNetTape(into: root, width: netWidth, height: Self.netHeight)
        addBallClothCollider(into: root)
    }

    @available(iOS 27.0, *)
    @MainActor
    func makeNetMesh(width: Float, height: Float, columns: Int, rows: Int) -> (positions: [SIMD3<Float>], indices: [UInt32]) {
        var positions: [SIMD3<Float>] = []
        positions.reserveCapacity((columns + 1) * (rows + 1))

        for row in 0...rows {
            let v = Float(row) / Float(rows)
            let y = v * height
            for column in 0...columns {
                let u = Float(column) / Float(columns)
                let z = (u - 0.5) * width
                positions.append(SIMD3<Float>(0, y, z))
            }
        }

        var indices: [UInt32] = []
        indices.reserveCapacity(columns * rows * 6)

        for row in 0..<rows {
            for column in 0..<columns {
                let lowerLeft = UInt32(row * (columns + 1) + column)
                let lowerRight = lowerLeft + 1
                let upperLeft = UInt32((row + 1) * (columns + 1) + column)
                let upperRight = upperLeft + 1
                indices += [lowerLeft, upperLeft, lowerRight, lowerRight, upperLeft, upperRight]
            }
        }

        return (positions, indices)
    }

    @available(iOS 27.0, *)
    func pinnedNetVertexIndices(columns: Int, rows: Int) -> [UInt32] {
        var pinned = Set<UInt32>()

        for column in 0...columns {
            pinned.insert(UInt32(rows * (columns + 1) + column))
            pinned.insert(UInt32(column))
        }

        for row in 0...rows {
            pinned.insert(UInt32(row * (columns + 1)))
            pinned.insert(UInt32(row * (columns + 1) + columns))
        }

        return Array(pinned)
    }

    @available(iOS 27.0, *)
    func addBallClothCollider(into root: Entity) {
        let collider = Entity()
        collider.name = "iPad Ball Cloth Collider"
        collider.position = simulation.position
        var component = ClothColliderComponent(shape: .sphere(.init(radius: Self.ballRadius * 1.08)))
        component.materialNames = ["ipad-table-tennis-ball"]
        component.isCollisionResponseEnabled = true
        component.enableCollisions(towards: .defaultBodies)
        collider.components.set(component)
        clothBallColliderEntity = collider
        root.addChild(collider)
    }
    #endif

    func addNetTape(into root: Entity, width: Float, height: Float) {
        let tapeMaterial = SimpleMaterial(color: UIColor.white.withAlphaComponent(0.94), roughness: 0.26, isMetallic: false)
        let sideTapeMaterial = SimpleMaterial(color: UIColor(white: 0.90, alpha: 0.96), roughness: 0.32, isMetallic: false)

        let topTape = ModelEntity(mesh: .generateBox(width: 0.014, height: 0.020, depth: width), materials: [tapeMaterial])
        topTape.name = "iPad Net Top Tape"
        topTape.position = SIMD3<Float>(0, height + 0.006, 0)
        root.addChild(topTape)

        let bottomTape = ModelEntity(mesh: .generateBox(width: 0.010, height: 0.008, depth: width), materials: [tapeMaterial])
        bottomTape.name = "iPad Net Bottom Tape"
        bottomTape.position = SIMD3<Float>(0, 0.004, 0)
        root.addChild(bottomTape)

        for z in [-width * 0.5, width * 0.5] {
            let sideTape = ModelEntity(mesh: .generateBox(width: 0.012, height: height + 0.024, depth: 0.015), materials: [sideTapeMaterial])
            sideTape.name = "iPad Net Side Tape"
            sideTape.position = SIMD3<Float>(0, height * 0.5 + 0.004, z)
            root.addChild(sideTape)
        }
    }

    func addVisibleNetGrid(into root: Entity, width: Float, height: Float) {
        let strandMaterial = SimpleMaterial(color: UIColor(red: 0.006, green: 0.008, blue: 0.010, alpha: 0.96), roughness: 0.36, isMetallic: false)
        let verticalCount = 32
        let horizontalCount = 7
        let strandThickness: Float = 0.0045
        let strandDepth: Float = 0.004

        for index in 0...verticalCount {
            let u = Float(index) / Float(verticalCount)
            let z = (u - 0.5) * width
            let strand = ModelEntity(
                mesh: .generateBox(width: strandDepth, height: height, depth: strandThickness),
                materials: [strandMaterial]
            )
            strand.name = "iPad Net Vertical Strand"
            strand.position = SIMD3<Float>(0, height * 0.5, z)
            root.addChild(strand)
        }

        for index in 1..<horizontalCount {
            let v = Float(index) / Float(horizontalCount)
            let y = v * height
            let strand = ModelEntity(
                mesh: .generateBox(width: strandDepth, height: strandThickness, depth: width),
                materials: [strandMaterial]
            )
            strand.name = "iPad Net Horizontal Strand"
            strand.position = SIMD3<Float>(0, y, 0)
            root.addChild(strand)
        }
    }

    func buildBall(into root: Entity) {
        let ball = ModelEntity(
            mesh: .generateSphere(radius: Self.ballRadius),
            materials: [SimpleMaterial(color: UIColor(red: 1.0, green: 0.54, blue: 0.20, alpha: 1), roughness: 0.24, isMetallic: false)]
        )
        ball.name = "iPad table tennis ball"
        ball.scale = SIMD3<Float>(repeating: activeBallScale)
        ballEntity = ball
        root.addChild(ball)
    }

    func buildProjectedTrajectoryMarkers(into root: Entity) {
        projectedTrajectoryMarkers.removeAll()
        let markerMaterial = SimpleMaterial(color: UIColor(red: 0.18, green: 0.74, blue: 1.0, alpha: 0.66), roughness: 0.22, isMetallic: false)
        for index in 0..<32 {
            let radius = 0.009 - Float(index) * 0.00012
            let marker = ModelEntity(mesh: .generateSphere(radius: max(radius, 0.0045)), materials: [markerMaterial])
            marker.name = "iPad Projected Trajectory \(index + 1)"
            marker.isEnabled = false
            marker.position = SIMD3<Float>(0, -0.4, 0)
            projectedTrajectoryMarkers.append(marker)
            root.addChild(marker)
        }
    }

    func updateProjectedTrajectoryMarkers() {
        guard showProjectedTrajectory, !projectedTrajectoryMarkers.isEmpty else {
            hideProjectedTrajectoryMarkers()
            return
        }

        applyProjectedTrajectoryTint()
        var projection = simulation
        let stepsPerMarker = 4
        for index in projectedTrajectoryMarkers.indices {
            for _ in 0..<stepsPerMarker {
                _ = projection.step(dt: Self.fixedTimeStep)
            }
            let inUsefulRange = abs(projection.position.x) <= Self.tableLength * 0.78 &&
                abs(projection.position.z) <= Self.tableWidth * 0.72 &&
                projection.position.y >= -0.12
            projectedTrajectoryMarkers[index].position = projection.position
            projectedTrajectoryMarkers[index].isEnabled = inUsefulRange && !projection.isStopped
            if projection.isStopped {
                for hiddenIndex in projectedTrajectoryMarkers.indices where hiddenIndex > index {
                    projectedTrajectoryMarkers[hiddenIndex].isEnabled = false
                }
                break
            }
        }
    }

    func hideProjectedTrajectoryMarkers() {
        for marker in projectedTrajectoryMarkers {
            marker.isEnabled = false
        }
    }

    // blue when the receiver will return the shot in flight, subtle red when the
    // shot ends the point. materials only change when the verdict changes
    func applyProjectedTrajectoryTint() {
        guard appliedTrajectoryTintSucceeds != projectedShotSucceeds else { return }
        appliedTrajectoryTintSucceeds = projectedShotSucceeds
        let color = projectedShotSucceeds == false
            ? UIColor(red: 1.0, green: 0.38, blue: 0.32, alpha: 0.52)
            : UIColor(red: 0.18, green: 0.74, blue: 1.0, alpha: 0.66)
        let material = SimpleMaterial(color: color, roughness: 0.22, isMetallic: false)
        for marker in projectedTrajectoryMarkers {
            marker.model?.materials = [material]
        }
    }

    func buildPaddle(into root: Entity) {
        let leftPaddle = makePaddle(
            name: "iPad left paddle",
            bladeColor: UIColor(red: 0.82, green: 0.12, blue: 0.07, alpha: 1),
            handleColor: UIColor(red: 0.40, green: 0.22, blue: 0.10, alpha: 1)
        )
        leftPaddle.position = SIMD3<Float>(-1.0, 0.28, 0)
        leftPaddle.orientation = simd_quatf(angle: Float.pi * 0.5, axis: SIMD3<Float>(0, 1, 0))
        paddleEntity = leftPaddle
        root.addChild(leftPaddle)

        let rightPaddle = makePaddle(
            name: "iPad right paddle",
            bladeColor: UIColor(red: 0.12, green: 0.38, blue: 0.92, alpha: 1),
            handleColor: UIColor(red: 0.26, green: 0.18, blue: 0.10, alpha: 1)
        )
        rightPaddle.position = SIMD3<Float>(1.0, 0.28, 0)
        rightPaddle.orientation = simd_quatf(angle: -Float.pi * 0.5, axis: SIMD3<Float>(0, 1, 0))
        rightPaddle.isEnabled = inputMode == .twoPlayer
        opponentPaddleEntity = rightPaddle
        root.addChild(rightPaddle)
    }

    private func makePaddle(name: String, bladeColor: UIColor, handleColor: UIColor) -> Entity {
        let paddle = Entity()
        paddle.name = name
        let blade = ModelEntity(mesh: .generateSphere(radius: 1), materials: [SimpleMaterial(color: bladeColor, roughness: 0.28, isMetallic: false)])
        blade.scale = SIMD3<Float>(0.15, 0.13, 0.012)
        paddle.addChild(blade)

        let handle = ModelEntity(mesh: .generateBox(width: 0.052, height: 0.18, depth: 0.032), materials: [SimpleMaterial(color: handleColor, roughness: 0.6, isMetallic: false)])
        handle.position = SIMD3<Float>(0, -0.20, 0)
        paddle.addChild(handle)
        return paddle
    }
}
#endif
