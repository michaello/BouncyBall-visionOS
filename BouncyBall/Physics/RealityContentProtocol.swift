import RealityKit
import Combine
import SwiftUI

// Protocol to unify RealityView content across platforms
public protocol RealityContentProtocol {
    func add(_ entity: Entity)
    func remove(_ entity: Entity)
    func subscribe<E>(to event: E.Type, on entity: Entity, _ closure: @escaping (E) -> Void) -> EventSubscription where E : Event
    func subscribe<E>(to event: E.Type, _ closure: @escaping (E) -> Void) -> EventSubscription where E : Event
}

#if os(visionOS)
// visionOS uses RealityViewContent
extension RealityViewContent: RealityContentProtocol {
    public func subscribe<E>(to event: E.Type, on entity: Entity, _ closure: @escaping (E) -> Void) -> EventSubscription where E : Event {
        // Use the native subscribe method with entity as EventSource
        return self.subscribe(to: event, on: entity as EventSource?, closure)
    }
    
    public func subscribe<E>(to event: E.Type, _ closure: @escaping (E) -> Void) -> EventSubscription where E : Event {
        // Use the native subscribe method with nil EventSource
        return self.subscribe(to: event, on: nil as EventSource?, closure)
    }
}
#else
// iOS uses RealityViewCameraContent
extension RealityViewCameraContent: RealityContentProtocol {
    public func subscribe<E>(to event: E.Type, on entity: Entity, _ closure: @escaping (E) -> Void) -> EventSubscription where E : Event {
        // Use the native subscribe method with entity as EventSource
        return self.subscribe(to: event, on: entity as EventSource?, closure)
    }
    
    public func subscribe<E>(to event: E.Type, _ closure: @escaping (E) -> Void) -> EventSubscription where E : Event {
        // Use the native subscribe method with nil EventSource
        return self.subscribe(to: event, on: nil as EventSource?, closure)
    }
}
#endif