import SwiftUI
import PhotosUI

enum FormSheet: Identifiable {
    case vehicle(Vehicle?)
    case refuel(vehicleId: String, existing: Refuel?, prefillOdo: Double?)
    case service(vehicleId: String, existing: MaintenanceLog?)
    case trip(vehicleId: String, existing: Trip?)

    var id: String {
        switch self {
        case .vehicle(let v): "v-\(v?.id ?? "new")"
        case .refuel(let id, let r, _): "r-\(id)-\(r?.id ?? "new")"
        case .service(let id, let m): "m-\(id)-\(m?.id ?? "new")"
        case .trip(let id, let t): "t-\(id)-\(t?.id ?? "new")"
        }
    }
}

struct FormSheetView: View {
    let sheet: FormSheet
    var body: some View {
        NavigationStack {
            switch sheet {
            case .vehicle(let v): VehicleForm(existing: v)
            case .refuel(let id, let r, let odo): RefuelForm(vehicleId: id, existing: r, prefillOdo: odo)
            case .service(let id, let m): ServiceForm(vehicleId: id, existing: m)
            case .trip(let id, let t): TripForm(vehicleId: id, existing: t)
            }
        }
        .presentationBackground(Theme.background)
        .presentationCornerRadius(32)
    }
}

/// Shared save/cancel toolbar and error handling for the forms.
struct FormChrome: ViewModifier {
    let title: String
    let canSave: Bool
    let save: () async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var busy = false
    @State private var error: String?

    func body(content: Content) -> some View {
        content
            .scrollContentBackground(.hidden)
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.background)
            .navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                // Number pads have no return key, so give them a way out.
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") {
                        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
                    }
                    .fontWeight(.semibold)
                }
                ToolbarItem(placement: .confirmationAction) {
                    if busy { ProgressView() } else {
                        Button("Save") {
                            busy = true
                            Task {
                                do {
                                    try await save()
                                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                                    dismiss()
                                } catch {
                                    self.error = error.localizedDescription
                                }
                                busy = false
                            }
                        }
                        .fontWeight(.semibold)
                        .disabled(!canSave)
                    }
                }
            }
            .alert("Couldn't save", isPresented: Binding(get: { error != nil }, set: { if !$0 { error = nil } })) {
                Button("OK", role: .cancel) {}
            } message: { Text(error ?? "") }
    }
}

extension View {
    func formChrome(_ title: String, canSave: Bool, save: @escaping () async throws -> Void) -> some View {
        modifier(FormChrome(title: title, canSave: canSave, save: save))
    }
}

/// Number entry row: label left, decimal field right.
struct NumberRow: View {
    let label: String
    @Binding var value: Double?
    var unit: String?
    var decimals = 2
    var body: some View {
        HStack {
            Text(label)
            Spacer()
            TextField("0", value: $value, format: .number.precision(.fractionLength(0...decimals)))
                .keyboardType(.decimalPad)
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(maxWidth: 150)
            if let unit { Text(unit).foregroundStyle(Theme.secondaryText) }
        }
    }
}

/// Optional date row with a toggle.
struct OptionalDateRow: View {
    let label: String
    @Binding var day: String?
    var body: some View {
        let on = Binding(get: { day != nil }, set: { day = $0 ? ISODate.day(.now.addingTimeInterval(86400 * 180)) : nil })
        Toggle(label, isOn: on.animation())
        if day != nil {
            DatePicker("Date", selection: Binding(get: { ISODate.date(day) ?? .now }, set: { day = ISODate.day($0) }), displayedComponents: .date)
        }
    }
}

// MARK: - Vehicle

struct VehicleForm: View {
    let existing: Vehicle?
    @Environment(AppStore.self) private var store
    @State private var v: Vehicle
    @State private var photoItem: PhotosPickerItem?
    @State private var importingModel = false
    @State private var processingPhoto = false
    @State private var mediaError: String?

