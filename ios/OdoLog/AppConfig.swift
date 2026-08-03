import Foundation

enum AppConfig {
    /// Production PWA entry point. Change to a local dev server URL when testing against `bun dev`.
    static let startURL = URL(string: "https://odolog.online/app")!

    static let allowedHosts: Set<String> = [
        "odolog.online",
        "www.odolog.online",
        "ejkvfravxfaezegnoklb.supabase.co",
        "accounts.google.com",
        "oauth2.googleapis.com",
    ]

    static func isAllowedNavigation(to url: URL) -> Bool {
        guard let host = url.host?.lowercased() else {
            return url.scheme == "about"
        }
        return allowedHosts.contains(where: { host == $0 || host.hasSuffix(".\($0)") })
    }
}
