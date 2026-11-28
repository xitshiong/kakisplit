import Foundation
import Supabase

/// Supabase-backed implementation, matching the queries in src/App.jsx and src/utils/supabase.js.
struct SupabaseBackend: Backend {
    let client: SupabaseClient

    static func fromInfoPlist() -> SupabaseBackend? {
        let info = Bundle.main.infoDictionary ?? [:]
        guard let urlString = info["KSSupabaseURL"] as? String, let url = URL(string: urlString), url.host != nil,
              let key = info["KSSupabaseAnonKey"] as? String, !key.isEmpty else { return nil }
        return SupabaseBackend(client: SupabaseClient(supabaseURL: url, supabaseKey: key))
    }

    private struct SessionRow: Codable {
        var code: String
        var items: [BillItem]?
        var qr_image: String?
        var paid: JSONValue?
        var selections: JSONValue?
        var table_name: String?
        var table_date: String?
        var concluded: Bool?
    }
    private struct PaidRow: Codable { var paid: JSONValue? }
    private struct SelectionsRow: Codable { var selections: JSONValue? }
    private struct NewSession: Encodable {
        var code: String; var items: [BillItem]; var qr_image: String?; var paid: JSONValue; var table_name: String; var table_date: String
    }

    func createTable(code: String, items: [BillItem], name: String, date: String) async throws {
        do {
            try await client.from("sessions")
                .insert(NewSession(code: code, items: items, qr_image: nil, paid: .object([:]), table_name: name, table_date: date))
                .execute()
        } catch let error as PostgrestError where error.code == "23505" {
            throw BackendError.duplicateCode
        }
    }

    func updateTableQR(code: String, image: String) async throws {
        try await client.from("sessions").update(["qr_image": image]).eq("code", value: code).execute()
    }

    func loadTable(code: String) async throws -> TableSession? {
        let rows: [SessionRow] = try await client.from("sessions").select().eq("code", value: code).limit(1).execute().value
        guard let row = rows.first, row.concluded != true else { return nil }
        return TableSession(code: row.code, items: row.items ?? [], qrImage: row.qr_image, paid: paidMap(from: row.paid),
                            selections: selections(from: row.selections), tableName: row.table_name ?? "My Table",
                            tableDate: row.table_date ?? "")
    }

    func loadState(code: String) async throws -> TableState {
        let rows: [SessionRow] = try await client.from("sessions").select("code,paid,selections").eq("code", value: code).limit(1).execute().value
        guard let row = rows.first else { return TableState() }
        return TableState(paid: paidMap(from: row.paid), selections: selections(from: row.selections))
    }

    func updateSelection(code: String, name: String, picked: Set<String>) async {
        do {
            let row: SelectionsRow = try await client.from("sessions").select("selections").eq("code", value: code).single().execute().value
            let updated = PaymentLogic.selections(row.selections, name: name, picked: picked)
            try await client.from("sessions").update(["selections": updated]).eq("code", value: code).execute()
        } catch {
            print("Selections sync failed", error)
        }
    }

    func savePayment(code: String, itemId: String, name: String, splitCount: Int, expectedCents: Int64?, price: String) async -> PaymentResult {
        await savePaymentWithRetry(read: {
            let row: PaidRow = try await client.from("sessions").select("paid").eq("code", value: code).single().execute().value
            return row.paid
        }, write: { new, snapshot in
            var update = try client.from("sessions").update(["paid": new]).eq("code", value: code)
            if let snapshot, snapshot != .null { update = update.eq("paid", value: snapshot.jsonString) } else { update = update.is("paid", value: nil) }
            let rows: [PaidRow] = try await update.select("paid").execute().value
            return !rows.isEmpty
        }, itemId: itemId, name: name, splitCount: splitCount, expectedCents: expectedCents, price: price)
    }

    func concludeTable(code: String) async throws {
        try await client.from("sessions").update(["concluded": true]).eq("code", value: code).execute()
    }

