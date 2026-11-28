import test from "node:test";
import assert from "node:assert/strict";
import { readFile } from "node:fs/promises";

test("Edge Function receipt reader matches the web copy", async () => {
  const web = await readFile(new URL("./receiptOcr.js", import.meta.url), "utf8");
  const edge = await readFile(new URL("../../supabase/functions/_shared/receiptOcr.js", import.meta.url), "utf8");
  assert.equal(edge, web, "Run `npm run sync:edge`.");
});
