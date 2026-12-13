// Bundle the actual handlers against an in-memory Supabase adapter. No network.
import { build } from "esbuild";
import assert from "node:assert/strict";
const thread = "00000000-0000-4000-8000-000000000001";
let failed = false;
const turns = [];
globalThis.memoryDb = {
  auth: { getUser: async () => ({ data: { user: { id: thread } } }) },
  from: () => ({
    select() {
      return this;
    },
    eq() {
      return this;
    },
    maybeSingle: () => ({ data: { role: "operator" } }),
  }),
  rpc(name, args) {
    if (name === "consume_mary_request") return { data: true };
    assert.equal(name, "mary_history");
    assert.equal(args.p_thread, thread);
    if (failed) return { error: { code: "42501" } };
    switch (args.p_action) {
      case "append":
        turns.push(args);
        return { data: true };
      case "notes":
        return {
          data: turns
            .filter(
              (t) =>
                t.p_question.startsWith("Lembre que ") &&
                t.p_question.includes(args.p_question || ""),
            )
            .map((t) => t.p_question.slice(11)),
        };
      case "delete":
        turns.length = 0;
        return { data: true };
      case "read":
        return { data: turns };
    }
    throw Error("Unexpected call");
  },
};
const result = await build({
  stdin: {
    contents:
      "export {POST as ask} from './apps/web/app/api/mary/route';export {POST as history} from './apps/web/app/api/mary/history/route'",
    resolveDir: process.cwd(),
  },
  bundle: true,
  platform: "node",
  format: "esm",
  write: false,
  plugins: [
    {
      name: "fixtures",
      setup(b) {
        b.onResolve({ filter: /next\/server|\/lib\/supabase$/ }, (args) => ({
          path: args.path,
          namespace: "fixture",
        }));
        b.onLoad({ filter: /.*/, namespace: "fixture" }, () => ({
          contents:
            "export const NextResponse=Response, configured=()=>true, supabase=()=>globalThis.memoryDb",
        }));
      },
    },
  ],
});
const { ask, history } = await import(
  "data:text/javascript;base64," +
    Buffer.from(result.outputFiles[0].contents).toString("base64")
);
const post = (fn, body, origin = "https://local.test") =>
  fn(
    new Request("https://local.test/api/mary", {
      method: "POST",
      headers: { origin },
      body: JSON.stringify({ ...body, thread }),
    }),
  );
const note = "Lembre que prefiro horários pela manhã";
assert.equal((await (await post(ask, { message: note })).json()).saved, true);
assert.match(
  (
    await (
      await post(ask, { message: "O que você lembra sobre horários?" })
    ).json()
  ).reply,
  /pela manhã/,
);
assert.equal(
  (await post(ask, { message: "Lembre que minha senha é teste" })).status,
  400,
);
assert.equal(
  (await post(history, { action: "delete" }, "https://other.test")).status,
  403,
);
assert.equal(
  (await (await post(history, { action: "read" })).json()).length,
  2,
);
assert.equal((await post(history, { action: "delete" })).status, 200);
assert.equal(turns.length, 0);
failed = true;
assert.equal((await post(ask, { message: note })).status, 503);
console.log("Memory route contracts passed");
