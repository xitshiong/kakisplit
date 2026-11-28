# KakiSplit 🧾

Split bills lah, no drama.

## Setup

1. Get a Google AI Studio API key at https://aistudio.google.com/apikey for primary receipt scanning with Gemini 2.5 Flash. Eligible accounts can use Google's free tier, subject to quotas and availability. Optionally get an OpenRouter key at https://openrouter.ai for paid Gemini 2.5 Flash Lite fallback.
2. Create a `.env` file in the root:
   ```
   VITE_GEMINI_API_KEY=your_google_ai_studio_key
   VITE_OPENROUTER_API_KEY=your_optional_openrouter_key
   ```
   Gemini is tried first. OpenRouter is used if the Gemini key is missing, or on quota exhaustion, server errors, connection failures or timeouts. After quota exhaustion, Gemini is skipped until the page is reloaded. Either key alone works; without either, items can still be entered manually.

   Vite embeds these keys in the browser bundle; they are not server-side secrets. Restrict keys and set provider quotas/spending limits before deploying publicly.

3. Install and run:
   ```bash
   npm install
   npm run dev
   ```

## Google sign-in

Configure Google Identity Services to start sign-in from KakiSplit instead of the Supabase redirect:

1. In Google Auth Platform → **Branding**, set the app name to **KakiSplit**. In **Clients**, use or create a **Web application** OAuth client.
2. On that client, add each origin serving KakiSplit to **Authorized JavaScript origins**, such as `https://kakisplit.vercel.app` and `http://localhost:3000` for local development. Use origins only, without `/app/` or other paths.
3. In the Supabase dashboard → **Authentication** → **Sign In / Providers** → **Google**, enable the provider and include the web OAuth client ID in **Client IDs**. If using the same client for the existing redirect flow, keep it first in the comma-separated list and keep its client secret in Supabase (never in Vite).
4. Set `VITE_GOOGLE_CLIENT_ID` to the web OAuth client ID in your local `.env` and in Vercel → **Settings** → **Environment Variables**, then restart Vite locally and redeploy on Vercel. If this variable is unset, sign-in uses the existing Supabase OAuth redirect.

## Tests

Use Node.js 22.13+ (on the 22.x LTS line). Run `npm ci` and then `npm test` for the full suite.
Use `npm run test:unit` for Node unit tests, `npm run test:receipt` for the
table receipt OCR and review tests, or `npm run test:ui` for React integration
tests in jsdom. The suite runs without live credentials or network services.
GitHub Actions runs the full suite and the production build on pull requests.

## Deploy to Vercel

1. Push to GitHub
2. Import repo on vercel.com
3. Add `VITE_GEMINI_API_KEY` (primary, free tier where available) and optionally `VITE_OPENROUTER_API_KEY` (paid fallback) in Vercel → Settings → Environment Variables
4. Deploy!
