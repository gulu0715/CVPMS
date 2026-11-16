import { createClient } from "npm:@supabase/supabase-js@2";

const corsHeaders = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Headers": "authorization, apikey, content-type, x-client-info",
  "Access-Control-Allow-Methods": "POST, OPTIONS",
};

function json(status: number, body: Record<string, unknown>) {
  return new Response(JSON.stringify(body), {
    status,
    headers: { ...corsHeaders, "Content-Type": "application/json" },
  });
}

function env(name: string): string {
  const value = Deno.env.get(name);
  if (!value) throw new Error(`Missing Edge Function environment variable: ${name}`);
  return value;
}

const supabaseUrl = env("SUPABASE_URL");
const serviceRoleKey = env("SUPABASE_SERVICE_ROLE_KEY");
const publishableKey =
  Deno.env.get("SUPABASE_ANON_KEY") ??
  (Deno.env.get("SUPABASE_PUBLISHABLE_KEYS")
    ? JSON.parse(Deno.env.get("SUPABASE_PUBLISHABLE_KEYS")!)["default"]
    : undefined);
if (!publishableKey) throw new Error("No Supabase anon / publishable key is configured.");

const admin = createClient(supabaseUrl, serviceRoleKey, {
  auth: { autoRefreshToken: false, persistSession: false },
});

function passwordProblems(password: string): string[] {
  const problems: string[] = [];
  if (password.length < 8) problems.push("Use at least 8 characters.");
  if (!/[a-z]/.test(password)) problems.push("Add a lowercase letter.");
  if (!/[A-Z]/.test(password)) problems.push("Add an uppercase letter.");
  if (!/[0-9]/.test(password)) problems.push("Add a number.");
  if (!/[^A-Za-z0-9]/.test(password)) problems.push("Add a symbol.");
  return problems;
}

function clientIp(req: Request): string {
  const forwarded = req.headers.get("x-forwarded-for")?.split(",").map((value) => value.trim()).filter(Boolean);
  // In proxy chains, the right-most address is the one appended by the edge proxy.
  return req.headers.get("cf-connecting-ip")?.trim()
    || req.headers.get("x-real-ip")?.trim()
    || forwarded?.at(-1)
    || "unknown";
}

async function enforceKeyAttemptLimit(req: Request): Promise<boolean> {
  const ip = clientIp(req);
  const material = new TextEncoder().encode(`${serviceRoleKey}:${ip}`);
  const digest = await crypto.subtle.digest("SHA-256", material);
  const fingerprint = Array.from(new Uint8Array(digest))
    .map((value) => value.toString(16).padStart(2, "0"))
    .join("");

  const { data, error } = await admin.rpc("consume_unit_access_key_attempt", {
    p_ip_fingerprint: fingerprint,
    p_max_attempts: 60,
    p_window_seconds: 900,
  });
  if (error) {
    console.error("Unit Access Key rate-limit check failed:", error);
    throw new Error("Registration service is temporarily unavailable. Please try again later.");
  }
  return data === true;
}

async function resolveUnitKey(rawKey: string) {
  const key = rawKey.trim();
  if (!key) return null;
  const { data, error } = await admin.rpc("resolve_unit_access_key", {
    p_unit_access_key: key,
  });
  if (error) throw error;
  return Array.isArray(data) && data.length === 1 ? data[0] : null;
}

async function resolveOnly(req: Request, input: Record<string, unknown>) {
  if (!(await enforceKeyAttemptLimit(req))) {
    return json(429, {
      success: false,
      code: "too_many_attempts",
      message: "Too many attempts. Please try again in 15 minutes.",
    });
  }

  const key = String(input.unit_access_key ?? "");
  const unit = await resolveUnitKey(key);
  if (!unit) {
    return json(403, {
      success: false,
      code: "invalid_unit_access_key",
      message: "The Unit Access Key is invalid or unavailable.",
    });
  }

  return json(200, {
    success: true,
    data: {
      unit_id: unit.unit_id,
      block_name: unit.block_name,
      floor_label: unit.floor_label,
      unit_number: unit.unit_number,
    },
  });
}

async function createPasswordSession(email: string, password: string) {
  const response = await fetch(`${supabaseUrl}/auth/v1/token?grant_type=password`, {
    method: "POST",
    headers: {
      apikey: publishableKey,
      "Content-Type": "application/json",
    },
    body: JSON.stringify({ email, password }),
  });
  const data = await response.json().catch(() => ({}));
  if (!response.ok || !data.access_token || !data.refresh_token) {
    console.error("Newly created account could not obtain an app session:", data.error_code ?? data.code ?? response.status);
    throw new Error("The account was created but the app session could not be started. Please sign in.");
  }
  return data;
}

