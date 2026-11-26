import { createClient } from "npm:@supabase/supabase-js@2";
import {
  isValidEmail,
  isValidUnitAccessKey,
  passwordProblems,
  resolvePublishableKey,
  trustedClientIp,
} from "../_shared/registration_validation.ts";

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
const publishableKey: string = resolvePublishableKey(
  Deno.env.get("SUPABASE_ANON_KEY"),
  Deno.env.get("SUPABASE_PUBLISHABLE_KEYS"),
  (name) => Deno.env.get(name),
) ?? "";
if (!publishableKey) throw new Error("No Supabase anon / publishable key is configured.");

const admin = createClient(supabaseUrl, serviceRoleKey, {
  auth: { autoRefreshToken: false, persistSession: false },
});

function clientIp(req: Request): string {
  // Do not trust client-controlled X-Real-IP. The proxy-injected address is required.
  const address = trustedClientIp(req.headers);
  if (!address) throw new Error("Trusted client IP is unavailable; registration is temporarily unavailable.");
  return address;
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
  // Avoid expensive bcrypt scans for values that cannot be valid generated Unit Keys.
  if (!isValidUnitAccessKey(key)) return null;
  const { data, error } = await admin.rpc("resolve_unit_access_key", {
    p_unit_access_key: key,
  });
  if (error) throw error;
  return Array.isArray(data) && data.length === 1 ? data[0] : null;
}

