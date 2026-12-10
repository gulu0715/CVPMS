import { createClient } from "npm:@supabase/supabase-js@2";

type JsonRecord = Record<string, unknown>;

let cachedGoogleAccessToken = "";
let cachedGoogleTokenExpiresAt = 0;

function json(status: number, body: JsonRecord) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

function base64Url(value: string | Uint8Array): string {
  const bytes = typeof value === "string" ? new TextEncoder().encode(value) : value;
  let binary = "";
  for (const byte of bytes) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/=/g, "").replace(/\+/g, "-").replace(/\//g, "_");
}

async function googleAccessToken(serviceAccount: JsonRecord): Promise<string> {
  if (cachedGoogleAccessToken && Date.now() < cachedGoogleTokenExpiresAt - 60_000) {
    return cachedGoogleAccessToken;
  }

  const clientEmail = String(serviceAccount.client_email ?? "");
  const privateKeyPem = String(serviceAccount.private_key ?? "");
  const tokenUri = String(serviceAccount.token_uri ?? "https://oauth2.googleapis.com/token");
  if (!clientEmail || !privateKeyPem) {
    throw new Error("Firebase service-account JSON is missing client_email or private_key.");
  }

  const derBase64 = privateKeyPem
    .replace("-----BEGIN PRIVATE KEY-----", "")
    .replace("-----END PRIVATE KEY-----", "")
    .replace(/\s/g, "");
  const der = Uint8Array.from(atob(derBase64), (character) => character.charCodeAt(0));
  const key = await crypto.subtle.importKey(
    "pkcs8",
    der,
    { name: "RSASSA-PKCS1-v1_5", hash: "SHA-256" },
    false,
    ["sign"],
  );

  const issuedAt = Math.floor(Date.now() / 1000);
  const header = base64Url(JSON.stringify({ alg: "RS256", typ: "JWT" }));
  const claims = base64Url(JSON.stringify({
    iss: clientEmail,
    scope: "https://www.googleapis.com/auth/firebase.messaging",
    aud: tokenUri,
    iat: issuedAt,
    exp: issuedAt + 3600,
  }));
  const unsigned = header + "." + claims;
  const signature = new Uint8Array(await crypto.subtle.sign(
    "RSASSA-PKCS1-v1_5",
    key,
    new TextEncoder().encode(unsigned),
  ));
  const assertion = unsigned + "." + base64Url(signature);

  const response = await fetch(tokenUri, {
    method: "POST",
    headers: { "Content-Type": "application/x-www-form-urlencoded" },
    body: new URLSearchParams({
      grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer",
      assertion,
    }),
  });
  const tokenData = await response.json().catch(() => ({}));
  if (!response.ok || !tokenData.access_token) {
    console.error("Google OAuth token exchange failed:", response.status, tokenData.error ?? "unknown");
    throw new Error("Unable to authenticate with Firebase Cloud Messaging.");
  }

  cachedGoogleAccessToken = String(tokenData.access_token);
  cachedGoogleTokenExpiresAt = Date.now() + Number(tokenData.expires_in ?? 3600) * 1000;
  return cachedGoogleAccessToken;
}

