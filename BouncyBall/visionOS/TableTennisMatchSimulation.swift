#if os(visionOS)
import simd

/// visionOS compatibility adapter over the same table-space physics controller
/// used by iPad, shot planning, and deterministic rally replay.
struct TableTennisMatchSimulation {
    static let tableLength: Float = 2.74
    static let tableWidth: Float = 1.525
    static let tableHeight: Float = 0.76
    static let tableThickness: Float = 0.045
    static let netHeight: Float = 0.1525
    static let ballRadius: Float = 0.02

    enum ContactKind {
        case table
        case side
        case floor
        case net
        case wall

        var label: String {
            switch self {
            case .table: "Table"
            case .side: "Table side"
            case .floor: "Floor"
            case .net: "Net"
            case .wall: "Wall"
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

    private var controller: TableTennisPhysicsController
    private var practiceWallX: Float?

    init() {
        practiceWallX = nil
        controller = TableTennisPhysicsController(
            configuration: Self.configuration(radius: Self.ballRadius),
            position: SIMD3<Float>(-1.0, Self.ballRadius + 0.18, 0)
        )
    }

    var position: SIMD3<Float> {
        get { controller.position + Self.sceneOffset }
        set { controller.position = newValue - Self.sceneOffset }
    }

    var velocity: SIMD3<Float> {
        get { controller.velocity }
        set { controller.velocity = newValue }
    }

    var angularVelocity: SIMD3<Float> {
        get { controller.angularVelocity }
        set { controller.angularVelocity = newValue }
    }

    var orientation: simd_quatf {
        get { controller.orientation }
        set { controller.orientation = newValue }
    }

    var peakHeights: [Float] {
        get { controller.peakHeights }
        set { controller.peakHeights = newValue }
    }

    var tableBounceCount: Int { controller.tableBounceCount }
    var contactCount: Int { controller.contactCount }
    var activeBallRadius: Float { controller.configuration.radius }
    var isStopped: Bool { controller.isStopped }

    var isMovingUp: Bool {
        get { controller.isMovingUp }
        set { controller.isMovingUp = newValue }
    }

    var currentPeakCenterY: Float {
        get { controller.currentPeakCenterY + Self.tableHeight }
        set { controller.currentPeakCenterY = newValue - Self.tableHeight }
    }

    mutating func setBallRadius(_ radius: Float) {
        let clamped = min(max(radius, Self.ballRadius * 0.55), Self.ballRadius * 1.85)
        controller.replaceConfiguration(Self.configuration(radius: clamped, practiceWallX: practiceWallX))
    }

    mutating func setPracticeWallEnabled(_ enabled: Bool) {
        practiceWallX = enabled ? Self.tableLength * 0.5 + 0.32 : nil
        controller.replaceConfiguration(Self.configuration(radius: activeBallRadius, practiceWallX: practiceWallX))
    }

    mutating func reset(position: SIMD3<Float>, velocity: SIMD3<Float>, angularVelocity: SIMD3<Float>) {
        controller = TableTennisPhysicsController(
            configuration: Self.configuration(radius: activeBallRadius, practiceWallX: practiceWallX),
            position: position - Self.sceneOffset,
            velocity: velocity,
            angularVelocity: angularVelocity
        )
    }

    mutating func applyHandHit(direction: SIMD3<Float>, speed: Float, spin: SIMD3<Float>) {
        let safeDirection = length(direction) > 0.0001 ? normalize(direction) : SIMD3<Float>(1, 0.45, 0)
        controller.setPostHitState(
            velocity: safeDirection * speed,
            spin: controller.angularVelocity + spin
        )
    }

    func isOverTable(_ scenePosition: SIMD3<Float>) -> Bool {
        abs(scenePosition.x) <= Self.tableLength * 0.5 + activeBallRadius
            && abs(scenePosition.z) <= Self.tableWidth * 0.5 + activeBallRadius
    }

    mutating func step(dt: Float) -> StepEvents {
        let events = controller.step(dt: dt)
        return StepEvents(
            contacts: events.contacts.compactMap(Self.contactEvent),
            apexes: events.apexes,
            didStop: events.didStop
        )
    }

    private static let sceneOffset = SIMD3<Float>(0, tableHeight, 0)

    private static func configuration(radius: Float, practiceWallX: Float? = nil) -> TableTennisPhysicsController.Configuration {
        .tableTennis(
            radius: radius,
            hasWalls: false,
            wallHalfExtent: 1.6,
            hasNet: true,
            netCenterX: 0,
            netBaseY: 0,
            netHeight: netHeight,
            netHalfWidth: tableWidth * 0.5 + 0.04,
            netHalfThickness: 0.009,
            tableHalfLength: tableLength * 0.5,
            tableHalfWidth: tableWidth * 0.5,
            floorY: -tableHeight,
            practiceWallX: practiceWallX
        )
    }

    private static func contactEvent(_ contact: TableTennisPhysicsController.ContactEvent) -> ContactEvent? {
        switch contact.kind {
        case .side:
            ContactEvent(kind: .side, impactSpeed: contact.impactSpeed)
        case .table, .edge, .ground:
            ContactEvent(kind: .table, impactSpeed: contact.impactSpeed)
        case .floor:
            ContactEvent(kind: .floor, impactSpeed: contact.impactSpeed)
        case .net:
            ContactEvent(kind: .net, impactSpeed: contact.impactSpeed)
        case .practiceWall:
            ContactEvent(kind: .wall, impactSpeed: contact.impactSpeed)
        case .wallX, .wallZ:
            nil
        }
    }
}
#endif