    init(existing: Vehicle?) {
        self.existing = existing
        _v = State(initialValue: existing ?? Vehicle(name: ""))
    }

    var body: some View {
        Form {
            Section {
                VehicleHero(vehicle: v, height: 130).listRowBackground(Color.clear)
                Picker("Type", selection: $v.kind) {
                    ForEach(VehicleKind.allCases) { Label($0.label, systemImage: $0.symbol).tag($0) }
                }
                .pickerStyle(.segmented)
                .listRowBackground(Color.clear)
            }
            Section {
                TextField("Name (e.g. Daily Swift)", text: $v.name)
                TextField("Make & model", text: Binding($v.make, default: ""))
                TextField("Registration number", text: Binding($v.regNumber, default: "")).textInputAutocapitalization(.characters)
                Picker("Fuel", selection: $v.fuelType) {
                    ForEach(FuelType.allCases) { Text($0.label).tag($0) }
                }
                HStack {
                    Text("Model year")
                    Spacer()
                    TextField("2022", value: $v.modelYear, format: .number.grouping(.never))
                        .keyboardType(.numberPad).multilineTextAlignment(.trailing).frame(maxWidth: 100)
                }
            }
            Section {
                PhotosPicker(selection: $photoItem, matching: .images) {
                    HStack {
                        Label(VehicleMedia.photo(v.id) == nil ? "Choose photo" : "Replace photo", systemImage: "photo")
                        if processingPhoto { Spacer(); ProgressView() }
                    }
                }
                Button { importingModel = true } label: {
                    Label(VehicleMedia.modelURL(v.id) == nil ? "Import 3D model" : "Replace 3D model", systemImage: "cube.transparent")
                }
                if VehicleMedia.photo(v.id) != nil || VehicleMedia.modelURL(v.id) != nil {
                    Button("Remove photo and model", role: .destructive) {
                        VehicleMedia.removePhoto(v.id); VehicleMedia.removeModel(v.id); store.mediaVersion += 1
                    }
                }
                TextField("Or image URL", text: Binding($v.imageUrl, default: ""))
                    .keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled()
            } header: { Text("Look") } footer: {
                Text("Photos are cut out from their background automatically, so a clear side or ¾ shot works best. A 3D model (.usdz) shows as a turntable. Both stay on this iPhone; the image URL syncs.")
            }
            Section("Documents") {
                OptionalDateRow(label: "Insurance expiry", day: $v.insuranceExpiry)
                OptionalDateRow(label: "PUC expiry", day: $v.pucExpiry)
            }
            Section("Ownership") {
                OptionalDateRow(label: "Purchase date", day: $v.purchaseDate)
                NumberRow(label: "Purchase price", value: $v.purchasePriceInr, unit: "₹", decimals: 0)
                TextField("Owner (if not you)", text: Binding($v.ownerName, default: ""))
            }
        }
        .onChange(of: photoItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    processingPhoto = true
                    try? await VehicleMedia.savePhoto(data, for: v.id)
                    processingPhoto = false
                    store.mediaVersion += 1
                }
            }
        }
        .fileImporter(isPresented: $importingModel, allowedContentTypes: VehicleMedia.modelTypes) { result in
            do {
                try VehicleMedia.importModel(from: result.get(), for: v.id)
                store.mediaVersion += 1
            } catch { mediaError = error.localizedDescription }
        }
        .alert("Couldn't import", isPresented: Binding(get: { mediaError != nil }, set: { if !$0 { mediaError = nil } })) {
            Button("OK", role: .cancel) {}
        } message: { Text(mediaError ?? "") }
        .formChrome(existing == nil ? "New vehicle" : "Edit vehicle", canSave: !v.name.trimmingCharacters(in: .whitespaces).isEmpty) {
            v.name = v.name.trimmingCharacters(in: .whitespaces)
            try await store.save(v)
            if existing == nil { store.selectedVehicleId = v.id }
        }
    }
}

