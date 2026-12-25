#if !os(visionOS)
import SwiftUI

struct ContentView_iOS: View {
    private enum Surface {
        case game
        case opponent
        case physicsLab
    }

    @State private var surface: Surface = .game
    @State private var showControls = false
    @State private var useMultiSimView = false
    @State private var phoneReceiver = PhonePaddleReceiverModel()

    var body: some View {
#if canImport(BouncyBallCore) && canImport(TableTennisPresentation)
        Group {
            if surface == .opponent {
                TouchOpponent(onExit: { surface = .game })
            } else if surface == .game {
                iPadTableTennisHostView()
                    .overlay(alignment: .topTrailing) {
                        VStack(spacing: 8) {
                            Button {
                                surface = .opponent
                            } label: {
                                Label("Join match", systemImage: "person.2.fill")
                                    .font(.subheadline.weight(.semibold))
                                    .padding(.horizontal, 14)
                                    .frame(minHeight: 44)
                                    .background(.ultraThinMaterial, in: Capsule())
                            }
                            .accessibilityIdentifier("match.open")
                            Button {
                                surface = .physicsLab
                            } label: {
                                Image(systemName: "testtube.2")
                                    .frame(width: 44, height: 44)
                                    .background(.ultraThinMaterial, in: Circle())
                            }
                            .accessibilityLabel("Open physics lab")
                        }
                        .padding(.top, 64)
                        .padding(.trailing, 10)
                    }
            } else if useMultiSimView {
                MultiSimView_iOS()
                    .overlay(alignment: .topTrailing) {
                        Button(action: showSingleBall) {
                            Label("Single Ball", systemImage: "1.circle")
                                .padding(8)
                                .background(.ultraThinMaterial)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .padding()
                    }
            } else {
                SingleBallExperienceView_iOS(
                    showControls: $showControls,
                    useMultiSimView: $useMultiSimView,
                    phoneReceiver: phoneReceiver
                )
                .overlay(alignment: .topLeading) {
                    Button {
                        surface = .game
                    } label: {
                        Label("Game", systemImage: "figure.table.tennis")
                            .padding(8)
                            .background(.ultraThinMaterial, in: Capsule())
                    }
                    .padding()
                }
            }
        }
#else
        physicsLab
#endif
    }

    private var physicsLab: some View {
        Group {
            if useMultiSimView {
                MultiSimView_iOS()
                    .overlay(alignment: .topTrailing) {
                        Button(action: showSingleBall) {
                            Label("Single Ball", systemImage: "1.circle")
                                .padding(8)
                                .background(.ultraThinMaterial)
                                .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .padding()
                    }
            } else {
                SingleBallExperienceView_iOS(
                    showControls: $showControls,
                    useMultiSimView: $useMultiSimView,
                    phoneReceiver: phoneReceiver
                )
            }
        }
    }

    private func showSingleBall() {
        useMultiSimView = false
    }
}

#Preview {
    ContentView_iOS()
        .environment(AppModel())
}
#endif
