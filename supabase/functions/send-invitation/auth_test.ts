import { assertEquals } from "https://deno.land/std@0.190.0/testing/asserts.ts";
import { allowedOrigins, type AuthDeps, authorizeLabAdmin, corsHeadersFor } from "./auth.ts";

const ADMIN = "admin-user";
const MEMBER = "member-user";
const MOVED_ADMIN = "admin-of-other-lab";
const LAB_A = "lab-a";
const LAB_B = "lab-b";

const tokens: Record<string, string> = {
  "Bearer admin-token": ADMIN,
  "Bearer member-token": MEMBER,
  "Bearer moved-admin-token": MOVED_ADMIN,
};
const profileOrg: Record<string, string> = { [ADMIN]: LAB_A, [MEMBER]: LAB_A, [MOVED_ADMIN]: LAB_B };
const adminOf: Record<string, string[]> = { [ADMIN]: [LAB_A], [MOVED_ADMIN]: [LAB_A] };

const deps: AuthDeps = {
  getUserId: (header) => Promise.resolve(tokens[header] ?? null),
  getUserOrgId: (userId) => Promise.resolve(profileOrg[userId] ?? null),
  isOrgAdmin: (userId, orgId) => Promise.resolve((adminOf[userId] ?? []).includes(orgId)),
};

Deno.test("SEC-04: no token is refused with 401", async () => {
  assertEquals(await authorizeLabAdmin(null, deps), { ok: false, status: 401, error: "Unauthorized" });
  assertEquals(await authorizeLabAdmin("Bearer ", deps), { ok: false, status: 401, error: "Unauthorized" });
  assertEquals(await authorizeLabAdmin("Basic abc", deps), { ok: false, status: 401, error: "Unauthorized" });
});

Deno.test("SEC-04: an invalid token is refused with 401", async () => {
  const result = await authorizeLabAdmin("Bearer forged-token", deps);
  assertEquals(result.ok ? 200 : result.status, 401);
});

Deno.test("SEC-04: a non-administrator is refused with 403", async () => {
  const result = await authorizeLabAdmin("Bearer member-token", deps);
  assertEquals(result.ok ? 200 : result.status, 403);
});

Deno.test("SEC-04: an administrator of another laboratory is refused with 403", async () => {
  const result = await authorizeLabAdmin("Bearer moved-admin-token", deps);
  assertEquals(result.ok ? 200 : result.status, 403);
});

Deno.test("SEC-04: an administrator of the laboratory is allowed", async () => {
  assertEquals(await authorizeLabAdmin("Bearer admin-token", deps), { ok: true, userId: ADMIN, orgId: LAB_A });
});

Deno.test("CORS allows only the app and local development origins", () => {
  const origins = allowedOrigins(undefined);
  assertEquals(corsHeadersFor("https://envirolab.vercel.app", origins)["Access-Control-Allow-Origin"], "https://envirolab.vercel.app");
  assertEquals(corsHeadersFor("http://localhost:8080", origins)["Access-Control-Allow-Origin"], "http://localhost:8080");
  assertEquals(corsHeadersFor("https://evil.example", origins)["Access-Control-Allow-Origin"], "https://envirolab.vercel.app");
  assertEquals(corsHeadersFor(null, origins)["Access-Control-Allow-Origin"], "https://envirolab.vercel.app");
});

Deno.test("CORS adds the APP_URL origin", () => {
  const origins = allowedOrigins("https://lablogic.example/app/");
  assertEquals(corsHeadersFor("https://lablogic.example", origins)["Access-Control-Allow-Origin"], "https://lablogic.example");
  assertEquals(allowedOrigins("not a url"), ["https://envirolab.vercel.app", "http://localhost:8080"]);
});