async function resolveOnly(req: Request, input: Record<string, unknown>) {
  if (!(await enforceKeyAttemptLimit(req))) {
    stageLog(registrationStage, "rejected");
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
      residential_units_id: unit.residential_units_id,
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
  let registrationStage = "rate_limit";
  const stageLog = (stage: string, outcome: string, detail?: Record<string, unknown>) => {
    console.info(JSON.stringify({ event: "CVPMS_REGISTRATION_STAGE", stage, outcome, ...detail }));
  };
  stageLog(registrationStage, "start");
  if (!(await enforceKeyAttemptLimit(req))) {
    return json(429, {
      success: false,
      code: "too_many_attempts",
      message: "Too many attempts. Please try again in 15 minutes.",
    });
  }

  stageLog(registrationStage, "ok");
  registrationStage = "input_validation";
  stageLog(registrationStage, "start");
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
  if (!isValidEmail(email)) {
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

  stageLog(registrationStage, "ok");
  registrationStage = "unit_key_resolution";
  stageLog(registrationStage, "start");
  const unit = await resolveUnitKey(accessKey);
  if (!unit) {
    return json(403, {
      success: false,
      code: "invalid_unit_access_key",
      message: "The Unit Access Key is invalid or unavailable.",
    });
  }

  stageLog(registrationStage, "ok");
  registrationStage = "auth_admin_create_user";
  stageLog(registrationStage, "start");

  // Admin createUser with email_confirm=true creates a confirmed Auth identity
  // without sending a confirmation email or requiring an email-verification step.
  const { data: created, error: createError } = await admin.auth.admin.createUser({
    email,
    password,
    email_confirm: true,
    user_metadata: { full_name: fullName, phone },
  });

  if (createError || !created.user?.id) {
    stageLog(registrationStage, "error", { message: createError?.message ?? "Auth returned no user id", status: createError?.status ?? null, code: createError?.code ?? null });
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
  stageLog(registrationStage, "ok");
  registrationStage = "profile_upsert";
  try {
    stageLog(registrationStage, "start");
    // Upsert handles both the normal Auth profile trigger and installations where
    // the trigger did not create a row. The role is assigned by this trusted server
    // path, never from user_metadata or a client-supplied role.
    const { data: profile, error: profileError } = await admin
      .from("profiles")
      .upsert({
        id: userId,
        full_name: fullName,
        phone,
        app_role: "resident",
        account_status: "active",
      }, { onConflict: "id" })
      .select("id,app_role,account_status")
      .single();
    if (profileError) throw profileError;
    stageLog(registrationStage, "ok", { app_role: profile.app_role, account_status: profile.account_status });
    registrationStage = "membership_rpc";
    stageLog(registrationStage, "start");
    if (profile.app_role !== "resident" || profile.account_status !== "active") {
      throw new Error("Resident profile could not be activated safely.");
    }

    const { error: membershipError } = await admin.rpc("resident_assign_unit_after_registration", {
      p_user_id: userId,
      p_residential_units_id: unit.residential_units_id,
    });
    if (membershipError) throw membershipError;
    stageLog(registrationStage, "ok");
    registrationStage = "password_session";
    stageLog(registrationStage, "start");

    // The returned session lets the Resident enter the app immediately.
    const session = await createPasswordSession(email, password);
    stageLog(registrationStage, "ok");
    stageLog("registration", "complete");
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
    stageLog(registrationStage, "error", {
      name: error instanceof Error ? error.name : "UnknownError",
      message: error instanceof Error ? error.message : String(error),
      code: (error as { code?: string })?.code ?? null,
      status: (error as { status?: number })?.status ?? null,
    });
    // Auth and Postgres do not share one transaction. Roll back the Auth user if
    // profile, membership or session setup fails so no partial registration remains.
    const { error: deleteError } = await admin.auth.admin.deleteUser(userId);
    console.error("Resident registration failed after Auth user creation:", error);
    if (deleteError) {
      console.error("Registration compensation could not delete the new Auth user:", deleteError);
      return json(500, {
        success: false,
        code: "registration_cleanup_incomplete",
        message: "Registration could not be completed and account cleanup could not be confirmed. Contact support before retrying.",
      });
    }
    return json(500, {
      success: false,
      code: "registration_setup_failed",
      message: "Registration could not be completed. The incomplete account was removed; please try again.",
    });
  }
}


async function changePassword(req: Request, input: Record<string, unknown>) {
  const authorization = req.headers.get("Authorization") ?? "";
  const match = authorization.match(/^Bearer\s+(.+)$/i);
  if (!match) {
    return json(401, { success: false, code: "session_required", message: "Sign in before changing your password." });
  }

  const oldPassword = String(input.old_password ?? "");
  const newPassword = String(input.new_password ?? "");
  if (!oldPassword || !newPassword) {
    return json(400, { success: false, message: "Current and new passwords are required." });
  }

  const weakReasons = passwordProblems(newPassword);
  if (weakReasons.length > 0) {
    return json(422, {
      success: false,
      code: "weak_password",
      message: "Password does not meet the required strength.",
      details: weakReasons,
    });
  }

  const userClient = createClient(supabaseUrl, publishableKey, {
    auth: { autoRefreshToken: false, persistSession: false },
  });
  const { data: userData, error: userError } = await userClient.auth.getUser(match[1]);
  if (userError || !userData.user?.email) {
    return json(401, { success: false, code: "invalid_session", message: "Your session is invalid. Sign in again." });
  }

  const { data: profile, error: profileError } = await admin
    .from("profiles")
    .select("account_status")
    .eq("id", userData.user.id)
    .maybeSingle();
  if (profileError) {
    console.error("Password change profile lookup failed:", profileError);
    return json(500, { success: false, message: "Password change is temporarily unavailable." });
  }
  if (profile?.account_status !== "active") {
    return json(403, { success: false, code: "account_not_active", message: "Only active accounts can change their password." });
  }

  // Re-authenticate with the password the caller already knows. No password
  // reset email, SMS, or anonymous reset token is generated by this operation.
  const { data: reauthenticated, error: reauthError } = await userClient.auth.signInWithPassword({
    email: userData.user.email,
    password: oldPassword,
  });
  if (reauthError || !reauthenticated.user?.id || reauthenticated.user.id !== userData.user.id ||
      !reauthenticated.session?.access_token || !reauthenticated.session.refresh_token) {
    return json(401, {
      success: false,
      code: "invalid_current_password",
      message: "The current password is incorrect. No changes were made.",
    });
  }

  const { error: updateError } = await admin.auth.admin.updateUserById(userData.user.id, {
    password: newPassword,
  });
  if (updateError) {
    console.error("Password change update failed:", updateError.message);
    return json(400, { success: false, message: "The new password could not be saved. Please try again." });
  }

  return json(200, {
    success: true,
    data: {
      access: reauthenticated.session.access_token,
      refresh: reauthenticated.session.refresh_token,
    },
    message: "Password updated successfully.",
  });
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
    p_residential_units_id: unit.residential_units_id,
  });
  if (error) {
    console.error("Resident Unit change failed:", error);
    return json(400, { success: false, message: "The Unit change could not be completed." });
  }

  return json(200, {
    success: true,
    data: {
      membership_status: data,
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
    const contentLength = Number(req.headers.get("content-length") ?? "0");
    if (Number.isFinite(contentLength) && contentLength > 16_384) {
      return json(413, { success: false, message: "Request body is too large." });
    }
    // Enforce the cap on actual bytes as well: chunked requests can omit or lie
    // about Content-Length, so the header alone is not a safe memory limit.
    const rawBody = await req.text();
    if (new TextEncoder().encode(rawBody).byteLength > 16_384) {
      return json(413, { success: false, message: "Request body is too large." });
    }
    const parsed = (() => {
      try { return JSON.parse(rawBody); } catch { return null; }
    })();
    if (!parsed || typeof parsed !== "object" || Array.isArray(parsed)) {
      return json(400, { success: false, message: "A JSON object is required." });
    }
    const input = parsed as Record<string, unknown>;
    const action = String(input.action ?? "register");
    if (action === "resolve_unit") return await resolveOnly(req, input);
    if (action === "register") return await registerResident(req, input);
    if (action === "change_unit") return await changeResidentUnit(req, input);
    if (action === "change_password") return await changePassword(req, input);
    return json(400, { success: false, message: "Unknown registration action." });
  } catch (error) {
    console.error("Resident registration request failed:", error);
    return json(500, {
      success: false,
      message: "The registration service is temporarily unavailable. Please try again.",
    });
  }
});
