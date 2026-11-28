// Reads receipt photos for the iOS and web apps so Gemini/OpenRouter keys stay server-side.
// Secrets: `supabase secrets set GEMINI_API_KEY=... OPENROUTER_API_KEY=...`
import { scanReceipt } from "../_shared/receiptOcr.js";

const MAX_IMAGE_LENGTH = 12_000_000;
const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, x-client-info, apikey, content-type",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), { status, headers: { ...corsHeaders, "Content-Type": "application/json" } });

Deno.serve(async (req) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json({ error: "Method not allowed" }, 405);

  const body = await req.json().catch(() => null);
  const image = body?.image;
  if (typeof image !== "string" || !/^data:image\/[\w.+-]+;base64,/.test(image) || image.length > MAX_IMAGE_LENGTH) {
    return json({ error: "Send one receipt photo as a base64 image data URL." }, 400);
  }

  try {
    const result = await scanReceipt(image, {
      geminiApiKey: Deno.env.get("GEMINI_API_KEY"),
      openRouterApiKey: Deno.env.get("OPENROUTER_API_KEY"),
    });
    return json(result);
  } catch (error) {
    return json({ error: error instanceof Error ? error.message : "Couldn't scan this receipt." }, 502);
  }
});
