import SwiftUI
import UIKit

@MainActor
enum DashboardOrientation {
    static var lockedScenes = Set<String>()
}

extension AppDelegate {
    func application(_ application: UIApplication, supportedInterfaceOrientationsFor window: UIWindow?) -> UIInterfaceOrientationMask {
        if let scene = window?.windowScene,
           DashboardOrientation.lockedScenes.contains(scene.session.persistentIdentifier) {
            return .landscape
        }
        return window?.traitCollection.userInterfaceIdiom == .pad ? .all : .portrait
    }
}

/// Uses the view's own scene, rather than a process-wide "first window".
struct DashboardScreen: UIViewControllerRepresentable {
    let keepAwake: Bool
    let active: Bool
    let onOrientationError: (String) -> Void

    func makeUIViewController(context: Context) -> Controller { Controller() }
    func updateUIViewController(_ controller: Controller, context: Context) {
        controller.onOrientationError = onOrientationError
        controller.keepAwake = keepAwake && active
        controller.updateAwake()
    }
    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.release()
    }

    final class Controller: UIViewController {
        var keepAwake = false
        var onOrientationError: ((String) -> Void)?
        private weak var lockedScene: UIWindowScene?
        private var originalOrientation: UIInterfaceOrientationMask = .portrait
        private var ownsAwake = false
        private static var awakeOwners = Set<ObjectIdentifier>()
        private static var previousIdleValue = false

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            guard lockedScene == nil, let scene = view.window?.windowScene else { return }
            lockedScene = scene
            switch scene.effectiveGeometry.interfaceOrientation {
            case .landscapeLeft: originalOrientation = .landscapeLeft
            case .landscapeRight: originalOrientation = .landscapeRight
            case .portraitUpsideDown: originalOrientation = .portraitUpsideDown
            default: originalOrientation = .portrait
            }
            DashboardOrientation.lockedScenes.insert(scene.session.persistentIdentifier)
            updateControllers(scene)
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscape)) { [weak self] error in
                self?.onOrientationError?(error.localizedDescription)
            }
            updateAwake()
        }

        func updateAwake() {
            let id = ObjectIdentifier(self)
            if keepAwake && !ownsAwake {
                if Self.awakeOwners.isEmpty { Self.previousIdleValue = UIApplication.shared.isIdleTimerDisabled }
                Self.awakeOwners.insert(id)
                UIApplication.shared.isIdleTimerDisabled = true
                ownsAwake = true
            } else if !keepAwake && ownsAwake {
                Self.awakeOwners.remove(id)
                ownsAwake = false
                if Self.awakeOwners.isEmpty { UIApplication.shared.isIdleTimerDisabled = Self.previousIdleValue }
            }
        }

        func release() {
            keepAwake = false
            updateAwake()
            guard let scene = lockedScene else { return }
            DashboardOrientation.lockedScenes.remove(scene.session.persistentIdentifier)
            updateControllers(scene)
            let restored: UIInterfaceOrientationMask = traitCollection.userInterfaceIdiom == .pad ? originalOrientation : .portrait
            scene.requestGeometryUpdate(.iOS(interfaceOrientations: restored))
            lockedScene = nil
        }

        private func updateControllers(_ scene: UIWindowScene) {
            for window in scene.windows {
                var controller = window.rootViewController
                while let current = controller {
                    current.setNeedsUpdateOfSupportedInterfaceOrientations()
                    controller = current.presentedViewController
                }
            }
            parent?.setNeedsUpdateOfSupportedInterfaceOrientations()
        }
    }
}
