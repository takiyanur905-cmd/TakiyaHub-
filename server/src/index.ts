import express, { type NextFunction, type Request, type Response } from "express";
import cors from "cors";
import helmet from "helmet";
import { rateLimit } from "express-rate-limit";
import { createClient, type SupabaseClient } from "@supabase/supabase-js";
import { z } from "zod";

const envSchema = z.object({
  PORT: z.coerce.number().int().positive().default(8080),
  SUPABASE_URL: z.string().url(),
  SUPABASE_ANON_KEY: z.string().min(20),
  FRONTEND_ORIGIN: z.string().url().default("http://localhost:5173")
});
const env = envSchema.parse(process.env);
const app = express();

app.disable("x-powered-by");
app.use(helmet());
app.use(cors({ origin: env.FRONTEND_ORIGIN, credentials: false }));
app.use(express.json({ limit: "32kb" }));
app.use(rateLimit({ windowMs: 60_000, limit: 120, standardHeaders: "draft-7", legacyHeaders: false }));

type AuthenticatedRequest = Request & {
  user?: { id: string; email?: string };
  supabase?: SupabaseClient;
};

function asyncRoute(fn: (req: AuthenticatedRequest, res: Response, next: NextFunction) => Promise<void>) {
  return (req: Request, res: Response, next: NextFunction) =>
    Promise.resolve(fn(req as AuthenticatedRequest, res, next)).catch(next);
}

const requireAuth = asyncRoute(async (req, res, next) => {
  const header = req.header("authorization");
  const token = header?.startsWith("Bearer ") ? header.slice(7) : "";
  if (!token) { res.status(401).json({ error: { code: "UNAUTHENTICATED", message: "Sign in required." } }); return; }

  const client = createClient(env.SUPABASE_URL, env.SUPABASE_ANON_KEY, {
    auth: { persistSession: false, autoRefreshToken: false },
    global: { headers: { Authorization: `Bearer ${token}` } }
  });
  const { data, error } = await client.auth.getUser(token);
  if (error || !data.user) { res.status(401).json({ error: { code: "INVALID_SESSION", message: "Session is invalid or expired." } }); return; }
  req.user = { id: data.user.id, email: data.user.email };
  req.supabase = client;
  next();
});

app.get("/health", (_req, res) => res.json({ ok: true, service: "takiyahub-api" }));

app.get("/api/v1/me", requireAuth, asyncRoute(async (req, res) => {
  const user = req.user!;
  const { data: roles, error } = await req.supabase!.rpc("current_user_roles");
  if (error) {
    res.status(503).json({ error: { code: "ROLE_LOOKUP_UNAVAILABLE", message: "Apply the current-user roles migration before enabling role-based screens." } });
    return;
  }
  res.json({ data: { id: user.id, email: user.email ?? null, roles: roles ?? [] } });
}));

app.get("/api/v1/features", asyncRoute(async (_req, res) => {
  const client = createClient(env.SUPABASE_URL, env.SUPABASE_ANON_KEY, { auth: { persistSession: false } });
  const { data, error } = await client.from("feature_catalog")
    .select("feature_key,serial_no,name")
    .eq("enabled", true)
    .order("serial_no", { ascending: true });
  if (error) {
    res.status(503).json({ error: { code: "FEATURE_CATALOG_UNAVAILABLE", message: "Feature catalog is not available yet." } });
    return;
  }
  res.json({ data: data ?? [] });
}));

app.use((_req, res) => res.status(404).json({ error: { code: "NOT_FOUND", message: "Endpoint not found." } }));
app.use((err: unknown, _req: Request, res: Response, _next: NextFunction) => {
  // Keep internal error details in server logs only; never echo tokens or provider responses.
  console.error("Unhandled API error", err instanceof Error ? err.message : "unknown");
  res.status(500).json({ error: { code: "INTERNAL_ERROR", message: "Unexpected server error." } });
});

app.listen(env.PORT, () => {
  console.log(`TakiyaHub API listening on port ${env.PORT}`);
});
