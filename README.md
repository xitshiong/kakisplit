# KakiSplit 🧾

Split bills lah, no drama.

## Setup

1. Get a Google AI Studio API key at https://aistudio.google.com/apikey for primary receipt scanning with Gemini 2.5 Flash. Eligible accounts can use Google's free tier, subject to quotas and availability. Optionally get an OpenRouter key at https://openrouter.ai for paid Gemini 2.5 Flash Lite fallback.
2. Store them as Supabase secrets and deploy the receipt-scanning Edge Function, which the web and iOS apps both call:
   ```
   supabase secrets set GEMINI_API_KEY=your_google_ai_studio_key OPENROUTER_API_KEY=your_optional_openrouter_key
   supabase functions deploy scan-receipt
   ```
   Gemini is tried first. OpenRouter is used if the Gemini key is missing, or on quota exhaustion, server errors, connection failures or timeouts. Either key alone works; without either, items can still be entered manually. The keys never reach the browser or the app.

   `supabase/functions/_shared/receiptOcr.js` is a copy of `src/lib/receiptOcr.js`; run `npm run sync:edge` after editing it.

The native iOS app lives in [`ios/`](ios/README.md).

## Deploy to Vercel

1. Push to GitHub
2. Import repo on vercel.com
3. Deploy! (receipt-scanning keys live in Supabase, not Vercel)
