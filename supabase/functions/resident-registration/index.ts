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

async function resolveUnitKey(rawKey: string) {
  const key = rawKey.trim();
  if (!key) return null;
  const { data, error } = await admin.rpc("resolve_unit_access_key", {
    p_unit_access_key: key,
  });
  if (error) throw error;
  return Array.isArray(data) && data.length === 1 ? data[0] : null;
}

async function resolveOnly(input: Record<string, unknown>) {
  const key = String(input.unit_access_key ?? "");
  const unit = await resolveUnitKey(key);
  if (!unit) {
    return json(403, {
      success: false,
      code: "invalid_unit_access_key",
      message: "The Unit Access Key is invalid, revoked, or its Unit is unavailable.",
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

async function registerResident(input: Record<string, unknown>) {
  const email = String(input.email ?? "").trim().toLowerCase();
  const password = String(input.password ?? "");
  const fullName = String(input.full_name ?? "").trim();
  const phone = String(input.phone ?? "").trim();
  const accessKey = String(input.unit_access_key ?? "");

  if (!email || !password || !fullName || !accessKey) {
    return json(400, { success: false, message: "Complete all required registration fields." });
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
      message: "The Unit Access Key is invalid, revoked, or its Unit is unavailable.",
    });
  }

  // Continue through the public Auth signup endpoint so configured confirmation
  // behavior and email templates remain unchanged.
  const signupResponse = await fetch(`${supabaseUrl}/auth/v1/signup`, {
    method: "POST",
    headers: { apikey: publishableKey, "Content-Type": "application/json" },
    body: JSON.stringify({
      email,
      password,
      data: { full_name: fullName, ...(phone ? { phone } : {}) },
    }),
  });
  const signupData = await signupResponse.json().catch(() => ({}));
  if (!signupResponse.ok) {
    const message = signupData.msg ?? signupData.message ??
      signupData.error_description ?? signupData.error ??
      "Registration was rejected by Supabase Auth.";
    return json(signupResponse.status, {
      success: false,
      code: signupData.code ?? "signup_failed",
      message: String(message),
      details: signupData.weak_password?.reasons ?? signupData.details ?? [],
    });
  }

  const userId = signupData.user?.id ?? signupData.id;
  if (!userId) {
    return json(502, { success: false, message: "Supabase Auth did not return the new account ID." });
  }

  try {
    const { error: profileError } = await admin
      .from("profiles")
      .update({ account_status: "active" })
      .eq("id", userId);
    if (profileError) throw profileError;

    // Locks the Unit and assigns Primary/Member inside one database transaction.
    const { error: membershipError } = await admin.rpc("resident_assign_unit_after_registration", {
      p_user_id: userId,
      p_unit_id: unit.unit_id,
    });
    if (membershipError) throw membershipError;
  } catch (error) {
    await admin.auth.admin.deleteUser(userId);
    throw error;
  }

  return json(200, {
    success: true,
    data: {
      user_id: userId,
      unit: {
        block_name: unit.block_name,
        floor_label: unit.floor_label,
        unit_number: unit.unit_number,
      },
      confirmation_required: !signupData.access_token,
      ...(signupData.access_token ? { access: signupData.access_token } : {}),
      ...(signupData.refresh_token ? { refresh: signupData.refresh_token } : {}),
    },
    message: signupData.access_token
      ? "Registration complete. Your individual account is linked to the confirmed Unit."
      : "Registration complete. Verify your email if requested, then sign in. Your Unit membership is already created.",
  });
}

async function changeResidentUnit(req: Request, input: Record<string, unknown>) {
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
    return json(403, { success: false, code: "invalid_unit_access_key", message: "The Unit Access Key is invalid or unavailable." });
  }

  const { data, error } = await admin.rpc("resident_change_unit_after_key", {
    p_user_id: userData.user.id,
    p_unit_id: unit.unit_id,
  });
  if (error) throw error;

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
    message: "Your residential Unit and household access have been updated.",
  });
}

Deno.serve(async (req: Request) => {
  if (req.method === "OPTIONS") return new Response("ok", { headers: corsHeaders });
  if (req.method !== "POST") return json(405, { success: false, message: "Method not allowed." });

  try {
    const input = await req.json().catch(() => ({}));
    const action = String(input.action ?? "register");
    if (action === "resolve_unit") return await resolveOnly(input);
    if (action === "register") return await registerResident(input);
    if (action === "change_unit") return await changeResidentUnit(req, input);
    return json(400, { success: false, message: "Unknown registration action." });
  } catch (error) {
    const message = error instanceof Error ? error.message : "Unexpected registration error.";
    return json(500, { success: false, message });
  }
});
