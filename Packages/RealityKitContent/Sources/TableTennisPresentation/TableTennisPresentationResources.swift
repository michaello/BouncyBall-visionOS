import Foundation
import RealityKit

#if os(macOS)
import AppKit
typealias PresentationColor = NSColor
#else
import UIKit
typealias PresentationColor = UIColor
#endif

enum PresentationMeshKey: Hashable {
    case tableTop
    case tableLineLong
    case tableLineShort
    case tableLeg
    case tableFoot
    case net
    case netTape
    case netPost
    case ball
    case paddleBlade
    case paddleRubber
    case paddleHandle
    case targetBacking
    case targetTile
    case tableTargetMarker
    case robotBody
    case robotHead
    case robotEye
    case robotAntenna
    case robotArm
    case effectSpark
    case trajectoryMarker
    case shadowBall
    case shadowPaddle
}

@MainActor
final class PresentationResourceCache {
    private(set) var meshes: [PresentationMeshKey: MeshResource] = [:]

    let tableMaterial: PhysicallyBasedMaterial
    let tableEdgeMaterial: PhysicallyBasedMaterial
    let lineMaterial: SimpleMaterial
    let legMaterial: PhysicallyBasedMaterial
    let footMaterial: SimpleMaterial
    let netMaterial: PhysicallyBasedMaterial
    let metalMaterial: PhysicallyBasedMaterial
    let ballMaterial: PhysicallyBasedMaterial
    let leftPaddleMaterial: PhysicallyBasedMaterial
    let rightPaddleMaterial: PhysicallyBasedMaterial
    let paddleWoodMaterial: PhysicallyBasedMaterial
    let targetBackingMaterial: SimpleMaterial
    let targetMaterial: SimpleMaterial
    let activeTargetMaterial: SimpleMaterial
    let robotBodyMaterial: PhysicallyBasedMaterial
    let robotAccentMaterial: PhysicallyBasedMaterial
    let robotEyeMaterial: SimpleMaterial
    let trajectoryMaterial: SimpleMaterial
    let projectedGoodMaterial: SimpleMaterial
    let projectedBadMaterial: SimpleMaterial
    let sparkMaterial: SimpleMaterial
    let celebrationMaterial: SimpleMaterial
    let shadowMaterial: SimpleMaterial

    init() {
        tableMaterial = Self.pbr(
            color: Self.color(0.035, 0.42, 0.32),
            roughness: 0.34,
            clearcoat: 0.42,
            clearcoatRoughness: 0.22
        )
        tableEdgeMaterial = Self.pbr(color: Self.color(0.018, 0.13, 0.105), roughness: 0.48)
        lineMaterial = SimpleMaterial(color: Self.color(0.98, 0.97, 0.91), roughness: 0.18, isMetallic: false)
        legMaterial = Self.pbr(color: Self.color(0.28, 0.20, 0.13), roughness: 0.68)
        footMaterial = SimpleMaterial(color: Self.color(0.035, 0.038, 0.044), roughness: 0.58, isMetallic: false)
        netMaterial = Self.pbr(color: Self.color(0.018, 0.025, 0.032, 0.84), roughness: 0.58)
        metalMaterial = Self.pbr(color: Self.color(0.82, 0.86, 0.90), roughness: 0.30, metallic: 0.82)
        ballMaterial = Self.pbr(
            color: Self.color(1.0, 0.43, 0.09),
            roughness: 0.28,
            clearcoat: 0.22,
            clearcoatRoughness: 0.36
        )
        leftPaddleMaterial = Self.pbr(color: Self.color(0.91, 0.08, 0.055), roughness: 0.76)
        rightPaddleMaterial = Self.pbr(color: Self.color(0.055, 0.18, 0.92), roughness: 0.76)
        paddleWoodMaterial = Self.pbr(color: Self.color(0.46, 0.27, 0.12), roughness: 0.62)
        targetBackingMaterial = SimpleMaterial(color: Self.color(0.055, 0.07, 0.11), roughness: 0.52, isMetallic: true)
        targetMaterial = SimpleMaterial(color: Self.color(0.08, 0.68, 0.76, 0.82), roughness: 0.26, isMetallic: false)
        activeTargetMaterial = SimpleMaterial(color: Self.color(1.0, 0.78, 0.10), roughness: 0.16, isMetallic: false)
        robotBodyMaterial = Self.pbr(color: Self.color(0.88, 0.93, 0.98), roughness: 0.28, metallic: 0.38)
        robotAccentMaterial = Self.pbr(color: Self.color(0.15, 0.77, 0.92), roughness: 0.22, metallic: 0.20)
        robotEyeMaterial = SimpleMaterial(color: Self.color(0.05, 0.13, 0.19), roughness: 0.08, isMetallic: false)
        trajectoryMaterial = SimpleMaterial(color: Self.color(0.98, 0.98, 1.0, 0.66), roughness: 0.22, isMetallic: false)
        projectedGoodMaterial = SimpleMaterial(color: Self.color(0.18, 0.76, 1.0, 0.72), roughness: 0.18, isMetallic: false)
        projectedBadMaterial = SimpleMaterial(color: Self.color(1.0, 0.32, 0.26, 0.65), roughness: 0.18, isMetallic: false)
        sparkMaterial = SimpleMaterial(color: Self.color(1.0, 0.82, 0.20, 0.88), roughness: 0.12, isMetallic: false)
        celebrationMaterial = SimpleMaterial(color: Self.color(0.32, 0.92, 0.84, 0.90), roughness: 0.12, isMetallic: false)
        shadowMaterial = SimpleMaterial(color: Self.color(0.0, 0.0, 0.0, 0.13), roughness: 0.90, isMetallic: false)
    }

