enum MultiSimRealismLanes {
    static func defaultConfigs() -> [SimulationConfig] {
        [
            lane(name: "Hybrid h=0.10", dropHeight: 0.1, physicsMode: .hybridRealityKitTableTennis),
            lane(name: "Hybrid h=0.305", dropHeight: 0.325, physicsMode: .hybridRealityKitTableTennis),
            lane(name: "Hybrid h=0.25", dropHeight: 0.25, physicsMode: .hybridRealityKitTableTennis),
            lane(name: "Hybrid h=0.50", dropHeight: 0.5, physicsMode: .hybridRealityKitTableTennis),
            lane(name: "Hybrid h=1.00", dropHeight: 1.0, physicsMode: .hybridRealityKitTableTennis),
            lane(name: "RK pure h=0.10", dropHeight: 0.1, physicsMode: .nativeNoCorrection),
            lane(name: "RK pure h=0.305", dropHeight: 0.325, physicsMode: .nativeNoCorrection),
            lane(name: "RK pure h=0.25", dropHeight: 0.25, physicsMode: .nativeNoCorrection),
            lane(name: "RK pure h=0.50", dropHeight: 0.5, physicsMode: .nativeNoCorrection),
            lane(name: "RK pure h=1.00", dropHeight: 1.0, physicsMode: .nativeNoCorrection),
            lane(
                name: "Hybrid walls h=0.50",
                dropHeight: 0.5,
                physicsMode: .hybridRealityKitTableTennis,
                hasWalls: true
            ),
            lane(
                name: "Hybrid small box",
                dropHeight: 0.24,
                physicsMode: .hybridRealityKitTableTennis,
                hasWalls: true,
                wallHalfExtent: 0.22,
                wallHeight: 0.22,
                autoHitAfterDrop: true,
                hitSpeed: 2.8
            ),
            lane(name: "RK scale100 h=0.50", worldScale: 100, dropHeight: 0.5, physicsMode: .nativeNoCorrection)
        ]
    }

    private static func lane(
        name: String,
        worldScale: Float = 1,
        dropHeight: Float,
        physicsMode: PhysicsMode,
        hasWalls: Bool = false,
        wallHalfExtent: Float = 0.45,
        wallHeight: Float = 0.04,
        autoHitAfterDrop: Bool = false,
        hitSpeed: Float = 2.6
    ) -> SimulationConfig {
        SimulationConfig(
            name: name,
            worldScale: worldScale,
            dropHeight: dropHeight,
            radius: 0.02,
            params: .init(
                staticFriction: 0.0,
                dynamicFriction: 0.0,
                linearDamping: 0.0,
                angularDamping: 0.0,
                restitution: 0.93
            ),
            physicsMode: physicsMode,
            hasWalls: hasWalls,
            wallHalfExtent: wallHalfExtent,
            wallHeight: wallHeight,
            autoHitAfterDrop: autoHitAfterDrop,
            hitSpeed: hitSpeed
        )
    }
}
