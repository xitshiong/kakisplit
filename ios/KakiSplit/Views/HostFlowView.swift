import PhotosUI
import SwiftUI

/// Host setup: Receipt → Details → Items → QR → Share, as in HostView in App.jsx.
struct HostFlowView: View {
    static let steps = ["Receipt", "Details", "Items", "QR", "Share"]

    @Environment(AppModel.self) private var model
    @State private var step = 0
    @State private var receipts: [ReceiptImage] = []
    @State private var items: [BillItem] = []
    @State private var warnings: [ScanWarning] = []
    @State private var tableName = ""
    @State private var tableDate = TableDates.localDate()
    @State private var qrImage: String?
    @State private var code = ""
    @State private var busy = false
    @State private var error = ""
    @State private var receiptPicks: [PhotosPickerItem] = []
    @State private var qrPick: PhotosPickerItem?
    @State private var showCamera = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ScreenHeader(title: step == 4 ? "Table live" : "Host a table", back: back)
            StepIndicator(current: step)
            switch step {
            case 0: receiptStep
            case 1: detailsStep
            case 2:
                ForEach(warnings, id: \.receiptId) {
                    Text($0.message).font(Theme.body(13)).foregroundStyle(Theme.orange).accessibilityIdentifier("scanWarning")
                }
                ReceiptItemEditor(items: $items, currency: model.currency, onNext: { step = 3 })
            case 3: qrStep
            default:
                TableOverviewView(code: code, tableName: tableName.isEmpty ? "My Table" : tableName, tableDate: tableDate, items: items)
                Button("Back to home") { model.screen = .landing }.buttonStyle(NeonButtonStyle(color: Theme.paper, filled: false))
            }
            ErrorText(text: error)
        }
        .onAppear { if qrImage == nil { qrImage = model.profile?.qrURL } }
        .onChange(of: receiptPicks) { _, picks in Task { await addReceipts(picks) } }
        .onChange(of: qrPick) { _, pick in Task { await setQR(pick) } }
        .sheet(isPresented: $showCamera) {
            CameraPicker { image in if let url = ImageTools.receiptDataURL(image) { receipts.append(ReceiptImage(id: UUID().uuidString, dataURL: url)) } }
                .ignoresSafeArea()
        }
    }

    private func back() {
        if step == 0 || step == 4 { model.screen = .landing } else { step -= 1 }
        error = ""
    }

    // MARK: Receipt

    private var receiptStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Snap or upload the receipt. Add more photos for long bills.").font(Theme.body(15)).foregroundStyle(Theme.inkFaint)
            if !receipts.isEmpty {
                ScrollView(.horizontal) {
                    HStack {
                        ForEach(receipts) { receipt in
                            ZStack(alignment: .topTrailing) {
                                if let image = ImageTools.image(fromDataURL: receipt.dataURL) {
                                    Image(uiImage: image).resizable().scaledToFill().frame(width: 90, height: 120).clipped()
                                } else {
                                    Theme.paperDark.frame(width: 90, height: 120)
                                }
                                Button { receipts.removeAll { $0.id == receipt.id } } label: { Image(systemName: "xmark.circle.fill") }
                                    .foregroundStyle(Theme.pink).padding(4)
                            }
                            .clipShape(RoundedRectangle(cornerRadius: 6))
                            .accessibilityIdentifier("receiptThumb")
                        }
                    }
                }
            }
            ForEach(warnings, id: \.receiptId) { Text($0.message).font(Theme.body(13)).foregroundStyle(Theme.orange) }
            HStack(spacing: 10) {
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { showCamera = true } label: { Label("Camera", systemImage: "camera") }
                        .buttonStyle(NeonButtonStyle(color: Theme.cyan, filled: false))
                }
                PhotosPicker(selection: $receiptPicks, maxSelectionCount: 6, matching: .images) { Label("Photos", systemImage: "photo") }
                    .buttonStyle(NeonButtonStyle(color: Theme.cyan, filled: false)).accessibilityIdentifier("pickReceipts")
            }
            if model.isUITesting {
                Button("Add sample receipt") { receipts.append(ReceiptImage(id: UUID().uuidString, dataURL: MockBackend.sampleQR)) }
                    .accessibilityIdentifier("addSampleReceipt")
            }
            Button(busy ? "Reading receipt…" : "Scan \(receipts.count > 1 ? "\(receipts.count) receipts" : "receipt")") { Task { await scan() } }
                .buttonStyle(NeonButtonStyle()).disabled(receipts.isEmpty || busy).accessibilityIdentifier("scanReceipts")
            Button("Enter items manually") {
                items.removeAll { item in item.receiptId.map { id in !receipts.contains { $0.id == id } } ?? false }
                if items.isEmpty { items = [BillItem(name: "", price: "")] }
                step = 1
            }
            .buttonStyle(NeonButtonStyle(color: Theme.paper, filled: false)).accessibilityIdentifier("enterManually")
        }
    }

    private func addReceipts(_ picks: [PhotosPickerItem]) async {
        guard !picks.isEmpty else { return }
        var failed = 0
        for pick in picks {
            if let data = try? await pick.loadTransferable(type: Data.self), let image = UIImage(data: data), let url = ImageTools.receiptDataURL(image) {
                receipts.append(ReceiptImage(id: UUID().uuidString, dataURL: url))
            } else { failed += 1 }
        }
        receiptPicks = []
        if failed > 0 { error = "Some files couldn't be opened. Try uploading JPEG or PNG photos." }
    }

    /// Mirrors scanReceiptBatch: numeric ids in scan order, tagged with the receipt they came from.
    private func scan() async {
        busy = true
        error = ""
        defer { busy = false }
        var scanned: [BillItem] = []
        var found: [ScanWarning] = []
        for receipt in receipts {
            do {
                let result = try await model.backend.scanReceipt(image: receipt.dataURL)
                scanned += result.items.enumerated().map { offset, item in
                    BillItem(id: String(scanned.count + offset + 1), name: item.name, price: formatAmount(item.price), rawPrice: item.rawPrice,
                             itemTax: item.itemTax, receiptId: receipt.id, numericId: true)
                }
                if !result.warnings.isEmpty { found.append(ScanWarning(receiptId: receipt.id, message: result.warnings.joined(separator: " "))) }
            } catch {
                found.append(ScanWarning(receiptId: receipt.id, message: error.localizedDescription))
            }
        }
        items = scanned + items.filter { $0.receiptId == nil }
        warnings = found
        if !scanned.isEmpty { step = 1; Haptics.play(.success) } else { Haptics.play(.error) }
    }

    // MARK: Details

    private var detailsStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Table name").font(Theme.mono(12, medium: true)).foregroundStyle(Theme.inkFaint).textCase(.uppercase)
            TextField("", text: $tableName, prompt: Text("e.g. Friday mamak").foregroundStyle(Theme.inkFaint))
                .font(Theme.body(18)).padding(14).background(Theme.inkLight.opacity(0.35)).clipShape(RoundedRectangle(cornerRadius: 8))
                .foregroundStyle(Theme.paper).accessibilityIdentifier("tableNameField")
            Text("Date").font(Theme.mono(12, medium: true)).foregroundStyle(Theme.inkFaint).textCase(.uppercase)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(0..<7, id: \.self) { offset in
                        let date = Calendar.current.date(byAdding: .day, value: -offset, to: Date())!
                        let value = TableDates.localDate(date)
                        Button { tableDate = value; Haptics.play(.selection) } label: {
                            VStack(spacing: 2) {
                                Text(offset == 0 ? "Today" : offset == 1 ? "Yesterday" : date.formatted(.dateTime.weekday(.abbreviated)))
                                    .font(Theme.mono(11, medium: true))
                                Text(date.formatted(.dateTime.day())).font(Theme.display(24))
                            }
                            .frame(width: 76, height: 64)
                            .background(tableDate == value ? Theme.lime : Theme.inkLight.opacity(0.35))
                            .foregroundStyle(tableDate == value ? Theme.ink : Theme.paper)
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                    }
                }
            }
            Button("Next →") { step = 2 }.buttonStyle(NeonButtonStyle()).accessibilityIdentifier("detailsNext")
        }
    }

    // MARK: QR

    private var qrStep: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Guests scan this to pay you.").font(Theme.body(15)).foregroundStyle(Theme.inkFaint)
            ReceiptCard {
                if let image = ImageTools.image(fromDataURL: qrImage) {
                    Image(uiImage: image).resizable().interpolation(.none).scaledToFit().frame(maxHeight: 240).frame(maxWidth: .infinity)
                        .accessibilityIdentifier("hostQR")
                } else if let qrImage, let url = URL(string: qrImage) {
                    AsyncImage(url: url) { $0.resizable().scaledToFit() } placeholder: { ProgressView() }.frame(maxHeight: 240)
                        .accessibilityIdentifier("hostQR")
                }
                PhotosPicker(selection: $qrPick, matching: .images) {
                    VStack(spacing: 4) {
                        Text(qrImage == nil ? "Upload your QR code" : "Change QR code").font(Theme.body(16, weight: "Bold"))
                        Text("DuitNow • TNG • Maybank2u • Any QR").font(Theme.mono(12)).foregroundStyle(Theme.inkFaint)
                    }
                    .frame(maxWidth: .infinity).padding(.vertical, 14)
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(Theme.ink, style: StrokeStyle(lineWidth: 1.5, dash: [6])))
                }
                .foregroundStyle(Theme.ink)
                .accessibilityIdentifier("pickQR")
                if model.isUITesting {
                    Button("Use test QR") { qrImage = MockBackend.sampleQR }.accessibilityIdentifier("useTestQR")
                }
            }
            if qrImage == nil { ErrorText(text: "Upload your payment QR to continue — guests need it to pay you.") }
            Button(busy ? "Creating table…" : "Create table →") { Task { await finalise() } }
                .buttonStyle(NeonButtonStyle()).disabled(qrImage == nil || busy).accessibilityIdentifier("createTable")
        }
    }

    private func setQR(_ pick: PhotosPickerItem?) async {
        guard let pick else { return }
        defer { qrPick = nil }
        guard let data = try? await pick.loadTransferable(type: Data.self), let image = UIImage(data: data),
              let url = ImageTools.qrDataURL(image) else { error = "Couldn't read that QR image. Try a PNG or JPEG."; return }
        qrImage = url
        error = ""
    }

    private func finalise() async {
        guard ReceiptReview(items).valid else { step = 2; return }
        busy = true
        error = ""
        defer { busy = false }
        do {
            let allocated = try SplitMoney.allocateBillItems(items)
            let name = tableName.isEmpty ? "My Table" : tableName
            var created: String?
            for _ in 0..<10 where created == nil {
                let candidate = String(Int.random(in: 1000...9999))
                do {
                    try await model.backend.createTable(code: candidate, items: allocated, name: name, date: tableDate)
                    created = candidate
                } catch BackendError.duplicateCode { continue }
            }
            guard let created else { throw BackendError.message("Could not create table. Please try again.") }
            if let qrImage {
                for attempt in 0..<5 {
                    do { try await model.backend.updateTableQR(code: created, image: qrImage); break } catch {
                        if attempt < 4 { try? await Task.sleep(nanoseconds: 800_000_000) }
                    }
                }
            }
            model.remember(code: created, name: name, date: tableDate)
            items = allocated
            code = created
            step = 4
            Haptics.play(.success)
        } catch {
            self.error = error.localizedDescription
            Haptics.play(.error)
        }
    }
}

