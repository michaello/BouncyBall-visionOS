#if !os(visionOS)
import SwiftUI

struct ControlsView_iOS: View {
    @Environment(AppModel.self) private var appModel
    @Environment(\.dismiss) private var dismiss
    
    var body: some View {
        NavigationView {
            ScrollView {
                VStack(spacing: 24) {
                    iOSPhysicsPropertiesSection(
                        linearDamping: physicsBinding(\.linearDamping),
                        angularDamping: physicsBinding(\.angularDamping),
                        staticFriction: physicsBinding(\.staticFriction),
                        dynamicFriction: physicsBinding(\.dynamicFriction),
                        restitution: physicsBinding(\.restitution)
                    )
                    iOSBallPropertiesSection(
                        dropHeight: physicsBinding(\.dropHeight),
                        ballRadius: physicsBinding(\.ballRadius)
                    )
                    iOSInteractionSection(hitForce: physicsBinding(\.hitForce))
                }
                .padding()
            }
            .navigationTitle("Physics Controls")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("Done", action: close)
                }
            }
        }
    }

    private func close() {
        dismiss()
    }
    
    private func physicsBinding(_ keyPath: ReferenceWritableKeyPath<AppModel, Float>) -> Binding<Float> {
        Binding(
            get: { appModel[keyPath: keyPath] },
            set: { appModel[keyPath: keyPath] = $0 }
        )
    }
}

struct SliderRow: View {
    let title: String
    @Binding var value: Float
    let range: ClosedRange<Float>
    let step: Float
    let format: String
    var unit: String = ""
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.subheadline)
                Spacer()
                Text(String(format: format, value) + (unit.isEmpty ? "" : " \(unit)"))
                    .font(.subheadline.monospacedDigit())
                    .foregroundStyle(.blue)
            }
            
            Slider(value: $value, in: range, step: step)
                .tint(.blue)
        }
    }
}

#Preview {
    ControlsView_iOS()
        .environment(AppModel())
}
#endif
