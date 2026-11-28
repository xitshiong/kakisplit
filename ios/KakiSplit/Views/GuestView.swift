import SwiftUI

struct GuestCodeView: View {
    @Environment(AppModel.self) private var model
    @State private var code = ""
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ScreenHeader(title: "Join a table", subtitle: "Enter the 4-digit code from your host.", back: { model.screen = .landing })
            TextField("", text: $code, prompt: Text("0000").foregroundStyle(Theme.inkLight))
                .font(Theme.mono(56, medium: true))
                .multilineTextAlignment(.center)
                .keyboardType(.numberPad)
                .textContentType(.oneTimeCode)
                .foregroundStyle(Theme.lime)
                .padding(.vertical, 12)
                .background(Theme.inkLight.opacity(0.35))
                .clipShape(RoundedRectangle(cornerRadius: 8))
                .focused($focused)
                .onChange(of: code) { _, value in
                    let digits = String(value.filter(\.isNumber).prefix(4))
                    if digits != value { code = digits }
                }
                .accessibilityIdentifier("codeField")
            Button("Join table →") { Task { await model.join(code: code) } }
                .buttonStyle(NeonButtonStyle(color: Theme.cyan)).disabled(code.count != 4 || model.joining).accessibilityIdentifier("joinTable")
        }
        .onAppear { focused = true }
    }
}

/// Guest flow from GuestView in App.jsx: name → pick items and splits → pay host's QR → confirmed.
struct GuestView: View {
    @Environment(AppModel.self) private var model
    let session: TableSession
    @State private var name = ""
    @State private var named = false
    @State private var selected = Set<String>()
    @State private var splits: [String: Int] = [:]
    @State private var paid: PaidMap
    @State private var others: Selections = [:]
    @State private var showQR = false
    @State private var quote: [String: Int64]?
    @State private var paying = false
    @State private var done = false
    @State private var paidItems: [BillItem] = []
    @State private var error = ""

    init(session: TableSession) {
        self.session = session
        _paid = State(initialValue: session.paid)
    }