async function registerResident(req: Request, input: Record<string, unknown>) {
  if (!(await enforceKeyAttemptLimit(req))) {
    return json(429, {
      success: false,
      code: "too_many_attempts",
      message: "Too many attempts. Please try again in 15 minutes.",
    });
  }

  const email = String(input.email ?? "").trim().toLowerCase();
  const password = String(input.password ?? "");
  const confirmation = String(input.confirm_password ?? "");
  const fullName = String(input.full_name ?? "").trim();
  const phone = String(input.phone ?? "").trim();
  const accessKey = String(input.unit_access_key ?? "");

  if (!email || !password || !confirmation || !fullName || !phone || !accessKey) {
    return json(400, {
      success: false,
      message: "Name, Email, Phone, Password, Confirm Password and Unit Access Key are required.",
    });
  }
  if (password !== confirmation) {
    return json(422, {
      success: false,
      code: "password_confirmation_mismatch",
      message: "Password and Confirm Password do not match.",
    });
  }
  if (!/^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(email)) {
    return json(400, { success: false, message: "Enter a valid email address." });
  }

  const weakReasons = passwordProblems(password);
  if (weakReasons.length) {
    return json(422, {
      success: false,
      code: "weak_password",
      message: "Password does not meet the required strength.",
      details: weakReasons,
    });
  }

  const unit = await resolveUnitKey(accessKey);
  if (!unit) {
    return json(403, {
      success: false,
      code: "invalid_unit_access_key",
      message: "The Unit Access Key is invalid or unavailable.",
    });
  }

  // Admin createUser with email_confirm=true creates a confirmed Auth identity
  // without sending a confirmation email or requiring an email-verification step.
  const { data: created, error: createError } = await admin.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
    user_metadata: { full_name: fullName, phone },
  });

  if (createError || !created.user?.id) {
    const duplicate = /already|registered|exists/i.test(createError?.message ?? "");
    return json(duplicate ? 409 : 400, {
      success: false,
      code: duplicate ? "account_already_exists" : "account_creation_failed",
      message: duplicate
        ? "An account with this email address already exists."
        : "The account could not be created. Check the details and try again.",
    });
  }

  const userId = created.user.id;
  try {
    const { error: profileError } = await admin
      .from("profiles")
      .update({
        full_name: fullName,
        phone,
        account_status: "active",
      })
      .eq("id", userId);
    if (profileError) throw profileError;

    const { error: membershipError } = await admin.rpc("resident_assign_unit_after_registration", {
      p_user_id: userId,
      p_unit_id: unit.unit_id,
    });
    if (membershipError) throw membershipError;

    // The returned session lets the Resident enter the app immediately.
    const session = await createPasswordSession(email, password);
    return json(200, {
      success: true,
      data: {
        user_id: userId,
        access: session.access_token,
        refresh: session.refresh_token,
        unit: {
          block_name: unit.block_name,
          floor_label: unit.floor_label,
          unit_number: unit.unit_number,
        },
      },
      message: "Registration complete. Your account is active and linked to your Unit.",
    });
  } catch (error) {
    // Auth and Postgres do not share one transaction. Roll back the Auth user if
    // profile, membership or session setup fails so no partial registration remains.
    const { error: deleteError } = await admin.auth.admin.deleteUser(userId);
    if (deleteError) console.error("Registration compensation could not delete the new Auth user:", deleteError);
    console.error("Resident registration failed after Auth user creation:", error);
    return json(500, {
      success: false,
      code: "registration_setup_failed",
      message: "Registration could not be completed. No active account was created; please try again.",
    });
  }
}

async function changeResidentUnit(req: Request, input: Record<string, unknown>) {
  if (!(await enforceKeyAttemptLimit(req))) {
    return json(429, {
      success: false,
      code: "too_many_attempts",
      message: "Too many attempts. Please try again in 15 minutes.",
    });
  }

  const authorization = req.headers.get("Authorization") ?? "";
  const match = authorization.match(/^Bearer\s+(.+)$/i);
  if (!match) return json(401, { success: false, message: "Sign in before changing your Unit." });

  const userClient = createClient(supabaseUrl, publishableKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: userData, error: userError } = await userClient.auth.getUser(match[1]);
  if (userError || !userData.user) {
    return json(401, { success: false, message: "Your session is invalid. Sign in again." });
  }

  const unit = await resolveUnitKey(String(input.unit_access_key ?? ""));
  if (!unit) {
    return json(403, {
      success: false,
      code: "invalid_unit_access_key",
      message: "The Unit Access Key is invalid or unavailable.",
    });
  }

  const { data, error } = await admin.rpc("resident_change_unit_after_key", {
    p_user_id: userData.user.id,
    p_unit_id: unit.unit_id,
  });
  if (error) {
    console.error("Resident Unit change failed:", error);
    return json(400, { success: false, message: "The Unit change could not be completed." });
  }

  return json(200, {
    success: true,
    data: {
      membership_role: data,
      unit: {
        block_name: unit.block_name,
        floor_label: unit.floor_label,
        unit_number: unit.unit_number,
      },
    },
    message: "Your residential Unit has been updated. Your personal history is preserved.",
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json(405, { success: false, message: "Method not allowed." });

  try {
    const input = await req.json().catch(() => ({}));
    const action = String(input.action ?? "register");
    if (action === "resolve_unit") return await resolveOnly(req, input);
    if (action === "register") return await registerResident(req, input);
    if (action === "change_unit") return await changeResidentUnit(req, input);
    return json(400, { success: false, message: "Unknown registration action." });
  } catch (error) {
    console.error("Resident registration request failed:", error);
    return json(500, {
      success: false,
      message: "The registration service is temporarily unavailable. Please try again.",
    });
  }
});