    var materialCount: Int { 23 }

    func removeAllMeshes() {
        meshes.removeAll(keepingCapacity: true)
    }

    func mesh(_ key: PresentationMeshKey, configuration: TableTennisPresentationConfiguration) -> MeshResource {
        if let mesh = meshes[key] {
            return mesh
        }

        let mesh: MeshResource
        switch key {
        case .tableTop:
            mesh = .generateBox(width: configuration.tableLength, height: configuration.tableThickness, depth: configuration.tableWidth, cornerRadius: 0.018)
        case .tableLineLong:
            mesh = .generateBox(width: configuration.tableLength - 0.026, height: 0.006, depth: 0.016, cornerRadius: 0.003)
        case .tableLineShort:
            mesh = .generateBox(width: 0.016, height: 0.006, depth: configuration.tableWidth - 0.026, cornerRadius: 0.003)
        case .tableLeg:
            mesh = .generateBox(width: 0.055, height: configuration.tableHeight - 0.06, depth: 0.055, cornerRadius: 0.012)
        case .tableFoot:
            mesh = .generateBox(width: 0.16, height: 0.025, depth: 0.11, cornerRadius: 0.012)
        case .net:
            mesh = .generateBox(width: 0.014, height: configuration.netHeight, depth: configuration.tableWidth + 0.10)
        case .netTape:
            mesh = .generateBox(width: 0.020, height: 0.018, depth: configuration.tableWidth + 0.12, cornerRadius: 0.005)
        case .netPost:
            mesh = .generateBox(width: 0.034, height: configuration.netHeight + 0.08, depth: 0.034, cornerRadius: 0.006)
        case .ball:
            mesh = .generateSphere(radius: configuration.ballRadius)
        case .paddleBlade:
            mesh = .generateSphere(radius: 1)
        case .paddleRubber:
            mesh = .generateSphere(radius: 1)
        case .paddleHandle:
            mesh = .generateBox(width: 0.058, height: 0.205, depth: 0.036, cornerRadius: 0.012)
        case .targetBacking:
            mesh = .generateBox(width: 0.035, height: 0.76, depth: 0.86, cornerRadius: 0.05)
        case .targetTile:
            mesh = .generateBox(width: 0.022, height: 0.19, depth: 0.19, cornerRadius: 0.035)
        case .tableTargetMarker:
            mesh = .generateCylinder(height: 0.006, radius: 0.095)
        case .robotBody:
            mesh = .generateSphere(radius: 0.11)
        case .robotHead:
            mesh = .generateBox(width: 0.20, height: 0.15, depth: 0.16, cornerRadius: 0.055)
        case .robotEye:
            mesh = .generateSphere(radius: 0.018)
        case .robotAntenna:
            mesh = .generateCylinder(height: 0.11, radius: 0.009)
        case .robotArm:
            mesh = .generateCylinder(height: 0.17, radius: 0.018)
        case .effectSpark:
            mesh = .generateSphere(radius: 0.010)
        case .trajectoryMarker:
            mesh = .generateSphere(radius: 0.006)
        case .shadowBall:
            mesh = .generateBox(width: 0.12, height: 0.0015, depth: 0.075, cornerRadius: 0.035)
        case .shadowPaddle:
            mesh = .generateBox(width: 0.34, height: 0.0015, depth: 0.20, cornerRadius: 0.075)
        }
        meshes[key] = mesh
        return mesh
    }

    private static func pbr(
        color: PresentationColor,
        roughness: Float,
        metallic: Float = 0,
        clearcoat: Float = 0,
        clearcoatRoughness: Float = 0
    ) -> PhysicallyBasedMaterial {
        var material = PhysicallyBasedMaterial()
        material.baseColor = .init(tint: color)
        material.roughness = .init(floatLiteral: roughness)
        material.metallic = .init(floatLiteral: metallic)
        material.clearcoat = .init(floatLiteral: clearcoat)
        material.clearcoatRoughness = .init(floatLiteral: clearcoatRoughness)
        return material
    }

    private static func color(_ red: CGFloat, _ green: CGFloat, _ blue: CGFloat, _ alpha: CGFloat = 1) -> PresentationColor {
        PresentationColor(red: red, green: green, blue: blue, alpha: alpha)
    }
}
