#if !os(visionOS)
import SwiftUI
import RealityKit
import BouncyBallCore
import TableTennisPresentation
import UIKit
import os
import simd

extension iPadTableTennisHostModel {
    func startLoop() {
        timer?.invalidate()
        lastLoopTimestamp = Date().timeIntervalSinceReferenceDate
        loopAccumulator = 0
        timer = Timer.scheduledTimer(withTimeInterval: TimeInterval(Self.fixedTimeStep), repeats: true) { [weak self] _ in
            self?.advanceLoop()
        }
    }

    func advanceLoop(now: TimeInterval = Date().timeIntervalSinceReferenceDate) {
        let previous = lastLoopTimestamp ?? now
        lastLoopTimestamp = now
        loopAccumulator += min(max(now - previous, 0), 0.10)

        var steps = 0
        while loopAccumulator >= TimeInterval(Self.fixedTimeStep), steps < 8 {
            stepFrame()
            loopAccumulator -= TimeInterval(Self.fixedTimeStep)
            steps += 1
        }

        if steps == 8 {
            loopAccumulator = min(loopAccumulator, TimeInterval(Self.fixedTimeStep))
        }
    }

    func stepFrame() {
        let now = Date().timeIntervalSinceReferenceDate
        if isReplayingGame {
            stepGameReplayFrame()
            return
        }
        watchRelay?.update(now: now)
        _ = gameplay.tick(delta: Double(Self.fixedTimeStep))
        if let feedAt = nextGameplayFeedAt, now >= feedAt {
            nextGameplayFeedAt = nil
            serve()
        }
        updatePhoneController(now: now)
        updateCameraController(now: now)
        updateDebugReplay(now: now)
        updateTwoPlayerRally(now: now)
        detectActivePaddleHit(now: now)
        updatePracticeWallRally(now: now)

        if !paused && isReplayingRally {
            stepRallyReplayFrame()
        } else if !paused {
            let previousPosition = simulation.position
            let previousVelocity = simulation.velocity
            let events = simulation.step(dt: Self.fixedTimeStep)
            recordGameplayNetCrossing(from: previousPosition, to: simulation.position)
            if let contact = events.contacts.last {
                lastContact = contact.kind.rawValue
            }
            bounceCount = simulation.groundBounceCount
            contactCount = simulation.contactCount
            resolveTwoPlayerPaddleBlocks(previousPosition: previousPosition)
            syncBall()
            processGameplay(events: events, now: now)
            appendSimulationNetContactTrace(beforePosition: previousPosition, beforeVelocity: previousVelocity, events: events)
        }

        if inputMode == .twoPlayer || inputMode == .phone {
            handleTwoPlayerOutIfNeeded()
        } else if simulation.position.x > Self.tableLength * 0.62 || simulation.position.x < -Self.tableLength * 0.72 || simulation.position.y < -0.25 {
            status = "Out"
        }

        updateProjectedTrajectoryMarkers()
        updatePresentation(now: now)
        if !paused {
            gameReplayRecordingElapsed += Double(Self.fixedTimeStep)
            captureGameReplayFrame()
        }
    }

    func recordGameplayNetCrossing(from previousPosition: SIMD3<Float>, to position: SIMD3<Float>) {
        guard previousPosition.x != position.x,
              previousPosition.x * position.x <= 0 else { return }
        let progress = -previousPosition.x / (position.x - previousPosition.x)
        guard (0...1).contains(progress) else { return }
        let crossingY = previousPosition.y + (position.y - previousPosition.y) * progress
        let netTop = Self.netHeight + activeBallRadius
        let clearance = crossingY - netTop
        guard clearance > 0 else { return }
        _ = gameplay.send(.netCrossed(clearance: Double(clearance)))
    }

    func appendSimulationNetContactTrace(
        beforePosition: SIMD3<Float>,
        beforeVelocity: SIMD3<Float>,
        events: TableTennisPhysicsController.StepEvents
    ) {
        guard let contact = events.contacts.first(where: { $0.kind == .net }) else { return }
        let note = String(
            format: "impact=%.3f normal=(%.1f,%.1f,%.1f) pre=(%.3f,%.3f,%.3f) post=(%.3f,%.3f,%.3f) vpre=(%.3f,%.3f,%.3f) vpost=(%.3f,%.3f,%.3f)",
            contact.impactSpeed,
            contact.normal.x,
            contact.normal.y,
            contact.normal.z,
            beforePosition.x,
            beforePosition.y,
            beforePosition.z,
            simulation.position.x,
            simulation.position.y,
            simulation.position.z,
            beforeVelocity.x,
            beforeVelocity.y,
            beforeVelocity.z,
            simulation.velocity.x,
            simulation.velocity.y,
            simulation.velocity.z
        )
        trackingLog.appendEvent(
            mode: inputMode.rawValue,
            kind: "simulationNetContact",
            note: note,
            ballPosition: simulation.position
        )
    }

