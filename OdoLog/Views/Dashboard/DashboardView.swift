import SwiftUI

struct DashboardView: View {
    @Environment(OdoLogStore.self) private var store
    @Environment(FuelPriceStore.self) private var fuelPrices
    @Environment(WeatherStore.self) private var weather
    @Environment(AppSettings.self) private var settings
    @State private var showAddVehicle = false
    @State private var logFuelVehicle: Vehicle?
    @State private var showAuth = false
    @State private var activityQuery = ""
    @State private var openVehicle: Vehicle?
    @State private var editingItem: RefuelWithVehicle?
    @State private var reserveVehicle: Vehicle?
    @State private var reserveOdoText = ""
    @State private var reserveOdoError: String?
    @State private var isRefreshing = false
    @State private var checkFuelVehicle: Vehicle?

    var body: some View {
        LogFuelPerformance.measure("DashboardBody") {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                if let vehicle = homeVehicle {
                    heroHeader(vehicle)
                    vehicleCarousel(current: vehicle)
                    bento(vehicle)
                    quickActions(vehicle)
                    ComingUpSection(items: UpcomingItem.build(
                        vehicles: store.vehicles,
                        rules: care.rules,
                        documents: care.documents,
                        maintenance: store.allMaintenance,
                        odometer: { store.careOdometer(for: $0) },
                        kmPerDay: { store.dailyKm(for: $0) }
                    ))
                } else {
                    TwoToneTitle(muted: Format.greeting(name: store.displayName), bold: "Add your first vehicle")
                        .padding(.top, 12)
                    DashCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text("Your garage is empty").font(.headline)
                            Text("Add a vehicle, then log fuel with the lime button below.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            OdoPrimaryButton(title: "Add vehicle", systemImage: "plus") { showAddVehicle = true }
                        }
                    }
                }

                if !store.isSignedIn, !settings.hideSyncGaragePrompt {
                    DashCard {
                        HStack(spacing: 12) {
                            Button { showAuth = true } label: {
                                HStack(spacing: 12) {
                                    Image(systemName: "person.crop.circle.badge.plus")
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text("Sync this garage")
                                            .font(.subheadline.weight(.semibold))
                                        Text("Sign in — guest logs upload automatically")
                                            .font(.caption)
                                            .foregroundStyle(.secondary)
                                    }
                                    Spacer(minLength: 0)
                                }
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityHint("Opens Google or email sign-in")

                            Button {
                                settings.hideSyncGaragePrompt = true
                            } label: {
                                Image(systemName: "xmark")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .frame(width: 28, height: 28)
                                    .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Dismiss sync prompt")
                        }
                    }
                }

                if let insight = store.activeReserveInsight() {
                    let estimate = insight.estimate
                    let title: String = {
                        switch estimate.status {
                        case .critical: return "Reserve nearly empty"
                        case .refuelSoon: return "Refuel soon"
                        case .ok: return insight.vehicle.icon == .car ? "Fuel light on" : "On reserve"
                        }
                    }()
                    let message: String = {
                        var parts = ["\(insight.vehicle.displayName)"]
                        if let kmLeft = estimate.kmLeft {
                            parts.append("~\(Format.km(kmLeft)) left")
                        }
                        if let suggested = estimate.suggestedRefuelOdo {
                            parts.append("refuel by \(Format.km(suggested))")
                        }
                        return parts.joined(separator: " · ")
                    }()
                    Button {
                        store.clearReserve(
                            for: insight.vehicle.id,
                            at: store.lastOdo(for: insight.vehicle.id),
                            note: "Switched to main tank from Home"
                        )
                        Task {
                            await ReminderService.reschedule(using: store, enabled: settings.remindersEnabled)
                        }
                    } label: {
                        InsightBanner(
                            title: title,
                            message: message,
                            systemImage: "fuelpump.exclamationmark.fill",
                            tint: settings.accentColor,
                            tone: .caution
                        )
                    }
                    .buttonStyle(.plain)
                }

                if settings.shows(.spend), let insight = store.monthlySpendInsight() {
                    InsightBanner(
                        title: insight.costPerKm.map { Format.rupeesPerKm($0) } ?? "This month",
                        message: insight.line,
                        systemImage: "chart.line.uptrend.xyaxis",
                        tint: settings.accentColor,
                        tone: .info
                    )
                }

                if settings.shows(.cityRates) {
                    NavigationLink {
                        FuelPricesView()
                    } label: {
                        DashCard {
                            HStack(alignment: .center, spacing: 14) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("City rates · \(fuelPrices.city)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    if fuelPrices.isLoading {
                                        ProgressView()
                                    } else if let prices = fuelPrices.prices {
                                        HStack(spacing: 18) {
                                            if let petrol = prices.petrol { rate("Petrol", petrol) }
                                            if let diesel = prices.diesel { rate("Diesel", diesel) }
                                        }
                                    } else {
                                        Text("Choose city").foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Opens city fuel prices")
                }

                if settings.shows(.activity) {
                    DashCard(padding: 16) {
                        VStack(alignment: .leading, spacing: 14) {
                        HStack {
                            Text("Activity")
                                .font(.headline)
                            Spacer()
                            Text(subtitle)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Image(systemName: "magnifyingglass")
                                .foregroundStyle(.secondary)
                            TextField("Search fills…", text: $activityQuery)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                        }
                        .padding(.horizontal, 14)
                        .padding(.vertical, 11)
                        .background(Color.primary.opacity(0.05), in: RoundedRectangle(cornerRadius: 14, style: .continuous))

                        ActivityDots(days: fillDays, tint: settings.accentColor)

                        if filteredActivity.isEmpty {
                            Text(activityQuery.isEmpty ? "No refuels yet." : "No fills match “\(activityQuery)”.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                                .padding(.vertical, 8)
                        } else {
                            ForEach(filteredActivity) { item in
                                Button {
                                    editingItem = item
                                } label: {
                                    HStack(spacing: 12) {
                                        Image(systemName: item.vehicleIcon.systemImage)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundStyle(OdoPalette.ink)
                                            .frame(width: 40, height: 40)
                                            .background(OdoPalette.accent(for: item.vehicleId), in: Circle())
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(item.vehicleName)
                                                .font(.subheadline.weight(.semibold))
                                            HStack(spacing: 6) {
                                                Text(Format.dateLabel(item.refuel.refuelDate))
                                                    .font(.caption)
                                                    .foregroundStyle(.secondary)
                                                if item.refuel.fullTank {
                                                    Text("Full")
                                                        .font(.caption2.weight(.bold))
                                                        .foregroundStyle(settings.accentColor)
                                                        .padding(.horizontal, 6)
                                                        .padding(.vertical, 2)
                                                        .background(settings.accentColor.opacity(0.12), in: Capsule())
                                                }
                                            }
                                        }
                                        Spacer()
                                        VStack(alignment: .trailing, spacing: 2) {
                                            Text(Format.rupees(item.refuel.amountInr))
                                                .font(.subheadline.weight(.bold))
                                            if let odo = item.refuel.odoKm {
                                                Text(Format.km(odo))
                                                    .font(.caption2)
                                                    .foregroundStyle(.secondary)
                                            }
                                        }
                                    }
                                    .padding(.vertical, 2)
                                }
                                .buttonStyle(.plain)
                                .accessibilityHint("Edit this fill")
                                .accessibilityElement(children: .combine)
                            }
                        }
                    }
                    }
                }
            }
            .padding(16)
            .padding(.bottom, 8)
        }
        .toolbar(.hidden, for: .navigationBar)
        .background { DashBackdrop() }
        .refreshable {
            let refreshTask = Task { @MainActor in
                await refreshDashboard()
            }
            await refreshTask.value
        }
        .alert("Message", isPresented: Binding(
            get: { refreshErrorMessage != nil },
            set: {
                if !$0 {
                    store.errorMessage = nil
                    fuelPrices.errorMessage = nil
                    weather.errorMessage = nil
                }
            }
        )) {
            Button("OK", role: .cancel) {
                store.errorMessage = nil
                fuelPrices.errorMessage = nil
                weather.errorMessage = nil
            }
        } message: {
            Text(refreshErrorMessage ?? "")
        }
        .sheet(isPresented: $showAddVehicle) {
            NavigationStack { AddVehicleSheet() }
        }
        .sheet(item: $logFuelVehicle) { vehicle in
            NavigationStack { LogFuelSheet(vehicle: vehicle) }
        }
        .sheet(item: $editingItem) { item in
            if let vehicle = store.vehicle(id: item.vehicleId) {
                NavigationStack { LogFuelSheet(vehicle: vehicle, existing: item.refuel) }
            }
        }
        .sheet(item: $reserveVehicle) { vehicle in
            NavigationStack {
                Form {
                    Section {
                        TextField("Odometer", text: $reserveOdoText)
                            .keyboardType(.decimalPad)
                    } footer: {
                        VStack(alignment: .leading, spacing: 4) {
                            if vehicle.icon == .car {
                                Text("Odometer when the low-fuel light came on. OdoLog counts down the \(Format.litres(vehicle.reserveCapacityLitres ?? Vehicle.defaultWarningLightLitres)) left until your next fill.")
                            }
                            if let last = store.lastOdo(for: vehicle.id) {
                                Text("Last logged reading: \(Format.km(last))")
                            }
                        }
                    }
                    if let reserveOdoError {
                        Text(reserveOdoError)
                            .foregroundStyle(.red)
                    }
                }
                .navigationTitle(vehicle.icon == .car ? "Fuel light on" : "Start reserve")
                .keyboardDoneButton()
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { reserveVehicle = nil }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") { saveReserveStart(for: vehicle) }
                            .fontWeight(.semibold)
                    }
                }
            }
            .presentationDetents([.medium])
        }
        .sheet(isPresented: $showAuth) {
            NavigationStack { AuthView() }
        }
        .navigationDestination(item: $openVehicle) { vehicle in
            VehicleDetailView(vehicle: vehicle)
        }
        }
    }

    @MainActor
    private func refreshDashboard() async {
        guard !isRefreshing else { return }
        isRefreshing = true
        defer { isRefreshing = false }

        async let logs: Void = store.refresh(reportError: true)
        async let prices: Void = fuelPrices.refresh()
        async let forecast: Void = weather.refresh(for: fuelPrices.city)
        _ = await (logs, prices, forecast)
        store.recomputeMileageAndReserveState()
    }

    private var refreshErrorMessage: String? {
        store.errorMessage ?? fuelPrices.errorMessage ?? weather.errorMessage
    }

    // MARK: Home hero

    @AppStorage("odolog.home.vehicleID") private var homeVehicleRaw = ""
    @State private var serviceVehicle: Vehicle?
    @State private var care = VehicleCareStore.shared
    @State private var tripVehicle: Vehicle?

    private var homeVehicle: Vehicle? {
        store.vehicles.first { $0.id.uuidString == homeVehicleRaw }
            ?? store.preferredLogVehicle
            ?? store.vehicles.first
    }

    /// Swipe the photo left or right to switch vehicles; tap it to open the vehicle.
    private func vehicleCarousel(current: Vehicle) -> some View {
        let selection = Binding(
            get: { current.id.uuidString },
            set: { id in
                guard id != homeVehicleRaw else { return }
                UISelectionFeedbackGenerator().selectionChanged()
                withAnimation(.snappy) { homeVehicleRaw = id }
            }
        )
        return VStack(spacing: 6) {
            TabView(selection: selection) {
                ForEach(store.vehicles) { v in
                    Button { openVehicle = v } label: {
                        VehicleStage(vehicle: v, height: 200)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Open \(v.displayName)")
                    .tag(v.id.uuidString)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .never))
            .frame(height: 200)
            if store.vehicles.count > 1 {
                HStack(spacing: 6) {
                    ForEach(store.vehicles) { v in
                        Capsule()
                            .fill(v.id == current.id ? settings.accentColor : Color.primary.opacity(0.25))
                            .frame(width: v.id == current.id ? 18 : 6, height: 6)
                    }
                }
                .animation(.snappy, value: current.id)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Vehicle \((store.vehicles.firstIndex { $0.id == current.id } ?? 0) + 1) of \(store.vehicles.count). Swipe the photo to switch.")
            }
        }
    }

    private func heroHeader(_ vehicle: Vehicle) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 8) {
                    Text(Format.greeting(name: store.displayName))
                    if let weather = weather.snapshot {
                        Label("\(weather.temperatureC)°", systemImage: weather.symbolName)
                            .foregroundStyle(settings.accentColor)
                            .accessibilityLabel("\(weather.temperatureC) degrees")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(.secondary)
                Menu {
                    Picker("Vehicle", selection: Binding(get: { vehicle.id.uuidString }, set: { homeVehicleRaw = $0 })) {
                        ForEach(store.vehicles) { v in
                            Label(v.displayName, systemImage: v.icon.systemImage).tag(v.id.uuidString)
                        }
                    }
                    Divider()
                    Button("Add vehicle", systemImage: "plus") { showAddVehicle = true }
                } label: {
                    HStack(spacing: 6) {
                        Text(vehicle.displayName)
                            .font(.system(size: 34, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                        Image(systemName: "chevron.down")
                            .font(.subheadline.weight(.bold))
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(.primary)
                }
                .tint(.primary)
                .accessibilityLabel("Vehicle: \(vehicle.displayName). Tap to switch.")
                if let reg = vehicle.regNumber, !reg.isEmpty {
                    Text(reg.uppercased()).font(.caption.monospaced()).foregroundStyle(.tertiary)
                }
            }
            Spacer(minLength: 8)
            UserAvatar(name: store.displayName, size: 44, tint: settings.accentColor, photoStamp: settings.photoStamp)
        }
        .padding(.top, 8)
    }

    private func bento(_ vehicle: Vehicle) -> some View {
        let range = store.range(for: vehicle)
        let obdFuel = OBDSession.shared.vehicleId == vehicle.id ? OBDSession.shared.values[.fuelLevel] : nil
        let fuelFraction: Double? = obdFuel.map { $0 / 100 } ?? range.map { $0.fullRangeKm > 0 ? $0.kmLeft / $0.fullRangeKm : 0 }
        let onReserve = store.reserveOdo(for: vehicle.id) != nil
        let reserveKmLeft = onReserve ? store.reserveRange(for: vehicle)?.kmLeft : nil
        let reserveStatus: String = {
            let label = vehicle.icon == .car ? "Fuel light on" : "On reserve"
            return reserveKmLeft.map { "\(label) · ~\(Format.km($0)) left" } ?? label
        }()
        return HStack(alignment: .top, spacing: 12) {
            Button {
                if vehicle.fuelType.isFuelable, range != nil { checkFuelVehicle = vehicle }
            } label: {
            DashCard(padding: 16) {
                VStack(alignment: .leading, spacing: 10) {
                    Text(vehicle.fuelType == .electric ? "Charge" : "Fuel").font(.title3.weight(.semibold))
                    Text(onReserve ? reserveStatus : obdFuel != nil ? "Live from OBD" : range.map { "~\(Format.km($0.kmLeft)) left" } ?? "Log a fill to estimate")
                        .font(.caption)
                        .foregroundStyle(onReserve ? OdoPalette.amber : .secondary)
                    if vehicle.fuelType.isFuelable, obdFuel == nil, !onReserve, range != nil {
                        Label(range?.checkedAt.map { "Gauge read \($0.formatted(.relative(presentation: .named)))" } ?? "Tap to match your gauge",
                              systemImage: "gauge.with.needle")
                            .font(.caption2)
                            .foregroundStyle(.tertiary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    HStack(alignment: .bottom, spacing: 12) {
                        FuelLevelBar(fraction: fuelFraction, tint: onReserve ? OdoPalette.amber : settings.accentColor)
                            .frame(width: 54, height: 108)
                        VStack(alignment: .leading, spacing: 6) {
                            metric(store.homeEfficiencyKmpl(for: vehicle.id).map { String(format: "%.1f", $0) } ?? "—", "km/L")
                            if let note = store.mileageNote(for: vehicle.id) {
                                Text(note)
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                                    .minimumScaleFactor(0.8)
                            }
                            Divider()
                            metric(odometer(vehicle).map { $0.formatted(.number.precision(.fractionLength(0))) } ?? "—", "km")
                        }
                    }
                }
            }
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens Check fuel to correct the estimate from your gauge")
            .overlay(alignment: .topTrailing) {
                if vehicle.fuelType.isFuelable, vehicle.tracksReserve {
                    reserveButton(vehicle, on: onReserve)
                        .padding(10)
                }
            }
            .sheet(item: $checkFuelVehicle) { v in NavigationStack { FuelCheckSheet(vehicle: v) } }
            VStack(spacing: 12) {
                DashCard(padding: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Image(systemName: "indianrupeesign.circle").font(.title3).foregroundStyle(settings.accentColor)
                        Text(store.costPerKm(for: vehicle.id).map(Format.rupeesPerKm) ?? "—").font(.metric(22))
                        Text("per km").font(.caption).foregroundStyle(.secondary)
                    }
                }
                DashCard(padding: 16) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("This month").font(.caption).foregroundStyle(.secondary)
                        Text(Format.rupees(monthSpend(vehicle))).font(.metric(22))
                        Text("\(monthFills(vehicle)) fill\(monthFills(vehicle) == 1 ? "" : "s")")
                            .font(.caption).foregroundStyle(.tertiary)
                    }
                }
            }
        }
    }

    /// Live OBD odometer when connected to this vehicle, otherwise the last logged reading.
    private func odometer(_ vehicle: Vehicle) -> Double? {
        let obd = OBDSession.shared
        if obd.status.isConnected, obd.vehicleId == vehicle.id, let reading = obd.currentOdometer {
            return reading.value
        }
        // A between-fill fuel check can be newer than the last fill.
        let checked = FuelLevelStore.shared.checks(for: vehicle.id).last?.odoKm
        return [store.lastOdo(for: vehicle.id), checked, store.reserveOdo(for: vehicle.id)].compactMap { $0 }.max()
    }

    private func metric(_ value: String, _ unit: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 3) {
            Text(value).font(.metric(20)).lineLimit(1).minimumScaleFactor(0.6)
            Text(unit).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private func isThisMonth(_ ymd: String) -> Bool {
        guard let d = Self.dayParser.date(from: ymd) else { return false }
        return Calendar.current.isDate(d, equalTo: .now, toGranularity: .month)
    }

    private func monthSpend(_ vehicle: Vehicle) -> Double {
        store.refuels(for: vehicle.id).filter { isThisMonth($0.refuelDate) }.reduce(0) { $0 + $1.amountInr }
            + store.maintenance(for: vehicle.id).filter { isThisMonth($0.serviceDate) }.reduce(0) { $0 + ($1.costInr ?? 0) }
    }

    private func monthFills(_ vehicle: Vehicle) -> Int {
        store.refuels(for: vehicle.id).filter { isThisMonth($0.refuelDate) }.count
    }

    private func quickActions(_ vehicle: Vehicle) -> some View {
        HStack(spacing: 10) {
            if vehicle.fuelType.isFuelable {
                action("fuelpump.fill", "Refuel") {
                    LogFuelPerformance.tapFired()
                    logFuelVehicle = vehicle
                }
            }
            action("wrench.and.screwdriver.fill", "Service") { serviceVehicle = vehicle }
            action("road.lanes", "Trip") { tripVehicle = vehicle }
            if vehicle.icon.supportsReserveTap && vehicle.hasReserve {
                let on = store.reserveOdo(for: vehicle.id) != nil
                action(on ? "fuelpump" : "fuelpump.exclamationmark.fill", on ? "Main tank" : "Reserve", tint: on ? OdoPalette.amber : nil) {
                    toggleReserve(for: vehicle)
                }
            } else {
                action("speedometer", "Drive") { DashboardRouter.shared.open(vehicleID: vehicle.id) }
            }
        }
        .sheet(item: $serviceVehicle) { v in NavigationStack { MaintenanceSheet(vehicle: v) } }
        .sheet(item: $tripVehicle) { v in NavigationStack { TripSheet(vehicle: v) } }
    }

    private func action(_ symbol: String, _ title: String, tint: Color? = nil, run: @escaping () -> Void) -> some View {
        Button(action: run) {
            DashCard(padding: 0, radius: 20) {
                VStack(spacing: 8) {
                    Image(systemName: symbol).font(.title3).foregroundStyle(tint ?? .primary)
                    Text(title).font(.caption.weight(.medium))
                }
                .frame(maxWidth: .infinity, minHeight: 74)
            }
        }
        .buttonStyle(.plain)
    }

    private func rate(_ label: String, _ value: Double) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(String(format: "₹%.2f", value)).font(.metric(20))
            Text(label).font(.caption2).foregroundStyle(.secondary)
        }
    }

    private var subtitle: String {
        if store.vehicles.isEmpty { return "Add your first vehicle" }
        let n = store.vehicles.count
        let r = store.stats.count
        return "\(n) vehicle\(n == 1 ? "" : "s") · \(r) fill\(r == 1 ? "" : "s")"
    }

    private var filteredActivity: [RefuelWithVehicle] {
        let q = activityQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        let byId = Dictionary(uniqueKeysWithValues: store.vehicles.map { ($0.id, $0) })
        let items: [RefuelWithVehicle] = store.allRefuels.prefix(200).map { refuel in
            let vehicle = byId[refuel.vehicleId]
            return RefuelWithVehicle(
                refuel: refuel,
                vehicleName: vehicle?.displayName ?? "Unknown",
                vehicleIcon: vehicle?.icon ?? .car,
                vehicleId: refuel.vehicleId
            )
        }
        guard !q.isEmpty else { return Array(items.prefix(20)) }
        return items.filter { item in
            let r = item.refuel
            return item.vehicleName.localizedCaseInsensitiveContains(q)
                || Format.rupees(r.amountInr).localizedCaseInsensitiveContains(q)
                || Format.dateLabel(r.refuelDate).localizedCaseInsensitiveContains(q)
                || Format.shortDate(r.refuelDate).localizedCaseInsensitiveContains(q)
                || Format.litres(r.litres).localizedCaseInsensitiveContains(q)
                || (r.notes?.localizedCaseInsensitiveContains(q) ?? false)
                || (r.odoKm.map { Format.km($0).localizedCaseInsensitiveContains(q) } ?? false)
                || (r.fullTank && "full".localizedCaseInsensitiveContains(q))
        }
    }

    /// Corner button on the Fuel card: tap when the reserve tap is flipped or the car's
    /// low-fuel light comes on; tap again to clear it.
    private func reserveButton(_ vehicle: Vehicle, on: Bool) -> some View {
        Button {
            toggleReserve(for: vehicle)
        } label: {
            Label("Reserve", systemImage: "fuelpump.exclamationmark.fill")
                .font(.caption.weight(.semibold))
                .labelStyle(.titleAndIcon)
                .foregroundStyle(on ? Color.black : OdoPalette.amber)
                .padding(.horizontal, 10)
                .frame(height: 30)
                .background(on ? AnyShapeStyle(OdoPalette.amber) : AnyShapeStyle(OdoPalette.amber.opacity(0.18)), in: Capsule())
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(on
            ? (vehicle.icon == .car ? "Clear fuel light" : "Switch to main tank")
            : (vehicle.icon == .car ? "Fuel light came on" : "Switch to reserve"))
    }

    private func toggleReserve(for vehicle: Vehicle) {
        if store.reserveOdo(for: vehicle.id) != nil {
            store.clearReserve(
                for: vehicle.id, at: store.lastOdo(for: vehicle.id),
                note: vehicle.icon == .car ? "Fuel light cleared from Home" : "Switched to main tank from Home")
            rescheduleReminders()
        } else {
            let last = odometer(vehicle) ?? store.lastOdo(for: vehicle.id)
            reserveOdoText = last.map { String(format: "%.0f", $0) } ?? ""
            reserveOdoError = nil
            reserveVehicle = vehicle
        }
    }

    private func saveReserveStart(for vehicle: Vehicle) {
        let cleaned = reserveOdoText.replacingOccurrences(of: ",", with: "")
        guard let odo = Double(cleaned) else {
            reserveOdoError = "Enter a valid odometer reading."
            return
        }
        do {
            try store.validateReserveOdometer(odo, for: vehicle.id)
        } catch {
            reserveOdoError = error.localizedDescription
            return
        }
        store.markReserve(for: vehicle.id, at: odo, note: "Switched to reserve from Home")
        reserveVehicle = nil
        rescheduleReminders()
    }

    private func rescheduleReminders() {
        Task {
            await ReminderService.reschedule(using: store, enabled: settings.remindersEnabled)
        }
    }

    private var fillDays: [Bool] {
        let cal = Calendar.current
        let dates = Set(store.allRefuels.compactMap { ymd -> Date? in
            Self.dayParser.date(from: ymd.refuelDate)
        }.map { cal.startOfDay(for: $0) })
        return (0..<13).reversed().map { offset in
            let day = cal.date(byAdding: .day, value: -offset, to: cal.startOfDay(for: .now)) ?? .now
            return dates.contains(day)
        }
    }

    private static let dayParser: DateFormatter = {
        let f = DateFormatter()
        f.calendar = Calendar(identifier: .gregorian)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
}
