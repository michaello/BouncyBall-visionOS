import Foundation

public struct Vector2: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double

    public init(x: Double = 0, y: Double = 0) {
        self.x = x
        self.y = y
    }

    public func distance(to other: Vector2) -> Double {
        hypot(x - other.x, y - other.y)
    }
}

public struct Vector3: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var y: Double
    public var z: Double

    public init(x: Double = 0, y: Double = 0, z: Double = 0) {
        self.x = x
        self.y = y
        self.z = z
    }

    public static let zero = Vector3()

    public var magnitude: Double {
        sqrt(x * x + y * y + z * z)
    }
}

public enum CourtSide: String, Codable, CaseIterable, Sendable {
    case left
    case right

    public var opponent: CourtSide {
        self == .left ? .right : .left
    }

    public var forwardX: Double {
        self == .left ? 1 : -1
    }
}

public struct CourtPoint: Codable, Equatable, Hashable, Sendable {
    public var x: Double
    public var z: Double

    public init(x: Double, z: Double) {
        self.x = x
        self.z = z
    }

    public var side: CourtSide {
        x < 0 ? .left : .right
    }

    public var vector: Vector2 {
        Vector2(x: x, y: z)
    }
}

public struct ScalarRange: Codable, Equatable, Sendable {
    public var lowerBound: Double
    public var upperBound: Double

    public init(_ lowerBound: Double, _ upperBound: Double) {
        precondition(lowerBound <= upperBound)
        self.lowerBound = lowerBound
        self.upperBound = upperBound
    }

    public func contains(_ value: Double) -> Bool {
        lowerBound...upperBound ~= value
    }
}
