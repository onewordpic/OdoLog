import PhotosUI
import SwiftUI
import UIKit
import Vision

/// Reads the odometer off a photo of the dash, on this iPhone with Apple's text recognition.
/// Nothing leaves the phone.
enum DashPhotoReader {
    struct Reading: Equatable {
        var odometer: Double?
        /// Tank fraction, when the dash prints it as a percentage (some digital clusters do).
        var fuelLevel: Double?
    }

    static func read(_ image: UIImage, lastOdo: Double?) async -> Reading {
        let lines = await recognizedLines(image)
        return parse(lines, lastOdo: lastOdo)
    }

    /// Picks the odometer from recognised text. Clock times, decimals (trip meters, voltages)
    /// and short numbers are ignored. With a previous reading, the closest number at or above
    /// it (within 30,000 km) wins; otherwise the longest whole number.
    static func parse(_ lines: [String], lastOdo: Double?) -> Reading {
        var candidates: [Double] = []
        var fuel: Double?
        for line in lines {
            let upper = line.uppercased()
            // "FUEL 45%" style readouts.
            if fuel == nil, upper.contains("%"), upper.contains("FUEL") {
                let digits = upper.components(separatedBy: CharacterSet.decimalDigits.inverted).compactMap(Double.init).first
                if let d = digits, d <= 100 { fuel = d / 100 }
            }
            let tokens = line.split(whereSeparator: { $0 == " " || $0 == "\t" })
            for raw in tokens {
                var token = String(raw)
                if token.contains(":") || token.contains("%") { continue }
                // Thousands separators: "137,207" or "137.207" with exactly three digits after.
                if token.range(of: #"^\d{1,3}([.,]\d{3})+$"#, options: .regularExpression) != nil {
                    token.removeAll { $0 == "," || $0 == "." }
                }
                // Common OCR slips on seven-segment digits, only inside mostly-numeric tokens.
                if token.filter(\.isNumber).count >= 3 {
                    token = token.replacingOccurrences(of: "km", with: "", options: .caseInsensitive)
                    token = String(token.map { c -> Character in
                        switch c { case "O", "o", "D": "0"; case "I", "l": "1"; case "S": "5"; case "B": "8"; default: c }
                    })
                }
                token = token.trimmingCharacters(in: CharacterSet.decimalDigits.inverted)
                guard token.count >= 3, token.count <= 7, token.allSatisfy(\.isNumber), let n = Double(token) else { continue }
                candidates.append(n)
            }
        }
        let odo: Double?
        if let lastOdo, lastOdo > 0 {
            odo = candidates.filter { $0 >= lastOdo && $0 <= lastOdo + 30_000 }.min()
        } else {
            odo = candidates.filter { $0 >= 1000 }.max()
        }
        return Reading(odometer: odo, fuelLevel: fuel)
    }

    private static func recognizedLines(_ image: UIImage) async -> [String] {
        guard let cg = image.cgImage else { return [] }
        let orientation = CGImagePropertyOrientation(image.imageOrientation)
        return await withCheckedContinuation { continuation in
            let request = VNRecognizeTextRequest { request, _ in
                let observations = request.results as? [VNRecognizedTextObservation] ?? []
                // Keep a couple of alternatives per line; the first guess on LCD digits is often off.
                continuation.resume(returning: observations.flatMap { $0.topCandidates(2).map(\.string) })
            }
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = false
            DispatchQueue.global(qos: .userInitiated).async {
                do {
                    try VNImageRequestHandler(cgImage: cg, orientation: orientation).perform([request])
                } catch {
                    continuation.resume(returning: [])
                }
            }
        }
    }
}

private extension CGImagePropertyOrientation {
    init(_ o: UIImage.Orientation) {
        switch o {
        case .up: self = .up
        case .down: self = .down
        case .left: self = .left
        case .right: self = .right
        case .upMirrored: self = .upMirrored
        case .downMirrored: self = .downMirrored
        case .leftMirrored: self = .leftMirrored
        case .rightMirrored: self = .rightMirrored
        @unknown default: self = .up
        }
    }
}

/// "Read from dash photo": take or pick a photo and fill in what it shows.
struct DashPhotoButton: View {
    @Environment(OdoLogStore.self) private var store
    let vehicle: Vehicle
    let onRead: (DashPhotoReader.Reading) -> Void

    @State private var showCamera = false
    @State private var pickerItem: PhotosPickerItem?
    @State private var busy = false
    @State private var message: String?

    var body: some View {
        // A PhotosPicker row plus a camera icon. Presenting pickers from a Menu or dialog
        // inside a Form row doesn't work reliably.
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                PhotosPicker(selection: $pickerItem, matching: .images) {
                    Label("Read from dash photo", systemImage: "camera.viewfinder")
                }
                Spacer()
                if busy {
                    ProgressView()
                } else if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { showCamera = true } label: {
                        Image(systemName: "camera.fill").padding(.leading, 12)
                    }
                    .accessibilityLabel("Take a photo of the dash")
                }
            }
            .buttonStyle(.borderless)
            .disabled(busy)
            if let message {
                Text(message).font(.caption).foregroundStyle(.secondary)
            }
        }
        .onChange(of: pickerItem) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data) {
                    await read(image)
                }
                pickerItem = nil
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { image in
                showCamera = false
                if let image { Task { await read(image) } }
            }
            .ignoresSafeArea()
        }
    }

    private func read(_ image: UIImage) async {
        busy = true
        defer { busy = false }
        let reading = await DashPhotoReader.read(image, lastOdo: store.lastOdo(for: vehicle.id))
        if let odo = reading.odometer {
            message = "Read \(Format.km(odo)). Check it matches your dash."
            UINotificationFeedbackGenerator().notificationOccurred(.success)
        } else {
            message = "Couldn't find the odometer. Try closer, with the reading in focus."
            UINotificationFeedbackGenerator().notificationOccurred(.warning)
        }
        onRead(reading)
    }
}

/// Plain camera capture.
struct CameraPicker: UIViewControllerRepresentable {
    let onFinish: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(onFinish: onFinish) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let onFinish: (UIImage?) -> Void
        init(onFinish: @escaping (UIImage?) -> Void) { self.onFinish = onFinish }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            onFinish(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { onFinish(nil) }
    }
}
