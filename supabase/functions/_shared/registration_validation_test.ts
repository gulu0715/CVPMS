import {
  isValidEmail,
  isValidUnitAccessKey,
  passwordProblems,
  resolvePublishableKey,
  trustedClientIp,
} from "./registration_validation.ts";

function assert(condition: boolean, message: string): void {
  if (!condition) throw new Error(message);
}

Deno.test("password policy accepts a strong password and reports all missing rules", () => {
  assert(passwordProblems("Resident#2026").length === 0, "strong password should pass");
  assert(passwordProblems("weak").length === 4, "lowercase-only password should fail four rules");
});

Deno.test("email validation trims whitespace and rejects malformed or oversized values", () => {
  assert(isValidEmail(" resident@example.com "), "valid email with whitespace should pass");
  assert(!isValidEmail("resident@"), "malformed email should fail");
  assert(!isValidEmail("a".repeat(250) + "@example.com"), "oversized email should fail");
});

Deno.test("Unit Access Key accepts only 16 or 32 alphanumeric characters", () => {
  assert(isValidUnitAccessKey("a".repeat(16)), "16-character key should pass");
  assert(isValidUnitAccessKey("a".repeat(32)), "32-character key should pass");
  assert(!isValidUnitAccessKey("a".repeat(15)), "15-character key should fail");
  assert(!isValidUnitAccessKey("a".repeat(17)), "17-character key should fail");
  assert(!isValidUnitAccessKey("a".repeat(32) + "!"), "punctuation should fail");
});

Deno.test("client IP prefers the edge-injected Cloudflare address", () => {
  const headers = new Headers({
    "cf-connecting-ip": "203.0.113.20",
    "x-forwarded-for": "198.51.100.10, 203.0.113.8",
    "x-real-ip": "192.0.2.99",
  });
  assert(trustedClientIp(headers) === "203.0.113.20", "Cloudflare address should be trusted");
});

Deno.test("forwarded IP fallback uses only the right-most proxy-appended address", () => {
  const headers = new Headers({ "x-forwarded-for": "198.51.100.10, 203.0.113.8" });
  assert(trustedClientIp(headers) === "203.0.113.8", "right-most forwarded address should be selected");
  assert(trustedClientIp(new Headers({ "x-real-ip": "192.0.2.99" })) === null, "X-Real-IP alone must not be trusted");
});

Deno.test("publishable key-name mapping resolves the environment variable value", () => {
  const key = resolvePublishableKey(
    undefined,
    JSON.stringify({ default: "SUPABASE_PUBLISHABLE_KEY_DEFAULT" }),
    (name) => name === "SUPABASE_PUBLISHABLE_KEY_DEFAULT" ? "sb_publishable_test" : undefined,
  );
  assert(key === "sb_publishable_test", "default key alias should resolve to its environment value");
  assert(resolvePublishableKey("legacy-anon", undefined, () => undefined) === "legacy-anon", "legacy anon key should remain supported");
  assert(resolvePublishableKey(undefined, "{bad-json", () => undefined) === undefined, "invalid key mapping should fail closed");
});