    func handleInputModeChanged() {
        resetCameraTrackingState()
        opponentPaddleEntity?.isEnabled = (inputMode == .twoPlayer || inputMode == .phone) && !gameplay.isPlayground
        switch inputMode {
        case .twoPlayer:
            cameraInput.stop()
            startTwoPlayerRally(servingRight: twoPlayerServingRight)
            status = "2P rally"
        case .debug:
            cameraInput.stop()
            resetDebugReplay()
            status = "Debug replay"
        case .phone:
            cameraInput.stop()
            if UIDevice.current.userInterfaceIdiom == .phone, let watchRelay {
                watchRelay.start()
                controllerDeviceName = "Apple Watch"
                controllerStatus = .connected("Apple Watch")
            } else if phoneClient == nil {
                startPhoneBrowsing()
            }
            if !gameplay.isPlayground {
                startTwoPlayerRally(servingRight: true)
            }
            status = "Phone mode"
        case .cameraHand:
            neutralCameraPoint = nil
            cameraInput.start()
            trackingLog.appendEvent(mode: inputMode.rawValue, kind: "cameraModeStart", note: "iPad fallback: 2D hand points, approximate Z/depth and approximate orientation, one-euro fcmin=5 beta=0.5")
            status = "Camera mode"
        case .manual:
            cameraInput.stop()
            status = "Manual mode"
        }
    }

    func processGameplay(events: TableTennisPhysicsController.StepEvents, now: TimeInterval) {
        for contact in events.contacts {
            let point = BouncyBallCore.CourtPoint(x: Double(simulation.position.x), z: Double(simulation.position.z))
            let surface: BouncyBallCore.SemanticSurface
            switch contact.kind {
            case .ground, .table, .edge:
                surface = .table
                presentationRenderer?.handle(.tableBounce(position: simulation.position, intensity: min(max(contact.impactSpeed / 4, 0.2), 1), time: now))
                if gameplay.selectedMode == .servePractice {
                    resolveTarget(at: point, now: now)
                }
            case .floor:
                surface = .floor
            case .net:
                surface = .net
                presentationRenderer?.handle(.netContact(position: simulation.position, intensity: min(max(contact.impactSpeed / 3, 0.2), 1), time: now))
            case .practiceWall:
                surface = .endWall
                _ = gameplay.send(.wallReturned)
                nextGameplayFeedAt = nil
                resolveWallTarget(now: now)
                if !shapePracticeWallRebound(now: now) {
                    restartPracticeWallRally(now: now, reason: "Wall rebound unavailable")
                }
            case .wallX:
                surface = .endWall
            case .wallZ, .side:
                surface = .sideWall
            }
            let effects = gameplay.send(.contact(.init(surface: surface, point: point, impactSpeed: Double(contact.impactSpeed))))
            scheduleGameplayEffects(effects, now: now)
        }

        if (events.didStop || simulation.floorBounceCount > 0), !gameplayDeadBallReported {
            gameplayDeadBallReported = true
            let effects = gameplay.send(.ballDead(simulation.floorBounceCount > 0 ? .floor : .settled))
            if gameplay.usesPracticeWall {
                restartPracticeWallRally(now: now, reason: "Ball out")
            } else {
                scheduleGameplayEffects(effects, now: now)
            }
        }
    }

    func resolveTarget(at point: BouncyBallCore.CourtPoint, now: TimeInterval) {
        guard let target = nearestGameplayTarget(to: point) else { return }
        let distance = target.normalizedDistance(from: point)
        let hit = TargetHit(targetID: target.id, point: point, normalizedDistance: distance)
        let effects = gameplay.send(.targetHit(hit))
        scheduleGameplayEffects(effects, now: now)
        presentationRenderer?.handle(.targetHit(index: presentationTargetIndex(for: target), position: simulation.position, intensity: 1, time: now))
    }

    func resolveWallTarget(now: TimeInterval) {
        guard gameplay.usesPracticeWall else { return }
        let point = practiceWallGameplayPoint(at: simulation.position)
        guard let target = nearestGameplayTarget(to: point) else {
            trackingLog.appendEvent(
                mode: inputMode.rawValue,
                kind: "practiceWallTargetMiss",
                note: String(
                    format: "wall=(%.3f,%.3f) mapped=(%.3f,%.3f) active=%@",
                    simulation.position.y,
                    simulation.position.z,
                    point.x,
                    point.z,
                    gameplay.snapshot.activeTargets.first?.id ?? "none"
                ),
                ballPosition: simulation.position
            )
            scheduleGameplayEffects(gameplay.send(.targetMiss), now: now, allowFeed: false)
            return
        }
        let distance = target.normalizedDistance(from: point)
        let effects = gameplay.send(.targetHit(.init(targetID: target.id, point: point, normalizedDistance: distance)))
        presentationRenderer?.handle(.targetHit(index: presentationTargetIndex(for: target), position: simulation.position, intensity: 1, time: now))
        scheduleGameplayEffects(effects, now: now, allowFeed: false)
        status = distance <= 0.33 ? "Bullseye +100" : "Target hit"
        lastContact = "Practice wall target"
        trackingLog.appendEvent(
            mode: inputMode.rawValue,
            kind: "practiceWallTargetHit",
            note: String(
                format: "target=%@ wall=(%.3f,%.3f) mapped=(%.3f,%.3f) distance=%.3f score=%d feedback=%@",
                target.id,
                simulation.position.y,
                simulation.position.z,
                point.x,
                point.z,
                distance,
                gameplay.snapshot.score,
                gameplay.lastFeedback?.rawValue ?? "none"
            ),
            ballPosition: simulation.position
        )
    }