    func scanReceipt(image: String) async throws -> ScanResult {
        struct ErrorBody: Decodable { var error: String? }
        do {
            return try await client.functions.invoke("scan-receipt", options: FunctionInvokeOptions(body: ["image": image]))
        } catch FunctionsError.httpError(_, let data) {
            let message = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error
            throw BackendError.message(message ?? "The receipt service couldn't scan this photo. Try again or enter items manually.")
        }
    }

    func currentUser() async -> AppUser? {
        guard let session = try? await client.auth.session else { return nil }
        return Self.appUser(session.user)
    }

    func signIn(provider: IdTokenProvider, idToken: String, accessToken: String?, nonce: String?) async throws -> AppUser {
        let session = try await client.auth.signInWithIdToken(credentials: OpenIDConnectCredentials(
            provider: provider == .google ? .google : .apple, idToken: idToken, accessToken: accessToken, nonce: nonce))
        return Self.appUser(session.user)
    }

    func signOut() async { try? await client.auth.signOut() }

    private static func appUser(_ user: User) -> AppUser {
        let meta = user.userMetadata
        let name = meta["full_name"]?.stringValue ?? meta["name"]?.stringValue ?? user.email?.components(separatedBy: "@").first
        return AppUser(id: user.id.uuidString.lowercased(), email: user.email, name: name,
                       pictureURL: meta["avatar_url"]?.stringValue ?? meta["picture"]?.stringValue)
    }

    /// Same upsert-on-first-login as fetchProfile in App.jsx.
    func loadProfile(for user: AppUser) async -> Profile? {
        let fallbackName = user.name ?? "Host"
        do {
            let rows: [Profile] = try await client.from("profiles").select().eq("id", value: user.id).limit(1).execute().value
            if var profile = rows.first {
                if profile.fullName?.isEmpty ?? true || profile.avatarURL?.isEmpty ?? true {
                    profile.fullName = profile.fullName?.isEmpty == false ? profile.fullName : fallbackName
                    profile.avatarURL = profile.avatarURL?.isEmpty == false ? profile.avatarURL : (user.pictureURL ?? "")
                    try await client.from("profiles").update(["full_name": profile.fullName, "avatar_url": profile.avatarURL])
                        .eq("id", value: user.id).execute()
                }
                return profile
            }
            let created = Profile(id: user.id, fullName: fallbackName, avatarURL: user.pictureURL ?? "")
            try await client.from("profiles").insert(created).execute()
            return created
        } catch {
            return nil
        }
    }

    func saveProfileQR(userId: String, image: String) async throws {
        try await client.from("profiles").update(["qr_url": image]).eq("id", value: userId).execute()
    }
}

/// Used when Secrets.xcconfig is missing so the app still launches and explains what's needed.
struct UnconfiguredBackend: Backend {
    func createTable(code: String, items: [BillItem], name: String, date: String) async throws { throw BackendError.notConfigured }
    func updateTableQR(code: String, image: String) async throws { throw BackendError.notConfigured }
    func loadTable(code: String) async throws -> TableSession? { throw BackendError.notConfigured }
    func loadState(code: String) async throws -> TableState { throw BackendError.notConfigured }
    func updateSelection(code: String, name: String, picked: Set<String>) async {}
    func savePayment(code: String, itemId: String, name: String, splitCount: Int, expectedCents: Int64?, price: String) async -> PaymentResult { .failed }
    func concludeTable(code: String) async throws { throw BackendError.notConfigured }
    func scanReceipt(image: String) async throws -> ScanResult { throw BackendError.notConfigured }
    func currentUser() async -> AppUser? { nil }
    func signIn(provider: IdTokenProvider, idToken: String, accessToken: String?, nonce: String?) async throws -> AppUser { throw BackendError.notConfigured }
    func signOut() async {}
    func loadProfile(for user: AppUser) async -> Profile? { nil }
    func saveProfileQR(userId: String, image: String) async throws { throw BackendError.notConfigured }
}
