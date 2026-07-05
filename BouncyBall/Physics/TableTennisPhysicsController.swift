import simd

struct TableTennisPhysicsController {
    struct Surface {
        var normalRestitution: Float
        var lowImpactRetention: Float
        var lowImpactSpeed: Float
        var tangentFriction: Float
        var rollingFriction: Float
    }

    struct Configuration {
        var radius: Float
        var mass: Float
        var inertiaFactor: Float
        var dragFactor: Float
        var magnusFactor: Float
        var stopImpactSpeed: Float
        var stopLinearSpeed: Float
        var stopAngularSpeed: Float
        var wallHalfExtent: Float
        var hasWalls: Bool
        var hasNet: Bool
        var netCenterX: Float
        var netBaseY: Float
        var netHeight: Float
        var netHalfWidth: Float
        var netHalfThickness: Float
        var ground: Surface
        var wall: Surface
        var net: Surface

        var inertia: Float {
            inertiaFactor * mass * radius * radius
        }

        static func tableTennis(
            radius: Float,
            hasWalls: Bool,
            wallHalfExtent: Float,
            hasNet: Bool = false,
            netCenterX: Float = 0,
            netBaseY: Float = 0,
            netHeight: Float = 0.1525,
            netHalfWidth: Float? = nil,
            netHalfThickness: Float = 0.009
        ) -> Configuration {
            Configuration(
                radius: radius,
                mass: 0.0027,
                inertiaFactor: 2.0 / 3.0,
                dragFactor: 0.134,
                magnusFactor: 0.0037,
                stopImpactSpeed: 0.50,
                stopLinearSpeed: 0.035,
                stopAngularSpeed: 1.25,
                wallHalfExtent: wallHalfExtent,
                hasWalls: hasWalls,
                hasNet: hasNet,
                netCenterX: netCenterX,
                netBaseY: netBaseY,
                netHeight: netHeight,
                netHalfWidth: netHalfWidth ?? wallHalfExtent,
                netHalfThickness: netHalfThickness,
                ground: Surface(
                    normalRestitution: 0.92,
                    lowImpactRetention: 0.86,
                    lowImpactSpeed: 1.2,
                    tangentFriction: 0.25,
                    rollingFriction: 0.995
                ),
                wall: Surface(
                    normalRestitution: 0.86,
                    lowImpactRetention: 0.90,
                    lowImpactSpeed: 1.0,
                    tangentFriction: 0.20,
                    rollingFriction: 0.998
                ),
                net: Surface(
                    normalRestitution: 0.16,
                    lowImpactRetention: 0.82,
                    lowImpactSpeed: 1.0,
                    tangentFriction: 0.52,
                    rollingFriction: 0.95
                )
            )
        }
    }

    enum SurfaceKind: String {
        case ground
        case wallX
        case wallZ
        case net
    }

    struct ContactEvent {
        var kind: SurfaceKind
        var impactSpeed: Float
        var normal: SIMD3<Float>
    }

    struct StepEvents {
        var contacts: [ContactEvent] = []
        var apexes: [Float] = []
        var didStop = false
    }

    private(set) var configuration: Configuration
    var position: SIMD3<Float>
    var velocity: SIMD3<Float>
    var angularVelocity: SIMD3<Float>
    var orientation: simd_quatf
    var peakHeights: [Float]
    private(set) var groundBounceCount: Int
    private(set) var contactCount: Int

    var isMovingUp: Bool
    var currentPeakCenterY: Float
    var restFrames: Int
    var isStopped: Bool

    init(configuration: Configuration, position: SIMD3<Float>, velocity: SIMD3<Float> = .zero, angularVelocity: SIMD3<Float> = .zero) {
        self.configuration = configuration
        self.position = position
        self.velocity = velocity
        self.angularVelocity = angularVelocity
        self.orientation = simd_quatf(angle: 0, axis: SIMD3<Float>(0, 1, 0))
        self.peakHeights = [max(position.y - configuration.radius, 0)]
        self.groundBounceCount = 0
        self.contactCount = 0
        self.isMovingUp = false
        self.currentPeakCenterY = position.y
        self.restFrames = 0
        self.isStopped = false
    }

    mutating func applyHandHit(direction: SIMD3<Float>, speed: Float, spin: SIMD3<Float>) {
        let safeDirection = length(direction) > 0.0001 ? normalize(direction) : SIMD3<Float>(0.8, 0.55, 0.25)
        velocity += safeDirection * speed
        angularVelocity += spin
        isStopped = false
        restFrames = 0
        isMovingUp = velocity.y > 0
        currentPeakCenterY = position.y
    }

    mutating func replaceConfiguration(_ configuration: Configuration) {
        self.configuration = configuration
        position.y = max(position.y, configuration.radius)
        currentPeakCenterY = max(currentPeakCenterY, position.y)
    }

    mutating func step(dt: Float) -> StepEvents {
        var events = StepEvents()
        guard !isStopped else {
            events.didStop = true
            return events
        }

        var remainingTime = dt

        for _ in 0..<4 where remainingTime > 0 {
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

            if !isStopped {
                contactCount += 1
                if collision.kind == .ground {
                    groundBounceCount += 1
                    currentPeakCenterY = position.y
                    isMovingUp = true
                }
            } else {
                events.didStop = true
            }

            if events.didStop {
                break
            }

            remainingTime -= hitTime
            if remainingTime <= 0.00001 {
                break
            }
        }

        integrateOrientation(dt: dt)
        updateApex(events: &events)
        updateRestState(events: &events)
        return events
    }

}
