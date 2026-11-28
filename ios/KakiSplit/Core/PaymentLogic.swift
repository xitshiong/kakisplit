import Foundation

/// The read-modify-write step of src/lib/paidWrite.mjs, applied to the raw `paid` jsonb.
enum PaymentLogic {
    enum Step: Equatable { case write(JSONValue), done(PaymentResult) }

    static func apply(snapshot: JSONValue?, itemId: String, name: String, splitCount: Int,
                      expectedCents: Int64?, price: String) -> Step {
        var paid = snapshot?.objectValue ?? [:]
        var entry = paid[itemId] ?? .object(["payers": .array([]), "total": .number(Double(splitCount))])
        if entry["payers"] == nil { entry = .object(["payers": .array([entry]), "total": .number(1)]) }
        var payers = entry["payers"]?.arrayValue ?? []
        let total = entry["total"]?.numberValue.map { Int($0) }.flatMap { $0 > 0 ? $0 : nil } ?? splitCount
        if payers.contains(.string(name)) { return .done(.alreadyPaid) }
        if payers.count >= total { return .done(.full) }
        if let expectedCents,
           SplitMoney.guestShareCents(price: price, paid: PaidEntry(entry), name: name, count: total) != expectedCents {
            return .done(.amountChanged)
        }
        payers.append(.string(name))
        var object = entry.objectValue ?? [:]
        object["payers"] = .array(payers)
        if object["total"] == nil { object["total"] = .number(Double(total)) }
        paid[itemId] = .object(object)
        return .write(.object(paid))
    }

    /// Mirrors updateGuestSelection: a guest's name is removed from every item, then added to the ones they picked.
    static func selections(_ current: JSONValue?, name: String, picked: Set<String>) -> JSONValue {
        var map = current?.objectValue ?? [:]
        for (key, value) in map {
            if let list = value.arrayValue { map[key] = .array(list.filter { $0 != .string(name) }) }
        }
        for id in picked.sorted() {
            var list = map[id]?.arrayValue ?? []
            if !list.contains(.string(name)) { list.append(.string(name)) }
            map[id] = .array(list)
        }
        return .object(map)
    }

    /// New payers since the last check, grouped by payer, for "Incoming Payment!" notifications.
    static func newPayments(paid: PaidMap, items: [BillItem], notified: inout Set<String>, primed: inout Bool) -> [(payer: String, items: [String])] {
        if !primed {
            primed = true
            for (id, entry) in paid { entry.payers.forEach { notified.insert("\(id)-\($0)") } }
            return []
        }
        var grouped: [(payer: String, items: [String])] = []
        for (id, entry) in paid.sorted(by: { $0.key < $1.key }) {
            for payer in entry.payers where notified.insert("\(id)-\(payer)").inserted {
                let name = items.first { $0.id == id }?.name ?? "an item"
                if let index = grouped.firstIndex(where: { $0.payer == payer }) { grouped[index].items.append(name) }
                else { grouped.append((payer, [name])) }
            }
        }
        return grouped
    }

    /// Guest-typed text must paste as text, not as a spreadsheet formula.
    static func spreadsheetText(_ value: String) -> String {
        let clean = value.replacingOccurrences(of: "\t", with: " ").replacingOccurrences(of: "\n", with: " ")
        guard let first = clean.first, "=+-@".contains(first) else { return clean }
        return "'" + clean
    }

    static func excelRows(items: [BillItem], paid: PaidMap) -> String {
        var rows = ["Item\tPrice\tTax\tTotal\tPaid By"]
        var subtotal = 0.0
        for item in items {
            let original = item.rawPrice ?? Double(item.price) ?? 0
            let total = Double(item.price) ?? 0
            subtotal += total
            rows.append("\(spreadsheetText(item.name))\t\(formatAmount(original))\t\(formatAmount(item.itemTax ?? 0))\t\(formatAmount(total))\t\(spreadsheetText((paid[item.id]?.payers ?? []).joined(separator: ", ")))")
        }
        rows.append("\t\t\t\t")
        rows.append("Total\t\t\t\(formatAmount(subtotal))\t")
        return rows.joined(separator: "\n")
    }
}