    func practiceWallAim(for target: TargetZone?) -> (y: Float, z: Float) {
        guard let target else { return (y: 0.425, z: 0) }
        let normalizedRow = min(max((Float(target.center.x) - 0.35) / 0.80, 0), 1)
        let normalizedColumn = min(max((Float(target.center.z) + 0.55) / 1.10, 0), 1)
        return (
            y: 0.66 - normalizedRow * 0.47,
            z: -0.235 + normalizedColumn * 0.47
        )
    }

    func practiceWallGameplayPoint(at wallPosition: SIMD3<Float>) -> BouncyBallCore.CourtPoint {
        let normalizedRow = min(max((0.66 - wallPosition.y) / 0.47, 0), 1)
        let normalizedColumn = min(max((wallPosition.z + 0.235) / 0.47, 0), 1)
        return BouncyBallCore.CourtPoint(
            x: Double(0.35 + normalizedRow * 0.80),
            z: Double(-0.55 + normalizedColumn * 1.10)
        )
    }

    func scheduleGameplayEffects(_ effects: [GameplayEffect], now: TimeInterval, allowFeed: Bool = true) {
        for effect in effects {
            guard case .feed(let request) = effect else { continue }
            guard allowFeed else { continue }
            let delay: TimeInterval
            switch request.policy {
            case .manual:
                continue
            case .afterDeadBall(let value), .continuous(let value):
                delay = value
            case .timed(let interval):
                delay = interval
            case .limitedBalls:
                delay = 0.55
            }
            nextGameplayFeedAt = now + delay
        }
    }

    func presentationTargetIndex(for target: TargetZone) -> Int {
        let row = min(max(Int(((target.center.x - 0.35) / 0.80 * 2).rounded()), 0), 2)
        let column = min(max(Int(((target.center.z + 0.55) / 1.10 * 2).rounded()), 0), 2)
        return row * 3 + column
    }

    func nearestGameplayTarget(to point: BouncyBallCore.CourtPoint) -> TargetZone? {
        gameplay.snapshot.activeTargets
            .map { ($0, $0.normalizedDistance(from: point)) }
            .filter { $0.1 <= 1 }
            .min { $0.1 < $1.1 }?.0
    }

    var activePresentationTargetIndices: [Int] {
        gameplay.snapshot.activeTargets.map(presentationTargetIndex(for:))
    }

    var availablePresentationTargetIndices: [Int] {
        switch gameplay.selectedMode {
        case .arcadeMatch, .spinLab:
            []
        case .freeWall, .targetPractice, .comboRush:
            Array(0..<TableTennisPresentationConfiguration.targetSlotCount)
        case .precisionGrid, .servePractice:
            activePresentationTargetIndices
        }
    }

    var presentationTargetSurface: TableTennisTargetSurface {
        if gameplay.selectedMode == .servePractice { return .table }
        if gameplay.usesPracticeWall { return .wall }
        return .hidden
    }

    func updatePresentationTargetSurface() {
        guard let presentationRenderer else { return }
        if presentationRenderer.configuration.targetSurface != presentationTargetSurface {
            presentationRenderer.setTargetSurface(presentationTargetSurface)
        }
        presentationRenderer.rootEntity.findEntity(named: "Floating Primitive Robot")?.isEnabled = !gameplay.isPlayground
        for hiddenName in ["Procedural Table", "Authored Table", "Static Net", "Ball", "Left Paddle", "Right Paddle", "Ball Contact Shadow", "Paddle Contact Shadow"] {
            presentationRenderer.rootEntity.findEntity(named: hiddenName)?.isEnabled = false
        }
    }

    func updatePresentation(now: TimeInterval) {
        let mood: TableTennisRobotMood = gameplay.lastFeedback == .gameWon || gameplay.lastFeedback == .matchWon || gameplay.lastFeedback == .perfect
            ? .celebrating
            : (paused ? .cheerful : .focused)
        presentationRenderer?.apply(.init(
            time: now,
            ballVisible: false,
            leftPaddleVisible: false,
            rightPaddleVisible: false,
            activeTargetIndices: activePresentationTargetIndices,
            availableTargetIndices: availablePresentationTargetIndices,
            leftScore: gameplay.snapshot.score,
            rightScore: gameplay.snapshot.secondaryScore,
            robotMood: mood
        ))
        presentationRenderer?.courtShadows?.update(
            ball: ballEntity?.isEnabled == true ? ballEntity?.position : nil,
            left: paddleEntity?.isEnabled == true ? paddleEntity?.position : nil,
            right: opponentPaddleEntity?.isEnabled == true ? opponentPaddleEntity?.position : nil)
    }
}
#endif