struct StepIndicator: View {
    var current: Int
    var body: some View {
        HStack(spacing: 6) {
            ForEach(Array(HostFlowView.steps.enumerated()), id: \.offset) { index, label in
                VStack(spacing: 4) {
                    Text(index < current ? "✓" : "\(index + 1)")
                        .font(Theme.mono(12, medium: true))
                        .frame(width: 26, height: 26)
                        .background(index < current ? Theme.lime : index == current ? Theme.paper : .clear)
                        .foregroundStyle(Theme.ink)
                        .overlay(Circle().stroke(index <= current ? .clear : Theme.inkLight, lineWidth: 1.5))
                        .clipShape(Circle())
                    Text(label).font(Theme.mono(10)).foregroundStyle(index == current ? Theme.paper : Theme.inkFaint)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Step \(current + 1) of 5, \(HostFlowView.steps[current])")
        .accessibilityIdentifier("stepIndicator")
    }
}

struct CameraPicker: UIViewControllerRepresentable {
    var onImage: (UIImage) -> Void
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let image = info[.originalImage] as? UIImage { parent.onImage(image) }
            parent.dismiss()
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { parent.dismiss() }
    }
}

/// Editable bill lines with the same validation as ReceiptItemEditor.jsx.
struct ReceiptItemEditor: View {
    @Binding var items: [BillItem]
    var currency: String
    var onNext: () -> Void
    @State private var attempted = false
    @State private var undo: (item: BillItem, index: Int)?

    var body: some View {
        let review = ReceiptReview(items)
        VStack(alignment: .leading, spacing: 12) {
            Text("Check every line. Mark tax, service charge, discounts and rounding as whole-bill so they're shared fairly.")
                .font(Theme.body(14)).foregroundStyle(Theme.inkFaint)
            ForEach(Array($items.enumerated()), id: \.element.id) { index, $item in
                let errors = review.errors.indices.contains(index) ? review.errors[index] : .init()
                VStack(alignment: .leading, spacing: 8) {
                    HStack(spacing: 8) {
                        TextField("", text: $item.name, prompt: Text("Item name").foregroundStyle(Theme.inkFaint))
                            .font(Theme.body(16)).accessibilityIdentifier("itemName-\(index)")
                        TextField("", text: $item.price, prompt: Text("0.00").foregroundStyle(Theme.inkFaint))
                            .font(Theme.mono(16)).keyboardType(.numbersAndPunctuation).multilineTextAlignment(.trailing)
                            .frame(width: 96).accessibilityIdentifier("itemPrice-\(index)")
                        Button {
                            undo = (item, index)
                            items.remove(at: index)
                            Haptics.play(.medium)
                        } label: { Image(systemName: "trash") }
                            .foregroundStyle(Theme.pink).accessibilityIdentifier("deleteItem-\(index)")
                    }
                    Toggle(isOn: $item.billLevel) { Text("Whole-bill adjustment").font(Theme.body(13)) }
                        .toggleStyle(.switch).tint(Theme.cyan).accessibilityIdentifier("billLevel-\(index)")
                    if attempted || !errors.price.isEmpty && !item.price.isEmpty {
                        ErrorText(text: [errors.name, errors.price].filter { !$0.isEmpty }.joined(separator: " "))
                    }
                }
                .padding(12)
                .foregroundStyle(Theme.paper)
                .background(Theme.inkLight.opacity(0.3))
                .clipShape(RoundedRectangle(cornerRadius: 8))
            }
            if let undo {
                Button("Undo delete \(undo.item.name.isEmpty ? "item" : undo.item.name)") {
                    items.insert(undo.item, at: min(undo.index, items.count))
                    self.undo = nil
                }
                .font(Theme.body(14, weight: "SemiBold")).foregroundStyle(Theme.cyan).accessibilityIdentifier("undoDelete")
                .task { try? await Task.sleep(nanoseconds: 4_000_000_000); self.undo = nil }
            }
            Button { items.append(BillItem(name: "", price: "")) } label: { Label("Add item", systemImage: "plus") }
                .buttonStyle(NeonButtonStyle(color: Theme.cyan, filled: false)).accessibilityIdentifier("addItem")
            HStack {
                Text("Total").font(Theme.mono(13, medium: true)).foregroundStyle(Theme.inkFaint).textCase(.uppercase)
                Spacer()
                Text(review.totalText.map { "\(currency == "MYR" ? "RM" : "\(currency) ")\($0)" } ?? "—")
                    .font(Theme.mono(22, medium: true)).foregroundStyle(Theme.lime).accessibilityIdentifier("itemsTotal")
            }
            if attempted { ErrorText(text: review.totalError) }
            Button("Next →") {
                attempted = true
                if review.valid { onNext() } else { Haptics.play(.error) }
            }
            .buttonStyle(NeonButtonStyle()).accessibilityIdentifier("itemsNext")
        }
    }
}