extension Binding where Value == String {
    /// Bridges an optional string field to a TextField; empty means nil.
    init(_ source: Binding<String?>, default fallback: String) {
        self.init(get: { source.wrappedValue ?? fallback }, set: { source.wrappedValue = $0.isEmpty ? nil : $0 })
    }
}

// MARK: - Refuel

struct RefuelForm: View {
    let vehicleId: String
    let existing: Refuel?
    @Environment(AppStore.self) private var store
    @State private var date = Date()
    @State private var amount: Double?
    @State private var rate: Double?
    @State private var quantity: Double?
    @State private var odo: Double?
    @State private var fullTank = true
    @State private var subtype: FuelSubtype?
    @State private var brand = ""
    @State private var notes = ""

    init(vehicleId: String, existing: Refuel?, prefillOdo: Double?) {
        self.vehicleId = vehicleId
        self.existing = existing
        if let r = existing {
            _date = State(initialValue: ISODate.date(r.refuelDate) ?? .now)
            _amount = State(initialValue: r.amountInr)
            _rate = State(initialValue: r.ratePerLitre)
            _quantity = State(initialValue: r.litres)
            _odo = State(initialValue: r.odoKm)
            _fullTank = State(initialValue: r.fullTank)
            _subtype = State(initialValue: r.fuelSubtype)
            _brand = State(initialValue: r.fuelBrand ?? "")
            _notes = State(initialValue: r.notes ?? "")
        } else {
            _odo = State(initialValue: prefillOdo.map { $0.rounded() })
        }
    }

    private var vehicle: Vehicle? { store.vehicle(vehicleId) }
    private var unit: String { vehicle?.fuelType.unit ?? "L" }
    private var lastRefuel: Refuel? { store.refuels(for: vehicleId).first { $0.id != existing?.id } }
    private var previousOdo: Double? { store.refuels(for: vehicleId).filter { $0.id != existing?.id }.compactMap(\.odoKm).max() }

