import Foundation

/// Swift port of src/lib/splitMoney.mjs, receiptReview.mjs and tableUi.mjs. Money is integer cents.
enum SplitMoney {
    /// Parses "12", "12.3", "12,30", "-1.5", ".5". Amounts too large for Int64 saturate so range checks still reject them.
    static func priceCentsWide(_ value: String?) -> Int64? {
        var text = (value ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        if let match = text.wholeMatch(of: /^(-?\d+),(\d{1,2})$/) { text = "\(match.1).\(match.2)" }
        guard text.wholeMatch(of: /^-?(?:\d+\.?\d{0,2}|\.\d{1,2})$/) != nil else { return nil }
        let negative = text.hasPrefix("-")
        let parts = text.drop(while: { $0 == "-" }).split(separator: ".", omittingEmptySubsequences: false)
        let whole = parts[0].drop(while: { $0 == "0" })
        let fraction = parts.count > 1 ? String(parts[1]).padding(toLength: 2, withPad: "0", startingAt: 0) : "00"
        guard whole.count <= 16, let w = Int64(whole.isEmpty ? "0" : String(whole)), let f = Int64(fraction) else {
            return negative ? Int64.min : Int64.max
        }
        let cents = w * 100 + f
        return negative ? -cents : cents
    }

    static let maxSafeInteger: Int64 = 9_007_199_254_740_991

    static func priceCents(_ value: String?) -> Int64? {
        guard let cents = priceCentsWide(value), cents >= -maxSafeInteger, cents <= maxSafeInteger else { return nil }
        return cents
    }

    static func shareCents(_ cents: Int64, count: Int, slot: Int) -> Int64 {
        precondition(cents >= 0 && count >= 1 && slot >= 0, "Invalid share")
        if slot >= count { return 0 }
        let n = Int64(count)
        return cents / n + (Int64(slot) < cents % n ? 1 : 0)
    }

    static func guestShareCents(price: String, paid: PaidEntry?, name: String, count: Int = 1) -> Int64 {
        guard let cents = priceCents(price), cents >= 0 else { return 0 }
        let payers = paid?.payers ?? []
        let index = payers.firstIndex(of: name) ?? payers.count
        return shareCents(cents, count: max(1, paid?.total ?? count), slot: index)
    }

    static func isPayable(_ item: BillItem) -> Bool {
        guard let cents = priceCents(item.price) else { return false }
        return cents >= 0
    }

    static func canConfirmSelection(_ items: [BillItem], cents: Int64) -> Bool { !items.isEmpty && cents >= 0 }

    struct InvalidBill: Error {}

    /// Spreads whole-bill adjustments (tax, service, discounts) across regular items by price, with exact cent rounding.
    static func allocateBillItems(_ items: [BillItem]) throws -> [BillItem] {
        let regular = items.filter { !$0.billLevel }
        let cents = items.map { priceCents($0.price) }
        guard !cents.contains(where: { $0 == nil }) else { throw InvalidBill() }
        let subtotal = regular.reduce(Int64(0)) { $0 + priceCents($1.price)! }
        let adjustment = items.filter(\.billLevel).reduce(Int64(0)) { $0 + priceCents($1.price)! }
        let total = subtotal + adjustment
        guard !regular.isEmpty, subtotal > 0, total > 0,
              !regular.contains(where: { priceCents($0.price)! < 0 }) else { throw InvalidBill() }
        var weight: Int64 = 0
        var allocated: Int64 = 0
        return regular.map { item in
            let c = priceCents(item.price)!
            weight += c
            let (product, overflow) = total.multipliedReportingOverflow(by: weight * 2)
            let cumulative = overflow
                ? Int64(((Decimal(total) * Decimal(weight) * 2 + Decimal(subtotal)) / (2 * Decimal(subtotal))).rounded(.down))
                : (product + subtotal) / (2 * subtotal)
            let price = cumulative - allocated
            allocated = cumulative
            var copy = item
            copy.price = formatCents(price)
            copy.rawPrice = item.rawPrice ?? Double(c) / 100
            let rawCents = priceCents(item.rawPrice.map(formatAmount) ?? item.price) ?? c
            copy.itemTax = Double(price - rawCents) / 100
            return copy
        }
    }
}

private extension Decimal {
    func rounded(_ mode: NSDecimalNumber.RoundingMode) -> Decimal {
        var value = self, result = Decimal()
        NSDecimalRound(&result, &value, 0, mode)
        return result
    }
}
private extension Int64 {
    init(_ decimal: Decimal) { self = NSDecimalNumber(decimal: decimal).int64Value }
}

struct ReceiptReview: Equatable {
    struct FieldErrors: Equatable { var name = ""; var price = "" }
    var errors: [FieldErrors]
    var totalText: String?
    var totalError: String
    var valid: Bool

