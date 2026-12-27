#if os(visionOS)
import Foundation
import BouncyBallCore
import RealityKit
import SwiftUI
import os
import simd

enum TableTennisCommand {
    case resetBall
    case serve
    case drop
    case scriptedHandHit
    case dragHit(CGSize)
    case togglePause
    case setPaddleMode(TableTennisPaddleMode)
    case setVisualQuality(TableTennisVisualQuality)
    case calibrateController
    case disconnectController
    case startHandTracking
    case stopHandTracking
    case setTraceReplayEnabled(Bool)
    case setSimulatedHandEnabled(Bool)
    case replayStoredRally
}

struct TableTennisSnapshot: Equatable {
    var selectedTab: TableTennisControlTab
    var paddleMode: TableTennisPaddleMode
    var visualQuality: TableTennisVisualQuality
    var paused: Bool
    var leftScore: Int
    var rightScore: Int
    var rallyShotCount: Int
    var rallyStatus: String
    var bounceCount: Int
    var contactCount: Int
    var lastContact: String
    var controllerStatus: BouncyPaddleConnectionStatus
    var controllerDeviceName: String
    var handTrackingStatus: String
    var visualFeatureStatus: String
    var visualAssetStatus: String

    init(model: TableTennisExperienceModel) {
        selectedTab = model.selectedTab
        paddleMode = model.paddleMode
        visualQuality = model.visualQuality
        paused = model.paused
        leftScore = model.leftScore
        rightScore = model.rightScore
        rallyShotCount = model.rallyShotCount
        rallyStatus = model.rallyStatus
        bounceCount = model.bounceCount
        contactCount = model.contactCount
        lastContact = model.lastContact
        controllerStatus = model.controllerStatus
        controllerDeviceName = model.controllerDeviceName
        handTrackingStatus = model.handTrackingStatus
        visualFeatureStatus = model.visualFeatureStatus
        visualAssetStatus = model.visualAssetStatus
    }
}

enum TableTennisAttachmentID: String {
    case scoreboard = "table-tennis-scoreboard"
    case pointAnnouncement = "table-tennis-point-announcement"
    case trainingCue = "table-tennis-training-cue"
}

final class TableTennisRuntimeComponent: Component {
    weak var model: TableTennisExperienceModel?
    var accumulatedTime: TimeInterval = 0
    var lastSnapshot: TableTennisSnapshot?

    init(model: TableTennisExperienceModel) {
        self.model = model
    }
}

final class TableTennisEntityRefsComponent: Component {
    weak var model: TableTennisExperienceModel?

    init(model: TableTennisExperienceModel) {
        self.model = model
    }
}

struct TableTennisInputComponent: Component, Codable {
    enum Role: String, Codable {
        case ball
        case table
        case paddle
        case diagnostics
    }

    var role: Role
}

final class TableTennisVisualQualityComponent: Component {
    weak var model: TableTennisExperienceModel?

    init(model: TableTennisExperienceModel) {
        self.model = model
    }
}

final class TableTennisPhoneControllerComponent: Component {
    weak var model: TableTennisExperienceModel?

    init(model: TableTennisExperienceModel) {
        self.model = model
    }
}

final class TableTennisHandTrackingComponent: Component {
    weak var model: TableTennisExperienceModel?

    init(model: TableTennisExperienceModel) {
        self.model = model
    }
}

enum TableTennisECS {
    private static var registered = false

    static func register() {
        guard !registered else { return }
        registered = true

        TableTennisRuntimeComponent.registerComponent()
        TableTennisEntityRefsComponent.registerComponent()
        TableTennisInputComponent.registerComponent()
        TableTennisVisualQualityComponent.registerComponent()
        TableTennisPhoneControllerComponent.registerComponent()
        TableTennisHandTrackingComponent.registerComponent()

        TableTennisSimulationSystem.registerSystem()
        TableTennisVisualSystem.registerSystem()
        TableTennisControllerSystem.registerSystem()
        TableTennisHandTrackingSystem.registerSystem()
        TableTennisInputSystem.registerSystem()
    }
}

struct TableTennisSimulationSystem: System {
    static let query = EntityQuery(where: .has(TableTennisRuntimeComponent.self))

    init(scene: RealityKit.Scene) {}

