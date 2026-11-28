import Foundation

/// In-memory backend used when the app is launched with `-ui-testing`, so UI tests run without network or accounts.
actor MockBackend: Backend {
    struct Row { var session: TableSession; var paidJSON: JSONValue; var selectionsJSON: JSONValue; var concluded = false }
    private var rows: [String: Row] = [:]
    private var user: AppUser?
    private var profiles: [String: Profile] = [:]
    var scanDelay: UInt64 = 300_000_000

    init(seed: Bool = true) {
        guard seed else { return }
        let items = [
            BillItem(id: "1", name: "Nasi Lemak", price: "12.50", numericId: true),
            BillItem(id: "2", name: "Teh Tarik", price: "4.20", numericId: true),
            BillItem(id: "3", name: "Roti Canai Platter", price: "18.00", numericId: true),
        ]
        rows["4821"] = Row(session: TableSession(code: "4821", items: items, qrImage: Self.sampleQR, paid: [:], selections: [:],
                                                 tableName: "Mamak Night", tableDate: TableDates.localDate()),
                           paidJSON: .object([:]), selectionsJSON: .object([:]))
    }

    static let sampleQR = "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg=="

    func createTable(code: String, items: [BillItem], name: String, date: String) async throws {
        if rows[code] != nil { throw BackendError.duplicateCode }
        rows[code] = Row(session: TableSession(code: code, items: items, qrImage: nil, paid: [:], selections: [:], tableName: name, tableDate: date),
                         paidJSON: .object([:]), selectionsJSON: .object([:]))
    }

    func updateTableQR(code: String, image: String) async throws { rows[code]?.session.qrImage = image }

    func loadTable(code: String) async throws -> TableSession? {
        guard let row = rows[code], !row.concluded else { return nil }
        var session = row.session
        session.paid = paidMap(from: row.paidJSON)
        session.selections = selections(from: row.selectionsJSON)
        return session
    }

    func loadState(code: String) async throws -> TableState {
        guard let row = rows[code] else { return TableState() }
        return TableState(paid: paidMap(from: row.paidJSON), selections: selections(from: row.selectionsJSON))
    }

    func updateSelection(code: String, name: String, picked: Set<String>) async {
        guard let row = rows[code] else { return }
        rows[code]?.selectionsJSON = PaymentLogic.selections(row.selectionsJSON, name: name, picked: picked)
    }

    func savePayment(code: String, itemId: String, name: String, splitCount: Int, expectedCents: Int64?, price: String) async -> PaymentResult {
        guard let row = rows[code] else { return .failed }
        switch PaymentLogic.apply(snapshot: row.paidJSON, itemId: itemId, name: name, splitCount: splitCount, expectedCents: expectedCents, price: price) {
        case .done(let result): return result
        case .write(let new): rows[code]?.paidJSON = new; return .success
        }
    }

    /// Lets UI tests simulate another guest paying from a different phone.
    func simulatePayment(code: String, itemId: String, name: String) async {
        guard let price = rows[code]?.session.items.first(where: { $0.id == itemId })?.price else { return }
        _ = await savePayment(code: code, itemId: itemId, name: name, splitCount: 1, expectedCents: nil, price: price)
    }

    func concludeTable(code: String) async throws { rows[code]?.concluded = true }

    func scanReceipt(image: String) async throws -> ScanResult {
        try await Task.sleep(nanoseconds: scanDelay)
        return ScanResult(items: [
            .init(name: "Char Kway Teow", rawPrice: 14.0, itemTax: 0, price: 14.0),
            .init(name: "Iced Milo", rawPrice: 5.5, itemTax: 0, price: 5.5),
        ], warnings: [])
    }

    func currentUser() async -> AppUser? { user }

    func signIn(provider: IdTokenProvider, idToken: String, accessToken: String?, nonce: String?) async throws -> AppUser {
        let signedIn = AppUser(id: "mock-user", email: "host@example.com", name: provider == .apple ? "Apple Host" : "Google Host")
        user = signedIn
        return signedIn
    }

    func signOut() async { user = nil }

    func loadProfile(for user: AppUser) async -> Profile? {
        if profiles[user.id] == nil { profiles[user.id] = Profile(id: user.id, fullName: user.name) }
        return profiles[user.id]
    }

    func saveProfileQR(userId: String, image: String) async throws { profiles[userId]?.qrURL = image }
}
