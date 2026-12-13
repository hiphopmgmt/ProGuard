// Run from repository root with a synthetic pt-BR WAV fixture. No real service credentials.
import { build } from "esbuild";
import { execFileSync } from "node:child_process";
import { readFileSync } from "node:fs";
import { createHash } from "node:crypto";
import assert from "node:assert/strict";
import { pathToFileURL } from "node:url";
const src = pathToFileURL(process.cwd() + "/apps/api/src/");
const { runAudioInbox } = await import(new URL("mary-whatsapp-audio.mjs", src));
const { transcribeLocal } = await import(new URL("mary-local-stt.mjs", src));
const env = process.env;
assert.equal(env.MARY_TRANSCRIPTION_BACKEND, "local");
env.MARY_MULTIMODAL_ENABLED = "true";
env.MARY_MULTIMODAL_PRIVACY_APPROVED = "true";
globalThis.fetch = () => {
  throw Error("Network must not be used");
};
const fixture = readFileSync(process.argv[2]);
const encode = (args) =>
  execFileSync(env.MARY_FFMPEG_BIN, ["-v", "error", ...args, "pipe:1"], {
    maxBuffer: 9000000,
  });
const ogg = encode(["-i", process.argv[2], "-c:a", "libopus", "-f", "ogg"]);
const silence = (n) => {
  const wav = encode([
    "-f",
    "lavfi",
    "-i",
    "anullsrc=r=16000:cl=mono",
    "-t",
    String(n),
    "-f",
    "wav",
  ]);
  wav.writeUInt32LE(wav.length - 8, 4);
  const data = wav.indexOf("data");
  wav.writeUInt32LE(wav.length - data - 8, data + 4);
  return wav;
};
await assert.rejects(transcribeLocal(silence(1), "audio/wav", env), {
  code: "empty",
});
await assert.rejects(transcribeLocal(silence(121), "audio/wav", env), {
  code: "duration",
});
await assert.rejects(
  transcribeLocal(Buffer.from("OggSinvalid"), "audio/ogg", env),
);
const calls = [];
globalThis.db = {
  auth: { getUser: async () => ({ data: { user: { id: "fixture" } } }) },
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
    calls.push([name, args]);
    return { data: name === "begin_mary_media" ? "job" : true };
  },
};
const bundle = await build({
  entryPoints: ["apps/web/app/api/mary/media/route.ts"],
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
            "export const NextResponse=Response,configured=()=>true,supabase=()=>globalThis.db",
        }));
      },
    },
  ],
});
const { POST } = await import(
  "data:text/javascript;base64," +
    Buffer.from(bundle.outputFiles[0].contents).toString("base64")
);
function submit(consent, bytes = fixture) {
  const body = new FormData();
  body.set("file", new File([bytes], "fala.wav", { type: "audio/wav" }));
  body.set("operation", "transcription");
  body.set("consent", String(consent));
  return POST(
    new Request("https://local.test/api/mary/media", { method: "POST", body }),
  );
}
assert.equal((await submit(false)).status, 503);
assert.equal(calls.length, 0);
assert.equal((await submit(true, silence(1))).status, 422);
assert.equal(calls.at(-1)[1].p_success, false);
const data = await (await submit(true)).json();
assert.equal(data.reviewOnly, true);
assert.match(data.transcript, /reserva/i);
assert.match(data.transcript, /dez|10/i);
assert.equal(calls.at(-1)[1].p_success, true);
const job = {
  media_id: "123",
  inbox_id: "aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa",
  lease: "bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb",
};
let finish;
const db = {
  rpc(name, args) {
    if (name === "mary_audio_claim") {
      assert.equal(args.p_limit, 1);
      return { data: [job] };
    }
    assert.equal(name, "mary_audio_finish");
    finish = args;
    return { data: true };
  },
};
const result = await runAudioInbox(
  db,
  {
    ...env,
    MARY_OPENAI_API_KEY: undefined,
    META_WA_RECIPIENT_ID: "1",
    META_WA_ACCESS_TOKEN: "fixture",
    META_GRAPH_VERSION: "v23.0",
    MARY_WHATSAPP_AUDIO_ENABLED: "true",
  },
  async (url) => {
    if (String(url).startsWith("https://graph.facebook.com/"))
      return Response.json({
        id: "123",
        url: "https://lookaside.fbsbx.com/media/test",
        mime_type: "audio/ogg",
        file_size: ogg.length,
        sha256: createHash("sha256").update(ogg).digest("hex"),
      });
    assert.equal(String(url), "https://lookaside.fbsbx.com/media/test");
    return new Response(ogg);
  },
);
assert.equal(result.submitted, 1);
assert.equal(finish.p_lease, job.lease);
assert.match(finish.p_transcript, /reserva/i);
assert.match(finish.p_transcript, /dez|10/i);
console.log("Offline speech passed: ERP WAV and simulated WhatsApp Ogg/Opus");