    func update(context: SceneUpdateContext) {
        for entity in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            guard let runtime = entity.components[TableTennisRuntimeComponent.self],
                  let model = runtime.model,
                  model.rootEntity === entity else {
                continue
            }
            advance(runtime: runtime, context: context, model: model)
        }
    }

    private func advance(
        runtime: TableTennisRuntimeComponent,
        context: SceneUpdateContext,
        model: TableTennisExperienceModel
    ) {
        let log = SessionRecorder.shared
        let start = ProcessInfo.processInfo.systemUptime
        log.sample("volume_update_ms", context.deltaTime*1000)
        let step = TimeInterval(model.fixedTimeStep)
        let maxAccumulatedTime = step * 8
        let pending = runtime.accumulatedTime + context.deltaTime
        log.sample("volume_discarded_ms", max(0,pending-maxAccumulatedTime)*1000)
        runtime.accumulatedTime = min(pending, maxAccumulatedTime)

        while runtime.accumulatedTime >= step {
            model.stepFrame(now: Date().timeIntervalSinceReferenceDate)
            runtime.accumulatedTime -= step
        }

        RallyMonitor.shared.volume(model)
        let snapshot = TableTennisSnapshot(model: model)
        if let last = runtime.lastSnapshot {
            if last.contactCount != snapshot.contactCount || last.bounceCount != snapshot.bounceCount ||
               last.leftScore != snapshot.leftScore || last.rightScore != snapshot.rightScore ||
               last.paused != snapshot.paused || last.paddleMode != snapshot.paddleMode {
                log.event("volume_change",["shots":Double(snapshot.rallyShotCount),
                    "bounces":Double(snapshot.bounceCount),"contacts":Double(snapshot.contactCount),
                    "left":Double(snapshot.leftScore),"right":Double(snapshot.rightScore)],
                    tags:["mode":snapshot.paddleMode.rawValue,"paused":String(snapshot.paused)])
            }
        }
        log.sample("volume_work_ms",(ProcessInfo.processInfo.systemUptime-start)*1000)
        if snapshot != runtime.lastSnapshot {
            runtime.lastSnapshot = snapshot
            model.latestSnapshot = snapshot
        }
    }
}

struct TableTennisVisualSystem: System {
    static let query = EntityQuery(where: .has(TableTennisVisualQualityComponent.self))

    init(scene: RealityKit.Scene) {}

    func update(context: SceneUpdateContext) {
        for entity in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            guard let component = entity.components[TableTennisVisualQualityComponent.self],
                  let model = component.model,
                  model.rootEntity === entity else {
                continue
            }
            model.applySceneSettings()
        }
    }
}

struct TableTennisControllerSystem: System {
    static let query = EntityQuery(where: .has(TableTennisPhoneControllerComponent.self))

    init(scene: RealityKit.Scene) {}

    func update(context: SceneUpdateContext) {
        for entity in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            guard let component = entity.components[TableTennisPhoneControllerComponent.self],
                  let model = component.model,
                  model.rootEntity === entity else {
                continue
            }
            model.updateControllerSystemStatus(now: Date().timeIntervalSinceReferenceDate)
        }
    }
}

struct TableTennisHandTrackingSystem: System {
    static let query = EntityQuery(where: .has(TableTennisHandTrackingComponent.self))

    init(scene: RealityKit.Scene) {}

    func update(context: SceneUpdateContext) {
        for entity in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            guard let component = entity.components[TableTennisHandTrackingComponent.self],
                  let model = component.model,
                  model.rootEntity === entity else {
                continue
            }
            model.updateHandTrackingSystemStatus(now: Date().timeIntervalSinceReferenceDate)
        }
    }
}

struct TableTennisInputSystem: System {
    static let query = EntityQuery(where: .has(TableTennisInputComponent.self))

    init(scene: RealityKit.Scene) {}

    func update(context: SceneUpdateContext) {
        for entity in context.entities(matching: Self.query, updatingSystemWhen: .rendering) {
            guard entity.components.has(TableTennisInputComponent.self) else { continue }
        }
    }
}

extension TableTennisExperienceModel {
    func configureECSRuntime(on root: Entity) {
        root.components.set(TableTennisRuntimeComponent(model: self))
        root.components.set(TableTennisEntityRefsComponent(model: self))
        root.components.set(TableTennisVisualQualityComponent(model: self))
        root.components.set(TableTennisPhoneControllerComponent(model: self))
        root.components.set(TableTennisHandTrackingComponent(model: self))
    }

    func send(_ command: TableTennisCommand) {
        switch command {
        case .resetBall:
            resetBall()
        case .serve:
            serve()
        case .drop:
            drop()
        case .scriptedHandHit:
            scriptedHandHit()
        case .dragHit(let translation):
            hitFromDrag(translation)
        case .togglePause:
            togglePause()
        case .setPaddleMode(let mode):
            setPaddleMode(mode)
        case .setVisualQuality(let quality):
            visualQuality = quality
        case .calibrateController:
            calibratePhoneController()
        case .disconnectController:
            disconnectPhoneController()
        case .startHandTracking:
            startHandTracking()
        case .stopHandTracking:
            stopHandTracking()
        case .setTraceReplayEnabled(let enabled):
            setHandTraceReplayEnabled(enabled)
        case .setSimulatedHandEnabled(let enabled):
            setSimulatedHandInputEnabled(enabled)
        case .replayStoredRally:
            startRallyReplay()
        }
    }

    func updateControllerSystemStatus(now: TimeInterval) {
        if let latestPhoneSample {
            lastControllerSampleAgeMilliseconds = max(0, now - latestPhoneSample.timestamp) * 1000
        }

        guard now - lastLatencyProbeTime > 2.0,
              case .connected = controllerStatus else {
            return
        }
        sendPhoneLatencyProbe()
    }

    func updateHandTrackingSystemStatus(now: TimeInterval) {
        if handPaddleMounted,
           let lastMountedHandPaddleTime,
           now - lastMountedHandPaddleTime > 0.45,
           !simulatedHandInputEnabled,
           !handTraceReplayEnabled {
            handTrackingStatus = "Hand stale"
        }
    }
}
#endif
