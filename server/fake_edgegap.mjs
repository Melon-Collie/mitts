// The backend function (supabase/functions/match/index.ts, the real one, with
// Deno's two calls stood in for) in front of a fake Edgegap that runs the
// server's image on this machine. stage-net.sh server-ask starts it, and server-cup
// and server-season with "local" for the image: this checkout's server, as $GODOT
// runs it, logging to the file named last.
//
//   node --experimental-strip-types server/fake_edgegap.mjs <port> <image tag>
//   node --experimental-strip-types server/fake_edgegap.mjs <port> local <log>
//
// The fake answers as Edgegap's API reference says it does, and refuses what the
// real one has been seen to. What else the reference has wrong only a real
// deployment shows.

import { execFileSync, spawn } from "node:child_process";
import { mkdtempSync, openSync, readFileSync, rmSync } from "node:fs";
import { createServer } from "node:http";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { fileURLToPath } from "node:url";

const [port, image] = [Number(process.argv[2]), process.argv[3]];
const docker = (...args) => execFileSync("docker", args, { encoding: "utf8" }).trim();
const asked = {}; // deployment id -> times its status was asked for
const say = (what) => console.log(`[edgegap] ${what}`);

const inDocker = {
  count: () => docker("ps", "-q", "--filter", "label=mitts-fake-edgegap").split("\n").filter(Boolean).length,
  start: (made, vars) => docker("run", "-d", "--name", made, "--label", "mitts-fake-edgegap",
    "--cpus", "1.5", "--memory", "3g", "-p", "24600/udp", "--add-host", "host.docker.internal:host-gateway",
    ...Object.entries({ ...vars, ARBITRIUM_DELETE_URL: `http://host.docker.internal:${port}/self/stop/${made}` })
      .flatMap(([key, value]) => ["-e", `${key}=${value}`]), image),
  port: (id) => Number(docker("port", id, "24600/udp").split("\n")[0].split(":").pop()),
  log: (id) => docker("logs", id),
  remove: (id) => docker("rm", "-f", id),
};
const running = {}; // deployment id -> its user data directory
const local = {
  count: () => Object.keys(running).length,
  start: (made, vars) => {
    running[made] = mkdtempSync(join(tmpdir(), "mitts-server-"));
    const log = openSync(process.argv[4], "w");
    spawn(process.env.GODOT, ["--headless", "--path", fileURLToPath(new URL("..", import.meta.url)),
      "--audio-driver", "Dummy", "--", "--server"], { stdio: ["ignore", log, log], env: { ...process.env,
      ...vars, ARBITRIUM_DELETE_URL: `http://127.0.0.1:${port}/self/stop/${made}`,
      MITTS_PORT: String(port + 1), XDG_DATA_HOME: running[made], APPDATA: running[made] } });
  },
  port: () => port + 1,
  log: () => readFileSync(process.argv[4], "utf8"),
  // It quits by itself once it has asked for this.
  remove: (id) => {
    rmSync(running[id], { recursive: true, force: true });
    delete running[id];
  },
};
const machine = image === "local" ? local : inDocker;

function edgegap(method, path, body) {
  const id = path.split("/").pop();
  if (path.startsWith("/v1/deployments")) {
    return [200, { total_count: machine.count(), data: [] }];
  }
  if (method === "POST" && path === "/v2/deployments") {
    const bare = body.environment_variables.findIndex((e) => typeof e.is_hidden !== "boolean");
    if (bare >= 0) return [400, { message: "Input payload validation failed",
      errors: { [`environment_variables.${bare}.is_hidden`]: "'is_hidden' is a required property" } }];
    const made = Math.random().toString(16).slice(2, 14).padEnd(12, "0");
    machine.start(made, { ...Object.fromEntries(body.environment_variables.map((e) => [e.key, e.value])),
      ARBITRIUM_REQUEST_ID: made, ARBITRIUM_DELETE_TOKEN: "stop-token" });
    asked[made] = 0;
    say(`deployed ${made}, version ${body.version}, placed by ${body.users[0].user_type}`);
    return [202, { request_id: made }];
  }
  if (path.startsWith("/v1/status/")) {
    if (!(id in asked)) return [404, { message: "not found" }];
    // Pulling, then up: no real one is ready the first time it is asked after.
    if (++asked[id] < 3) return [200, { running: false, error: false, fqdn: "", ports: {} }];
    const external = machine.port(id);
    return [200, { running: true, error: false, fqdn: "127.0.0.1",
      ports: { gameport: { external, internal: 24600, protocol: "UDP" } } }];
  }
  return [404, { message: `no ${method} ${path}` }];
}

let handler;
globalThis.Deno = {
  env: { get: (name) => ({ EDGEGAP_API_TOKEN: "token key", ...process.env })[name] },
  serve: (h) => (handler = h),
};
globalThis.fetch = async (url, init = {}) => {
  if (init.headers.Authorization !== "token key") return Response.json({}, { status: 401 });
  const [status, answer] = edgegap(init.method ?? "GET", new URL(url).pathname,
    init.body && JSON.parse(init.body));
  return Response.json(answer, { status });
};
await import("../supabase/functions/match/index.ts");

createServer(async (request, response) => {
  let body = "";
  for await (const chunk of request) body += chunk;
  if (request.url.startsWith("/self/stop/")) {
    const id = request.url.split("/").pop();
    say(`${id} asked to be stopped, ${request.headers.authorization === "stop-token" ? "with" : "WITHOUT"} its token`);
    response.end("{}");
    say(`its log:\n${machine.log(id).split("\n").filter((l) => /^\[server\]|ERROR/.test(l)).join("\n")}`);
    machine.remove(id);
    return;
  }
  const answer = await handler(new Request(`http://127.0.0.1:${port}${request.url}`, {
    method: request.method, headers: { "x-forwarded-for": "203.0.113.9" }, body: body || undefined }));
  const text = await answer.text();
  say(`${request.method} -> ${answer.status} ${text}`);
  response.writeHead(answer.status, { "Content-Type": "application/json" });
  response.end(text);
}).listen(port, "0.0.0.0", () => say("up"));
