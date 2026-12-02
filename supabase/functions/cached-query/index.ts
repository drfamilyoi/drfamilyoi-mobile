import { createClient, type SupabaseClient } from "npm:@supabase/supabase-js@2";
import { Redis } from "npm:@upstash/redis@1.34.3";

const CACHE_TTL_SECONDS = {
  DRUG_SEARCH: 900,
  DRUG_DETAIL: 1800,
  USER_MEDICATION_PLANS: 120,
} as const;

const CACHE_KEY_PREFIX = "dfoi:v1";
const MIN_QUERY_LENGTH = 2;
const MAX_PAGE_LIMIT = 50;
const REDIS_TIMEOUT_MS = 1500;

type CacheAction =
  | "drug_search"
  | "drug_detail"
  | "user_medication_plans"
  | "invalidate_user_plans";

interface CacheRequest {
  action: CacheAction;
  params?: Record<string, unknown>;
}

const getRequiredEnv = (key: string): string => {
  const value = Deno.env.get(key);
  if (!value) throw new Error(`Missing required environment variable: ${key}`);
  return value;
};

// Upstash REST works over HTTPS, avoiding TCP pool exhaustion in Deno serverless isolates.
const createRedisClient = (): Redis | null => {
  const url = Deno.env.get("UPSTASH_REDIS_REST_URL");
  const token = Deno.env.get("UPSTASH_REDIS_REST_TOKEN");
  if (!url || !token) return null;
  return new Redis({ url, token });
};

const redis = createRedisClient();

const withTimeout = <T>(promise: Promise<T>, ms: number): Promise<T> =>
  Promise.race([
    promise,
    new Promise<never>((_, reject) =>
      setTimeout(() => reject(new Error("Redis operation timed out")), ms)
    ),
  ]);

// Fail-open on Redis outages so clinical/medication reads still fall back to Supabase.
async function safeRedisGet<T>(key: string): Promise<T | null> {
  if (!redis) return null;
  try {
    return await withTimeout(redis.get<T>(key), REDIS_TIMEOUT_MS);
  } catch (err) {
    console.error("[redis-cache] GET failed, falling back to Supabase:", err);
    return null;
  }
}

async function safeRedisSet(key: string, value: unknown, ttlSeconds: number): Promise<void> {
  if (!redis) return;
  try {
    await withTimeout(redis.set(key, value, { ex: ttlSeconds }), REDIS_TIMEOUT_MS);
  } catch (err) {
    console.error("[redis-cache] SET failed:", err);
  }
}

async function safeRedisDel(key: string): Promise<void> {
  if (!redis) return;
  try {
    await withTimeout(redis.del(key), REDIS_TIMEOUT_MS);
  } catch (err) {
    console.error("[redis-cache] DEL failed:", err);
  }
}

const jsonResponse = (
  status: number,
  body: unknown,
  cacheStatus: "HIT" | "MISS" | "BYPASS" = "BYPASS",
): Response =>
  new Response(JSON.stringify(body), {
    status,
    headers: {
      "Content-Type": "application/json",
      "X-Cache": cacheStatus,
    },
  });

async function executeCached<T>(
  cacheKey: string,
  ttlSeconds: number,
  fetcher: () => Promise<T>,
): Promise<{ data: T; cacheStatus: "HIT" | "MISS" }> {
  const cached = await safeRedisGet<T>(cacheKey);
  if (cached !== null) {
    return { data: cached, cacheStatus: "HIT" };
  }

  const fresh = await fetcher();
  await safeRedisSet(cacheKey, fresh, ttlSeconds);
  return { data: fresh, cacheStatus: "MISS" };
}

