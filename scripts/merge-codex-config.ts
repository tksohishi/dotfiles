// Overlay the tracked Codex config onto the live one and print the result.
// Tracked keys win; keys only the live file has (app state such as plugins,
// mcp_servers, hooks.state, [projects], and the model picked in the app) are
// kept. A key dropped from the tracked file therefore stays in the live one
// until removed there by hand.
// usage: bun merge-codex-config.ts <tracked.toml> <live.toml>

import { readFileSync } from "node:fs";
import { parse, stringify } from "smol-toml@1";

type Table = Record<string, unknown>;

const isTable = (v: unknown): v is Table => {
  if (typeof v !== "object" || v === null || Array.isArray(v)) return false;
  const proto = Object.getPrototypeOf(v);
  return proto === Object.prototype || proto === null;
};

function overlay(tracked: Table, live: Table): Table {
  const out: Table = {};
  for (const [k, v] of Object.entries(tracked)) {
    out[k] = isTable(v) && isTable(live[k]) ? overlay(v, live[k]) : v;
  }
  for (const [k, v] of Object.entries(live)) {
    if (!(k in out)) out[k] = v;
  }
  return out;
}

const [trackedPath, livePath] = process.argv.slice(2);
if (!trackedPath || !livePath) {
  console.error("usage: bun merge-codex-config.ts <tracked.toml> <live.toml>");
  process.exit(2);
}
const tracked = parse(readFileSync(trackedPath, "utf8")) as Table;
const live = parse(readFileSync(livePath, "utf8")) as Table;
process.stdout.write(stringify(overlay(tracked, live)) + "\n");