    private var odoWarning: String? {
        guard let odo, let prev = previousOdo, existing == nil, odo <= prev else { return nil }
        return "Odometer is lower than your last reading (\(Fmt.km(prev)))."
    }

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Amount paid").font(.caption).foregroundStyle(Theme.secondaryText)
                    HStack(alignment: .firstTextBaseline, spacing: 4) {
                        Text("₹").font(.hero(40))
                        TextField("0", value: edited(.amount), format: .number.precision(.fractionLength(0...2)))
                            .font(.hero(56)).keyboardType(.decimalPad)
                    }
                }
                .listRowBackground(Color.clear)
            }
            Section {
                NumberRow(label: "Price", value: edited(.rate), unit: "₹/\(unit)")
                NumberRow(label: "Quantity", value: edited(.quantity), unit: unit, decimals: 3)
                Toggle("Filled to full", isOn: $fullTank)
            } footer: {
                Text("Enter any two of amount, price and quantity. Full-tank fills give the most accurate mileage.")
            }
            Section {
                NumberRow(label: "Odometer", value: $odo, unit: "km", decimals: 0)
                if let w = odoWarning { Label(w, systemImage: "exclamationmark.triangle.fill").font(.footnote).foregroundStyle(Theme.amber) }
                if OBDSession.shared.status.isConnected, OBDSession.shared.vehicleId == vehicleId, let reading = OBDSession.shared.currentOdometer {
                    Button {
                        odo = reading.value.rounded()
                    } label: {
                        Label("Use OBD reading (\(Fmt.km(reading.value))\(reading.isEstimate ? ", estimated" : ""))", systemImage: "dot.radiowaves.left.and.right")
                    }
                }
                DatePicker("Date", selection: $date, in: ...Date.now, displayedComponents: .date)
            }
            if vehicle?.fuelType == .petrol {
                Section("Fuel") {
                    Picker("Grade", selection: $subtype) {
                        Text("Not set").tag(FuelSubtype?.none)
                        ForEach(FuelSubtype.allCases) { Text($0.label).tag(FuelSubtype?.some($0)) }
                    }
                    TextField("Station / brand", text: $brand)
                }
            }
            Section("Notes") {
                TextField("Optional", text: $notes, axis: .vertical)
            }
        }
        .onAppear {
            if existing == nil, rate == nil, let last = lastRefuel { rate = last.ratePerLitre; subtype = last.fuelSubtype; brand = last.fuelBrand ?? "" }
        }
        .formChrome(existing == nil ? (vehicle?.fuelType == .electric ? "Charge" : "Refuel") : "Edit refuel",
                    canSave: (amount ?? 0) > 0 && (quantity ?? 0) > 0) {
            var r = existing ?? Refuel(vehicleId: vehicleId, amountInr: 0, ratePerLitre: 0, litres: 0)
            r.refuelDate = ISODate.day(date)
            r.amountInr = amount ?? 0
            r.litres = quantity ?? 0
            r.ratePerLitre = rate ?? ((amount ?? 0) / max(quantity ?? 1, 0.001))
            r.odoKm = odo
            r.fullTank = fullTank
            r.fuelSubtype = subtype
            r.fuelBrand = brand.isEmpty ? nil : brand
            r.notes = notes.isEmpty ? nil : notes
            try await store.save(r)
        }
    }

    private enum Source { case amount, rate, quantity }

    /// Binding that records a user edit, then derives the third value.
    private func edited(_ source: Source) -> Binding<Double?> {
        Binding(
            get: { switch source { case .amount: amount; case .rate: rate; case .quantity: quantity } },
            set: { v in
                switch source { case .amount: amount = v; case .rate: rate = v; case .quantity: quantity = v }
                recalc(from: source)
            }
        )
    }
    @State private var lastEdited: [Source] = []

    /// Keep amount = price × quantity, deriving whichever was edited least recently.
    private func recalc(from source: Source) {
        lastEdited.removeAll { $0 == source }
        lastEdited.append(source)
        guard lastEdited.count >= 2 else {
            if source != .quantity, let a = amount, let r = rate, r > 0 { quantity = (a / r * 1000).rounded() / 1000 }
            return
        }
        let recent = Set(lastEdited.suffix(2))
        if !recent.contains(.quantity), let a = amount, let r = rate, r > 0 {
            let q = (a / r * 1000).rounded() / 1000
            if q != quantity { quantity = q }
        } else if !recent.contains(.amount), let r = rate, let q = quantity {
            let a = (r * q * 100).rounded() / 100
            if a != amount { amount = a }
        } else if !recent.contains(.rate), let a = amount, let q = quantity, q > 0 {
            let p = (a / q * 100).rounded() / 100
            if p != rate { rate = p }
        }
    }
}

// MARK: - Service

struct ServiceForm: View {
    let vehicleId: String
    let existing: MaintenanceLog?
    @Environment(AppStore.self) private var store
    @State private var m: MaintenanceLog

    init(vehicleId: String, existing: MaintenanceLog?) {
        self.vehicleId = vehicleId
        self.existing = existing
        _m = State(initialValue: existing ?? MaintenanceLog(vehicleId: vehicleId, serviceType: ""))
    }

    private var isEV: Bool { store.vehicle(vehicleId)?.fuelType == .electric }
    private var presets: [String] {
        isEV
            ? ["General service", "Brake pads", "Brake fluid", "Tyre check", "Tyre rotation", "Tyre replacement", "Battery health check", "Coolant (battery)", "Cabin filter", "Software update"]
            : ["Oil change", "Oil filter", "Tyre check", "Tyre rotation", "Tyre replacement", "Brake pads", "Air filter", "Coolant", "Chain lube", "General service"]
    }
    private var conditions: [String] {
        if m.serviceType.localizedCaseInsensitiveContains("tyre") { return ["New", "Good", "Worn", "Replace soon", "Punctured"] }
        if m.serviceType.localizedCaseInsensitiveContains("oil") { return ["Fresh", "OK", "Dirty", "Needs change"] }
        return ["Good", "OK", "Needs attention"]
    }

