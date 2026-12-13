import test from "node:test";
import assert from "node:assert/strict";
import {
  localReady,
  transcribeLocal,
} from "../apps/api/src/mary-local-stt.mjs";
import { transcriptParts } from "../apps/web/lib/mary-transcript.mjs";
import {
  audioConfigurationIssues,
  runAudioInbox,
} from "../apps/api/src/mary-whatsapp-audio.mjs";
import { inspectMedia } from "../apps/web/lib/mary-media-policy.mjs";
test("missing local backend never switches to paid transcription or claims a job", async () => {
  const env = {
    MARY_TRANSCRIPTION_BACKEND: "local",
    MARY_WHATSAPP_AUDIO_ENABLED: "true",
    META_WA_ACCESS_TOKEN: "fixture",
    META_WA_RECIPIENT_ID: "123",
    META_GRAPH_VERSION: "v23.0",
    MARY_OPENAI_API_KEY: "fixture",
  };
  assert.equal(localReady(env), false);
  assert.deepEqual(audioConfigurationIssues(env), [
    "Local transcription unavailable",
  ]);
  assert.equal(
    (await runAudioInbox({ rpc: assert.fail }, env, assert.fail)).unavailable,
    true,
  );
  await assert.rejects(transcribeLocal(Buffer.from("RIFF"), "audio/wav", env));
  assert.ok(
    audioConfigurationIssues({
      ...env,
      MARY_TRANSCRIPTION_BACKEND: "typo",
    }).includes("Invalid transcription backend"),
  );
});
test("long transcripts preserve words, Unicode and final characters", () => {
  for (const text of [
    "Teste",
    "um texto ".repeat(1100),
    "a".repeat(1999) + "🚤" + "z".repeat(2010),
  ]) {
    const parts = transcriptParts(text);
    assert.equal(parts.join(""), text);
    assert.ok(parts.every((p) => p.length <= 2000 && p.isWellFormed()));
  }
});
test("validated Ogg/Opus voice note accepted with common WhatsApp mime types", () => {
  for (const type of [
    "application/ogg",
    "audio/ogg; codecs=opus",
    "audio/opus",
  ])
    assert.equal(
      inspectMedia(Buffer.from("OggS"), "voz.opus", type).mime,
      "audio/ogg",
    );
  assert.throws(() =>
    inspectMedia(Buffer.from("RIFF"), "voz.opus", "audio/ogg"),
  );
});