    private var myItems: [BillItem] { session.items.filter { selected.contains($0.id) && SplitMoney.isPayable($0) } }
    private func split(_ item: BillItem) -> Int { paid[item.id]?.total ?? splits[item.id] ?? 1 }
    private func share(_ item: BillItem) -> Int64 { SplitMoney.guestShareCents(price: item.price, paid: paid[item.id], name: name, count: splits[item.id] ?? 1) }
    private var myTotal: Int64 { myItems.reduce(0) { $0 + share($1) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            header
            if done { doneView } else if showQR { qrView } else if named { itemsView } else { nameView }
            ErrorText(text: error)
        }
        .task(id: session.code) {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if let state = try? await model.backend.loadState(code: session.code) { apply(state) }
            }
        }
        .onChange(of: selected) { _, picked in
            guard named else { return }
            Task { await model.backend.updateSelection(code: session.code, name: name, picked: picked) }
        }
    }

    private var header: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 4) {
                Text(session.tableName).font(Theme.display(34, black: true)).foregroundStyle(Theme.paper).textCase(.uppercase)
                    .accessibilityIdentifier("guestTableName")
                Text("Table \(session.code) · \(TableDates.format(session.tableDate))").font(Theme.mono(13)).foregroundStyle(Theme.inkFaint)
            }
            Spacer()
            Button { model.screen = .landing } label: { Image(systemName: "house") }.foregroundStyle(Theme.cyan).accessibilityIdentifier("guestHome")
        }
    }

    private var nameView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("What's your name?").font(Theme.display(28)).foregroundStyle(Theme.paper).textCase(.uppercase)
            Text("So the host knows who paid.").font(Theme.body(15)).foregroundStyle(Theme.inkFaint)
            TextField("", text: $name, prompt: Text("Your name").foregroundStyle(Theme.inkFaint))
                .font(Theme.body(20)).padding(14).background(Theme.inkLight.opacity(0.35)).clipShape(RoundedRectangle(cornerRadius: 8))
                .foregroundStyle(Theme.paper).textContentType(.givenName).submitLabel(.continue)
                .onSubmit(continueWithName)
                .accessibilityIdentifier("guestName")
            Button("Continue →", action: continueWithName)
                .buttonStyle(NeonButtonStyle(color: Theme.cyan)).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
                .accessibilityIdentifier("guestContinue")
        }
    }

    private func continueWithName() {
        name = name.trimmingCharacters(in: .whitespaces)
        guard !name.isEmpty else { return }
        named = true
        Haptics.play(.light)
    }

    private var itemsView: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pick what you had, \(name)").font(Theme.display(26)).foregroundStyle(Theme.paper).textCase(.uppercase)
            ForEach(session.items) { item in itemRow(item) }
            VStack(spacing: 10) {
                HStack {
                    Text("Your total").font(Theme.mono(13, medium: true)).foregroundStyle(Theme.inkFaint).textCase(.uppercase)
                    Spacer()
                    Text(Money.text(myTotal, currency: model.currency)).font(Theme.mono(26, medium: true)).foregroundStyle(Theme.lime)
                        .accessibilityIdentifier("guestTotal")
                }
                let payHost = myTotal > 0 && session.qrImage != nil
                Button(payHost ? "Pay host →" : "Confirm →") {
                    error = ""
                    if payHost {
                        quote = Dictionary(uniqueKeysWithValues: myItems.map { ($0.id, share($0)) })
                        showQR = true
                    } else {
                        Task { await confirm() }
                    }
                }
                .buttonStyle(NeonButtonStyle()).disabled(!SplitMoney.canConfirmSelection(myItems, cents: myTotal) || paying)
                .accessibilityIdentifier("payHost")
            }
            .padding(.top, 8)
        }
    }

    @ViewBuilder private func itemRow(_ item: BillItem) -> some View {
        let status = PaymentBreakdown.status(paid[item.id])
        let total = split(item)
        if !SplitMoney.isPayable(item) {
            row(item.name, detail: "Not payable · check with host", dimmed: true)
        } else if status.payers.count >= total {
            row(item.name, detail: "paid by \(status.payers.joined(separator: ", "))", dimmed: true, struck: true)
        } else if status.payers.contains(name) {
            row(item.name, detail: "you paid", dimmed: true, check: true)
        } else {
            let isSelected = selected.contains(item.id)
            let highlighted = (others[item.id] ?? []).filter { $0 != name }
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    if isSelected { selected.remove(item.id) } else { selected.insert(item.id) }
                    Haptics.play(.selection)
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Image(systemName: isSelected ? "checkmark.square.fill" : "square").foregroundStyle(isSelected ? Theme.lime : Theme.inkFaint)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).font(Theme.body(16, weight: "SemiBold"))
                            if total > 1 { Text("Split \(total) ways · your share").font(Theme.body(12)).foregroundStyle(Theme.inkFaint) }
                            if !highlighted.isEmpty {
                                Text("Highlighted by \(highlighted.joined(separator: ", "))").font(Theme.body(12, weight: "SemiBold")).foregroundStyle(Theme.cyan)
                            }
                        }
                        Spacer()
                        Text(Money.text(share(item), currency: model.currency)).font(Theme.mono(15))
                    }
                    .foregroundStyle(Theme.paper)
                    .contentShape(Rectangle())
                }
                .accessibilityIdentifier("guestItem-\(item.name)")
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                if isSelected, paid[item.id]?.total == nil || status.payers.isEmpty {
                    let count = splits[item.id] ?? total
                    HStack(spacing: 12) {
                        Text("Share with").font(Theme.body(13)).foregroundStyle(Theme.inkFaint)
                        Button { splits[item.id] = max(1, count - 1) } label: { Image(systemName: "minus.circle") }
                            .disabled(count <= 1).accessibilityIdentifier("splitFewer-\(item.name)")
                        Text(count == 1 ? "no one" : "\(count - 1) other\(count > 2 ? "s" : "")").font(Theme.mono(13, medium: true))
                            .accessibilityIdentifier("splitLabel-\(item.name)")
                        Button { splits[item.id] = count + 1 } label: { Image(systemName: "plus.circle") }
                            .accessibilityIdentifier("splitMore-\(item.name)")
                    }
                    .foregroundStyle(Theme.cyan)
                    .padding(.leading, 32)
                }
            }
            .padding(12)
            .background(isSelected ? Theme.inkLight.opacity(0.55) : Theme.inkLight.opacity(0.25))
            .overlay(RoundedRectangle(cornerRadius: 8).stroke(isSelected ? Theme.lime : .clear, lineWidth: 1.5))
            .clipShape(RoundedRectangle(cornerRadius: 8))
        }
    }

    private func row(_ title: String, detail: String, dimmed: Bool, struck: Bool = false, check: Bool = false) -> some View {
        HStack {
            Image(systemName: check ? "checkmark" : "minus").foregroundStyle(Theme.inkFaint)
            Text(title).strikethrough(struck).font(Theme.body(16))
            Spacer()
            Text(detail).font(Theme.mono(12)).foregroundStyle(Theme.inkFaint)
        }
        .foregroundStyle(Theme.paper.opacity(dimmed ? 0.55 : 1))
        .padding(12)
        .background(Theme.inkLight.opacity(0.15))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("guestItem-\(title)")
    }

    private var qrView: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Scan & pay the host").font(Theme.display(28)).foregroundStyle(Theme.paper).textCase(.uppercase)
            Text("Open your banking app and pay exactly this amount.").font(Theme.body(15)).foregroundStyle(Theme.inkFaint)
            Text(Money.text(quote?.values.reduce(0, +) ?? myTotal, currency: model.currency))
                .font(Theme.mono(40, medium: true)).foregroundStyle(Theme.pink).frame(maxWidth: .infinity).accessibilityIdentifier("quoteTotal")
            Group {
                if let image = ImageTools.image(fromDataURL: session.qrImage) {
                    Image(uiImage: image).resizable().interpolation(.none).scaledToFit()
                } else if let string = session.qrImage, let url = URL(string: string) {
                    AsyncImage(url: url) { $0.resizable().scaledToFit() } placeholder: { ProgressView() }
                }
            }
            .frame(maxWidth: 320, maxHeight: 320).padding(20).frame(maxWidth: .infinity).background(Color.white)
            .clipShape(RoundedRectangle(cornerRadius: 8)).accessibilityLabel("Host's payment QR code").accessibilityIdentifier("guestQR")
            Button(paying ? "Saving…" : "I have paid") { Task { await confirm() } }
                .buttonStyle(NeonButtonStyle()).disabled(paying).accessibilityIdentifier("iHavePaid")
            Button("← Back to items") { showQR = false; quote = nil }
                .buttonStyle(NeonButtonStyle(color: Theme.paper, filled: false)).disabled(paying)
        }
    }

    private var doneView: some View {
        VStack(spacing: 14) {
            Text("Confirmed, \(name)!").font(Theme.display(34, black: true)).foregroundStyle(Theme.lime).accessibilityIdentifier("confirmed")
            Text("Here's your share of the bill").font(Theme.body(15)).foregroundStyle(Theme.inkFaint)
            ReceiptCard {
                Text("You paid").font(Theme.mono(12, medium: true)).foregroundStyle(Theme.inkFaint).textCase(.uppercase)
                Text(Money.text(paidItems.reduce(0) { $0 + share($1) }, currency: model.currency)).font(Theme.mono(36, medium: true))
                    .accessibilityIdentifier("youPaid")
                ForEach(paidItems) { item in
                    HStack {
                        Text(item.name + (split(item) > 1 ? " (split \(split(item)) ways)" : ""))
                        Spacer()
                        Text(Money.text(share(item), currency: model.currency)).font(Theme.mono(14))
                    }
                    .font(Theme.body(14))
                }
            }
            Button("Back to home") { model.screen = .landing }.buttonStyle(NeonButtonStyle(color: Theme.paper, filled: false))
        }
    }

    /// Drops items someone else finished paying and backs out of the QR screen if the quoted share changed.
    private func apply(_ state: TableState) {
        paid = state.paid
        others = state.selections
        guard !paying, !done else { return }
        selected = selected.filter { id in
            let status = PaymentBreakdown.status(paid[id])
            return !status.complete && !status.payers.contains(name)
        }
        if showQR, let quote, session.items.contains(where: { item in
            guard let quoted = quote[item.id] else { return false }
            let status = PaymentBreakdown.status(paid[item.id])
            return status.complete || status.payers.contains(name) || share(item) != quoted
        }) {
            showQR = false
            self.quote = nil
            error = "Your share changed. Check the updated amount before paying; if you already transferred, contact your host."
        }
    }

    private func confirm() async {
        let items = myItems
        guard !paying, SplitMoney.canConfirmSelection(items, cents: myTotal) else { return }
        paying = true
        error = ""
        defer { paying = false }
        var full: [BillItem] = [], failed: [BillItem] = []
        for item in items {
            let count = split(item)
            let result = await model.backend.savePayment(code: session.code, itemId: item.id, name: name, splitCount: count,
                                                         expectedCents: quote?[item.id] ?? share(item), price: item.price)
            switch result {
            case .amountChanged:
                error = "Your share changed. Check the updated amount before confirming; if you already transferred, contact your host."
                if let state = try? await model.backend.loadState(code: session.code) { paid = state.paid }
                showQR = false; quote = nil
                return
            case .full: full.append(item)
            case .failed: failed.append(item)
            case .success, .alreadyPaid: break
            }
        }
        if let state = try? await model.backend.loadState(code: session.code) { paid = state.paid }
        if !full.isEmpty {
            showQR = false; quote = nil
            error = "Already paid by someone else: \(full.map(\.name).joined(separator: ", ")). Go back to check your items before confirming again."
            Haptics.play(.error)
        } else if !failed.isEmpty {
            error = "Couldn’t save your payment status. Check your connection and try again. If you already transferred, don’t pay again."
            Haptics.play(.error)
        } else {
            paidItems = items
            done = true
            Haptics.play(.success)
        }
    }
}