    var body: some View {
        Form {
            Section {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(presets, id: \.self) { p in
                            Button(p) { m.serviceType = p }
                                .font(.subheadline)
                                .padding(.horizontal, 14).padding(.vertical, 9)
                                .background(m.serviceType == p ? Theme.lime : Theme.cardRaised, in: .capsule)
                                .foregroundStyle(m.serviceType == p ? .black : .white)
                        }
                    }
                }
                .listRowBackground(Color.clear)
                .listRowInsets(EdgeInsets())
                TextField("Service type", text: $m.serviceType)
            }
            Section {
                DatePicker("Date", selection: Binding(get: { ISODate.date(m.serviceDate) ?? .now }, set: { m.serviceDate = ISODate.day($0) }), in: ...Date.now, displayedComponents: .date)
                NumberRow(label: "Odometer", value: $m.odoKm, unit: "km", decimals: 0)
                NumberRow(label: "Cost", value: $m.costInr, unit: "₹", decimals: 0)
                Picker("Condition", selection: $m.condition) {
                    Text("Not set").tag(String?.none)
                    ForEach(conditions, id: \.self) { Text($0).tag(String?.some($0)) }
                }
            }
            Section {
                NumberRow(label: "Next at", value: $m.nextServiceOdoKm, unit: "km", decimals: 0)
                OptionalDateRow(label: "Remind on date", day: $m.nextServiceDate)
            } header: { Text("Next service") } footer: { Text("You'll get a reminder a week before the date.") }
            Section("Notes") { TextField("Optional", text: Binding($m.notes, default: ""), axis: .vertical) }
        }
        .onAppear {
            if existing == nil, m.odoKm == nil { m.odoKm = OBDSession.shared.vehicleId == vehicleId ? OBDSession.shared.currentOdometer?.value.rounded() : nil }
        }
        .formChrome(existing == nil ? "Log service" : "Edit service", canSave: !m.serviceType.trimmingCharacters(in: .whitespaces).isEmpty) {
            try await store.save(m)
        }
    }
}

// MARK: - Trip

struct TripForm: View {
    let vehicleId: String
    let existing: Trip?
    @Environment(AppStore.self) private var store
    @State private var t: Trip

    static let purposes = ["Commute", "Work", "Personal", "Road trip", "Errand"]

    init(vehicleId: String, existing: Trip?) {
        self.vehicleId = vehicleId
        self.existing = existing
        _t = State(initialValue: existing ?? Trip(vehicleId: vehicleId))
    }

    var body: some View {
        Form {
            Section {
                Picker("Purpose", selection: Binding(get: { t.purpose ?? "" }, set: { t.purpose = $0.isEmpty ? nil : $0 })) {
                    Text("None").tag("")
                    ForEach(Self.purposes, id: \.self) { Text($0).tag($0) }
                    if let p = t.purpose, !Self.purposes.contains(p) { Text(p).tag(p) }
                }
                DatePicker("Date", selection: Binding(get: { ISODate.date(t.tripDate) ?? .now }, set: { t.tripDate = ISODate.day($0) }), displayedComponents: .date)
            }
            Section {
                NumberRow(label: "Start odometer", value: $t.startOdoKm, unit: "km", decimals: 0)
                NumberRow(label: "End odometer", value: $t.endOdoKm, unit: "km", decimals: 0)
                if let d = t.distanceKm { LabeledContent("Distance", value: Fmt.km(d)) }
                NumberRow(label: "Tolls & parking", value: $t.tollsInr, unit: "₹", decimals: 0)
            }
            Section("Notes") { TextField("Optional", text: Binding($t.notes, default: ""), axis: .vertical) }
        }
        .onAppear {
            if existing == nil, t.startOdoKm == nil { t.startOdoKm = store.latestOdo(for: vehicleId) }
        }
        .formChrome(existing == nil ? "New trip" : "Edit trip", canSave: true) {
            try await store.save(t)
        }
    }
}
