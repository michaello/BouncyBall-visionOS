#if os(visionOS)
import simd

struct TableTennisMatchSimulation {
    static let tableLength: Float = 2.74
    static let tableWidth: Float = 1.525
    static let tableHeight: Float = 0.76
    static let tableThickness: Float = 0.045
    static let netHeight: Float = 0.1525
    static let ballRadius: Float = 0.02

    struct Surface {
        var normalRestitution: Float
        var lowImpactRetention: Float
        var lowImpactSpeed: Float
        var tangentFriction: Float
        var rollingFriction: Float
    }

    enum ContactKind {
        case table
        case floor
        case net

        var label: String {
            switch self {
            case .table: "Table"
            case .floor: "Floor"
            case .net: "Net"
            }
        }
    }

    struct ContactEvent {
        var kind: ContactKind
        var impactSpeed: Float
    }

    struct StepEvents {
        var contacts: [ContactEvent] = []
        var apexes: [Float] = []
        var didStop = false
    }

    var position = SIMD3<Float>(-1.0, tableHeight + ballRadius + 0.18, 0)
    var velocity = SIMD3<Float>.zero
    var angularVelocity = SIMD3<Float>.zero
    var orientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
    var peakHeights: [Float] = []
    private(set) var tableBounceCount = 0
    private(set) var contactCount = 0
    var activeBallRadius = ballRadius

    let mass: Float = 0.0027
    let inertiaFactor: Float = 2.0 / 3.0
    let dragFactor: Float = 0.134
    let magnusFactor: Float = 0.0037
    let rollingImpactSpeed: Float = 0.10
    let stopLinearSpeed: Float = 0.006
    let stopAngularSpeed: Float = 0.35
    let settleFrameCount = 180
    let tableSurface = Surface(normalRestitution: 0.92, lowImpactRetention: 0.86, lowImpactSpeed: 1.2, tangentFriction: 0.25, rollingFriction: 0.995)
    let floorSurface = Surface(normalRestitution: 0.78, lowImpactRetention: 0.82, lowImpactSpeed: 1.0, tangentFriction: 0.30, rollingFriction: 0.985)
    let netSurface = Surface(normalRestitution: 0.24, lowImpactRetention: 0.9, lowImpactSpeed: 1.0, tangentFriction: 0.52, rollingFriction: 0.95)

    var isMovingUp = false
    var currentPeakCenterY: Float = tableHeight + ballRadius
    var restFrames = 0
    var isStopped = false
    var supportedSurface: ContactKind?

    var inertia: Float {
        inertiaFactor * mass * activeBallRadius * activeBallRadius
    }

    mutating func setBallRadius(_ radius: Float) {
        activeBallRadius = min(max(radius, Self.ballRadius * 0.55), Self.ballRadius * 1.85)
        position.y = max(position.y, activeBallRadius)
        currentPeakCenterY = max(currentPeakCenterY, position.y)
    }

    mutating func reset(position: SIMD3<Float>, velocity: SIMD3<Float>, angularVelocity: SIMD3<Float>) {
        self.position = position
        self.velocity = velocity
        self.angularVelocity = angularVelocity
        orientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
        tableBounceCount = 0
        contactCount = 0
        peakHeights = [clearanceAboveNearestSurface(centerY: position.y)]
        isMovingUp = velocity.y > 0
        currentPeakCenterY = position.y
        restFrames = 0
        isStopped = false
        supportedSurface = nil
    }

    mutating func applyHandHit(direction: SIMD3<Float>, speed: Float, spin: SIMD3<Float>) {
        let safeDirection = length(direction) > 0.0001 ? normalize(direction) : SIMD3<Float>(1, 0.45, 0)
        velocity = safeDirection * speed
        angularVelocity += spin
        isStopped = false
        supportedSurface = nil
        restFrames = 0
        isMovingUp = velocity.y > 0
        currentPeakCenterY = position.y
    }

    mutating func step(dt: Float) -> StepEvents {
        var events = StepEvents()
        guard !isStopped else {
            events.didStop = true
            return events
        }

        if let supportedSurface {
            return stepSupportedMotion(kind: supportedSurface, dt: dt)
        }

        var remainingTime = dt
        for _ in 0..<5 where remainingTime > 0 {
            let startPosition = position
            let startVelocity = velocity
            let acceleration = acceleration(for: startVelocity, angularVelocity: angularVelocity)
            let predictedPosition = startPosition + startVelocity * remainingTime + 0.5 * acceleration * remainingTime * remainingTime
            let predictedVelocity = startVelocity + acceleration * remainingTime

            guard let collision = earliestCollision(from: startPosition, to: predictedPosition) else {
                position = predictedPosition
                velocity = predictedVelocity
                break
            }

            let hitTime = max(0, min(remainingTime * collision.fraction, remainingTime))
            position = startPosition + startVelocity * hitTime + 0.5 * acceleration * hitTime * hitTime
            velocity = startVelocity + acceleration * hitTime

            let contact = resolveContact(normal: collision.normal, kind: collision.kind)
            events.contacts.append(contact)
            contactCount += 1
            if collision.kind == .table {
                tableBounceCount += 1
                currentPeakCenterY = position.y
                isMovingUp = true
            }

            remainingTime -= hitTime
            if remainingTime <= 0.00001 || events.didStop {
                break
            }
        }

        integrateOrientation(dt: dt)
        updateApex(events: &events)
        updateRestState(events: &events)
        return events
    }

}
#endif
