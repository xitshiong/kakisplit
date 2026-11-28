import PhotosUI
import SwiftUI

struct ProfileView: View {
    @Environment(AppModel.self) private var model
    @State private var pick: PhotosPickerItem?
    @State private var saving = false
    @State private var error = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ScreenHeader(title: model.user == nil ? "Host login" : "Your profile",
                         subtitle: model.user == nil ? "Sign in to save your payment QR and reuse it on every table." : model.user?.email,
                         back: { model.screen = .landing })
            if let user = model.user {
                ReceiptCard {
                    Text(model.profile?.fullName ?? user.name ?? "Host").font(Theme.display(28)).accessibilityIdentifier("profileName")
                    Text("Default payment QR").font(Theme.mono(12, medium: true)).foregroundStyle(Theme.inkFaint).textCase(.uppercase)
                    if let qr = ImageTools.image(fromDataURL: model.profile?.qrURL) {
                        Image(uiImage: qr).resizable().interpolation(.none).scaledToFit().frame(maxHeight: 220)
                            .frame(maxWidth: .infinity).accessibilityIdentifier("defaultQR")
                    } else if let urlString = model.profile?.qrURL, let url = URL(string: urlString) {
                        AsyncImage(url: url) { $0.resizable().scaledToFit() } placeholder: { ProgressView() }
                            .frame(maxHeight: 220).accessibilityIdentifier("defaultQR")
                    } else {
                        Text("No default QR yet. Upload your DuitNow, TNG or bank QR once and every new table uses it.")
                            .font(Theme.body(14)).foregroundStyle(Theme.inkLight)
                    }
                    PhotosPicker(selection: $pick, matching: .images) {
                        Text(saving ? "Saving…" : model.profile?.qrURL == nil ? "Upload QR" : "Replace QR")
                    }
                    .buttonStyle(NeonButtonStyle(color: Theme.ink, filled: false))
                    .disabled(saving)
                    .accessibilityIdentifier("uploadDefaultQR")
                    ErrorText(text: error)
                }
                Button("Sign out") { Task { await model.signOut() } }
                    .buttonStyle(NeonButtonStyle(color: Theme.pink, filled: false)).accessibilityIdentifier("signOut")
            } else {
                SignInButtons()
            }
        }
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task {
                saving = true
                defer { saving = false; pick = nil }
                guard let data = try? await item.loadTransferable(type: Data.self), let image = UIImage(data: data),
                      let qr = ImageTools.qrDataURL(image) else { error = "Couldn't read that image. Try a PNG or JPEG."; return }
                do { try await model.saveDefaultQR(qr); error = ""; Haptics.play(.success) } catch { self.error = error.localizedDescription }
            }
        }
    }
}
