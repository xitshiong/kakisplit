import Foundation

enum BackendError: LocalizedError, Equatable {
    case duplicateCode, notConfigured, message(String)
    var errorDescription: String? {
        switch self {
        case .duplicateCode: "That table code is taken."
        case .notConfigured: "KakiSplit isn't connected to its server. Add Config/Secrets.xcconfig."
        case .message(let text): text
        }
    }
}

struct ScanResult: Decodable, Equatable, Sendable {
    var items: [ScannedItem]
    var warnings: [String]

    struct ScannedItem: Decodable, Equatable, Sendable {
        var name: String
        var rawPrice: Double?
        var itemTax: Double?
        var price: Double
    }
}

enum IdTokenProvider: Sendable { case google, apple }

/// Everything the app needs from Supabase. `SupabaseBackend` talks to the real project; `MockBackend` backs UI tests and previews.
protocol Backend: Sendable {
    func createTable(code: String, items: [BillItem], name: String, date: String) async throws
    func updateTableQR(code: String, image: String) async throws
    func loadTable(code: String) async throws -> TableSession?
    func loadState(code: String) async throws -> TableState
    func updateSelection(code: String, name: String, picked: Set<String>) async
    func savePayment(code: String, itemId: String, name: String, splitCount: Int, expectedCents: Int64?, price: String) async -> PaymentResult
    func concludeTable(code: String) async throws
    func scanReceipt(image: String) async throws -> ScanResult

    func currentUser() async -> AppUser?
    func signIn(provider: IdTokenProvider, idToken: String, accessToken: String?, nonce: String?) async throws -> AppUser
    func signOut() async
    func loadProfile(for user: AppUser) async -> Profile?
    func saveProfileQR(userId: String, image: String) async throws
}

extension Backend {
    /// Shared CAS loop from paidWrite.mjs: read `paid`, apply, write only if nobody else changed it meanwhile.
    func savePaymentWithRetry(read: () async throws -> JSONValue?, write: (_ new: JSONValue, _ snapshot: JSONValue?) async throws -> Bool,
                              itemId: String, name: String, splitCount: Int, expectedCents: Int64?, price: String) async -> PaymentResult {
        for _ in 0..<5 {
            do {
                let snapshot = try await read()
                switch PaymentLogic.apply(snapshot: snapshot, itemId: itemId, name: name, splitCount: splitCount,
                                          expectedCents: expectedCents, price: price) {
                case .done(let result): return result
                case .write(let new): if try await write(new, snapshot) { return .success }
                }
            } catch {
                return .failed
            }
        }
        return .failed
    }
}
