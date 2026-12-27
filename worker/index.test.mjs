// node --test worker/index.test.mjs
import assert from "node:assert/strict";
import { registerHooks } from "node:module";
import { test } from "node:test";

// Stands in for the module that only exists inside Cloudflare
registerHooks({
  resolve: (name, context, next) =>
    name === "cloudflare:workers"
      ? { url: "data:text/javascript,export class DurableObject { constructor(ctx) { this.ctx = ctx } }", shortCircuit: true }
      : next(name, context),
});
const { default: worker, InstallCounter } = await import("./index.js");

function setup({ allowed = true } = {}) {
  const storage = new Map();
  const cache = new Map();
  globalThis.caches = {
    default: { match: async (r) => cache.get(r.url)?.clone(), put: async (r, res) => void cache.set(r.url, res) },
  };
  const counter = new InstallCounter({
    storage: { get: async (k) => storage.get(k), put: async (k, v) => void storage.set(k, v) },
  });
  const env = { INSTALLS: { getByName: () => counter }, INSTALL_LIMIT: { limit: async () => ({ success: allowed }) } };
  const send = (path, method = "GET") =>
    worker.fetch(new Request(`https://x.test${path}`, { method }), env, { waitUntil: () => {} });
  return { send, clearCache: () => cache.clear() };
}

test("adds one per install, and caches the total whatever the query string", async () => {
  const { send, clearCache } = setup();
  assert.deepEqual(await (await send("/api/installs")).json(), { installs: 0 });
  assert.equal((await send("/api/install", "POST")).status, 204);
  assert.equal((await send("/api/install", "POST")).status, 204);
  assert.deepEqual(await (await send("/api/installs?bust=1")).json(), { installs: 0 });
  clearCache();
  assert.deepEqual(await (await send("/api/installs")).json(), { installs: 2 });
});

test("repeated requests from one address aren't counted", async () => {
  const { send } = setup({ allowed: false });
  assert.equal((await send("/api/install", "POST")).status, 429);
  assert.deepEqual(await (await send("/api/installs")).json(), { installs: 0 });
});

test("only the right method and path do anything", async () => {
  const { send } = setup();
  assert.equal((await send("/api/install")).status, 405);
  assert.equal((await send("/api/installs", "POST")).status, 405);
  assert.equal((await send("/api/founders")).status, 404);
});
