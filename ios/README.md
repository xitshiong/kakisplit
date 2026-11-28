# KakiSplit for iOS

Native SwiftUI app (iOS 17+) with the same host, guest, receipt, QR and table flows as the web app, on the same Supabase project. The web guest page stays at `/app/?table=1234`; with Universal Links those links open the app when it's installed.

## Run on the Simulator (no Apple Developer account needed)

```sh
brew install xcodegen          # only to regenerate the project after editing project.yml
cp ios/Config/Secrets.example.xcconfig ios/Config/Secrets.xcconfig   # fill in Supabase + Google values
open ios/KakiSplit.xcodeproj    # pick an iPhone Simulator and Run
```

Without `Secrets.xcconfig` the app launches but can't reach Supabase.

## Tests

```sh
cd ios
xcodebuild test -project KakiSplit.xcodeproj -scheme KakiSplit \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' CODE_SIGN_IDENTITY=-
```

- `KakiSplitTests`: Swift port of the money, receipt review, payment write and link logic (mirrors `src/lib/*.test.mjs`).
- `KakiSplitUITests`: host manual entry, receipt scan, item validation, guest join/split/pay, Universal Link, sign-in. They launch with `-ui-testing`, which swaps in an in-memory backend seeded with table `4821`.

## Backend pieces

| Piece | Where | What to do |
| --- | --- | --- |
| Receipt scanning | `supabase/functions/scan-receipt` | `supabase functions deploy scan-receipt` and `supabase secrets set GEMINI_API_KEY=… OPENROUTER_API_KEY=…`. Neither app ships provider keys any more. |
| Google sign-in | Google Auth Platform | Create an **iOS** OAuth client for bundle id `app.kakisplit.ios`, put its id in `Secrets.xcconfig`, and add it to Supabase → Auth → Google → Client IDs (next to the web one). |
| Sign in with Apple | Supabase → Auth → Apple | Enable Apple and add `app.kakisplit.ios` as a client id. Needs the Apple Developer account (below). |
| Universal Links | `public/.well-known/apple-app-site-association` | Replace `APPLE_TEAM_ID` with your Team ID and redeploy the web app. |

## Needs an Apple Developer account (later)

Simulator builds work without one. A paid account is needed for:

1. Installing on a real iPhone beyond 7-day free provisioning, and TestFlight / App Store.
2. The Sign in with Apple and Associated Domains capabilities (set `DEVELOPMENT_TEAM` in `Secrets.xcconfig`).
3. Your Team ID in the apple-app-site-association file.

## Native replacements

| Web | iOS |
| --- | --- |
| Google Identity Services | GoogleSignIn SDK → `signInWithIdToken` |
| — | Sign in with Apple → `signInWithIdToken` |
| `Notification` / service worker | `UNUserNotificationCenter` local notifications ("Incoming Payment!") |
| `navigator.vibrate` | UIKit feedback generators |
| File input + canvas resize | PhotosPicker / camera + `UIGraphicsImageRenderer` |
| `localStorage` (`ks_tables`, `ks_currency`) | `UserDefaults` |
