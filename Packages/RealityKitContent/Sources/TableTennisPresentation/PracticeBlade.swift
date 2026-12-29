import simd

/// AuthoredPaddle dimensions in metres. Local Y follows the fingers, Z is
/// normal to the face. The origin is the centre of the oval plywood blade.
public enum PracticeBlade {
    public static let ratio: Float = 0.16 / 0.15
    public static let pivotY: Float = 0.029 * ratio
    public static let half = SIMD3<Float>(0.075,0.079,0.0056) * ratio
    public static let rubber = SIMD3<Float>(0.072,0.0725,0.0004) * ratio
    public static let rubberY: Float = 0.0335 * ratio - pivotY
    public static let gripToCenter: Float = (0.029 + (0.058 + 0.147) / 2) * ratio
}
