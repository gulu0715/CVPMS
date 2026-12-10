import { createClient } from "npm:@supabase/supabase-js@2";

function json(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json(405, { success: false, message: "Method not allowed." });

  try {
    const authorization = req.headers.get("Authorization") ?? "";
    const match = authorization.match(/^Bearer\s+(.+)$/i);
    if (!match) return json(401, { success: false, message: "A signed-in CVPMS session is required." });

    const input = await req.json().catch(() => null);
    if (!input || typeof input !== "object" || Array.isArray(input)) {
      return json(400, { success: false, message: "A JSON object is required." });
    }

    const body = input as Record<string, unknown>;
    const action = String(body.action ?? "register");
    const token = String(body.token ?? "").trim();
    if (!["register", "unregister"].includes(action)) {
      return json(400, { success: false, message: "Unsupported device-token action." });
    }
    if (token.length < 40 || token.length > 4096) {
      return json(400, { success: false, message: "The Firebase device token is invalid." });
    }

    const url = Deno.env.get("SUPABASE_URL");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    if (!url || !serviceRoleKey) throw new Error("Supabase server credentials are unavailable.");

    const admin = createClient(url, serviceRoleKey, {
      auth: { autoRefreshToken: false, persistSession: false },
    });
    const { data: authData, error: authError } = await admin.auth.getUser(match[1]);
    if (authError || !authData.user) {
      return json(401, { success: false, message: "The CVPMS session is invalid." });
    }

    // Only active CVPMS accounts may register a device for private notifications.
    const { data: profile, error: profileError } = await admin
      .from("profiles")
      .select("account_status")
      .eq("id", authData.user.id)
      .maybeSingle();
    if (profileError) throw profileError;
    if (profile?.account_status !== "active") {
      return json(403, { success: false, message: "Only active CVPMS accounts can register a device." });
    }

    const { data: current, error: currentError } = await admin.auth.admin.getUserById(authData.user.id);
    if (currentError || !current.user) throw currentError ?? new Error("Auth user was not found.");

    const appMetadata = current.user.app_metadata ?? {};
    const stored = appMetadata.cvpms_fcm_tokens;
    const currentTokens = Array.isArray(stored)
      ? stored.filter((value: unknown): value is string => typeof value === "string")
      : [];
    const nextTokens = action === "register"
      ? [...currentTokens.filter((value) => value !== token), token].slice(-5)
      : currentTokens.filter((value) => value !== token);

    const { error: updateError } = await admin.auth.admin.updateUserById(authData.user.id, {
      app_metadata: { ...appMetadata, cvpms_fcm_tokens: nextTokens },
    });
    if (updateError) throw updateError;

    return json(200, { success: true, registered: action === "register" });
  } catch (error) {
    console.error("CVPMS device-token operation failed:", error);
    return json(500, { success: false, message: "Device notification registration is temporarily unavailable." });
  }
});
