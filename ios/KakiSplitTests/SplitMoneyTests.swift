import XCTest
@testable import KakiSplit

/// Mirrors src/lib/*.test.mjs so the Swift port stays in step with the web app.
final class SplitMoneyTests: XCTestCase {
    func testParsesPrices() {
        XCTAssertEqual(SplitMoney.priceCents("12"), 1200)
        XCTAssertEqual(SplitMoney.priceCents("12.3"), 1230)
        XCTAssertEqual(SplitMoney.priceCents("12,30"), 1230)
        XCTAssertEqual(SplitMoney.priceCents(".5"), 50)
        XCTAssertEqual(SplitMoney.priceCents("-1.50"), -150)
        XCTAssertNil(SplitMoney.priceCents("1.234"))
        XCTAssertNil(SplitMoney.priceCents("abc"))
        XCTAssertNil(SplitMoney.priceCents(""))
    }

    func testSharesGiveRemainderToEarlySlots() {
        XCTAssertEqual((0..<3).map { SplitMoney.shareCents(1000, count: 3, slot: $0) }, [334, 333, 333])
        XCTAssertEqual(SplitMoney.shareCents(1000, count: 3, slot: 3), 0)
    }

    func testGuestShareUsesPayerSlot() {
        let paid = PaidEntry(payers: ["Ali"], total: 3)
        XCTAssertEqual(SplitMoney.guestShareCents(price: "10.00", paid: paid, name: "Ali"), 334)
        XCTAssertEqual(SplitMoney.guestShareCents(price: "10.00", paid: paid, name: "Bee"), 333)
        XCTAssertEqual(SplitMoney.guestShareCents(price: "10.00", paid: nil, name: "Bee", count: 2), 500)
    }

    func testAllocatesBillLevelAdjustments() throws {
        let items = [
            BillItem(name: "A", price: "10.00"), BillItem(name: "B", price: "20.00"),
            BillItem(name: "Service 10%", price: "3.00", billLevel: true), BillItem(name: "Rounding", price: "-0.01", billLevel: true),
        ]
        let allocated = try SplitMoney.allocateBillItems(items)
        XCTAssertEqual(allocated.map(\.name), ["A", "B"])
        XCTAssertEqual(allocated.map(\.price), ["11.00", "21.99"])
        XCTAssertEqual(allocated.compactMap { SplitMoney.priceCents($0.price) }.reduce(0, +), 3299)
        XCTAssertEqual(allocated[0].rawPrice, 10)
        XCTAssertEqual(allocated[0].itemTax ?? 0, 1, accuracy: 0.001)
    }

    func testRejectsInvalidBills() {
        XCTAssertThrowsError(try SplitMoney.allocateBillItems([BillItem(name: "Discount", price: "-5", billLevel: true)]))
        XCTAssertThrowsError(try SplitMoney.allocateBillItems([BillItem(name: "A", price: "5"), BillItem(name: "Off", price: "-6", billLevel: true)]))
    }

    func testReceiptReview() {
        XCTAssertTrue(ReceiptReview([BillItem(name: "A", price: "5")]).valid)
        let bad = ReceiptReview([BillItem(name: "", price: "-1")])
        XCTAssertFalse(bad.valid)
        XCTAssertEqual(bad.errors[0].name, "Enter an item name.")
        XCTAssertEqual(bad.errors[0].price, "Only whole-bill adjustments can be negative.")
        XCTAssertEqual(ReceiptReview([]).totalError, "Add at least one item to continue.")
        XCTAssertEqual(ReceiptReview([BillItem(name: "A", price: "1000000.01")]).errors[0].price,
                       "Amount is too large. Maximum per line is 1,000,000.00.")
        XCTAssertEqual(ReceiptReview([BillItem(name: "A", price: "0")]).totalError, "Your bill total must be more than zero.")
    }

    func testPaymentBreakdown() {
        let breakdown = PaymentBreakdown(price: "9.00", paid: PaidEntry(payers: ["Ali"], total: 3), selected: ["Ali", "Bee", "Bee", " "])
        XCTAssertEqual(breakdown.paidCents, 300)
        XCTAssertEqual(breakdown.owing, ["Bee"])
        XCTAssertEqual(breakdown.unnamedShares, 1)
        XCTAssertFalse(breakdown.complete)
    }

