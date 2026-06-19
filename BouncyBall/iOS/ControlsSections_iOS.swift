#if !os(visionOS)
import SwiftUI

struct iOSPhysicsPropertiesSection: View {
    @Binding var linearDamping: Float
    @Binding var angularDamping: Float
    @Binding var staticFriction: Float
    @Binding var dynamicFriction: Float
    @Binding var restitution: Float

    var body: some View {
        iOSControlsSection(title: "Physics Properties") {
            VStack(spacing: 20) {
                SliderRow(title: "Linear Damping", value: $linearDamping, range: 0...1, step: 0.05, format: "%.2f")
                SliderRow(title: "Angular Damping", value: $angularDamping, range: 0...1, step: 0.05, format: "%.2f")
                SliderRow(title: "Static Friction", value: $staticFriction, range: 0...1, step: 0.05, format: "%.2f")
                SliderRow(title: "Dynamic Friction", value: $dynamicFriction, range: 0...1, step: 0.05, format: "%.2f")
                SliderRow(title: "Restitution", value: $restitution, range: 0...1, step: 0.05, format: "%.2f")
            }
        }
    }
}

struct iOSBallPropertiesSection: View {
    @Binding var dropHeight: Float
    @Binding var ballRadius: Float

    var body: some View {
        iOSControlsSection(title: "Ball Properties") {
            VStack(spacing: 20) {
                SliderRow(title: "Drop Height", value: $dropHeight, range: 0.1...2.0, step: 0.05, format: "%.2f", unit: "m")
                SliderRow(title: "Ball Radius", value: $ballRadius, range: 0.02...0.2, step: 0.01, format: "%.2f", unit: "m")
            }
        }
    }
}

struct iOSInteractionSection: View {
    @Binding var hitForce: Float

    var body: some View {
        iOSControlsSection(title: "Interaction") {
            SliderRow(title: "Hit Force", value: $hitForce, range: 10...100, step: 5, format: "%.0f", unit: "N")
        }
    }
}

private struct iOSControlsSection<Content: View>: View {
    let title: String
    let content: Content

    init(title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title)
                .font(.headline)
                .foregroundStyle(.secondary)
            content
        }
        .padding()
        .background(Color(.systemGray6))
        .cornerRadius(12)
    }
}
#endif
