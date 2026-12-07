import SwiftUI
import SceneKit
import UniformTypeIdentifiers
import Vision
import CoreImage

/// Per-vehicle photo and 3D model, stored on this device (not synced).
enum VehicleMedia {
    static let modelTypes: [UTType] = [.usdz, .sceneKitScene, UTType(filenameExtension: "obj") ?? .data, UTType(filenameExtension: "dae") ?? .data]

    private static var dir: URL {
        let d = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appending(path: "VehicleMedia")
        try? FileManager.default.createDirectory(at: d, withIntermediateDirectories: true)
        return d
    }

    static func photoURL(_ id: String) -> URL { dir.appending(path: "\(id).jpg") }
    /// Background-removed version of the photo, when the cut-out worked.
    static func cutoutURL(_ id: String) -> URL { dir.appending(path: "\(id)-cutout.png") }

    /// Studio cut-outs that ship with the app, matched by vehicle name or make.
    static let bundled: [(keyword: String, asset: String)] = [
        ("i20", "CarI20"),
    ]

    static func bundledAsset(for vehicle: Vehicle) -> String? {
        let text = "\(vehicle.name) \(vehicle.make ?? "")".lowercased()
        return bundled.first { text.contains($0.keyword) }?.asset
    }

    static func modelURL(_ id: String) -> URL? {
        let files = (try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)) ?? []
        return files.first { $0.lastPathComponent.hasPrefix("\(id)-model.") }
    }

    static func photo(_ id: String) -> UIImage? { UIImage(contentsOfFile: photoURL(id).path) }
    static func cutout(_ id: String) -> UIImage? { UIImage(contentsOfFile: cutoutURL(id).path) }

    /// Saves the photo and, when Vision can find the vehicle, a transparent cut-out of it.
    static func savePhoto(_ data: Data, for id: String) async throws {
        guard let img = UIImage(data: data), let jpg = img.jpegData(compressionQuality: 0.85) else { return }
        try jpg.write(to: photoURL(id), options: .atomic)
        try? FileManager.default.removeItem(at: cutoutURL(id))
        let cut = await Task.detached(priority: .userInitiated) { removeBackground(img) }.value
        if let png = cut?.pngData() { try png.write(to: cutoutURL(id), options: .atomic) }
    }

    static func removePhoto(_ id: String) {
        try? FileManager.default.removeItem(at: photoURL(id))
        try? FileManager.default.removeItem(at: cutoutURL(id))
    }

    /// Lifts the main subject out of the photo (same tech as Photos' "Lift subject").
    nonisolated static func removeBackground(_ image: UIImage) -> UIImage? {
        // Redraw so orientation is baked in.
        let upright = UIGraphicsImageRenderer(size: image.size).image { _ in image.draw(at: .zero) }
        guard let cg = upright.cgImage else { return nil }
        let handler = VNImageRequestHandler(cgImage: cg)
        let request = VNGenerateForegroundInstanceMaskRequest()
        guard (try? handler.perform([request])) != nil,
              let result = request.results?.first,
              let buffer = try? result.generateMaskedImage(ofInstances: result.allInstances, from: handler, croppedToInstancesExtent: true)
        else { return nil }
        let ci = CIImage(cvPixelBuffer: buffer)
        guard let out = CIContext().createCGImage(ci, from: ci.extent) else { return nil }
        return UIImage(cgImage: out)
    }

    static func importModel(from source: URL, for id: String) throws {
        let scoped = source.startAccessingSecurityScopedResource()
        defer { if scoped { source.stopAccessingSecurityScopedResource() } }
        removeModel(id)
        let dest = dir.appending(path: "\(id)-model.\(source.pathExtension.lowercased())")
        try FileManager.default.copyItem(at: source, to: dest)
        guard (try? SCNScene(url: dest)) != nil else {
            try? FileManager.default.removeItem(at: dest)
            throw OBDError(message: "Couldn't open that model. Use a .usdz file (convert .glb/.fbx with Apple's Reality Converter).")
        }
    }

    static func removeModel(_ id: String) {
        if let url = modelURL(id) { try? FileManager.default.removeItem(at: url) }
    }
}

/// Turntable view of a 3D car model: rotates slowly, drag to spin.
struct Car3DView: UIViewRepresentable {
    let url: URL

    func makeUIView(context: Context) -> SCNView {
        let view = SCNView()
        view.backgroundColor = .clear
        view.antialiasingMode = .multisampling4X
        view.allowsCameraControl = true
        view.defaultCameraController.interactionMode = .orbitTurntable
        view.defaultCameraController.maximumVerticalAngle = 25
        view.defaultCameraController.minimumVerticalAngle = -2
        view.autoenablesDefaultLighting = false
        view.scene = Self.makeScene(url)
        view.isPlaying = true
        return view
    }

    func updateUIView(_ view: SCNView, context: Context) {}

    static func makeScene(_ url: URL) -> SCNScene {
        let scene = SCNScene()
        let car = SCNNode()
        if let loaded = try? SCNScene(url: url) {
            for child in loaded.rootNode.childNodes { car.addChildNode(child) }
        }
        // Normalise: centre on the ground and fit to ~4 units long.
        let (minB, maxB) = car.boundingBox
        let size = SCNVector3(maxB.x - minB.x, maxB.y - minB.y, maxB.z - minB.z)
        let longest = max(size.x, size.y, size.z)
        let scale = longest > 0 ? 4 / longest : 1
        car.scale = SCNVector3(scale, scale, scale)
        car.pivot = SCNMatrix4MakeTranslation((minB.x + maxB.x) / 2, minB.y, (minB.z + maxB.z) / 2)
        let turntable = SCNNode()
        turntable.addChildNode(car)
        turntable.runAction(.repeatForever(.rotateBy(x: 0, y: .pi * 2, z: 0, duration: 24)))
        scene.rootNode.addChildNode(turntable)

        // Soft studio lighting.
        let ambient = SCNNode()
        ambient.light = SCNLight()
        ambient.light?.type = .ambient
        ambient.light?.intensity = 500
        scene.rootNode.addChildNode(ambient)
        let key = SCNNode()
        key.light = SCNLight()
        key.light?.type = .directional
        key.light?.intensity = 1100
        key.light?.castsShadow = true
        key.light?.shadowMode = .deferred
        key.light?.shadowColor = UIColor.black.withAlphaComponent(0.6)
        key.eulerAngles = SCNVector3(-Float.pi / 3, Float.pi / 5, 0)
        scene.rootNode.addChildNode(key)
        let rim = SCNNode()
        rim.light = SCNLight()
        rim.light?.type = .directional
        rim.light?.intensity = 500
        rim.light?.color = UIColor(Theme.lime)
        rim.eulerAngles = SCNVector3(-Float.pi / 8, Float.pi, 0)
        scene.rootNode.addChildNode(rim)

        // Invisible floor that only catches the shadow.
        let floor = SCNFloor()
        floor.reflectivity = 0
        floor.firstMaterial?.colorBufferWriteMask = []
        floor.firstMaterial?.lightingModel = .shadowOnly
        scene.rootNode.addChildNode(SCNNode(geometry: floor))

        let camera = SCNNode()
        camera.camera = SCNCamera()
        camera.camera?.fieldOfView = 32
        camera.position = SCNVector3(0, 1.7, 7.2)
        camera.look(at: SCNVector3(0, 0.55, 0))
        scene.rootNode.addChildNode(camera)
        return scene
    }
}