    func testPaymentWriteMatchesPaidWrite() {
        let legacy: JSONValue = .object(["1": .object(["name": .string("Host")])])
        XCTAssertEqual(PaymentLogic.apply(snapshot: legacy, itemId: "1", name: "Ali", splitCount: 1, expectedCents: nil, price: "5"), .done(.full))
        guard case .write(let written) = PaymentLogic.apply(snapshot: nil, itemId: "2", name: "Ali", splitCount: 2, expectedCents: 250, price: "5")
        else { return XCTFail("expected a write") }
        XCTAssertEqual(paidMap(from: written)["2"], PaidEntry(payers: ["Ali"], total: 2))
        XCTAssertEqual(PaymentLogic.apply(snapshot: written, itemId: "2", name: "Ali", splitCount: 2, expectedCents: 250, price: "5"), .done(.alreadyPaid))
        XCTAssertEqual(PaymentLogic.apply(snapshot: written, itemId: "2", name: "Bee", splitCount: 2, expectedCents: 999, price: "5"), .done(.amountChanged))
    }

    func testSelectionsMoveGuestBetweenItems() {
        let current: JSONValue = .object(["1": .array([.string("Ali"), .string("Bee")])])
        let updated = selections(from: PaymentLogic.selections(current, name: "Ali", picked: ["2"]))
        XCTAssertEqual(updated["1"], ["Bee"])
        XCTAssertEqual(updated["2"], ["Ali"])
    }

    func testNewPaymentNotificationsSkipExistingPayers() {
        var notified = Set<String>(), primed = false
        let items = [BillItem(id: "1", name: "Teh", price: "3"), BillItem(id: "2", name: "Roti", price: "4")]
        XCTAssertTrue(PaymentLogic.newPayments(paid: ["1": PaidEntry(payers: ["Ali"], total: 1)], items: items, notified: &notified, primed: &primed).isEmpty)
        let fresh = PaymentLogic.newPayments(paid: ["1": PaidEntry(payers: ["Ali"], total: 1), "2": PaidEntry(payers: ["Bee"], total: 1)],
                                             items: items, notified: &notified, primed: &primed)
        XCTAssertEqual(fresh.map(\.payer), ["Bee"])
        XCTAssertEqual(fresh.first?.items, ["Roti"])
    }

    func testBillItemRoundTripsWebJSON() throws {
        let json = #"[{"id":3,"name":"Teh","price":"4.20","rawPrice":4,"itemTax":0.2},{"id":"abc","name":"Fee","price":1.5,"billLevel":true}]"#
        let items = try JSONDecoder().decode([BillItem].self, from: Data(json.utf8))
        XCTAssertEqual(items[0].id, "3")
        XCTAssertEqual(items[1].price, "1.50")
        XCTAssertTrue(items[1].billLevel)
        let encoded = String(data: try JSONEncoder().encode([items[0]]), encoding: .utf8)!
        XCTAssertTrue(encoded.contains(#""id":3"#))
    }

    func testSpreadsheetTextCannotBecomeFormula() {
        XCTAssertEqual(PaymentLogic.spreadsheetText("=HYPERLINK(\"x\")"), "'=HYPERLINK(\"x\")")
        XCTAssertEqual(PaymentLogic.spreadsheetText("@Ali\tBee"), "'@Ali Bee")
        XCTAssertEqual(PaymentLogic.spreadsheetText("Teh Tarik"), "Teh Tarik")
        let rows = PaymentLogic.excelRows(items: [BillItem(id: "1", name: "+Tea", price: "3")], paid: ["1": PaidEntry(payers: ["-Ali"], total: 1)])
        XCTAssertTrue(rows.contains("'+Tea\t3.00\t0.00\t3.00\t'-Ali"))
    }

    func testLocalDateIsGregorian() {
        let date = DateComponents(calendar: Calendar(identifier: .gregorian), timeZone: .current, year: 2026, month: 11, day: 28, hour: 12).date!
        XCTAssertEqual(TableDates.localDate(date), "2026-11-28")
    }

    func testTableLinks() {
        XCTAssertEqual(AppModel.tableCode(from: URL(string: "https://kakisplit.vercel.app/app/?table=4821")!), "4821")
        XCTAssertEqual(AppModel.tableCode(from: URL(string: "kakisplit://table/1234")!), "1234")
        XCTAssertNil(AppModel.tableCode(from: URL(string: "https://kakisplit.vercel.app/app/?table=12")!))
    }

    func testQRResizeFitsLimit() {
        let image = UIGraphicsImageRenderer(size: CGSize(width: 2000, height: 2000)).image { ctx in
            for x in stride(from: 0, to: 2000, by: 20) { (x / 20 % 2 == 0 ? UIColor.black : .white).setFill(); ctx.fill(CGRect(x: x, y: 0, width: 20, height: 2000)) }
        }
        let url = ImageTools.qrDataURL(image)
        XCTAssertNotNil(url)
        XCTAssertLessThanOrEqual(url?.count ?? .max, ImageTools.maxQRLength)
    }
}
