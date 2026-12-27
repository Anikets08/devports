// Counts installs. The app calls POST /api/install once per Mac, with nothing in it, and
// GET /api/installs returns the total. Everything else is a static file in site/.
import { DurableObject } from "cloudflare:workers";

const CACHE_SECONDS = 60;

export class InstallCounter extends DurableObject {
  async add() {
    const installs = (await this.total()) + 1;
    await this.ctx.storage.put("installs", installs);
    return installs;
  }

  async total() {
    return (await this.ctx.storage.get("installs")) ?? 0;
  }
}

export default {
  async fetch(request, env, ctx) {
    const url = new URL(request.url);
    const counter = () => env.INSTALLS.getByName("total");

    if (url.pathname === "/api/install") {
      if (request.method !== "POST") return new Response("Method not allowed", { status: 405 });
      // Makes the number harder to inflate. The address is only used for this check, never stored.
      const { success } = await env.INSTALL_LIMIT.limit({ key: request.headers.get("CF-Connecting-IP") ?? "unknown" });
      if (!success) return new Response("Too many requests", { status: 429 });
      await counter().add();
      return new Response(null, { status: 204 });
    }

    if (url.pathname === "/api/installs") {
      if (request.method !== "GET") return new Response("Method not allowed", { status: 405 });
      const cacheKey = new Request(`${url.origin}/api/installs`);
      const cached = await caches.default.match(cacheKey);
      if (cached) return cached;
      const response = Response.json(
        { installs: await counter().total() },
        { headers: { "Cache-Control": `public, max-age=${CACHE_SECONDS}` } }
      );
      ctx.waitUntil(caches.default.put(cacheKey, response.clone()));
      return response;
    }

    return new Response("Not found", { status: 404 });
  },
};