async function sendToToken(
  projectId: string,
  accessToken: string,
  token: string,
  data: Record<string, string>,
): Promise<"sent" | "invalid" | "failed"> {
  const response = await fetch(
    "https://fcm.googleapis.com/v1/projects/" + encodeURIComponent(projectId) + "/messages:send",
    {
      method: "POST",
      headers: {
        Authorization: "Bearer " + accessToken,
        "Content-Type": "application/json",
      },
      body: JSON.stringify({
        message: {
          token,
          data,
          android: { priority: "HIGH", ttl: "86400s" },
        },
      }),
    },
  );

  if (response.ok) return "sent";
  const errorBody = await response.json().catch(() => ({}));
  const serialized = JSON.stringify(errorBody);
  if (serialized.includes("UNREGISTERED") || (response.status === 404 && serialized.includes("NOT_FOUND"))) {
    return "invalid";
  }
  console.error("FCM delivery failed:", response.status, errorBody?.error?.status ?? "unknown");
  return "failed";
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") return json(405, { success: false, message: "Method not allowed." });

  try {
    // Database Webhooks use a dedicated secret header; no end-user JWT is involved.
    const expectedSecret = Deno.env.get("CVPMS_PUSH_WEBHOOK_SECRET") ?? "";
    const suppliedSecret = req.headers.get("x-cvpms-webhook-secret") ?? "";
    if (expectedSecret.length < 32 || suppliedSecret !== expectedSecret) {
      return json(401, { success: false, message: "Webhook authentication failed." });
    }

    const webhook = await req.json().catch(() => null) as JsonRecord | null;
    if (!webhook || webhook.type !== "INSERT" || webhook.schema !== "public") {
      return json(202, { success: true, skipped: true });
    }

    const table = String(webhook.table ?? "");
    const record = webhook.record as JsonRecord | null;
    if (!record || !["user_notifications", "parcel_notifications"].includes(table)) {
      return json(202, { success: true, skipped: true });
    }

    const supabaseUrl = Deno.env.get("SUPABASE_URL");
    const serviceRoleKey = Deno.env.get("SUPABASE_SERVICE_ROLE_KEY");
    const serviceAccountJson = Deno.env.get("FCM_SERVICE_ACCOUNT_JSON");
    if (!supabaseUrl || !serviceRoleKey || !serviceAccountJson) {
      console.error("Push service is missing its Supabase or FCM service-account configuration.");
      return json(503, { success: false, message: "Push delivery is not configured yet." });
    }

    const admin = createClient(supabaseUrl, serviceRoleKey, {
      auth: { autoRefreshToken: false, persistSession: false },
    });

    let recipientUserId = "";
    let notificationId = "";
    let source = "";
    let relatedEntityId = "";

    if (table === "user_notifications") {
      recipientUserId = String(record.id ?? "");
      notificationId = String(record.user_notifications_id ?? "");
      relatedEntityId = String(record.related_entity_id ?? "");
      source = "USER";
    } else {
      const profileId = String(record.profiles_id ?? "");
      notificationId = String(record.parcel_notifications_id ?? "");
      relatedEntityId = String(record.parcels_id ?? "");
      source = "PARCEL";
      if (profileId) {
        const { data: profile, error } = await admin
          .from("profiles")
          .select("id")
          .eq("profiles_id", profileId)
          .maybeSingle();
        if (error) throw error;
        recipientUserId = String(profile?.id ?? "");
      }
    }

    if (!recipientUserId || !notificationId) return json(202, { success: true, skipped: true });

    const { data: authData, error: authError } = await admin.auth.admin.getUserById(recipientUserId);
    if (authError || !authData.user) return json(202, { success: true, skipped: true });

    const appMetadata = authData.user.app_metadata ?? {};
    const tokens = Array.isArray(appMetadata.cvpms_fcm_tokens)
      ? appMetadata.cvpms_fcm_tokens.filter((value: unknown): value is string => typeof value === "string")
      : [];
    if (tokens.length === 0) return json(200, { success: true, sent: 0 });

    const serviceAccount = JSON.parse(serviceAccountJson) as JsonRecord;
    const projectId = String(serviceAccount.project_id ?? "");
    if (!projectId) throw new Error("Firebase service-account JSON is missing project_id.");
    const accessToken = await googleAccessToken(serviceAccount);

    // Data-only delivery is rendered by CvpmsFirebaseMessagingService so that
    // foreground and background notifications use the same UI and deduplication.
    const data = {
      notification_id: notificationId,
      recipient_user_id: recipientUserId,
      source,
      notification_type: String(record.notification_type ?? ""),
      title: String(record.title ?? "CVPMS update"),
      message: String(record.message ?? "You have a new CVPMS update."),
      related_entity_id: relatedEntityId,
    };

    const results = await Promise.all(tokens.map((token) =>
      sendToToken(projectId, accessToken, token, data)
    ));
    const invalidTokens = tokens.filter((_token, index) => results[index] === "invalid");
    if (invalidTokens.length > 0) {
      const remaining = tokens.filter((token) => !invalidTokens.includes(token));
      const { error: updateError } = await admin.auth.admin.updateUserById(recipientUserId, {
        app_metadata: { ...appMetadata, cvpms_fcm_tokens: remaining },
      });
      if (updateError) console.error("Unable to prune invalid FCM tokens:", updateError.message);
    }

    return json(200, {
      success: results.every((result) => result !== "failed"),
      sent: results.filter((result) => result === "sent").length,
      failed: results.filter((result) => result === "failed").length,
      removed_invalid_tokens: invalidTokens.length,
    });
  } catch (error) {
    console.error("CVPMS push notification webhook failed:", error);
    return json(500, { success: false, message: "Push notification delivery failed." });
  }
});