    static let maxAmountCents: Int64 = 100_000_000

    init(_ items: [BillItem]) {
        var total: Int64 = 0, subtotal: Int64 = 0
        errors = items.map { item in
            var error = FieldErrors()
            if item.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { error.name = "Enter an item name." }
            let cents = SplitMoney.priceCentsWide(item.price)
            if cents == nil {
                error.price = "Enter an amount with up to 2 decimal places."
            } else if cents! > Self.maxAmountCents || cents! < -Self.maxAmountCents {
                error.price = "Amount is too large. Maximum per line is 1,000,000.00."
            } else if cents! < 0 && !item.billLevel {
                error.price = "Only whole-bill adjustments can be negative."
            }
            if error.price.isEmpty, let cents {
                total += cents
                if !item.billLevel { subtotal += cents }
            }
            return error
        }
        let hasErrors = errors.contains { !$0.name.isEmpty || !$0.price.isEmpty }
        let tooLarge = total > Self.maxAmountCents || total < -Self.maxAmountCents || subtotal > Self.maxAmountCents
        var message = items.isEmpty ? "Add at least one item to continue."
            : !hasErrors && tooLarge ? "Amount is too large. Maximum bill or regular-item subtotal is 1,000,000.00."
            : !hasErrors && total <= 0 ? "Your bill total must be more than zero." : ""
        if message.isEmpty, !hasErrors, subtotal <= 0 { message = "Add a regular item with a positive price." }
        totalError = message
        totalText = tooLarge ? nil : formatCents(total)
        valid = !hasErrors && message.isEmpty
    }
}

struct PaymentBreakdown: Equatable {
    var payers: [String]
    var total: Int
    var complete: Bool
    var totalCents: Int64
    var paidCents: Int64
    var owing: [String]
    var unnamedShares: Int

    static func status(_ entry: PaidEntry?) -> (payers: [String], total: Int, complete: Bool) {
        let payers = entry?.payers ?? []
        let total = max(1, entry?.total ?? 1)
        return (payers, total, payers.count >= total)
    }

    init(price: String, paid: PaidEntry?, selected: [String] = []) {
        let status = Self.status(paid)
        payers = status.payers; total = status.total; complete = status.complete
        totalCents = SplitMoney.priceCents(price) ?? 0
        let magnitude = abs(totalCents), sign: Int64 = totalCents < 0 ? -1 : 1
        paidCents = complete ? totalCents : payers.indices.reduce(0) {
            $0 + sign * SplitMoney.shareCents(magnitude, count: status.total, slot: $1)
        }
        var seen = Set<String>()
        owing = selected.filter { name in
            !name.trimmingCharacters(in: .whitespaces).isEmpty && !status.payers.contains(name) && seen.insert(name).inserted
        }
        unnamedShares = max(0, status.total - payers.count - owing.count)
    }
}

enum TableDates {
    static func localDate(_ date: Date = Date()) -> String {
        let c = Calendar(identifier: .gregorian).dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!)
    }

    static func parse(_ value: String) -> Date? {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd'T'HH:mm"
        return f.date(from: "\(value)T12:00")
    }

    static func format(_ value: String?) -> String {
        guard let value, !value.isEmpty else { return "" }
        guard let date = parse(value) else { return value }
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_MY")
        f.dateFormat = "d MMM yyyy"
        return f.string(from: date)
    }
}

enum Money {
    static func text(_ cents: Int64, currency: String) -> String {
        "\(currency == "MYR" ? "RM" : "\(currency) ")\(formatCents(cents))"
    }
}
