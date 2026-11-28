import SwiftUI

/// Live host view of a table: code, guest link/QR, unpaid / part-paid / paid groups. Polls every 2s like the web app.
struct TableOverviewView: View {
    @Environment(AppModel.self) private var model
    var code: String
    var tableName: String
    var tableDate: String
    var items: [BillItem]
    @State private var state = TableState()
    @State private var notified = Set<String>()
    @State private var primed = false
    @State private var copied = ""
    @State private var confirmConclude = false
    @State private var error = ""

    private var link: URL { model.guestLink(code: code) }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ReceiptCard {
                Text(tableName).font(Theme.display(30)).textCase(.uppercase).accessibilityIdentifier("tableName")
                Text(TableDates.format(tableDate)).font(Theme.mono(13)).foregroundStyle(Theme.inkFaint)
                HStack(alignment: .center) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Table code").font(Theme.mono(12, medium: true)).foregroundStyle(Theme.inkFaint).textCase(.uppercase)
                        Text(code).font(Theme.mono(48, medium: true)).foregroundStyle(Theme.ink).accessibilityIdentifier("tableCode")
                    }
                    Spacer()
                    if let qr = ImageTools.qrCode(for: link.absoluteString) {
                        Image(uiImage: qr).interpolation(.none).resizable().frame(width: 110, height: 110).accessibilityLabel("Guest link QR")
                    }
                }
                HStack(spacing: 10) {
                    ShareLink(item: link, message: Text("Join my KakiSplit table \(code)")) { Label("Share link", systemImage: "square.and.arrow.up") }
                        .accessibilityIdentifier("shareLink")
                    Spacer()
                    Button { copy(code, label: "Code copied") } label: { Label("Copy code", systemImage: "doc.on.doc") }
                        .accessibilityIdentifier("copyCode")
                }
                .font(Theme.body(14, weight: "SemiBold"))
                .foregroundStyle(Theme.ink)
            }

            let groups = grouped
            group("Unpaid", groups.unpaid, color: Theme.pink)
            group("Part paid", groups.part, color: Theme.orange)
            group("Paid", groups.paid, color: Theme.lime)

            HStack {
                Text("Bill total").font(Theme.mono(13, medium: true)).foregroundStyle(Theme.inkFaint).textCase(.uppercase)
                Spacer()
                Text(Money.text(items.reduce(0) { $0 + (SplitMoney.priceCents($1.price) ?? 0) }, currency: model.currency))
                    .font(Theme.mono(22, medium: true)).foregroundStyle(Theme.lime).accessibilityIdentifier("billTotal")
            }

            Button("Copy to Excel") { copy(PaymentLogic.excelRows(items: items, paid: state.paid), label: "Copied for Excel") }
                .buttonStyle(NeonButtonStyle(color: Theme.cyan, filled: false)).accessibilityIdentifier("copyExcel")
            Button("Conclude table") { confirmConclude = true }
                .buttonStyle(NeonButtonStyle(color: Theme.pink, filled: false)).accessibilityIdentifier("concludeTable")
            if !copied.isEmpty { Text(copied).font(Theme.mono(13)).foregroundStyle(Theme.lime).accessibilityIdentifier("copiedToast") }
            ErrorText(text: error)
        }
        .confirmationDialog("Conclude this table?", isPresented: $confirmConclude, titleVisibility: .visible) {
            Button("Conclude table", role: .destructive) { Task { await conclude() } }
        } message: { Text("Guests won't be able to open it any more.") }
        .task(id: code) {
            _ = await LocalNotifications.shared.requestPermission()
            while !Task.isCancelled {
                await refresh()
                try? await Task.sleep(nanoseconds: 2_000_000_000)
            }
        }
    }

    private var grouped: (unpaid: [BillItem], part: [BillItem], paid: [BillItem]) {
        var result: ([BillItem], [BillItem], [BillItem]) = ([], [], [])
        for item in items {
            let status = PaymentBreakdown.status(state.paid[item.id])
            if status.complete { result.2.append(item) } else if status.payers.isEmpty { result.0.append(item) } else { result.1.append(item) }
        }
        return result
    }

    @ViewBuilder private func group(_ title: String, _ list: [BillItem], color: Color) -> some View {
        if !list.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Text("\(title) · \(list.count)").font(Theme.mono(13, medium: true)).foregroundStyle(color).textCase(.uppercase)
                ForEach(list) { item in
                    let breakdown = PaymentBreakdown(price: item.price, paid: state.paid[item.id], selected: state.selections[item.id] ?? [])
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            Text(item.name).font(Theme.body(15, weight: "SemiBold"))
                            Spacer()
                            Text(Money.text(breakdown.totalCents, currency: model.currency)).font(Theme.mono(15))
                        }
                        if !breakdown.payers.isEmpty {
                            Text("Paid by \(breakdown.payers.joined(separator: ", "))").font(Theme.body(13)).foregroundStyle(Theme.lime)
                        }
                        if !breakdown.complete, !breakdown.owing.isEmpty {
                            Text("Waiting on \(breakdown.owing.joined(separator: ", "))").font(Theme.body(13)).foregroundStyle(Theme.inkFaint)
                        }
                        if !breakdown.complete, breakdown.total > 1 {
                            Text("\(breakdown.payers.count) of \(breakdown.total) shares paid").font(Theme.mono(12)).foregroundStyle(Theme.inkFaint)
                        }
                    }
                    .padding(12)
                    .foregroundStyle(Theme.paper)
                    .background(Theme.inkLight.opacity(0.3))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("overview-\(title)-\(item.name)")
                }
            }
        }
    }

    private func refresh() async {
        guard let latest = try? await model.backend.loadState(code: code) else { return }
        for payment in PaymentLogic.newPayments(paid: latest.paid, items: items, notified: &notified, primed: &primed) {
            LocalNotifications.shared.send(title: "Incoming Payment!", body: "\(payment.payer) paid for \(payment.items.joined(separator: ", "))")
            Haptics.play(.success)
        }
        state = latest
    }

    private func copy(_ text: String, label: String) {
        UIPasteboard.general.string = text
        copied = label
        Haptics.play(.light)
    }

    private func conclude() async {
        do {
            try await model.backend.concludeTable(code: code)
            model.forget(code: code)
            model.screen = .landing
            Haptics.play(.success)
        } catch {
            self.error = error.localizedDescription
        }
    }
}

struct HostReturnView: View {
    @Environment(AppModel.self) private var model
    var code: String
    @State private var session: TableSession?
    @State private var missing = false

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            ScreenHeader(title: "Your table", back: { model.screen = .landing })
            if let session {
                TableOverviewView(code: code, tableName: session.tableName, tableDate: session.tableDate, items: session.items)
            } else if missing {
                Text("This table was concluded or can't be found.").font(Theme.body(15)).foregroundStyle(Theme.inkFaint)
                Button("Remove from your tables") { model.forget(code: code); model.screen = .landing }
                    .buttonStyle(NeonButtonStyle(color: Theme.pink, filled: false))
            } else {
                ProgressView().tint(Theme.lime).frame(maxWidth: .infinity)
            }
        }
        .task(id: code) {
            session = try? await model.backend.loadTable(code: code)
            missing = session == nil
        }
    }
}
