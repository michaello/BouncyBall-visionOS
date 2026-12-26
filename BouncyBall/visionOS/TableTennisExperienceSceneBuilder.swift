#if os(visionOS)
import SwiftUI
import RealityKit
import RealityKitContent
import TableTennisPresentation
import Combine
import ARKit
import UIKit
import os
import simd

extension TableTennisExperienceModel {
    func buildTable(into root: Entity) {
        authoredTableVisualRootEntity = nil
        proceduralTableVisualRootEntity = nil
        authoredTableVisualLoaded = false
        authoredTableLoadError = nil

        let authoredRoot = Entity()
        authoredRoot.name = "Authored Table Visual Root"
        authoredTableVisualRootEntity = authoredRoot
        if let authoredTable = loadAuthoredTableVisualEntity() {
            authoredRoot.addChild(authoredTable)
            root.addChild(authoredRoot)
            authoredTableVisualLoaded = true
        } else {
            authoredTableVisualRootEntity = nil
        }

        let proceduralRoot = Entity()
        proceduralRoot.name = "Procedural Table Visual Root"
        buildProceduralTable(into: proceduralRoot)
        root.addChild(proceduralRoot)
        proceduralTableVisualRootEntity = proceduralRoot
        applyTableVisualSelection()
    }

    func buildProceduralTable(into root: Entity) {
        decorativeDetailEntities.removeAll()
        let tableMaterial = TableTennisRealisticMaterials.tabletop
        let lineMaterial = SimpleMaterial(color: UIColor(white: 0.96, alpha: 1), roughness: 0.18, isMetallic: false)
        let legMaterial = TableTennisRealisticMaterials.tableWood
        let footMaterial = SimpleMaterial(color: UIColor(red: 0.05, green: 0.05, blue: 0.052, alpha: 1), roughness: 0.52, isMetallic: false)
        let netPostMaterial = TableTennisRealisticMaterials.netPostMetal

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
        tabletop.components.set(TableTennisInputComponent(role: .table))
        root.addChild(tabletop)

        addLine(width: TableTennisMatchSimulation.tableLength, depth: 0.018, position: SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + 0.003, 0), root: root, material: lineMaterial)
        addLine(width: 0.018, depth: TableTennisMatchSimulation.tableWidth, position: SIMD3<Float>(-TableTennisMatchSimulation.tableLength * 0.5 + 0.012, TableTennisMatchSimulation.tableHeight + 0.004, 0), root: root, material: lineMaterial)
        addLine(width: 0.018, depth: TableTennisMatchSimulation.tableWidth, position: SIMD3<Float>(TableTennisMatchSimulation.tableLength * 0.5 - 0.012, TableTennisMatchSimulation.tableHeight + 0.004, 0), root: root, material: lineMaterial)
        addLine(width: TableTennisMatchSimulation.tableLength, depth: 0.018, position: SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + 0.004, -TableTennisMatchSimulation.tableWidth * 0.5 + 0.012), root: root, material: lineMaterial)
        addLine(width: TableTennisMatchSimulation.tableLength, depth: 0.018, position: SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + 0.004, TableTennisMatchSimulation.tableWidth * 0.5 - 0.012), root: root, material: lineMaterial)
        addTableEdgeDetail(into: root)
        addTableUndersideDetail(into: root)

        buildTightNet(into: root)

        for z in [-TableTennisMatchSimulation.tableWidth * 0.5 - 0.05, TableTennisMatchSimulation.tableWidth * 0.5 + 0.05] {
            let post = ModelEntity(
                mesh: .generateBox(width: 0.035, height: TableTennisMatchSimulation.netHeight + 0.06, depth: 0.035),
                materials: [netPostMaterial]
            )
            post.name = "Net Post"
            post.position = SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + (TableTennisMatchSimulation.netHeight + 0.06) * 0.5, z)
            root.addChild(post)
        }

        for x in [-0.98, 0.98] {
            for z in [-0.52, 0.52] {
                let leg = ModelEntity(mesh: .generateBox(width: 0.052, height: TableTennisMatchSimulation.tableHeight, depth: 0.052), materials: [legMaterial])
                leg.name = "Table Leg"
                leg.position = SIMD3<Float>(Float(x), TableTennisMatchSimulation.tableHeight * 0.5, Float(z))
                root.addChild(leg)

                let foot = ModelEntity(mesh: .generateBox(width: 0.14, height: 0.018, depth: 0.095), materials: [footMaterial])
                foot.name = "Table Leg Foot"
                foot.position = SIMD3<Float>(Float(x), 0.011, Float(z))
                decorativeDetailEntities.append(foot)
                root.addChild(foot)
            }
        }

        // The simulation still has floor collision; rendering it here reads like a second table in a volumetric window.
    }

    func loadAuthoredTableVisualEntity() -> Entity? {
        do {
            #if DEBUG && targetEnvironment(simulator)
            let name = ProcessInfo.processInfo.environment["REVIVAL_TABLE"] == "AuthoredTable" ? "AuthoredTable" : "FoldingTable"
            #else
            let name = "FoldingTable"
            #endif
            let table = try Entity.load(named: name, in: realityKitContentBundle)
            #if DEBUG
            print("Loaded " + name)
            #endif
            if name == "FoldingTable", let parent = authoredTableVisualRootEntity {
                TournamentFinish.apply(to: table, in: parent, height: TableTennisMatchSimulation.tableHeight)
            }
            table.name = "Authored Table Asset"
            table.position = .zero
            table.orientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
            table.scale = SIMD3<Float>(repeating: 1)
            table.components.set(TableTennisInputComponent(role: .table))
            return table
        } catch {
            authoredTableLoadError = error.localizedDescription
            return nil
        }
    }

    func applyTableVisualSelection() {
        if authoredTableVisualLoaded {
            authoredTableVisualRootEntity?.isEnabled = !showProceduralTableVisual
            proceduralTableVisualRootEntity?.isEnabled = showProceduralTableVisual
        } else {
            authoredTableVisualRootEntity?.isEnabled = false
            proceduralTableVisualRootEntity?.isEnabled = true
            if !showProceduralTableVisual {
                showProceduralTableVisual = true
            }
        }
        updateVisualAssetStatus()
    }

    func updateVisualAssetStatus() {
        if authoredTableVisualLoaded {
            visualAssetStatus = showProceduralTableVisual ? "Procedural compare" : "Authored USD"
        } else if let authoredTableLoadError {
            visualAssetStatus = authoredTableLoadError.isEmpty ? "Procedural fallback" : "Fallback: load failed"
        } else {
            visualAssetStatus = "Procedural fallback"
        }
    }

    func addLine(width: Float, depth: Float, position: SIMD3<Float>, root: Entity, material: SimpleMaterial) {
        let line = ModelEntity(mesh: .generateBox(width: width, height: 0.006, depth: depth), materials: [material])
        line.position = position
        root.addChild(line)
    }

    func buildBall(into root: Entity) {
        let material = TableTennisRealisticMaterials.ball
        let ball = ModelEntity(mesh: .generateSphere(radius: TableTennisMatchSimulation.ballRadius), materials: [material])
        ball.name = "Table Tennis Ball"
        ball.scale = SIMD3<Float>(repeating: activeBallScale)
        addBallRotationMarkers(to: ball)
        ball.components.set(TableTennisInputComponent(role: .ball))
        ballEntity = ball
        root.addChild(ball)
    }

    func addTableEdgeDetail(into root: Entity) {
        let edgeMaterial = SimpleMaterial(color: UIColor(red: 0.018, green: 0.12, blue: 0.095, alpha: 1), roughness: 0.48, isMetallic: false)
        let tableLength = TableTennisMatchSimulation.tableLength
        let tableWidth = TableTennisMatchSimulation.tableWidth
        let y = TableTennisMatchSimulation.tableHeight - TableTennisMatchSimulation.tableThickness - 0.014

        let sideDepth: Float = 0.028
        for z in [-tableWidth * 0.5 - sideDepth * 0.5, tableWidth * 0.5 + sideDepth * 0.5] {
            let band = ModelEntity(
                mesh: .generateBox(width: tableLength + 0.042, height: 0.034, depth: sideDepth),
                materials: [edgeMaterial]
            )
            band.name = "Table Side Edge"
            band.position = SIMD3<Float>(0, y, z)
            decorativeDetailEntities.append(band)
            root.addChild(band)
        }

        let endWidth: Float = 0.028
        for x in [-tableLength * 0.5 - endWidth * 0.5, tableLength * 0.5 + endWidth * 0.5] {
            let band = ModelEntity(
                mesh: .generateBox(width: endWidth, height: 0.034, depth: tableWidth + 0.098),
                materials: [edgeMaterial]
            )
            band.name = "Table End Edge"
            band.position = SIMD3<Float>(x, y, 0)
            decorativeDetailEntities.append(band)
            root.addChild(band)
        }
    }

    func addTableUndersideDetail(into root: Entity) {
        let undersideMaterial = SimpleMaterial(color: UIColor(red: 0.024, green: 0.10, blue: 0.085, alpha: 1), roughness: 0.62, isMetallic: false)
        let braceMaterial = SimpleMaterial(color: UIColor(red: 0.18, green: 0.16, blue: 0.14, alpha: 1), roughness: 0.70, isMetallic: false)
        let y = TableTennisMatchSimulation.tableHeight - TableTennisMatchSimulation.tableThickness - 0.035

        let centerSpine = ModelEntity(
            mesh: .generateBox(width: TableTennisMatchSimulation.tableLength - 0.24, height: 0.024, depth: 0.030),
            materials: [undersideMaterial]
        )
        centerSpine.name = "Table Underside Spine"
        centerSpine.position = SIMD3<Float>(0, y, 0)
        decorativeDetailEntities.append(centerSpine)
        root.addChild(centerSpine)

        for x in [-0.72, 0.72] {
            let crossBrace = ModelEntity(
                mesh: .generateBox(width: 0.030, height: 0.026, depth: TableTennisMatchSimulation.tableWidth - 0.24),
                materials: [braceMaterial]
            )
            crossBrace.name = "Table Underside Cross Brace"
            crossBrace.position = SIMD3<Float>(Float(x), y - 0.006, 0)
            decorativeDetailEntities.append(crossBrace)
            root.addChild(crossBrace)
        }
    }

    func addBallRotationMarkers(to ball: Entity) {
        let whiteMaterial = SimpleMaterial(color: UIColor.white.withAlphaComponent(0.94), roughness: 0.12, isMetallic: false)
        let inkMaterial = SimpleMaterial(color: UIColor(red: 0.12, green: 0.08, blue: 0.035, alpha: 1), roughness: 0.2, isMetallic: false)
        let radius = TableTennisMatchSimulation.ballRadius * 1.04
        let markers: [(SIMD3<Float>, Float, SimpleMaterial)] = [
            (normalize(SIMD3<Float>(0.92, 0.36, 0.14)) * radius, 0.0042, whiteMaterial),
            (normalize(SIMD3<Float>(-0.28, 0.86, 0.42)) * radius, 0.0034, whiteMaterial),
            (normalize(SIMD3<Float>(0.18, -0.40, 0.90)) * radius, 0.0036, inkMaterial),
            (normalize(SIMD3<Float>(-0.76, -0.18, -0.48)) * radius, 0.0028, inkMaterial)
        ]

        for (index, marker) in markers.enumerated() {
            let dot = ModelEntity(mesh: .generateSphere(radius: marker.1), materials: [marker.2])
            dot.name = "Ball Spin Marker \(index + 1)"
            dot.position = marker.0
            ball.addChild(dot)
        }

        let ringRadius = TableTennisMatchSimulation.ballRadius * 1.045
        for index in 0..<9 {
            let angle = Float(index) / 9.0 * Float.pi * 2
            let material = index.isMultiple(of: 3) ? inkMaterial : whiteMaterial
            let dot = ModelEntity(mesh: .generateSphere(radius: index.isMultiple(of: 3) ? 0.0036 : 0.0024), materials: [material])
            dot.name = "Ball Spin Ring \(index + 1)"
            dot.position = SIMD3<Float>(cos(angle) * ringRadius, sin(angle) * ringRadius * 0.20, sin(angle) * ringRadius)
            ball.addChild(dot)
        }
    }

    func buildPaddleProxy(into root: Entity) {
        let leftPaddle = TableTennisPaddleFactory.makePaddle(
            name: "Left Paddle",
            frontColor: UIColor(red: 0.82, green: 0.05, blue: 0.035, alpha: 1),
            backColor: UIColor(red: 0.03, green: 0.035, blue: 0.04, alpha: 1),
            accentColor: UIColor(red: 0.70, green: 0.11, blue: 0.08, alpha: 1),
            enablesManipulation: true,
            showsHitBox: false
        )
        leftPaddle.position = SIMD3<Float>(-1.50, TableTennisMatchSimulation.tableHeight + 0.24, -0.62)
        leftPaddle.scale = SIMD3<Float>(repeating: 0.48)
        leftPaddle.look(at: SIMD3<Float>(-0.82, TableTennisMatchSimulation.tableHeight + 0.15, -1.24), from: leftPaddle.position, relativeTo: root)
        leftPaddle.components.set(TableTennisInputComponent(role: .paddle))
        leftIdlePaddleEntity = leftPaddle
        root.addChild(leftPaddle)

        let rightPaddle = TableTennisPaddleFactory.makePaddle(
            name: "Right Paddle",
            frontColor: UIColor(red: 0.04, green: 0.09, blue: 0.82, alpha: 1),
            backColor: UIColor(red: 0.025, green: 0.028, blue: 0.035, alpha: 1),
            accentColor: UIColor(red: 0.08, green: 0.18, blue: 0.70, alpha: 1),
            enablesManipulation: true,
            showsHitBox: false
        )
        rightPaddle.position = SIMD3<Float>(1.50, TableTennisMatchSimulation.tableHeight + 0.24, -0.62)
        rightPaddle.scale = SIMD3<Float>(repeating: 0.48)
        rightPaddle.look(at: SIMD3<Float>(0.82, TableTennisMatchSimulation.tableHeight + 0.15, -1.24), from: rightPaddle.position, relativeTo: root)
        rightPaddle.components.set(TableTennisInputComponent(role: .paddle))
        rightIdlePaddleEntity = rightPaddle
        root.addChild(rightPaddle)

        let paddle = TableTennisPaddleFactory.makePaddle(
            name: "Strike Paddle",
            frontColor: UIColor(red: 1.0, green: 0.20, blue: 0.04, alpha: 1),
            backColor: UIColor(red: 0.08, green: 0.025, blue: 0.018, alpha: 1),
            accentColor: UIColor(red: 1.0, green: 0.48, blue: 0.10, alpha: 1),
            enablesManipulation: false,
            showsHitBox: true,
            visualOpacity: 1
        )
        paddle.isEnabled = false
        paddle.scale = SIMD3<Float>(repeating: 0.48)
        TableTennisPaddleFactory.setSolidPartsVisible(paddle, visible: true)
        TableTennisPaddleFactory.setHitBoxVisible(paddle, visible: visualQuality.showsPaddleHitBox)
        paddle.components.set(TableTennisInputComponent(role: .paddle))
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

    func buildProjectedTrajectoryMarkers(into root: Entity) {
        projectedTrajectoryMarkers.removeAll()
        let material = SimpleMaterial(color: UIColor(red: 0.18, green: 0.74, blue: 1.0, alpha: 0.72), roughness: 0.18, isMetallic: false)
        for index in 0..<32 {
            let radius = 0.0075 - Float(index) * 0.00009
            let marker = ModelEntity(mesh: .generateSphere(radius: max(radius, 0.0045)), materials: [material])
            marker.name = "Projected Trajectory \(index + 1)"
            marker.isEnabled = false
            marker.position = SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight - 0.5, 0)
            projectedTrajectoryMarkers.append(marker)
            root.addChild(marker)
        }
    }

    func updateProjectedTrajectoryMarkers() {
        guard showProjectedTrajectory, !projectedTrajectoryMarkers.isEmpty else {
            hideProjectedTrajectoryMarkers()
            return
        }

        var projection = simulation
        projection.setBallRadius(activeBallRadius)
        let activeMarkers = activeProjectedTrajectoryMarkerCount()
        let stepsPerMarker = 4
        for index in projectedTrajectoryMarkers.indices {
            guard index < activeMarkers else {
                projectedTrajectoryMarkers[index].isEnabled = false
                continue
            }
            for _ in 0..<stepsPerMarker {
                _ = projection.step(dt: fixedTimeStep)
            }
            let inUsefulRange = abs(projection.position.x) <= TableTennisMatchSimulation.tableLength * 0.78 &&
                abs(projection.position.z) <= TableTennisMatchSimulation.tableWidth * 0.72 &&
                projection.position.y >= -0.08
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

    func buildVisualLighting(into root: Entity) {
        let lightingRoot = Entity()
        lightingRoot.name = "Visual Lighting Root"
        root.addChild(lightingRoot)
        visualLightingRootEntity = lightingRoot

        buildGeneratedAmbientLight(into: lightingRoot)

        let keyLight = Entity()
        keyLight.name = "Table Key Spotlight"
        keyLight.position = SIMD3<Float>(-0.85, TableTennisMatchSimulation.tableHeight + 1.20, -0.85)
        keyLight.components.set(SpotLightComponent(color: .white, intensity: 1050, innerAngleInDegrees: 34, outerAngleInDegrees: 58, attenuationRadius: 4.0))
        visualKeyLightEntity = keyLight
        configureRealityKit27SpotlightEffects(on: keyLight)
        keyLight.look(at: SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + 0.05, 0), from: keyLight.position, relativeTo: lightingRoot)
        lightingRoot.addChild(keyLight)

        let fillLight = Entity()
        fillLight.name = "Table Fill Directional Light"
        fillLight.position = SIMD3<Float>(0.90, TableTennisMatchSimulation.tableHeight + 0.80, 0.70)
        fillLight.components.set(DirectionalLightComponent(color: .white, intensity: 240))
        fillLight.look(at: SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + 0.12, 0), from: fillLight.position, relativeTo: lightingRoot)
        lightingRoot.addChild(fillLight)
    }

    func buildGeneratedAmbientLight(into root: Entity) {
        let ambient = Entity()
        ambient.name = "Generated Ambient IBL"
        ambient.isEnabled = visualQuality != .off
        #if targetEnvironment(simulator)
        // The simulator has no real room probe, so use a generated room-gradient
        // environment that gives clearcoat and metal something to reflect.
        if let resource = try? EnvironmentResource.generate(fromEquirectangular: roomGradientCGImage()) {
            var light = ImageBasedLightComponent(source: .single(resource))
            light.intensityExponent = 0.72
            ambient.components.set(light)
            visualRootEntity?.parent?.components.set(ImageBasedLightReceiverComponent(imageBasedLight: ambient))
            generatedAmbientLightActive = true
        } else {
            generatedAmbientLightActive = false
        }
        #else
        // On device, setting no ImageBasedLightComponent leaves the system room
        // probe in charge, so the table and paddles pick up the real room's light.
        generatedAmbientLightActive = false
        #endif
        visualAmbientLightEntity = ambient
        root.addChild(ambient)
    }

    // Equirectangular room environment: warm ceiling, neutral walls, darker warm
    // floor, and one bright window patch so reflections have a highlight.
    func roomGradientCGImage() -> CGImage {
        let width = 64
        let height = 32
        let renderer = UIGraphicsImageRenderer(size: CGSize(width: width, height: height))
        return renderer.image { rendererContext in
            let context = rendererContext.cgContext
            for row in 0..<height {
                let v = CGFloat(row) / CGFloat(height - 1)
                let color: UIColor
                if v < 0.30 {
                    color = UIColor(red: 0.95, green: 0.93, blue: 0.88, alpha: 1)
                } else if v < 0.72 {
                    let blend = (v - 0.30) / 0.42
                    color = UIColor(
                        red: 0.82 - 0.30 * blend,
                        green: 0.80 - 0.32 * blend,
                        blue: 0.76 - 0.34 * blend,
                        alpha: 1
                    )
                } else {
                    color = UIColor(red: 0.38, green: 0.30, blue: 0.24, alpha: 1)
                }
                color.setFill()
                context.fill(CGRect(x: 0, y: row, width: width, height: 1))
            }
            UIColor(red: 1.0, green: 0.98, blue: 0.92, alpha: 1).setFill()
            context.fill(CGRect(x: 46, y: 9, width: 10, height: 12))
        }.cgImage!
    }

    func configureRealityKit27SpotlightEffects(on keyLight: Entity) {
        #if BOUNCYBALL_HAS_REALITYKIT27_VISUALS
        if #available(visionOS 27.0, *) {
            realityKit27VisualAPIsAvailable = true
            guard visualQuality != .off else { return }
            let screenshotQuality = visualQuality == .high || visualQuality == .diagnostic
            var shadow = SpotLightComponent.Shadow()
            shadow.lightSize = screenshotQuality ? 0.18 : 0.11
            shadow.quality = visualThermalQualityLimited ? .low : (screenshotQuality ? .high : .medium)
            keyLight.components.set(shadow)
            keyLight.components.set(SpotLightComponent.SurroundingsLight())
            nativeSoftShadowsActive = true
            nativePhysicalLightingActive = true

            if let ballEntity {
                markRealityKit27ShadowCaster(ballEntity)
            }
            if let paddleProxyEntity {
                markRealityKit27ShadowCaster(paddleProxyEntity)
            }
            if let leftIdlePaddleEntity {
                markRealityKit27ShadowCaster(leftIdlePaddleEntity)
            }
            if let rightIdlePaddleEntity {
                markRealityKit27ShadowCaster(rightIdlePaddleEntity)
            }
            if let authoredTableVisualRootEntity {
                markRealityKit27ShadowCaster(authoredTableVisualRootEntity)
            }
            if let proceduralTableVisualRootEntity {
                markRealityKit27ShadowCaster(proceduralTableVisualRootEntity)
            }
        }
        #endif
    }

    func markRealityKit27ShadowCaster(_ entity: Entity) {
        #if BOUNCYBALL_HAS_REALITYKIT27_VISUALS
        if #available(visionOS 27.0, *) {
            entity.components.set(DynamicLightShadowComponent(castsShadow: true))
            for child in entity.children {
                markRealityKit27ShadowCaster(child)
            }
        }
        #endif
    }

    func buildVisualContactShadows(into root: Entity) {
        let shadowRoot = Entity()
        shadowRoot.name = "Fallback Contact Shadow Root"
        root.addChild(shadowRoot)
        visualShadowRootEntity = shadowRoot

        let ballShadow = makeContactShadow(name: "Ball Contact Shadow", width: 0.13, depth: 0.085, alpha: 0.20)
        ballContactShadowEntity = ballShadow
        shadowRoot.addChild(ballShadow)

        let paddleShadow = makeContactShadow(name: "Paddle Contact Shadow", width: 0.36, depth: 0.24, alpha: 0.16)
        paddleContactShadowEntity = paddleShadow
        shadowRoot.addChild(paddleShadow)

        for x in [-0.98, 0.98] {
            for z in [-0.52, 0.52] {
                let shadow = makeContactShadow(name: "Table Leg Grounding Shadow", width: 0.18, depth: 0.12, alpha: 0.10)
                shadow.position = SIMD3<Float>(Float(x), 0.003, Float(z))
                visualStaticShadowEntities.append(shadow)
                shadowRoot.addChild(shadow)
            }
        }

        for z in [-TableTennisMatchSimulation.tableWidth * 0.5 - 0.05, TableTennisMatchSimulation.tableWidth * 0.5 + 0.05] {
            let shadow = makeContactShadow(name: "Net Post Contact Shadow", width: 0.11, depth: 0.055, alpha: 0.11)
            shadow.position = SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + 0.006, z)
            visualStaticShadowEntities.append(shadow)
            shadowRoot.addChild(shadow)
        }
    }

    func makeContactShadow(name: String, width: Float, depth: Float, alpha: CGFloat) -> ModelEntity {
        var material = visualShadowMaterial(alpha: alpha)
        material.faceCulling = .none
        let entity = ModelEntity(mesh: .generatePlane(width: width, depth: depth), materials: [material])
        entity.name = name
        entity.position = SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + 0.006, 0)
        entity.isEnabled = false
        return entity
    }

    func buildTrainingProjectionFallback(into root: Entity) {
        let projectionRoot = Entity()
        projectionRoot.name = "Training Projection Fallback Root"
        root.addChild(projectionRoot)
        visualTrainingProjectionRootEntity = projectionRoot

        addTrainingDecal(
            to: projectionRoot,
            name: "Serve Target Left",
            position: SIMD3<Float>(0.76, TableTennisMatchSimulation.tableHeight + 0.010, -0.34),
            size: SIMD2<Float>(0.46, 0.22),
            color: UIColor.systemYellow.withAlphaComponent(0.30)
        )
        addTrainingDecal(
            to: projectionRoot,
            name: "Serve Target Right",
            position: SIMD3<Float>(0.76, TableTennisMatchSimulation.tableHeight + 0.011, 0.34),
            size: SIMD2<Float>(0.46, 0.22),
            color: UIColor.systemTeal.withAlphaComponent(0.26)
        )
        addTrainingDecal(
            to: projectionRoot,
            name: "Guided Capture Axis Cue",
            position: SIMD3<Float>(-0.52, TableTennisMatchSimulation.tableHeight + 0.012, 0),
            size: SIMD2<Float>(0.88, 0.032),
            color: UIColor.systemCyan.withAlphaComponent(0.30)
        )
        configureRealityKit27ProjectiveTrainingLight(into: projectionRoot)
    }

    func configureRealityKit27ProjectiveTrainingLight(into root: Entity) {
        #if BOUNCYBALL_HAS_REALITYKIT27_VISUALS
        if #available(visionOS 27.0, *),
           let texture = makeTrainingProjectionTexture() {
            realityKit27VisualAPIsAvailable = true
            let projector = Entity()
            projector.name = "Native Projective Training Light"
            projector.position = SIMD3<Float>(0.72, TableTennisMatchSimulation.tableHeight + 0.86, 0)
            projector.components.set(SpotLightComponent(color: .white, intensity: 420, innerAngleInDegrees: 18, outerAngleInDegrees: 34, attenuationRadius: 2.4))
            projector.components.set(SpotLightComponent.ProjectiveTexture(texture: texture, scale: SIMD2<Float>(1, 1)))
            projector.look(at: SIMD3<Float>(0.72, TableTennisMatchSimulation.tableHeight + 0.01, 0), from: projector.position, relativeTo: root)
            visualProjectorEntity = projector
            root.addChild(projector)
            nativeProjectiveTrainingLightActive = true
        }
        #endif
    }

    func makeTrainingProjectionTexture() -> TextureResource? {
        #if BOUNCYBALL_HAS_REALITYKIT27_VISUALS
        if #available(visionOS 27.0, *) {
            let renderer = UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256))
            let image = renderer.image { context in
                UIColor.clear.setFill()
                context.cgContext.fill(CGRect(x: 0, y: 0, width: 256, height: 256))

                UIColor.systemYellow.withAlphaComponent(0.78).setFill()
                UIBezierPath(roundedRect: CGRect(x: 28, y: 42, width: 200, height: 72), cornerRadius: 18).fill()

                UIColor.systemTeal.withAlphaComponent(0.72).setFill()
                UIBezierPath(roundedRect: CGRect(x: 28, y: 142, width: 200, height: 72), cornerRadius: 18).fill()

                UIColor.white.withAlphaComponent(0.86).setStroke()
                let path = UIBezierPath()
                path.lineWidth = 6
                path.move(to: CGPoint(x: 32, y: 128))
                path.addLine(to: CGPoint(x: 224, y: 128))
                path.stroke()
            }
            guard let cgImage = image.cgImage else { return nil }
            let options = TextureResource.CreateOptions(semantic: .color, mipmapsMode: .allocateAndGenerateAll)
            return try? TextureResource.generate(from: cgImage, withName: "BouncyBallTrainingProjection", options: options)
        }
        #endif
        return nil
    }

    func configureRealityKit27LightmapReadiness() {
        #if BOUNCYBALL_HAS_REALITYKIT27_VISUALS
        if #available(visionOS 27.0, *) {
            realityKit27VisualAPIsAvailable = true
            nativeLightmapAPIsAvailable = true
            let bakeTypeCount = LightmapResource.BakeType.allCases.count
            visualLightmapStatus = authoredTableVisualLoaded ? "API ready \(bakeTypeCount)" : "API ready, no asset"
        }
        #endif
    }

    func addTrainingDecal(to root: Entity, name: String, position: SIMD3<Float>, size: SIMD2<Float>, color: UIColor) {
        var material = SimpleMaterial(color: color, roughness: 0.35, isMetallic: false)
        material.faceCulling = .none
        let decal = ModelEntity(mesh: .generateBox(width: size.x, height: 0.003, depth: size.y), materials: [material])
        decal.name = name
        decal.position = position
        root.addChild(decal)
    }

    func buildNetImpactFlash(into root: Entity) {
        var material = SimpleMaterial(color: UIColor.systemYellow.withAlphaComponent(0.50), roughness: 0.14, isMetallic: false)
        material.faceCulling = .none
        let flash = ModelEntity(mesh: .generateBox(width: 0.016, height: 0.055, depth: 0.18), materials: [material])
        flash.name = "Static Net Impact Flash"
        flash.position = SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + TableTennisMatchSimulation.netHeight * 0.55, 0)
        flash.isEnabled = false
        netImpactFlashEntity = flash
        root.addChild(flash)
    }

    func updateVisualEffects() {
        updateBallContactShadow()
        updatePaddleContactShadow()
        updateNetImpactFlash()
    }

    func updateBallContactShadow() {
        guard visualQuality.enablesFallbackShadows,
              let shadow = ballContactShadowEntity else {
            ballContactShadowEntity?.isEnabled = false
            return
        }

        let ballPosition = simulation.position
        let overTable = simulation.isOverTable(ballPosition) && ballPosition.y >= TableTennisMatchSimulation.tableHeight
        let shadowY = overTable ? TableTennisMatchSimulation.tableHeight + 0.002 : 0.004
        let height = max(0.02, ballPosition.y - shadowY)
        let scale = min(2.1, 0.72 + height * 2.2)
        let alpha = CGFloat(max(0.055, min(0.22, 0.24 - height * 0.13)))

        shadow.position = SIMD3<Float>(ballPosition.x, shadowY, ballPosition.z)
        shadow.scale = SIMD3<Float>(scale, 1, scale * 0.72)
        let bucket = alphaBucket(alpha)
        if bucket != ballShadowAlphaBucket {
            shadow.model?.materials = [visualShadowMaterial(alpha: alpha)]
            ballShadowAlphaBucket = bucket
        }
        shadow.isEnabled = ballPosition.y > 0
    }

    func updatePaddleContactShadow() {
        guard visualQuality.enablesFallbackShadows,
              let paddle = paddleProxyEntity,
              paddle.isEnabled,
              let shadow = paddleContactShadowEntity else {
            paddleContactShadowEntity?.isEnabled = false
            return
        }

        let position = paddle.position
        let overTable = simulation.isOverTable(position) && position.y >= TableTennisMatchSimulation.tableHeight
        let shadowY = overTable ? TableTennisMatchSimulation.tableHeight + 0.0025 : 0.004
        let height = max(0.02, position.y - shadowY)
        let scale = min(1.75, 0.72 + height * 1.45)
        let faceAxis = paddle.orientation.act(SIMD3<Float>(0, 0, 1))
        let yaw = atan2(faceAxis.x, faceAxis.z)

        shadow.position = SIMD3<Float>(position.x, shadowY, position.z)
        shadow.orientation = simd_quatf(angle: yaw, axis: SIMD3<Float>(0, 1, 0))
        shadow.scale = SIMD3<Float>(scale, 1, scale * 0.70)
        let alpha = CGFloat(max(0.045, min(0.18, 0.19 - height * 0.07)))
        let bucket = alphaBucket(alpha)
        if bucket != paddleShadowAlphaBucket {
            shadow.model?.materials = [visualShadowMaterial(alpha: alpha)]
            paddleShadowAlphaBucket = bucket
        }
        shadow.isEnabled = true
    }

    func triggerNetImpactFlash(at position: SIMD3<Float>, impactSpeed: Float) {
        guard visualQuality != .off else { return }
        netImpactFlashRemaining = min(0.22, 0.08 + impactSpeed * 0.035)
        let clampedZ = max(-TableTennisMatchSimulation.tableWidth * 0.5, min(TableTennisMatchSimulation.tableWidth * 0.5, position.z))
        netImpactFlashEntity?.position = SIMD3<Float>(0, TableTennisMatchSimulation.tableHeight + TableTennisMatchSimulation.netHeight * 0.56, clampedZ)
        netImpactFlashEntity?.scale = SIMD3<Float>(1, 1, max(0.62, min(1.55, 0.70 + impactSpeed * 0.16)))
    }

    func updateNetImpactFlash() {
        guard let flash = netImpactFlashEntity else { return }
        guard netImpactFlashRemaining > 0, visualQuality != .off else {
            flash.isEnabled = false
            return
        }
        netImpactFlashRemaining = max(0, netImpactFlashRemaining - fixedTimeStep)
        let normalized = max(0, min(netImpactFlashRemaining / 0.22, 1))
        let alpha = CGFloat(0.12 + normalized * 0.42)
        let bucket = alphaBucket(alpha)
        if bucket != netFlashAlphaBucket {
            var material = SimpleMaterial(color: UIColor.systemYellow.withAlphaComponent(alpha), roughness: 0.14, isMetallic: false)
            material.faceCulling = .none
            flash.model?.materials = [material]
            netFlashAlphaBucket = bucket
        }
        flash.isEnabled = true
    }

    private static let penumbra: TextureResource? = {
        let size = 96
        let space = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(data:nil, width:size, height:size, bitsPerComponent:8, bytesPerRow:size,
            space:space, bitmapInfo:CGImageAlphaInfo.none.rawValue),
            let fade = CGGradient(colorSpace:space, colorComponents:[1,1,0.72,1,0.15,1,0,1],
                                  locations:[0,0.22,0.7,1], count:4) else { return nil }
        let center = CGPoint(x:48,y:48)
        ctx.drawRadialGradient(fade, startCenter:center, startRadius:0, endCenter:center, endRadius:48, options:[])
        guard let image = ctx.makeImage() else { return nil }
        return try? TextureResource(image:image,options:.init(semantic:.raw))
    }()

    func visualShadowMaterial(alpha: CGFloat) -> UnlitMaterial {
        var shadow = UnlitMaterial(color: .black)
        shadow.blending = .transparent(opacity: .init(floatLiteral: Float(alpha)*1.65))
        if let map = Self.penumbra {
            shadow.blending = .transparent(opacity: .init(scale:Float(alpha)*1.65, texture:.init(map)))
        }
        return shadow
    }

    func alphaBucket(_ alpha: CGFloat) -> Int {
        Int((alpha * 100).rounded())
    }
}
#endif
