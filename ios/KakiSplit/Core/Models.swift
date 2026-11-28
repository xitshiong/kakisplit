import Foundation

/// A bill line as stored in `sessions.items`. Ids are numbers for scanned items and UUID strings for manual ones.
struct BillItem: Codable, Identifiable, Equatable, Hashable, Sendable {
    var id: String
    var numericId: Bool = false
    var name: String
    var price: String
    var rawPrice: Double?
    var itemTax: Double?
    var billLevel: Bool = false
    var receiptId: String?

    init(id: String = UUID().uuidString.lowercased(), name: String, price: String, rawPrice: Double? = nil,
         itemTax: Double? = nil, billLevel: Bool = false, receiptId: String? = nil, numericId: Bool = false) {
        self.id = id; self.name = name; self.price = price; self.rawPrice = rawPrice
        self.itemTax = itemTax; self.billLevel = billLevel; self.receiptId = receiptId; self.numericId = numericId
    }

    enum CodingKeys: String, CodingKey { case id, name, price, rawPrice, itemTax, billLevel, receiptId }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let n = try? c.decode(Int.self, forKey: .id) { id = String(n); numericId = true }
        else { id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString.lowercased() }
        name = (try? c.decode(String.self, forKey: .name)) ?? ""
        if let s = try? c.decode(String.self, forKey: .price) { price = s }
        else if let d = try? c.decode(Double.self, forKey: .price) { price = formatAmount(d) }
        else { price = "" }
        rawPrice = try? c.decode(Double.self, forKey: .rawPrice)
        itemTax = try? c.decode(Double.self, forKey: .itemTax)
        billLevel = (try? c.decode(Bool.self, forKey: .billLevel)) ?? false
        receiptId = try? c.decode(String.self, forKey: .receiptId)
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        if numericId, let n = Int(id) { try c.encode(n, forKey: .id) } else { try c.encode(id, forKey: .id) }
        try c.encode(name, forKey: .name)
        try c.encode(price, forKey: .price)
        try c.encodeIfPresent(rawPrice, forKey: .rawPrice)
        try c.encodeIfPresent(itemTax, forKey: .itemTax)
        if billLevel { try c.encode(true, forKey: .billLevel) }
        try c.encodeIfPresent(receiptId, forKey: .receiptId)
    }
}

/// One item's entry in `sessions.paid`: `{ payers: [name], total }`, or a legacy single payer object.
struct PaidEntry: Equatable, Sendable {
    var payers: [String]
    var total: Int?

    init(payers: [String], total: Int?) { self.payers = payers; self.total = total }

    init?(_ value: JSONValue?) {
        guard let value, value != .null else { return nil }
        let entries = value["payers"]?.arrayValue ?? [value]
        payers = entries.map { $0.stringValue ?? $0["name"]?.stringValue ?? "Host" }
        total = value["payers"] == nil ? 1 : value["total"]?.numberValue.map { Int($0) }
    }
}

typealias PaidMap = [String: PaidEntry]
typealias Selections = [String: [String]]

func paidMap(from json: JSONValue?) -> PaidMap {
    var map = PaidMap()
    json?.objectValue?.forEach { key, value in if let entry = PaidEntry(value) { map[key] = entry } }
    return map
}

func selections(from json: JSONValue?) -> Selections {
    var map = Selections()
    json?.objectValue?.forEach { key, value in
        map[key] = value.arrayValue?.compactMap(\.stringValue) ?? []
    }
    return map
}

struct TableSession: Equatable, Sendable {
    var code: String
    var items: [BillItem]
    var qrImage: String?
    var paid: PaidMap
    var selections: Selections
    var tableName: String
    var tableDate: String
}

struct TableState: Equatable, Sendable {
    var paid: PaidMap = [:]
    var selections: Selections = [:]
}

struct Profile: Codable, Equatable, Sendable {
    var id: String
    var fullName: String?
    var avatarURL: String?
    var qrURL: String?

    enum CodingKeys: String, CodingKey {
        case id, fullName = "full_name", avatarURL = "avatar_url", qrURL = "qr_url"
    }
}

struct AppUser: Equatable, Sendable {
    var id: String
    var email: String?
    var name: String?
    var pictureURL: String?
}

struct SavedTable: Codable, Equatable, Identifiable, Sendable {
    var code: String
    var name: String?
    var date: String?
    var id: String { code }
}

enum PaymentResult: Equatable, Sendable {
    case success, alreadyPaid, full, amountChanged, failed
}

struct ReceiptImage: Identifiable, Equatable, Sendable {
    let id: String
    let dataURL: String
}

struct ScanWarning: Equatable, Sendable {
    let receiptId: String
    let message: String
}

func formatAmount(_ value: Double) -> String { String(format: "%.2f", value) }

func formatCents(_ cents: Int64) -> String {
    let sign = cents < 0 ? "-" : ""
    let magnitude = cents.magnitude
    return "\(sign)\(magnitude / 100).\(String(format: "%02d", Int(magnitude % 100)))"
}
