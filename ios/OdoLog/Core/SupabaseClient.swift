import Foundation
import Security

struct AuthSession: Codable, Sendable {
    var accessToken: String
    var refreshToken: String
    var expiresAt: Date
    var userId: String
    var email: String?
}

struct SupabaseError: LocalizedError {
    let message: String
    var errorDescription: String? { message }
}

/// A small REST client for Supabase Auth (GoTrue) and PostgREST, so the app
/// needs no third-party packages.
actor SupabaseClient {
    static let shared = SupabaseClient()

    private(set) var session: AuthSession?
    private let urlSession = URLSession(configuration: .default)
    private let keychainKey = "odolog.supabase.session"

    init() {
        session = Keychain.load(AuthSession.self, key: keychainKey)
    }

    var currentSession: AuthSession? { session }

    // MARK: Auth

    func signIn(email: String, password: String) async throws -> AuthSession {
        let body = ["email": email, "password": password]
        let data = try await authRequest(path: "token?grant_type=password", body: body)
        return try storeSession(from: data)
    }

    /// Returns nil when the project requires email confirmation first.
    func signUp(email: String, password: String, name: String) async throws -> AuthSession? {
        let body: [String: Any] = [
            "email": email, "password": password,
            "data": ["display_name": name.isEmpty ? String(email.split(separator: "@").first ?? "") : name],
        ]
        let data = try await authRequest(path: "signup", body: body)
        let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        if json?["access_token"] == nil { return nil }
        return try storeSession(from: data)
    }

    /// Emails a password-reset link. Opening it signs you in on odolog.online, which then
    /// asks for a new password.
    func sendPasswordReset(email: String) async throws {
        _ = try await authRequest(path: "recover", body: ["email": email])
    }

    func signOut() async {
        if let token = session?.accessToken {
            var req = URLRequest(url: SupabaseConfig.url.appending(path: "auth/v1/logout"))
            req.httpMethod = "POST"
            req.setValue(SupabaseConfig.publishableKey, forHTTPHeaderField: "apikey")
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
            _ = try? await urlSession.data(for: req)
        }
        session = nil
        Keychain.delete(key: keychainKey)
    }

    private func refreshIfNeeded() async throws {
        guard let s = session, s.expiresAt.timeIntervalSinceNow < 60 else { return }
        do {
            let data = try await authRequest(path: "token?grant_type=refresh_token", body: ["refresh_token": s.refreshToken])
            _ = try storeSession(from: data)
        } catch {
            session = nil
            Keychain.delete(key: keychainKey)
            throw SupabaseError(message: "Your session expired. Please sign in again.")
        }
    }

    private func authRequest(path: String, body: [String: Any]) async throws -> Data {
        var req = URLRequest(url: URL(string: "\(SupabaseConfig.url.absoluteString)/auth/v1/\(path)")!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.setValue(SupabaseConfig.publishableKey, forHTTPHeaderField: "apikey")
        req.httpBody = try JSONSerialization.data(withJSONObject: body)
        let (data, response) = try await urlSession.data(for: req)
        try Self.check(response, data)
        return data
    }

    private func storeSession(from data: Data) throws -> AuthSession {
        guard let json = try JSONSerialization.jsonObject(with: data) as? [String: Any],
              let access = json["access_token"] as? String,
              let refresh = json["refresh_token"] as? String,
              let user = json["user"] as? [String: Any],
              let userId = user["id"] as? String
        else { throw SupabaseError(message: "Unexpected sign-in response.") }
        let expiresIn = (json["expires_in"] as? Double) ?? 3600
        let s = AuthSession(accessToken: access, refreshToken: refresh,
                            expiresAt: Date().addingTimeInterval(expiresIn),
                            userId: userId, email: user["email"] as? String)
        session = s
        Keychain.save(s, key: keychainKey)
        return s
    }

    // MARK: PostgREST

    func select<T: Decodable>(_ type: T.Type, from table: String, query: String = "select=*") async throws -> [T] {
        let data = try await rest(method: "GET", path: "\(table)?\(query)")
        return try JSONDecoder().decode([T].self, from: data)
    }

    func insert<T: Codable>(_ value: T, into table: String) async throws -> T {
        let data = try await rest(method: "POST", path: table, body: try JSONEncoder().encode(value), prefer: "return=representation")
        guard let row = try JSONDecoder().decode([T].self, from: data).first else {
            throw SupabaseError(message: "Insert returned no row.")
        }
        return row
    }

    /// PATCH a row. `columns` lists fields to null out when the value omits them.
    func update<T: Encodable>(_ value: T, in table: String, id: String, idColumn: String = "id", columns: [String] = []) async throws {
        var body = try JSONEncoder().encode(value)
        if !columns.isEmpty, var obj = try JSONSerialization.jsonObject(with: body) as? [String: Any] {
            for c in columns where obj[c] == nil && !["id", "user_id", "created_at"].contains(c) { obj[c] = NSNull() }
            body = try JSONSerialization.data(withJSONObject: obj)
        }
        _ = try await rest(method: "PATCH", path: "\(table)?\(idColumn)=eq.\(id)", body: body)
    }

    func delete(from table: String, id: String) async throws {
        _ = try await rest(method: "DELETE", path: "\(table)?id=eq.\(id)")
    }

    func deleteAll(from table: String, userId: String) async throws {
        _ = try await rest(method: "DELETE", path: "\(table)?user_id=eq.\(userId)")
    }

    private func rest(method: String, path: String, body: Data? = nil, prefer: String? = nil) async throws -> Data {
        try await refreshIfNeeded()
        guard let token = session?.accessToken else { throw SupabaseError(message: "Not signed in.") }
        var req = URLRequest(url: URL(string: "\(SupabaseConfig.url.absoluteString)/rest/v1/\(path)")!)
        req.httpMethod = method
        req.setValue(SupabaseConfig.publishableKey, forHTTPHeaderField: "apikey")
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let prefer { req.setValue(prefer, forHTTPHeaderField: "Prefer") }
        req.httpBody = body
        let (data, response) = try await urlSession.data(for: req)
        try Self.check(response, data)
        return data
    }

    private static func check(_ response: URLResponse, _ data: Data) throws {
        guard let http = response as? HTTPURLResponse else { return }
        guard (200..<300).contains(http.statusCode) else {
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
            let msg = (json?["msg"] ?? json?["message"] ?? json?["error_description"] ?? json?["error"]) as? String
            throw SupabaseError(message: msg ?? "Request failed (\(http.statusCode)).")
        }
    }
}

// MARK: - Keychain

enum Keychain {
    static func save<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        delete(key: key)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecValueData as String: data,
            kSecAttrAccessible as String: kSecAttrAccessibleAfterFirstUnlock,
        ]
        SecItemAdd(query as CFDictionary, nil)
    }

    static func load<T: Decodable>(_ type: T.Type, key: String) -> T? {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecReturnData as String: true,
            kSecMatchLimit as String: kSecMatchLimitOne,
        ]
        var item: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
              let data = item as? Data else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    static func delete(key: String) {
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key]
        SecItemDelete(query as CFDictionary)
    }
}
