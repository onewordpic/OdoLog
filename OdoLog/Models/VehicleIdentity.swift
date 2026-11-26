import Foundation

/// Spacing- and case-insensitive vehicle matching, so "i 20", "i20", "I-20" and
/// "Hyundai i20" are all recognised as the same car.
nonisolated enum VehicleIdentity {
    /// Lowercase letters and digits only: "i 20" → "i20".
    static func squash(_ text: String?) -> String {
        (text ?? "").lowercased().filter { $0.isLetter || $0.isNumber }
    }

    /// Name and make joined and squashed, for keyword checks like "i20" or "glamour".
    static func searchText(_ vehicle: Vehicle) -> String {
        squash(vehicle.name) + "|" + squash(vehicle.make)
    }

    static func mentions(_ vehicle: Vehicle, _ keyword: String) -> Bool {
        searchText(vehicle).contains(squash(keyword))
    }

    /// The model part of the name, with a leading make removed ("Hyundai i20" → "i20").
    static func modelKey(_ vehicle: Vehicle) -> String {
        let name = squash(vehicle.name)
        let make = squash(vehicle.make)
        if !make.isEmpty, name.hasPrefix(make), name.count > make.count {
            return String(name.dropFirst(make.count))
        }
        return name
    }

    /// Same registration, or same kind of vehicle with the same model name.
    static func isSame(_ a: Vehicle, _ b: Vehicle) -> Bool {
        let regA = squash(a.regNumber), regB = squash(b.regNumber)
        if !regA.isEmpty, !regB.isEmpty { return regA == regB }
        let carA = a.icon == .car, carB = b.icon == .car
        guard carA == carB else { return false }
        let keyA = modelKey(a), keyB = modelKey(b)
        return !keyA.isEmpty && keyA == keyB
    }
}
