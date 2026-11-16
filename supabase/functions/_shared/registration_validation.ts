export function passwordProblems(password: string): string[] {
  const problems: string[] = [];
  if (password.length < 8) problems.push("Use at least 8 characters.");
  if (!/[a-z]/.test(password)) problems.push("Add a lowercase letter.");
  if (!/[A-Z]/.test(password)) problems.push("Add an uppercase letter.");
  if (!/[0-9]/.test(password)) problems.push("Add a number.");
  if (!/[^A-Za-z0-9]/.test(password)) problems.push("Add a symbol.");
  return problems;
}

export function isValidEmail(value: string): boolean {
  const email = value.trim();
  return email.length <= 254 && /^[^\\s@]+@[^\\s@]+\\.[^\\s@]+$/.test(email);
}

export function isValidUnitAccessKey(value: string): boolean {
  const key = value.trim();
  return /^[A-Za-z0-9]{16}(?:[A-Za-z0-9]{16})?$/.test(key);
}

/**
 * Prefer the Cloudflare client address injected by the edge proxy. If unavailable,
 * use the right-most X-Forwarded-For value appended by the proxy. Never trust
 * X-Real-IP because clients can supply that header themselves.
 */
export function trustedClientIp(headers: Headers): string | null {
  const cloudflareIp = headers.get("cf-connecting-ip")?.trim();
  if (cloudflareIp) return cloudflareIp;

  const forwarded = headers.get("x-forwarded-for")
    ?.split(",")
    .map((value) => value.trim())
    .filter(Boolean);
  return forwarded?.at(-1) || null;
}

export function resolvePublishableKey(
  legacyAnonKey: string | undefined,
  publishableKeyNamesJson: string | undefined,
  getEnv: (name: string) => string | undefined,
): string | undefined {
  if (legacyAnonKey?.trim()) return legacyAnonKey.trim();
  if (!publishableKeyNamesJson) return undefined;

  try {
    const names = JSON.parse(publishableKeyNamesJson) as Record<string, unknown>;
    const defaultName = names.default;
    if (typeof defaultName !== "string" || !defaultName.trim()) return undefined;
    return getEnv(defaultName.trim())?.trim() || undefined;
  } catch {
    return undefined;
  }
}
