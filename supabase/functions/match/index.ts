// Asks Edgegap for a server to play a match on, for a client that cannot hold
// the key to do it (docs/dedicated-server-plan.md, §11).
//
//   POST {version, config}  -> {id}, or {hosted: false} for "play it yourself"
//   GET  ?id=<id>           -> {state: "starting" | "ready" | "failed", host, port}
//
// Secrets: EDGEGAP_API_TOKEN. Settings: HOSTED ("off" plays every match on a
// player's machine, with no client update) and MAX_SERVERS (3).

import { callerIp, deployment, place, readAsk } from "./match.ts";

const API = "https://api.edgegap.com";
// The dashboard hands it out with the word "token" in front.
const TOKEN = (Deno.env.get("EDGEGAP_API_TOKEN") ?? "").replace(/^token\s+/i, "").trim();
const HOSTED = (Deno.env.get("HOSTED") ?? "on") !== "off";
const MAX_SERVERS = Number(Deno.env.get("MAX_SERVERS") ?? "3");

function answer(body: unknown, status = 200): Response {
  return new Response(JSON.stringify(body), {
    status,
    headers: { "Content-Type": "application/json" },
  });
}

function edgegap(path: string, init: RequestInit = {}): Promise<Response> {
  return fetch(API + path, {
    ...init,
    headers: { Authorization: `token ${TOKEN}`, "Content-Type": "application/json" },
    signal: AbortSignal.timeout(10_000),
  });
}

async function start(request: Request): Promise<Response> {
  if (!HOSTED || TOKEN === "") return answer({ hosted: false, why: "off" });
  const ask = readAsk(await request.json().catch(() => null));
  if (typeof ask === "string") return answer({ error: ask }, 400);
  // The key that calls this ships in every client, so this is what bounds the
  // bill: past it nobody gets a server until one is done.
  const active = await edgegap("/v1/deployments?limit=1");
  if (!active.ok) return answer({ hosted: false, why: "unreachable" });
  if ((await active.json()).total_count >= MAX_SERVERS) return answer({ hosted: false, why: "full" });
  const made = await edgegap("/v2/deployments", {
    method: "POST",
    body: JSON.stringify(deployment(ask, callerIp(request.headers.get("x-forwarded-for")))),
  });
  if (!made.ok) {
    console.error("deploy refused", made.status, await made.text());
    return answer({ hosted: false, why: "refused" });
  }
  return answer({ id: (await made.json()).request_id });
}

async function where(id: string): Promise<Response> {
  if (!/^[0-9a-f]{6,32}$/.test(id)) return answer({ error: "no such server" }, 400);
  const status = await edgegap(`/v1/status/${id}`);
  if (status.status === 404) return answer({ state: "failed" });
  // Edgegap hiccuping is not the server failing; the client asks again.
  if (!status.ok) return answer({ state: "starting" });
  return answer(place(await status.json()));
}

Deno.serve(async (request) => {
  try {
    if (request.method === "POST") return await start(request);
    if (request.method === "GET") {
      return await where(new URL(request.url).searchParams.get("id") ?? "");
    }
    return answer({ error: "POST or GET" }, 405);
  } catch (error) {
    console.error(error);
    return answer({ hosted: false, why: "unreachable" });
  }
});
