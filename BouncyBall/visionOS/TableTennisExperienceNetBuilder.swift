#if os(visionOS)
import RealityKit
import UIKit
import simd

extension TableTennisExperienceModel {
    func buildStaticNet(into root: Entity) {
        let net = ModelEntity(
            mesh: .generateBox(width: 0.014, height: TableTennisMatchSimulation.netHeight, depth: TableTennisMatchSimulation.tableWidth + 0.10),
            materials: [TableTennisRealisticMaterials.netWeave]
        )
        net.name = "Static Net"
        net.position = SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + TableTennisMatchSimulation.netHeight * 0.5, 0)
        root.addChild(net)
        addVisibleNetGrid(into: root, width: TableTennisMatchSimulation.tableWidth + 0.10, height: TableTennisMatchSimulation.netHeight)
        addNetTape(into: root, width: TableTennisMatchSimulation.tableWidth + 0.10, height: TableTennisMatchSimulation.netHeight)
    }

    func addNetTape(into root: Entity, width: Float, height: Float) {
        let tapeMaterial = SimpleMaterial(color: UIColor.white.withAlphaComponent(0.94), roughness: 0.26, isMetallic: false)
        let sideTapeMaterial = SimpleMaterial(color: UIColor(white: 0.90, alpha: 0.96), roughness: 0.32, isMetallic: false)

        let topTape = ModelEntity(mesh: .generateBox(width: 0.014, height: 0.020, depth: width), materials: [tapeMaterial])
        topTape.name = "Net Top Tape"
        topTape.position = SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + height + 0.006, 0)
        root.addChild(topTape)

        let bottomTape = ModelEntity(mesh: .generateBox(width: 0.010, height: 0.008, depth: width), materials: [tapeMaterial])
        bottomTape.name = "Net Bottom Tape"
        bottomTape.position = SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + 0.004, 0)
        root.addChild(bottomTape)

        for z in [-width * 0.5, width * 0.5] {
            let sideTape = ModelEntity(mesh: .generateBox(width: 0.012, height: height + 0.024, depth: 0.015), materials: [sideTapeMaterial])
            sideTape.name = "Net Side Tape"
            sideTape.position = SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + height * 0.5 + 0.004, z)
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
            strand.name = "Net Vertical Strand"
            strand.position = SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + height * 0.5, z)
            root.addChild(strand)
        }

        for index in 1..<horizontalCount {
            let v = Float(index) / Float(horizontalCount)
            let y = TableTennisMatchSimulation.tableHeight + v * height
            let strand = ModelEntity(
                mesh: .generateBox(width: strandDepth, height: strandThickness, depth: width),
                materials: [strandMaterial]
            )
            strand.name = "Net Horizontal Strand"
            strand.position = SIMD3<Float>(0, y, 0)
            root.addChild(strand)
        }
    }

}
#endif
