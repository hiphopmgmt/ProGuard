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
const browser = await chromium.launch({ executablePath: process.env.CHROMIUM });
try {
  const p = await browser.newPage();
  p.setDefaultTimeout(3000);
  const calls = [];
  const histories = new Map();
  const order = [];
  await p.route("**/*", (r) => {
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
      histories
        .get(thread)
        .push({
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
  console.log("Staff chat isolation and frame sampling OK");
} finally {
  await browser.close();
}
