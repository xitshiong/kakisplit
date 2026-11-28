import SwiftUI

struct RootView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        ZStack {
            Theme.ink.ignoresSafeArea()
            ScrollView {
                Group {
                    switch model.screen {
                    case .landing: LandingView()
                    case .host: HostFlowView()
                    case .hostReturn(let code): HostReturnView(code: code)
                    case .guestCode: GuestCodeView()
                    case .guest(let session): GuestView(session: session).id(session.code)
                    case .profile: ProfileView()
                    case .notFound(let code): NotFoundView(code: code)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 16)
            }
            .scrollDismissesKeyboard(.interactively)
            .safeAreaInset(edge: .top, spacing: 0) { Color.clear.frame(height: 0).background(Theme.ink) }
            if model.joining { ProgressView().tint(Theme.lime).accessibilityIdentifier("joining") }
        }
        .preferredColorScheme(.dark)
        .animation(.easeOut(duration: 0.2), value: model.screen)
    }
}

struct LandingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        VStack(alignment: .leading, spacing: 28) {
            HStack {
                Image("Logo").resizable().scaledToFit().frame(height: 36).padding(4)
                    .background(Theme.paper, in: RoundedRectangle(cornerRadius: 6)).accessibilityLabel("KakiSplit")
                Spacer()
                if let user = model.user {
                    Button { model.screen = .profile } label: {
                        Label(model.profile?.fullName ?? user.name ?? "Profile", systemImage: "person.crop.circle.fill")
                            .font(Theme.mono(13, medium: true)).lineLimit(1)
                    }
                    .foregroundStyle(Theme.lime)
                    .accessibilityIdentifier("profileButton")
                } else {
                    Button("Host Login") { model.screen = .profile }
                        .font(Theme.mono(13, medium: true))
                        .padding(.horizontal, 14).padding(.vertical, 8)
                        .overlay(Capsule().stroke(Theme.cyan, lineWidth: 1.5))
                        .foregroundStyle(Theme.cyan)
                        .accessibilityIdentifier("hostLogin")
                }
            }

            VStack(alignment: .leading, spacing: 10) {
                (Text("Split bills lah,\n").foregroundStyle(Theme.paper) + Text("no drama.").foregroundStyle(Theme.pink))
                    .font(Theme.display(56, black: true))
                    .textCase(.uppercase)
                    .accessibilityIdentifier("hero")
                Text("Snap a receipt. Share a code.\nEveryone pays their exact share — no drama.")
                    .font(Theme.body(16)).foregroundStyle(Theme.inkFaint)
            }

            HStack(spacing: 10) {
                ForEach(AppModel.currencies, id: \.self) { code in
                    Button(code) { model.currency = code; Haptics.play(.selection) }
                        .font(Theme.mono(14, medium: true))
                        .padding(.horizontal, 16).padding(.vertical, 8)
                        .background(model.currency == code ? Theme.lime : .clear)
                        .foregroundStyle(model.currency == code ? Theme.ink : Theme.paper)
                        .overlay(Capsule().stroke(model.currency == code ? Theme.lime : Theme.inkLight, lineWidth: 1.5))
                        .clipShape(Capsule())
                        .accessibilityIdentifier("currency-\(code)")
                        .accessibilityAddTraits(model.currency == code ? .isSelected : [])
                }
            }

            VStack(spacing: 12) {
                Button("🧾 Host a Table") { model.screen = .host }
                    .buttonStyle(NeonButtonStyle(color: Theme.lime)).accessibilityIdentifier("hostTable")
                Button("👥 Join as Guest") { model.screen = .guestCode }
                    .buttonStyle(NeonButtonStyle(color: Theme.cyan, filled: false)).accessibilityIdentifier("joinGuest")
            }

            ReceiptCard {
                Text("How it works").font(Theme.display(24)).textCase(.uppercase).accessibilityIdentifier("howItWorks")
                HowStep(number: "01", title: "Snap the receipt", detail: "AI reads every line item in seconds. Edit anything it misses.")
                HowStep(number: "02", title: "Share the code", detail: "Guests pick their items and split shared dishes.")
                HowStep(number: "03", title: "Settle up",
                        detail: "Everyone scans your \(model.currency == "MYR" ? "DuitNow " : "")QR and pays their exact share.")
            }

            if !model.savedTables.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    Text("Your tables").font(Theme.display(24)).foregroundStyle(Theme.paper).textCase(.uppercase)
                    ForEach(model.savedTables) { table in
                        Button { model.screen = .hostReturn(code: table.code) } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(table.name ?? "My Table").font(Theme.body(16, weight: "SemiBold"))
                                    Text(TableDates.format(table.date)).font(Theme.mono(12)).foregroundStyle(Theme.inkFaint)
                                }
                                Spacer()
                                Text(table.code).font(Theme.mono(20, medium: true)).foregroundStyle(Theme.lime)
                            }
                            .padding(14)
                            .background(Theme.inkLight.opacity(0.35))
                            .clipShape(RoundedRectangle(cornerRadius: 8))
                        }
                        .foregroundStyle(Theme.paper)
                        .accessibilityIdentifier("savedTable-\(table.code)")
                    }
                }
            }
        }
    }
}

private struct HowStep: View {
    var number: String, title: String, detail: String
    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Text(number).font(Theme.mono(14, medium: true)).foregroundStyle(Theme.pink)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(Theme.body(16, weight: "Bold"))
                Text(detail).font(Theme.body(14)).foregroundStyle(Theme.inkLight)
            }
        }
    }
}

struct NotFoundView: View {
    @Environment(AppModel.self) private var model
    var code: String
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            ScreenHeader(title: "Table not found", subtitle: "Table \(code) doesn't exist or has been concluded. Check the code with your host.")
            Button("Try another code") { model.screen = .guestCode }.buttonStyle(NeonButtonStyle(color: Theme.cyan))
            Button("Back to home") { model.screen = .landing }.buttonStyle(NeonButtonStyle(color: Theme.paper, filled: false))
        }
        .accessibilityIdentifier("notFound")
    }
}
