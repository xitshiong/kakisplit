import Foundation
import Observation

enum Screen: Equatable {
    case landing, host, hostReturn(code: String), guestCode, guest(TableSession), profile, notFound(code: String)
}

@MainActor @Observable
final class AppModel {
    static let currencies = ["MYR", "SGD", "AUD"]

    let backend: any Backend
    let isUITesting: Bool
    let defaults: UserDefaults
    let webBaseURL: URL
    var screen: Screen = .landing
    var currency: String { didSet { defaults.set(currency, forKey: "ks_currency") } }
    var savedTables: [SavedTable] = []
    var user: AppUser?
    var profile: Profile?
    var authError = ""
    var joining = false

    init(backend: any Backend, isUITesting: Bool, defaults: UserDefaults, webBaseURL: URL) {
        self.backend = backend
        self.isUITesting = isUITesting
        self.defaults = defaults
        self.webBaseURL = webBaseURL
        currency = defaults.string(forKey: "ks_currency").flatMap { Self.currencies.contains($0) ? $0 : nil } ?? "MYR"
        savedTables = (defaults.data(forKey: "ks_tables")).flatMap { try? JSONDecoder().decode([SavedTable].self, from: $0) } ?? []
    }

    static func live(arguments: [String] = ProcessInfo.processInfo.arguments) -> AppModel {
        let base = (Bundle.main.object(forInfoDictionaryKey: "KSWebBaseURL") as? String).flatMap(URL.init(string:))
            ?? URL(string: "https://kakisplit.vercel.app")!
        if arguments.contains("-ui-testing") {
            let defaults = UserDefaults(suiteName: "kakisplit.uitests")!
            defaults.removePersistentDomain(forName: "kakisplit.uitests")
            return AppModel(backend: MockBackend(), isUITesting: true, defaults: defaults, webBaseURL: base)
        }
        let backend: any Backend = SupabaseBackend.fromInfoPlist() ?? UnconfiguredBackend()
        return AppModel(backend: backend, isUITesting: false, defaults: .standard, webBaseURL: base)
    }

    func start() async {
        if let user = await backend.currentUser() {
            self.user = user
            profile = await backend.loadProfile(for: user)
        }
        let args = ProcessInfo.processInfo.arguments
        if let index = args.firstIndex(of: "-open-url"), index + 1 < args.count, let url = URL(string: args[index + 1]) { open(url) }
    }

    // MARK: Links

    func guestLink(code: String) -> URL { URL(string: "\(webBaseURL.absoluteString)/app/?table=\(code)")! }

    /// Accepts the web guest link (`https://…/app/?table=1234`, also via Universal Links) and `kakisplit://table/1234`.
    nonisolated static func tableCode(from url: URL) -> String? {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let candidate = components?.queryItems?.first(where: { $0.name == "table" })?.value
            ?? (url.scheme == "kakisplit" && url.host == "table" ? url.pathComponents.dropFirst().first : nil)
        guard let candidate, candidate.wholeMatch(of: /\d{4}/) != nil else { return nil }
        return candidate
    }

    func open(_ url: URL) {
        guard let code = Self.tableCode(from: url) else { return }
        Task { await join(code: code) }
    }

    func join(code: String) async {
        joining = true
        defer { joining = false }
        do {
            if let session = try await backend.loadTable(code: code) { screen = .guest(session) } else { screen = .notFound(code: code) }
        } catch {
            screen = .notFound(code: code)
        }
    }

    // MARK: Saved tables

    func remember(code: String, name: String, date: String) {
        savedTables.removeAll { $0.code == code }
        savedTables.insert(SavedTable(code: code, name: name, date: date), at: 0)
        persistTables()
        defaults.set(code, forKey: "ks_current_code")
    }

    func forget(code: String) {
        savedTables.removeAll { $0.code == code }
        persistTables()
        if defaults.string(forKey: "ks_current_code") == code { defaults.removeObject(forKey: "ks_current_code") }
    }

    private func persistTables() { defaults.set(try? JSONEncoder().encode(savedTables), forKey: "ks_tables") }

    // MARK: Auth

    func signIn(provider: IdTokenProvider, idToken: String, accessToken: String?, nonce: String?, fullName: String? = nil) async {
        authError = ""
        do {
            var signedIn = try await backend.signIn(provider: provider, idToken: idToken, accessToken: accessToken, nonce: nonce)
            if let fullName, !fullName.isEmpty, signedIn.name == nil || signedIn.name == signedIn.email?.components(separatedBy: "@").first {
                signedIn.name = fullName
            }
            user = signedIn
            profile = await backend.loadProfile(for: signedIn)
            Haptics.play(.success)
        } catch {
            authError = error.localizedDescription
            Haptics.play(.error)
        }
    }

    func signOut() async {
        await backend.signOut()
        user = nil
        profile = nil
        screen = .landing
    }

    func saveDefaultQR(_ image: String) async throws {
        guard let user else { return }
        try await backend.saveProfileQR(userId: user.id, image: image)
        profile?.qrURL = image
    }
}
