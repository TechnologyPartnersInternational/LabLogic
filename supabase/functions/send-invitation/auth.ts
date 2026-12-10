const DEFAULT_ORIGINS = ["https://envirolab.vercel.app", "http://localhost:8080"];

const ALLOWED_HEADERS =
  "authorization, x-client-info, apikey, content-type, x-supabase-client-platform, x-supabase-client-platform-version, x-supabase-client-runtime, x-supabase-client-runtime-version";

export function allowedOrigins(appUrl?: string | null): string[] {
  const origins = [...DEFAULT_ORIGINS];
  if (appUrl) {
    try {
      const origin = new URL(appUrl).origin;
      if (!origins.includes(origin)) origins.unshift(origin);
    } catch {
      return origins;
    }
  }
  return origins;
}

export function corsHeadersFor(origin: string | null, allowed: string[]): Record<string, string> {
  return {
    "Access-Control-Allow-Origin": origin && allowed.includes(origin) ? origin : allowed[0],
    "Access-Control-Allow-Headers": ALLOWED_HEADERS,
    "Access-Control-Allow-Methods": "POST, OPTIONS",
    "Vary": "Origin",
  };
}

export interface AuthDeps {
  getUserId(authHeader: string): Promise<string | null>;
  getUserOrgId(userId: string): Promise<string | null>;
  isOrgAdmin(userId: string, orgId: string): Promise<boolean>;
}

export type AuthResult =
  | { ok: true; userId: string; orgId: string }
  | { ok: false; status: 401 | 403; error: string };

export async function authorizeLabAdmin(authHeader: string | null, deps: AuthDeps): Promise<AuthResult> {
  const token = authHeader?.startsWith("Bearer ") ? authHeader.slice("Bearer ".length).trim() : "";
  if (!authHeader || !token) return { ok: false, status: 401, error: "Unauthorized" };

  const userId = await deps.getUserId(authHeader);
  if (!userId) return { ok: false, status: 401, error: "Unauthorized" };

  const orgId = await deps.getUserOrgId(userId);
  if (!orgId || !(await deps.isOrgAdmin(userId, orgId))) {
    return { ok: false, status: 403, error: "Only administrators of this laboratory can send invitations" };
  }

  return { ok: true, userId, orgId };
}
