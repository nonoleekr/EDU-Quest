// Supabase Edge Function: `ai-study-generate`
// Serves EduQuest's rate-limited Free Plan on Gemini 2.5 Flash-Lite with
// JWT verification, atomic Postgres quota reservation, hard kill-switch,
// prompt-injection containment, and fail-closed error handling.

import { createClient } from "https://esm.sh/@supabase/supabase-js@2.49.1";
import {
  DEFAULT_GEMINI_MODEL,
  type EdgeFunctionDeps,
  type GeminiCallResult,
  handleGenerateRequest,
  type QuotaReservation,
  resolveRegisteredUserId,
} from "./logic.ts";

const GEMINI_TIMEOUT_MS = 25_000;

Deno.serve(async (request: Request) => {
  const supabaseUrl = Deno.env.get("SUPABASE_URL") ?? "";
  const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY") ?? "";
  const geminiApiKey = Deno.env.get("GEMINI_API_KEY") ?? "";
  const geminiModel = Deno.env.get("GEMINI_FREE_MODEL") ?? DEFAULT_GEMINI_MODEL;

  const supabaseAdmin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const deps: EdgeFunctionDeps = {
    async verifyUser(jwt: string): Promise<string | null> {
      const { data, error } = await supabaseAdmin.auth.getUser(jwt);
      if (error) return null;
      return resolveRegisteredUserId(data?.user);
    },

    async consumeQuota(userId, inputChars, actionType): Promise<QuotaReservation> {
      const { data, error } = await supabaseAdmin.rpc("consume_free_ai_quota", {
        p_user_id: userId,
        p_input_chars: inputChars,
        p_action_type: actionType,
      });
      if (error || !data) {
        throw new Error(error?.message ?? "Quota reservation failed");
      }
      return data as QuotaReservation;
    },

    async finalizeQuota(ledgerId, status, outputTokens): Promise<void> {
      await supabaseAdmin.rpc("finalize_free_ai_quota", {
        p_ledger_id: ledgerId,
        p_status: status,
        p_output_tokens: outputTokens,
      });
    },

    async callGemini(body: Record<string, unknown>): Promise<GeminiCallResult> {
      if (!geminiApiKey) {
        return { status: 503, errorText: "GEMINI_API_KEY is not configured." };
      }
      const controller = new AbortController();
      const timer = setTimeout(() => controller.abort(), GEMINI_TIMEOUT_MS);
      try {
        const endpoint =
          `https://generativelanguage.googleapis.com/v1beta/models/${geminiModel}:generateContent`;
        const response = await fetch(endpoint, {
          method: "POST",
          headers: {
            "Content-Type": "application/json",
            "x-goog-api-key": geminiApiKey,
          },
          body: JSON.stringify(body),
          signal: controller.signal,
        });

        if (!response.ok) {
          return { status: response.status };
        }
        const json = await response.json();
        const parts = json?.candidates?.[0]?.content?.parts;
        const rawText = Array.isArray(parts)
          ? parts
            .map((p: { text?: unknown }) =>
              typeof p?.text === "string" ? p.text : ""
            )
            .join("\n")
            .trim()
          : "";
        const outputTokens =
          typeof json?.usageMetadata?.candidatesTokenCount === "number"
            ? json.usageMetadata.candidatesTokenCount
            : 0;
        return { status: response.status, rawText, outputTokens };
      } finally {
        clearTimeout(timer);
      }
    },
  };

  return handleGenerateRequest(request, deps);
});
