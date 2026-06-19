#if os(visionOS)
import RealityKit
import UIKit
import simd

extension TableTennisExperienceModel {
    func buildTightNet(into root: Entity, fallbackMaterial: SimpleMaterial) {
        #if compiler(>=6.4)
        if #available(visionOS 27.0, *) {
            do {
                try buildClothNet(into: root)
                return
            } catch {
                buildStaticNet(into: root, material: fallbackMaterial)
                return
            }
        }
        #endif

        buildStaticNet(into: root, material: fallbackMaterial)
    }

    #if compiler(>=6.4)
    @available(visionOS 27.0, *)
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
        simulation.materials["tight-net-body", ClothBodyMaterial.self] = netBodyMaterial

        var ballColliderMaterial = ClothColliderMaterial()
        ballColliderMaterial.staticFriction = 0.06
        ballColliderMaterial.kineticFriction = 0.04
        simulation.materials["table-tennis-ball", ClothColliderMaterial.self] = ballColliderMaterial

        root.components.set(simulation)

        let netWidth = TableTennisMatchSimulation.tableWidth + 0.10
        let netHeight = TableTennisMatchSimulation.netHeight
        let columns = 80
        let rows = 8
        let meshData = makeNetMesh(width: netWidth, height: netHeight, columns: columns, rows: rows)
        let clothMesh = try ClothMeshResource(positions: meshData.positions, triangleIndices: meshData.indices)
        let visualMesh = MeshResource(from: clothMesh)
        var netMaterial = SimpleMaterial(color: UIColor(red: 0.02, green: 0.03, blue: 0.03, alpha: 0.72), roughness: 0.42, isMetallic: false)
        netMaterial.faceCulling = .none

        let net = ModelEntity(mesh: visualMesh, materials: [netMaterial])
        net.name = "Tight Cloth Net"
        net.position = SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight, 0)

        var body = ClothBodyComponent(mesh: clothMesh)
        body.mass = 0.006
        body.materialNames = ["tight-net-body"]
        body.motionTypes.setAll(value: .dynamic)
        body.motionTypes.set(vertexIndices: pinnedNetVertexIndices(columns: columns, rows: rows), value: .kinematic)
        body.enableCollisions(towards: .defaultColliders)
        net.components.set(body)

        root.addChild(net)

        addVisibleNetGrid(into: root, width: netWidth, height: netHeight)
        addNetTape(into: root, width: netWidth, height: netHeight)
        addBallClothCollider(into: root)
    }

    @available(visionOS 27.0, *)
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

    @available(visionOS 27.0, *)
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

    @available(visionOS 27.0, *)
    func addBallClothCollider(into root: Entity) {
        let collider = Entity()
        collider.name = "Ball Cloth Collider"
        collider.position = simulation.position
        var component = ClothColliderComponent(shape: .sphere(.init(radius: TableTennisMatchSimulation.ballRadius * 1.08)))
        component.materialNames = ["table-tennis-ball"]
        component.isCollisionResponseEnabled = true
        component.enableCollisions(towards: .defaultBodies)
        collider.components.set(component)
        clothBallColliderEntity = collider
        root.addChild(collider)
    }
    #endif
}
#endif
