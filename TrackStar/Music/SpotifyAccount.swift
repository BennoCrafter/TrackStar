import AuthenticationServices
import CryptoKit
import Foundation
import Security
import SwiftUI

/// The connected Spotify account: authorization code flow with PKCE, no client secret.
/// The refresh token lives in the keychain; the access token only in memory.
@MainActor @Observable
final class SpotifyAccount {
    static let shared = SpotifyAccount()

    /// From the Spotify developer dashboard. Its redirect URIs must include `redirectURI`.
    nonisolated static let clientID = ""
    static let redirectURI = "trackstar://spotify-callback"
    /// Opens the Spotify app, which then shows up as a device to play on.
    static let appURL = URL(string: "spotify:")!
    private static let scopes = "user-read-playback-state user-modify-playback-state"

    private(set) var isConnected: Bool

    @ObservationIgnored private var accessToken: String?
    @ObservationIgnored private var expiresAt: Date = .distantPast
    /// Shared by concurrent callers: two refreshes with the same token could revoke each other.
    @ObservationIgnored private var refresh: Task<Void, Error>?

    private init() {
        isConnected = Keychain.read(Self.refreshTokenKey) != nil
    }

    nonisolated static var isConfigured: Bool {
        !clientID.isEmpty
    }

    // MARK: - Connect

    /// Opens Spotify's login in a browser sheet. Needs a view's `webAuthenticationSession`.
    func connect(using session: WebAuthenticationSession) async throws {
        guard Self.isConfigured else { throw MusicError.failed("No Spotify client ID") }
        let verifier = Self.randomString(length: 64)
        let state = Self.randomString(length: 16)
        var components = URLComponents(string: "https://accounts.spotify.com/authorize")!
        components.queryItems = [
            URLQueryItem(name: "client_id", value: Self.clientID),
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "redirect_uri", value: Self.redirectURI),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "code_challenge", value: Self.challenge(for: verifier)),
            URLQueryItem(name: "scope", value: Self.scopes),
            URLQueryItem(name: "state", value: state),
        ]
        let callback = try await session.authenticate(
            using: components.url!,
            callbackURLScheme: "trackstar",
            preferredBrowserSession: .shared
        )
        let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems ?? []
        guard items.first(where: { $0.name == "state" })?.value == state,
              let code = items.first(where: { $0.name == "code" })?.value
        else {
            throw MusicError.failed(items.first { $0.name == "error" }?.value ?? "No authorization code")
        }
        try await requestToken([
            "grant_type": "authorization_code",
            "code": code,
            "redirect_uri": Self.redirectURI,
            "client_id": Self.clientID,
            "code_verifier": verifier,
        ])
    }

    func disconnect() {
        Keychain.delete(Self.refreshTokenKey)
        accessToken = nil
        expiresAt = .distantPast
        isConnected = false
    }

    // MARK: - Tokens

    /// A valid access token, refreshed when it's about to expire.
    func validAccessToken() async throws -> String {
        if let accessToken, expiresAt.timeIntervalSinceNow > 60 {
            return accessToken
        }
        guard let refreshToken = Keychain.read(Self.refreshTokenKey) else { throw MusicError.notAuthorized }
        let refresh = refresh ?? Task {
            defer { self.refresh = nil }
            try await requestToken([
                "grant_type": "refresh_token",
                "refresh_token": refreshToken,
                "client_id": Self.clientID,
            ])
        }
        self.refresh = refresh
        try await refresh.value
        guard let accessToken else { throw MusicError.notAuthorized }
        return accessToken
    }

    /// After a 401 the token is dead even if it hasn't expired; the next request refreshes it.
    func invalidateAccessToken() {
        accessToken = nil
        expiresAt = .distantPast
    }

    private struct TokenResponse: Decodable {
        let access_token: String
        let expires_in: TimeInterval
        let refresh_token: String?
    }

    private func requestToken(_ form: [String: String]) async throws {
        var request = URLRequest(url: URL(string: "https://accounts.spotify.com/api/token")!)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var body = URLComponents()
        body.queryItems = form.map { URLQueryItem(name: $0.key, value: $0.value) }
        request.httpBody = body.percentEncodedQuery?.data(using: .utf8)

        let (data, response): (Data, URLResponse)
        do {
            (data, response) = try await URLSession.shared.data(for: request)
        } catch {
            throw MusicError.failed(error.localizedDescription)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            // A revoked or expired refresh token: the user has to connect again. A server hiccup isn't one.
            if form["grant_type"] == "refresh_token", status == 400 {
                disconnect()
                throw MusicError.notAuthorized
            }
            throw MusicError.failed(String(decoding: data, as: UTF8.self))
        }
        let token = try JSONDecoder().decode(TokenResponse.self, from: data)
        accessToken = token.access_token
        expiresAt = Date.now.addingTimeInterval(token.expires_in)
        // A refresh may or may not rotate the refresh token.
        if let refreshToken = token.refresh_token {
            Keychain.save(refreshToken, for: Self.refreshTokenKey)
        }
        isConnected = true
    }

    // MARK: - PKCE

    private static let refreshTokenKey = "spotify.refreshToken"

    private static func randomString(length: Int) -> String {
        let characters = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789")
        return String((0 ..< length).map { _ in characters.randomElement()! })
    }

    private static func challenge(for verifier: String) -> String {
        Data(SHA256.hash(data: Data(verifier.utf8)))
            .base64EncodedString()
            .replacingOccurrences(of: "+", with: "-")
            .replacingOccurrences(of: "/", with: "_")
            .replacingOccurrences(of: "=", with: "")
    }
}

/// Generic passwords in the app's keychain.
private enum Keychain {
    static func read(_ key: String) -> String? {
        var query = baseQuery(key)
        query[kSecReturnData as String] = true
        query[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        guard SecItemCopyMatching(query as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data
        else { return nil }
        return String(decoding: data, as: UTF8.self)
    }

    static func save(_ value: String, for key: String) {
        delete(key)
        var query = baseQuery(key)
        query[kSecValueData as String] = Data(value.utf8)
        query[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(query as CFDictionary, nil)
    }

    static func delete(_ key: String) {
        SecItemDelete(baseQuery(key) as CFDictionary)
    }

    private static func baseQuery(_ key: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrAccount as String: key]
    }
}
