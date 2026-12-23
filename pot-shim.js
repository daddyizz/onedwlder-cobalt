// pot-shim: caching front for the bgutil PO-token server.
//
// Cobalt POSTs {YOUTUBE_SESSION_SERVER}/get_pot every 300s and
// accepts bgutil's native response shape (poToken + contentBinding;
// see cobalt api/src/processing/helpers/youtube-session.js
// validateSession). Generating a token takes ~15-30s of CPU, so this
// shim caches one token for 30 minutes and refreshes it in the
// background, keeping cobalt's reloads instant and CPU spikes rare.
//
// Binds 127.0.0.1 only: the token endpoint must never be reachable
// from outside the container.

import http from "node:http";

const BGUTIL = "http://127.0.0.1:4416/get_pot";
const CACHE_MS = 30 * 60 * 1000;

let cached = null; // { body: string, at: number }
let refreshing = null;

async function refresh() {
    if (refreshing) return refreshing;
    refreshing = (async () => {
        const res = await fetch(BGUTIL, {
            method: "POST",
            headers: { "content-type": "application/json" },
            body: "{}",
            signal: AbortSignal.timeout(120000),
        });
        const text = await res.text();
        if (!res.ok) throw new Error(`bgutil HTTP ${res.status}: ${text.slice(0, 200)}`);
        const data = JSON.parse(text);
        if (!data.poToken || !data.contentBinding) {
            throw new Error("bgutil response missing poToken/contentBinding");
        }
        cached = { body: text, at: Date.now() };
        console.log(`[pot-shim] token refreshed, poToken length ${data.poToken.length}`);
        return cached;
    })();
    try {
        return await refreshing;
    } finally {
        refreshing = null;
    }
}

async function getToken() {
    if (cached && Date.now() - cached.at < CACHE_MS) return cached;
    // No cache yet (container just started, bgutil may still be
    // booting): keep retrying for up to ~2 minutes instead of
    // failing fast, so cobalt's first session load waits and
    // succeeds rather than leaving YouTube tokenless for 300s.
    const deadline = Date.now() + 120000;
    for (;;) {
        try {
            return await refresh();
        } catch (e) {
            console.error("[pot-shim] refresh failed:", e.message);
            if (cached) return cached; // stale token beats no token
            if (Date.now() > deadline) throw e;
            await new Promise(r => setTimeout(r, 5000));
        }
    }
}

// Pre-warm so cobalt's first load does not wait on generation,
// then keep refreshing ahead of cache expiry.
getToken().catch(() => {});
setInterval(() => { getToken().catch(() => {}); }, CACHE_MS - 60000);

const server = http.createServer(async (req, res) => {
    if (req.method === "POST" && req.url === "/get_pot") {
        try {
            const { body } = await getToken();
            res.writeHead(200, { "content-type": "application/json" });
            res.end(body);
        } catch (e) {
            res.writeHead(503, { "content-type": "application/json" });
            res.end(JSON.stringify({ error: String(e.message || e) }));
        }
    } else if (req.url === "/ping") {
        res.writeHead(200, { "content-type": "application/json" });
        res.end(JSON.stringify({ ok: true, cached: !!cached }));
    } else {
        res.writeHead(404);
        res.end();
    }
});

server.listen(8080, "127.0.0.1", () => {
    console.log("[pot-shim] listening on 127.0.0.1:8080");
});
