// The match function's rules, with nothing of Deno or Edgegap's network in
// them, so that test.ts can run them (docs/dedicated-server-plan.md, §11).

export const APP = "mitts";
// The app version's port name: server.yml creates it, the status answer uses it.
export const PORT = "gameport";
// Edgegap's cap on an environment variable's value.
const MAX_CONFIG_BYTES = 4096;

export interface Ask {
  version: string;
  config: string;
}

// What a client may ask for, or why not. The server reads the config strictly
// itself (MatchConfig); this only keeps out what should never cost a deployment.
export function readAsk(body: unknown): Ask | string {
  if (typeof body !== "object" || body === null) return "the body is not an object";
  const { version, config } = body as Record<string, unknown>;
  if (typeof version !== "string" || !/^\d+\.\d+\.\d+$/.test(version)) return "no such version";
  if (typeof config !== "object" || config === null) return "there is no config";
  const c = config as Record<string, unknown>;
  if (c.team_size !== 3 && c.team_size !== 5) return "team_size is not 3 or 5";
  if (!Array.isArray(c.seats) || c.seats.length > 2 * c.team_size) return "bad seats";
  const players = c.seats.filter((s) => typeof s?.steam_id === "string");
  if (players.length === 0) return "nobody is playing";
  if (!players.every((s) => /^\d{17}$/.test(s.steam_id))) return "bad SteamID";
  const text = JSON.stringify(config);
  if (new TextEncoder().encode(text).length > MAX_CONFIG_BYTES) return "the config is too long";
  return { version, config: text };
}

// The first address is the caller's own; a proxy appends after it.
export function callerIp(forwarded: string | null): string | null {
  const ip = forwarded?.split(",")[0].trim() ?? "";
  return /^[0-9a-fA-F.:]+$/.test(ip) ? ip : null;
}

export function deployment(ask: Ask, ip: string | null) {
  return {
    application: APP,
    version: ask.version,
    // Edgegap places the server by these. With no address, Dallas: the middle
    // of the continent the testers are on.
    users: [
      ip !== null
        ? { user_type: "ip_address", user_data: { ip_address: ip } }
        : { user_type: "geo_coordinates", user_data: { latitude: 32.78, longitude: -96.8 } },
    ],
    // Edgegap refuses the request without is_hidden, though its reference calls
    // it optional.
    environment_variables: [{ key: "MITTS_MATCH_CONFIG", value: ask.config, is_hidden: false }],
    tags: ["match"],
  };
}

export type Place =
  | { state: "starting" }
  | { state: "ready"; host: string; port: number }
  | { state: "failed" };

// What a refusal of GET /v1/status/{id} says of the server. Edgegap busy or
// broken says nothing, so the client asks again; any other means it has none.
export function refusedPlace(code: number): Place {
  return { state: code === 429 || code >= 500 ? "starting" : "failed" };
}

// From GET /v1/status/{id}.
export function place(status: Record<string, unknown>): Place {
  if (status.error === true) return { state: "failed" };
  if (status.running !== true) return { state: "starting" };
  const ports = status.ports as Record<string, { external?: number }> | undefined;
  const port = ports?.[PORT]?.external;
  const host = status.fqdn;
  if (typeof host !== "string" || typeof port !== "number") return { state: "failed" };
  return { state: "ready", host, port };
}
