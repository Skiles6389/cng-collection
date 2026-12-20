import { FreeTcgProvider } from "./providers/freeProvider.js";
import type { PricingProvider, SearchFilterType, WorkerEnv } from "./providers/types.js";

const CORS_HEADERS: Record<string, string> = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type",
  "Content-Type": "application/json; charset=utf-8"
};

function jsonResponse(payload: unknown, status = 200): Response {
  return new Response(JSON.stringify(payload), {
    status,
    headers: CORS_HEADERS
  });
}

function parseFilterType(raw: string | null): SearchFilterType {
  switch (raw?.toLowerCase()) {
    case "english":
      return "english";
    case "japanese":
      return "japanese";
    case "sealed":
      return "sealed";
    default:
      return "all";
  }
}

export function createWorkerHandler(provider: PricingProvider = new FreeTcgProvider()) {
  return {
    async fetch(request: Request, env: WorkerEnv): Promise<Response> {
      if (request.method === "OPTIONS") {
        return new Response(null, { status: 204, headers: CORS_HEADERS });
      }
      if (request.method !== "GET") {
        return jsonResponse({ error: "Method not allowed" }, 405);
      }

      const url = new URL(request.url);
      const path = url.pathname.replace(/\/+$/, "") || "/";

      if (path === "/api/health" || path === "/") {
        return jsonResponse({
          ok: true,
          service: "cng-collection-api",
          provider: provider.name,
          timestamp: new Date().toISOString()
        });
      }

      if (path === "/api/search") {
        const query = url.searchParams.get("q") ?? "";
        const type = parseFilterType(url.searchParams.get("type"));
        const limitRaw = Number(url.searchParams.get("limit") ?? "30");
        const limit = Number.isFinite(limitRaw) ? Math.max(1, Math.min(limitRaw, 50)) : 30;

        const items = await provider.search({ query, type, limit }, env);
        return jsonResponse({
          query,
          type,
          count: items.length,
          items
        });
      }

      if (path.startsWith("/api/item/")) {
        const id = decodeURIComponent(path.slice("/api/item/".length));
        if (!id) {
          return jsonResponse({ error: "Missing item id" }, 400);
        }
        const item = await provider.getItem(id, env);
        if (!item) {
          return jsonResponse({ error: "Item not found" }, 404);
        }
        return jsonResponse(item);
      }

      if (path === "/api/movers") {
        const movers = await provider.getMovers(env);
        return jsonResponse(movers);
      }

      return jsonResponse({ error: "Not found" }, 404);
    },

    async scheduled(_event: ScheduledEvent, env: WorkerEnv, ctx: ExecutionContext): Promise<void> {
      ctx.waitUntil(provider.refreshDailySnapshots(env));
    }
  };
}

export default createWorkerHandler();
