#if !os(visionOS)
import Combine
import RealityKit
import SwiftUI

struct SingleBallExperienceView_iOS: View {
    @Environment(AppModel.self) private var appModel
    @Binding var showControls: Bool
    @Binding var useMultiSimView: Bool
    @Bindable var phoneReceiver: PhonePaddleReceiverModel
    @State private var contentRef: RealityViewCameraContent?
    @State private var finalBounceCount: Int?
    @State private var cancellables = Set<AnyCancellable>()

    var body: some View {
        ZStack {
            realityScene
            overlays
        }
        .overlay(alignment: .topTrailing) {
            Button(action: showMultiTest) {
                Image(systemName: "square.grid.2x2")
                    .font(.title3.weight(.semibold))
                    .frame(width: 44, height: 44)
                    .background(.ultraThinMaterial)
                    .clipShape(Circle())
            }
            .accessibilityLabel("Show multi test")
            .padding(.top, 260)
            .padding(.trailing, 16)
        }
        .sheet(isPresented: $showControls) {
            ControlsView_iOS()
                .environment(appModel)
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
        }
        .onAppear(perform: start)
        .onChange(of: phoneReceiver.hitCounter) { _, _ in
            appModel.physicsManager.hitBall(force: phoneReceiver.lastHitForce)
        }
        .onChange(of: phoneReceiver.commandCounter) { _, _ in
            handlePhoneCommand(phoneReceiver.lastCommand)
        }
    }

    private var realityScene: some View {
        RealityView { content in
            contentRef = content
            content.camera = .virtual

            let cameraEntity = PerspectiveCamera()
            cameraEntity.position = SIMD3<Float>(0, 1, 3)
            cameraEntity.look(at: SIMD3<Float>(0, 0.3, 0), from: cameraEntity.position, relativeTo: nil)
            content.add(cameraEntity)

            let lightEntity = DirectionalLight()
            lightEntity.light.intensity = 5000
            lightEntity.orientation = simd_quatf(angle: -.pi / 4, axis: SIMD3<Float>(1, 0, 0))
            content.add(lightEntity)

            appModel.physicsManager.setupPhysicsScene(content)

            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(500))
                dropBall()
            }

            appModel.physicsManager.$ballStopped
                .sink { stopped in
                    if stopped {
                        finalBounceCount = appModel.physicsManager.bounceCount
                    }
                }
                .store(in: &cancellables)
        }
        .ignoresSafeArea()
    }

    private var overlays: some View {
        VStack {
            HStack {
                iOSSingleBallStatusPanel(
                    appModel: appModel,
                    phoneReceiver: phoneReceiver,
                    finalBounceCount: finalBounceCount
                )
                .padding()

                Spacer()
            }

            Spacer()

            iOSBottomControlBar(
                bounceCount: appModel.bounceCount,
                canHit: appModel.physicsManager.ballEntity != nil,
                onShowControls: toggleControls,
                onDrop: dropBall,
                onHit: hitBall
            )
            .padding(.horizontal)
            .padding(.bottom, 30)
        }
    }

    private func start() {
        print("iOS BouncyBall started with worldScale = \(appModel.physicsManager.worldScale)")
        print("This scaling prevents physics sleep threshold issues as recommended by Apple")
        phoneReceiver.startBrowsing()
    }

    private func showMultiTest() {
        useMultiSimView = true
    }

    private func toggleControls() {
        showControls.toggle()
    }

    private func hitBall() {
        appModel.physicsManager.hitBall(force: appModel.hitForce)
    }

    private func dropBall() {
        guard let content = contentRef else { return }

        finalBounceCount = nil
        let dropPosition = SIMD3<Float>(0, appModel.dropHeight, 0)

        print("\n=== Dropping ball ===")
        print("Drop height: \(appModel.dropHeight)m")
        print("Ball radius: \(appModel.ballRadius)m")
        print("Restitution: \(appModel.restitution)")
        print("Linear damping: \(appModel.linearDamping)")
        print("WorldScale: \(appModel.physicsManager.worldScale)")

        appModel.physicsManager.peakHeights.removeAll()
        appModel.physicsManager.bounceCount = 0
        appModel.physicsManager.ballStopped = false

        appModel.physicsManager.dropBall(
            in: content,
            at: dropPosition,
            radius: appModel.ballRadius,
            physicsParams: appModel.physicsParams,
            laneName: "iOS"
        )
    }

    private func handlePhoneCommand(_ command: BouncyPaddleControllerEvent?) {
        guard let command else { return }

        switch command {
        case .serve, .reset:
            dropBall()
        case .pause:
            appModel.physicsManager.hitBall(force: appModel.hitForce)
        case .calibrate:
            phoneReceiver.calibrate()
        case .disconnect:
            phoneReceiver.disconnect()
        }
    }
}

#endif
