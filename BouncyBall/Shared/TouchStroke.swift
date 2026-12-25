import Foundation

enum TouchStroke: String, CaseIterable, Identifiable {
    case swipe, drag, timed, motion, assisted
    var id: Self { self }

    func resolve(horizontal: Float, vertical: Float, speed: Float, ballZ: Float) -> (lateral: Float, aim: Float, pace: Float) {
        let x = min(1,max(-1,horizontal))
        let y = min(1,max(-1,vertical))
        let effort = min(1,max(0,speed))
        switch self {
        case .swipe: return (ballZ,0.56*x,1.15-0.35*effort)
        case .drag: return (0.76*x,0.44*x,1.05+0.12*y)
        case .timed: return (ballZ,-0.18*ballZ,1)
        case .motion: return (0.75*ballZ+0.19*x,0.45*x,1.12-0.28*effort)
        case .assisted: return (ballZ,0.32*x-0.12*ballZ,1.08-0.14*effort)
        }
    }
}
