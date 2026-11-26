import PhotosUI
import SwiftUI

struct ServiceRuleEditor: View {
    @Environment(OdoLogStore.self) private var store
    @Environment(\.dismiss) private var dismiss
    @State var rule: ServiceRule
    @State private var kmText = ""
    @State private var monthsText = ""
    @State private var odoText = ""
    @State private var hasDate = false
    @State private var date = Date()
    @State private var errorText: String?
    @State private var confirmDelete = false

    var body: some View {
        Form {
            Section("Service") {
                TextField("Name", text: $rule.name)
                Menu("Choose a service") {
                    ForEach(ServiceRule.names, id: \.self) { name in
                        Button(name) { rule.name = name; prefill() }
                    }
                }
            }
            Section {
                TextField("Interval (km)", text: $kmText).keyboardType(.decimalPad)
                TextField("Interval (months)", text: $monthsText).keyboardType(.numberPad)
            } header: { Text("Repeat every") } footer: {
                Text("Enter kilometres, months, or both. The earlier threshold wins.")
            }
            Section("Last done") {
                TextField("Odometer (km)", text: $odoText).keyboardType(.decimalPad)
                Toggle("Known last-done date", isOn: $hasDate)
                if hasDate { DatePicker("Date", selection: $date, in: ...Date(), displayedComponents: .date) }
                Button("Use latest matching service") { prefill() }
                Text("A new matching service entry resets this reminder automatically.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            if let errorText { Text(errorText).foregroundStyle(.red) }
            if VehicleCareStore.shared.rules.contains(where: { $0.id == rule.id }) {
                Button("Delete reminder", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle("Service reminder")
        .keyboardDoneButton()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
        }
        .onAppear { hydrate() }
        .alert("Delete this reminder?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                do { try VehicleCareStore.shared.deleteRule(rule.id); dismiss() }
                catch { errorText = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func hydrate() {
        kmText = rule.intervalKm.map { String($0) } ?? ""
        monthsText = rule.intervalMonths.map { String($0) } ?? ""
        odoText = rule.lastDoneOdo.map { String($0) } ?? ""
        hasDate = rule.lastDoneDate != nil
        date = rule.lastDoneDate ?? .now
    }

    private func prefill() {
        var candidate = rule
        candidate.lastDoneDate = nil
        candidate.lastDoneOdo = nil
        candidate = candidate.resolved(using: store.allMaintenance)
        rule.lastDoneDate = candidate.lastDoneDate
        rule.lastDoneOdo = candidate.lastDoneOdo
        odoText = candidate.lastDoneOdo.map { String($0) } ?? ""
        hasDate = candidate.lastDoneDate != nil
        date = candidate.lastDoneDate ?? .now
    }

    private func save() {
        let km = Double(kmText)
        let months = Int(monthsText)
        let odo = Double(odoText)
        guard !rule.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              (kmText.isEmpty || (km.map { $0.isFinite && $0 > 0 && $0 <= 1_000_000 } ?? false)),
              (monthsText.isEmpty || (months.map { $0 > 0 && $0 <= 600 } ?? false)),
              km != nil || months != nil,
              odoText.isEmpty || (odo.map { $0.isFinite && $0 >= 0 && $0 <= 10_000_000 } ?? false) else {
            errorText = "Enter a name, a positive interval in km or months, and a valid last-done odometer."
            return
        }
        rule.name = rule.name.trimmingCharacters(in: .whitespacesAndNewlines)
        rule.intervalKm = km
        rule.intervalMonths = months
        rule.lastDoneOdo = odo
        rule.lastDoneDate = hasDate ? date : nil
        do { try VehicleCareStore.shared.save(rule); dismiss() }
        catch { errorText = error.localizedDescription }
    }
}

struct VehicleDocumentEditor: View {
    @Environment(\.dismiss) private var dismiss
    @State var document: VehicleDocument
    @State private var costText = ""
    @State private var photoItem: PhotosPickerItem?
    @State private var loadingPhoto = false
    @State private var errorText: String?
    @State private var confirmDelete = false

    var body: some View {
        Form {
            Section("Document") {
                TextField("Name", text: $document.name)
                Menu("Choose a document") {
                    ForEach(VehicleDocument.names, id: \.self) { name in
                        Button(name) { document.name = name }
                    }
                }
                DatePicker("Expiry date", selection: $document.expiryDate, displayedComponents: .date)
                TextField("Notes", text: $document.notes, axis: .vertical)
            }
            Section {
                TextField("Cost (₹, optional)", text: $costText).keyboardType(.decimalPad)
                DatePicker("Paid on", selection: $document.paidDate, displayedComponents: .date)
            } footer: {
                Text("Enter a cost only if it is not already recorded in your service log.")
            }
            Section("Photo") {
                if let data = document.photo, let image = UIImage(data: data) {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 250)
                    Button("Remove photo", role: .destructive) { document.photo = nil; photoItem = nil }
                }
                PhotosPicker("Choose photo", selection: $photoItem, matching: .images)
                if loadingPhoto { ProgressView("Loading photo") }
            }
            Text("Alerts arrive 30, 7 and 1 day before expiry, and on the expiry date.")
                .font(.caption).foregroundStyle(.secondary)
            if let errorText { Text(errorText).foregroundStyle(.red) }
            if VehicleCareStore.shared.documents.contains(where: { $0.id == document.id }) {
                Button("Delete document", role: .destructive) { confirmDelete = true }
            }
        }
        .navigationTitle("Document")
        .keyboardDoneButton()
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Save", action: save).disabled(loadingPhoto) }
        }
        .onAppear { costText = document.costInr.map { String($0) } ?? "" }
        .task(id: photoItem) {
            guard let photoItem else { return }
            loadingPhoto = true
            defer { loadingPhoto = false }
            do {
                guard let data = try await photoItem.loadTransferable(type: Data.self),
                      let image = UIImage(data: data) else { throw CocoaError(.fileReadCorruptFile) }
                guard !Task.isCancelled else { return }
                let scale = min(1, 1600 / max(image.size.width, image.size.height))
                let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
                let format = UIGraphicsImageRendererFormat()
                format.scale = 1
                document.photo = UIGraphicsImageRenderer(size: size, format: format).image { _ in
                    image.draw(in: CGRect(origin: .zero, size: size))
                }.jpegData(compressionQuality: 0.8)
            } catch { errorText = "Could not load photo: \(error.localizedDescription)" }
        }
        .alert("Delete this document?", isPresented: $confirmDelete) {
            Button("Delete", role: .destructive) {
                do { try VehicleCareStore.shared.deleteDocument(document.id); dismiss() }
                catch { errorText = error.localizedDescription }
            }
            Button("Cancel", role: .cancel) {}
        }
    }

    private func save() {
        let cost = Double(costText)
        guard !document.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              costText.isEmpty || (cost.map { $0.isFinite && $0 >= 0 } ?? false) else {
            errorText = "Enter a document name and a valid non-negative cost."
            return
        }
        document.name = document.name.trimmingCharacters(in: .whitespacesAndNewlines)
        document.costInr = cost
        do { try VehicleCareStore.shared.save(document); dismiss() }
        catch { errorText = error.localizedDescription }
    }
}
