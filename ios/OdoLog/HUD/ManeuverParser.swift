import Foundation

/// MapKit steps only give a text instruction, so the maneuver icon is worked out from the
/// wording, with the actual road geometry (turn angle) as the fallback.
enum ManeuverParser {
    static func maneuver(for instruction: String, turnAngle: Double?) -> Maneuver {
        let t = instruction.lowercased()
        if t.isEmpty { return .depart }
        func has(_ s: String) -> Bool { t.contains(s) }
        let left = has("left"), right = has("right")

        if has("arrive") || has("destination") { return .arrive }
        if has("u-turn") || has("u turn") || has("make a u") { return .uTurn }
        if has("roundabout") || has("rotary") || has("traffic circle") { return .roundabout }
        if has("ferry") { return .ferry }
        if has("merge") { return .merge }
        if has("exit") || has("ramp") || has("slip road") {
            if left && !right { return .exitLeft }
            if right && !left { return .exitRight }
            return (turnAngle ?? 1) < 0 ? .exitLeft : .exitRight
        }
        if has("keep left") || has("bear left") || has("stay left") { return .keepLeft }
        if has("keep right") || has("bear right") || has("stay right") { return .keepRight }
        if has("sharp left") { return .sharpLeft }
        if has("sharp right") { return .sharpRight }
        if has("slight left") { return .slightLeft }
        if has("slight right") { return .slightRight }
        if has("turn left") || has("left onto") || has("left at") || t.hasPrefix("left") { return .left }
        if has("turn right") || has("right onto") || has("right at") || t.hasPrefix("right") { return .right }
        if let a = turnAngle { return fromAngle(a) }
        return .straight
    }

    /// Signed turn angle in degrees, positive = right.
    static func fromAngle(_ a: Double) -> Maneuver {
        let m = abs(a)
        let isRight = a > 0
        switch m {
        case ..<20: return .straight
        case ..<50: return isRight ? .slightRight : .slightLeft
        case ..<135: return isRight ? .right : .left
        case ..<165: return isRight ? .sharpRight : .sharpLeft
        default: return .uTurn
        }
    }

    /// "Turn right onto MG Road" -> "MG Road"
    static func street(from instruction: String) -> String {
        for marker in [" onto ", " toward ", " towards ", " on ", " to ", " at "] {
            if let r = instruction.range(of: marker, options: .caseInsensitive) {
                let s = instruction[r.upperBound...].trimmingCharacters(in: .whitespacesAndNewlines)
                if !s.isEmpty { return s }
            }
        }
        return instruction
    }
}
