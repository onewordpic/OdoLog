import Foundation

/// Infers the gear from OBD speed and RPM. In gear, km/h per 1000 rpm is fixed by the
/// gear ratio, so samples form one tight band per gear. Bands are learned per vehicle
/// while driving and kept on this iPhone, so no gearbox data is needed.
struct GearEstimator: Codable {
    struct Band: Codable { var center: Double; var count: Int }
    private(set) var bands: [Band] = []

    /// km/h per 1000 rpm.
    static func ratio(speed: Double, rpm: Double) -> Double? {
        guard speed > 3, rpm > 900 else { return nil }
        return speed / rpm * 1000
    }

    /// Feed steady in-gear samples (not while the clutch is slipping or coasting).
    mutating func learn(speed: Double, rpm: Double, throttle: Double?) {
        guard let r = Self.ratio(speed: speed, rpm: rpm), rpm > 1000, (throttle ?? 20) > 5 else { return }
        if let i = bands.firstIndex(where: { abs($0.center - r) / $0.center < 0.09 }) {
            let n = Double(min(bands[i].count, 200))
            bands[i].center = (bands[i].center * n + r) / (n + 1)
            bands[i].count += 1
        } else {
            bands.append(Band(center: r, count: 1))
        }
        bands.sort { $0.center < $1.center }
        // Merge bands that drifted together.
        var merged: [Band] = []
        for b in bands {
            if let last = merged.last, abs(last.center - b.center) / last.center < 0.09 {
                let total = last.count + b.count
                merged[merged.count - 1] = Band(center: (last.center * Double(last.count) + b.center * Double(b.count)) / Double(total), count: total)
            } else {
                merged.append(b)
            }
        }
        bands = merged
    }

    /// Bands seen often enough to trust, lowest gear first.
    private var gears: [Band] { bands.filter { $0.count >= 25 } }

    /// Typical km/h per 1000 rpm in gears 1–6 for a manual hatchback (the Hyundai i20
    /// 1.4 CRDi sits close to this). Used to number a gear; learned bands confirm it.
    static let typicalLadder: [Double] = [7.5, 13.5, 21, 29, 37, 45]

    /// "1"…"6" when the speed/RPM ratio sits in a learned in-gear band, "N" when stopped at
    /// idle, nil when unknown (band not learned yet, clutch in, or coasting).
    /// Low RPM alone isn't treated as neutral: diesels cruise in gear near idle speed.
    func gear(speed: Double?, rpm: Double?) -> String? {
        guard let speed, let rpm else { return nil }
        if speed < 3 { return rpm < 1100 ? "N" : nil }
        guard let r = Self.ratio(speed: speed, rpm: rpm),
              let band = gears.min(by: { abs($0.center - r) < abs($1.center - r) }),
              abs(band.center - r) / band.center < 0.12 else { return nil }
        // Number by position on the typical ladder, not by the order bands were learned
        // (top gear is usually learned first, from cruising).
        let ladder = Self.typicalLadder
        let index = ladder.indices.min(by: { abs(log(ladder[$0] / band.center)) < abs(log(ladder[$1] / band.center)) }) ?? 0
        return String(index + 1)
    }

    var learnedGearCount: Int { gears.count }

    static func load(for id: UUID) -> GearEstimator {
        guard let data = UserDefaults.standard.data(forKey: "obd.gears.\(id.uuidString)"),
              let g = try? JSONDecoder().decode(GearEstimator.self, from: data) else { return GearEstimator() }
        return g
    }

    func save(for id: UUID) {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: "obd.gears.\(id.uuidString)")
        }
    }
}
