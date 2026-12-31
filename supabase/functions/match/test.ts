// deno test supabase/functions/match/test.ts   (or: node --test, 22 and up)

import assert from "node:assert/strict";
import { test } from "node:test";
import { callerIp, deployment, place, readAsk, refusedPlace } from "./match.ts";

const CONFIG = {
  team_size: 3,
  fill_bots: true,
  leader: "76561198012345679",
  seats: [{ team: 0, slot: 0, steam_id: "76561198012345679" }],
};

test("a real ask is read, and its config is passed on whole", () => {
  const ask = readAsk({ version: "0.1.1234", config: CONFIG });
  assert.ok(typeof ask !== "string");
  assert.deepEqual(JSON.parse(ask.config), CONFIG);
  assert.equal(ask.version, "0.1.1234");
});

test("what should cost no deployment is refused", () => {
  const refused = (config: unknown, version = "0.1.1") =>
    assert.equal(typeof readAsk({ version, config }), "string");
  refused(CONFIG, "dev");
  refused(null);
  refused({ ...CONFIG, team_size: 4 });
  refused({ ...CONFIG, seats: [] });
  refused({ ...CONFIG, seats: [{ team: 0, slot: 0, bot: true }] });
  refused({ ...CONFIG, seats: [{ team: 0, slot: 0, steam_id: "1; drop" }] });
  refused({ ...CONFIG, seats: Array(7).fill(CONFIG.seats[0]) });
  refused({ ...CONFIG, game_id: "x".repeat(5000) });
  assert.equal(typeof readAsk("hello"), "string");
});

test("the server is placed by the caller's address, or in Dallas", () => {
  const ask = { version: "0.1.1", config: "{}" };
  assert.equal(callerIp("203.0.113.9, 10.0.0.1"), "203.0.113.9");
  assert.equal(callerIp("2001:db8::1"), "2001:db8::1");
  assert.equal(callerIp("<script>"), null);
  assert.equal(callerIp(null), null);
  assert.equal(deployment(ask, "203.0.113.9").users[0].user_type, "ip_address");
  assert.equal(deployment(ask, null).users[0].user_type, "geo_coordinates");
});

test("the config goes with every property Edgegap insists on", () => {
  const [sent] = deployment({ version: "0.1.1", config: "{}" }, null).environment_variables;
  assert.deepEqual(sent, { key: "MITTS_MATCH_CONFIG", value: "{}", is_hidden: false });
});

test("a server Edgegap does not know has failed, and a busy Edgegap has said nothing", () => {
  for (const code of [400, 403, 404, 410]) assert.equal(refusedPlace(code).state, "failed");
  for (const code of [429, 500, 503]) assert.equal(refusedPlace(code).state, "starting");
});

test("a status is an address only once the server is up", () => {
  const ports = { gameport: { external: 31504, internal: 24600 } };
  assert.deepEqual(place({ running: false, error: false }), { state: "starting" });
  assert.deepEqual(place({ running: true, fqdn: "a.pr.edgegap.net", ports }), {
    state: "ready",
    host: "a.pr.edgegap.net",
    port: 31504,
  });
  assert.deepEqual(place({ running: false, error: true }), { state: "failed" });
  assert.deepEqual(place({ running: true, fqdn: "a", ports: {} }), { state: "failed" });
});
