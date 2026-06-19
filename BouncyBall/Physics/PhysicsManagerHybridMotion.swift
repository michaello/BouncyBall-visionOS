import RealityKit
import SwiftUI
import Combine
import OSLog
#if canImport(UIKit)
import UIKit
#endif

extension PhysicsManager {
    func startHybridTableTennisMotion() {
        updateSubscription?.cancel()

        let initialVelocity = customHasWalls ? SIMD3<Float>(1.2, 0, 0.35) : .zero
        let initialAngularVelocity = customHasWalls ? SIMD3<Float>(8, 24, -18) : .zero
        let configuration = TableTennisPhysicsController.Configuration.tableTennis(
            radius: currentBallRadius,
            hasWalls: customHasWalls,
            wallHalfExtent: currentWallHalfExtent
        )

        tableTennisController = TableTennisPhysicsController(
            configuration: configuration,
            position: customPosition,
            velocity: initialVelocity,
            angularVelocity: initialAngularVelocity
        )
        bounceCount = 0
        peakHeights = tableTennisController?.peakHeights ?? []
        physicsLog("[\(laneName)] Bounce #0 (initial drop): height = \(String(format: "%.3f", peakHeights.first ?? 0))m")
        physicsLog("[\(laneName)] Hybrid RK table-tennis controller: drag=\(String(format: "%.3f", configuration.dragFactor)) magnus=\(String(format: "%.5f", configuration.magnusFactor)) groundE=\(String(format: "%.2f", configuration.ground.normalRestitution)) wallE=\(String(format: "%.2f", configuration.wall.normalRestitution))")

        startHybridMotionTimer()
    }

    func startHybridMotionTimer() {
        updateSubscription?.cancel()
        updateSubscription = Timer.publish(every: TimeInterval(customTimeStep), on: .main, in: .common)
            .autoconnect()
            .sink { [weak self] _ in
                self?.stepHybridTableTennisMotion()
            }
    }

    func restartHybridMotionIfNeeded() {
        if updateSubscription == nil {
            startHybridMotionTimer()
        }
    }

    func stepHybridTableTennisMotion() {
        guard let ball = ballEntity,
              var controller = tableTennisController,
              !ballStopped else { return }

        let events = controller.step(dt: customTimeStep)
        tableTennisController = controller
        customPosition = controller.position
        customVelocity = controller.velocity
        bounceCount = controller.groundBounceCount
        peakHeights = controller.peakHeights

        ball.position = controller.position
        ball.transform.rotation = controller.orientation
        updateFloatingLabelPosition(controller.position)

        motionElapsedTime += TimeInterval(customTimeStep)
        if motionElapsedTime >= nextMotionLogTime {
            let speed = length(controller.velocity)
            physicsLog("[\(laneName)] t=\(String(format: "%.0f", motionElapsedTime))s y=\(String(format: "%.3f", controller.position.y))m vy=\(String(format: "%.3f", controller.velocity.y))m/s speed=\(String(format: "%.3f", speed))m/s spin=\(String(format: "%.2f", length(controller.angularVelocity)))rad/s groundBounces=\(controller.groundBounceCount) contacts=\(controller.contactCount)")
            nextMotionLogTime += 1
        }

        for contact in events.contacts {
            physicsLog("[\(laneName)] Contact \(contact.kind.rawValue): impact=\(String(format: "%.3f", contact.impactSpeed))m/s normal=(\(String(format: "%.1f", contact.normal.x)),\(String(format: "%.1f", contact.normal.y)),\(String(format: "%.1f", contact.normal.z)))")
        }

        for apex in events.apexes {
            let previousHeight = peakHeights.count >= 2 ? peakHeights[peakHeights.count - 2] : 0
            let ratio = previousHeight > 0 ? apex / previousHeight : 0
            physicsLog("[\(laneName)] Bounce #\(controller.groundBounceCount): height = \(String(format: "%.3f", apex))m (previous ratio \(String(format: "%.2f", ratio)))")
        }

        if events.didStop {
            ballStopped = true
            finalizeHybridTableTennisStop(controller: controller)
        }
    }

    func finalizeHybridTableTennisStop(controller: TableTennisPhysicsController) {
        let heightsStr = controller.peakHeights.map { String(format: "%.3f", $0) }.joined(separator: ", ")
        physicsLog("[\(laneName)] STOPPED after \(controller.groundBounceCount) ground bounces and \(controller.contactCount) contacts")
        physicsLog("  All peak heights (m): [\(heightsStr)]")
        physicsLog("  Final velocity: \(String(format: "%.3f", length(controller.velocity)))m/s")
        physicsLog("  Final spin: \(String(format: "%.3f", length(controller.angularVelocity)))rad/s")
        updateSubscription?.cancel()
        updateSubscription = nil
    }
}
