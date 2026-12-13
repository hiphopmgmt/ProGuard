import { mkdtempSync, readFileSync, unlinkSync, rmdirSync } from "node:fs";
import { tmpdir } from "node:os";
import { build } from "esbuild";
import { execFileSync } from "node:child_process";
const bundle = await build({
  stdin: {
    contents: `
import {createRoot} from 'react-dom/client';
import {ChatConversation} from './app/components/floating-chat';
import {sampleVideo} from './lib/mary-video';
window.sampleVideo=sampleVideo;
createRoot(document.getElementById('root')).render(<ChatConversation conversationId="mary" title="Mary" mode="erp"/>);
`,
    loader: "tsx",
    resolveDir: process.cwd() + "/apps/web",
  },
  bundle: true,
  jsx: "automatic",
  write: false,
});
import { chromium } from "playwright";
import assert from "node:assert/strict";
const browser = await chromium.launch({
  args: [
    "--use-fake-device-for-media-stream",
    "--use-fake-ui-for-media-stream",
  ],
  executablePath: process.env.CHROMIUM,
});
try {
  const p = await browser.newPage();
  p.setDefaultTimeout(3000);
  const calls = [];
  let mediaCalls = 0;
  const transcript = "reserva ".repeat(300) + "fim";
  const histories = new Map();
  const order = [];
  await p.route("**/*", (r) => {
    if (r.request().url() === "http://localhost/api/mary/media") {
      mediaCalls++;
      return r.fulfill({
        json: { reviewOnly: true, reply: transcript, transcript },
      });
    }
    if (r.request().url() === "http://localhost/api/mary/history") {
      const { thread, action } = r.request().postDataJSON();
      if (action === "list")
        return r.fulfill({
          json: order.map((thread) => ({
            thread,
            title: histories.get(thread)[0].question,
          })),
        });
      if (action === "delete") {
        histories.delete(thread);
        order.splice(order.indexOf(thread), 1);
        return r.fulfill({ json: true });
      }
      return r.fulfill({ json: histories.get(thread) });
    }
    if (r.request().url() === "http://localhost/api/mary") {
      calls.push(r.request().postDataJSON());
      const { thread, message } = calls.at(-1);
      if (!histories.has(thread)) histories.set(thread, []);
      if (order.includes(thread)) order.splice(order.indexOf(thread), 1);
      order.unshift(thread);
      histories.get(thread).push({
        seq: calls.length,
        question: message,
        answer: "Resposta " + calls.length,
        created_at: new Date().toISOString(),
      });
      return r.fulfill({
        json: { saved: true, reply: "Resposta " + calls.length },
      });
    }
    return r.fulfill({
      contentType: "text/html",
      body: '<main id="root"></main>',
    });
  });
  await p.goto("http://localhost/");
  await p.addScriptTag({ content: bundle.outputFiles[0].text });
  async function ask(q) {
    const n = calls.length + 1;
    await p.getByLabel("Mensagem", { exact: true }).fill(q);
    await p.getByLabel("Consultar Mary").click();
    await p.getByText("Resposta " + n).waitFor();
  }
  await ask("Tem jet ski dia 01/01/2027 às 9h?");
  await p.getByText("Nova conversa").click();
  await ask("E às 10h?");
  assert.notEqual(calls[0].thread, calls[1].thread);
  assert.equal(calls[1].message, "E às 10h?");
  await p.locator("select").selectOption({ index: 0 });
  await ask("E às 11h?");
  assert.equal(calls[2].thread, calls[0].thread);
  assert.match(calls[2].message, /jet ski em 2027-01-01 às 11:00/);
  await p.reload();
  await p.addScriptTag({ content: bundle.outputFiles[0].text });
  await p.getByText("Resposta 3", { exact: true }).waitFor();
  assert.equal(await p.getByText("Resposta 2", { exact: true }).count(), 0);
  await ask("E às 14h?");
  assert.equal(calls[3].thread, calls[0].thread);
  assert.match(calls[3].message, /jet ski em 2027-01-01 às 14:00/);
  await p.locator("select").selectOption({ index: 1 });
  await p.getByText("Resposta 2", { exact: true }).waitFor();
  p.once("dialog", (d) => d.accept());
  await p.getByText("Apagar conversa", { exact: true }).click();
  await p.getByText("Resposta 2", { exact: true }).waitFor({ state: "hidden" });
  assert.equal(histories.has(calls[1].thread), false);
  await p.reload();
  await p.addScriptTag({ content: bundle.outputFiles[0].text });
  await p.getByText("Resposta 4", { exact: true }).waitFor();
  assert.equal(await p.locator("select option").count(), 1);
  const upload = p.locator('input[type=file][accept*=".wav"]');
  const wav = execFileSync("ffmpeg", [
    "-v",
    "error",
    "-f",
    "lavfi",
    "-i",
    "sine=frequency=440:duration=1",
    "-f",
    "wav",
    "pipe:1",
  ]);
  await upload.setInputFiles({
    name: "teste.wav",
    mimeType: "audio/wav",
    buffer: wav,
  });
  const transcribe = p.getByLabel("Transcrever áudio", { exact: true });
  await transcribe.click();
  await p
    .getByText("Autorize o processamento deste arquivo antes de enviar.")
    .waitFor();
  assert.equal(mediaCalls, 0);
  await p.getByRole("checkbox", { name: /Autorizo transcrever/ }).check();
  await transcribe.click();
  await p.getByText("Revisar parte 2 de 2").click();
  assert.equal(mediaCalls, 1);
  assert.equal(calls.length, 4);
  assert.match(
    await p.getByLabel("Mensagem", { exact: true }).inputValue(),
    /fim$/,
  );
  await p.getByLabel("Mensagem", { exact: true }).fill("");
  await p.getByLabel("Adicionar arquivos").click();
  await p.getByText("Gravar mensagem de áudio").click();
  const stop = p.getByLabel("Parar gravação de áudio");
  await stop.waitFor();
  await p.waitForTimeout(900);
  await stop.click();
  await transcribe.waitFor();
  const consent = p.getByRole("checkbox", { name: /Autorizo transcrever/ });
  assert.equal(await consent.isChecked(), false);
  await consent.check();
  await transcribe.click();
  await p.waitForFunction(() => document.querySelectorAll("audio").length >= 2);
  await p.getByText("Revisar parte 1 de 2").nth(1).waitFor();
  assert.equal(mediaCalls, 2);
  assert.equal(calls.length, 4);
  const dir = mkdtempSync(tmpdir() + "/mary-");
  const path = dir + "/sample.webm";
  execFileSync("ffmpeg", [
    "-loglevel",
    "error",
    "-f",
    "lavfi",
    "-i",
    "testsrc2=s=320x240:d=3",
    "-c:v",
    "libvpx",
    "-f",
    "webm",
    path,
  ]);
  const fixture = readFileSync(path);
  unlinkSync(path);
  rmdirSync(dir);
  const result = await p.evaluate(async (base64) => {
    const bytes = Uint8Array.from(atob(base64), (c) => c.charCodeAt(0));
    const img = await window.sampleVideo(
      new File([bytes], "video.webm", { type: "video/webm" }),
    );
    const decoded = await createImageBitmap(img);
    return [decoded.width, decoded.height, img.type];
  }, fixture.toString("base64"));
  assert.deepEqual(result, [1536, 896, "image/jpeg"]);
  console.log(
    "Staff chat isolation, audio review, microphone and frame sampling OK",
  );
} finally {
  await browser.close();
}