async function handleAction(
  supabase: SupabaseClient,
  userId: string,
  payload: CacheRequest,
): Promise<Response> {
  const params = payload.params ?? {};

  switch (payload.action) {
    case "drug_search": {
      const rawQuery = typeof params.query === "string" ? params.query.trim() : "";
      const limit = Number(params.limit ?? 20);
      const offset = Number(params.offset ?? 0);

      if (rawQuery.length < MIN_QUERY_LENGTH) {
        return jsonResponse(400, { error: "Query must be at least 2 characters" });
      }
      if (!Number.isInteger(limit) || limit < 1 || limit > MAX_PAGE_LIMIT) {
        return jsonResponse(400, { error: "Limit must be an integer between 1 and 50" });
      }
      if (!Number.isInteger(offset) || offset < 0) {
        return jsonResponse(400, { error: "Offset must be a non-negative integer" });
      }

      const key = `${CACHE_KEY_PREFIX}:public:drug_search:${rawQuery.toLowerCase()}:${limit}:${offset}`;
      const { data, cacheStatus } = await executeCached(
        key,
        CACHE_TTL_SECONDS.DRUG_SEARCH,
        async () => {
          const { data: rows, error } = await supabase.rpc(
            "search_drug_dictionary_with_packaging",
            { p_query: rawQuery, p_limit: limit, p_offset: offset },
          );
          if (error) throw error;
          return rows;
        },
      );
      return jsonResponse(200, { data }, cacheStatus);
    }

    case "drug_detail": {
      const id = typeof params.id === "string" ? params.id.trim() : "";
      if (!id) return jsonResponse(400, { error: "Missing drug id" });

      const key = `${CACHE_KEY_PREFIX}:public:drug_detail:${id}`;
      const { data, cacheStatus } = await executeCached(
        key,
        CACHE_TTL_SECONDS.DRUG_DETAIL,
        async () => {
          const { data: entry, error } = await supabase.rpc(
            "get_drug_dictionary_entry",
            { p_id: id },
          );
          if (error) throw error;
          return entry;
        },
      );
      return jsonResponse(200, { data }, cacheStatus);
    }

    case "user_medication_plans": {
      // Scope private health data strictly by verified JWT userId to prevent cross-tenant leaks.
      const key = `${CACHE_KEY_PREFIX}:user:${userId}:medication_plans`;
      const { data, cacheStatus } = await executeCached(
        key,
        CACHE_TTL_SECONDS.USER_MEDICATION_PLANS,
        async () => {
          const { data: plans, error } = await supabase
            .from("medication_plans")
            .select("*, medication_schedules(*)")
            .eq("user_id", userId)
            .order("created_at", { ascending: false });
          if (error) throw error;
          return plans;
        },
      );
      return jsonResponse(200, { data }, cacheStatus);
    }

    case "invalidate_user_plans": {
      const key = `${CACHE_KEY_PREFIX}:user:${userId}:medication_plans`;
      await safeRedisDel(key);
      return jsonResponse(200, { invalidated: true }, "BYPASS");
    }

    default:
      return jsonResponse(400, { error: "Unsupported cache action" });
  }
}

Deno.serve(async (req: Request) => {
  if (req.method !== "POST") {
    return jsonResponse(405, { error: "Method not allowed" });
  }

  const authHeader = req.headers.get("Authorization");
  if (!authHeader?.startsWith("Bearer ")) {
    return jsonResponse(401, { error: "Missing or invalid Authorization header" });
  }

  try {
    // Forward caller JWT with anon key so PostgreSQL RLS policies remain strictly enforced.
    const supabase = createClient(
      getRequiredEnv("SUPABASE_URL"),
      getRequiredEnv("SUPABASE_ANON_KEY"),
      { global: { headers: { Authorization: authHeader } } },
    );

    const { data: { user }, error: authError } = await supabase.auth.getUser();
    if (authError || !user) {
      return jsonResponse(401, { error: "Unauthorized" });
    }

    const payload = (await req.json()) as CacheRequest;
    if (!payload?.action) {
      return jsonResponse(400, { error: "Missing action" });
    }

    return await handleAction(supabase, user.id, payload);
  } catch (err) {
    console.error("[redis-cache] Request error:", err);
    return jsonResponse(500, { error: "Internal server error" });
  }
});

