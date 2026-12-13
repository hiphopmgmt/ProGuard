import test from "node:test";
import assert from "node:assert/strict";
import { slotQuery, crmRequest } from "../apps/web/lib/mary-dialogue.mjs";
import { initialDemo, demoAction } from "../apps/web/app/demo/demo-domain.mjs";
test("read-only one-hour availability follow-ups in Fortaleza", () => {
  const q = slotQuery("Tem Jet ski dia 01/02/2027 às 9h para 2 pessoas?");
  assert.equal(q.start, "2027-02-01T12:00:00.000Z");
  assert.equal(slotQuery("E às 10h?", q).start, q.end);
  assert.equal(slotQuery("E às 10h?"), null);
  for (const bad of [
    "Tem jet ski dia 31/02/2027 às 9h",
    "Tem Jet ski 2027-01-01 25:00",
    "E às 11h | reservar",
    "cancelar",
  ])
    assert.equal(slotQuery(bad, q), null);
});
test("explicit CRM only, no unbounded fields", () => {
  assert.equal(crmRequest("Não cadastrar cliente"), null);
  assert.equal(
    crmRequest("Cadastrar cliente | Marina | Teste | - | - | ref-1").invalid,
    false,
  );
  for (const bad of [
    "Cadastrar cliente",
    "Cadastrar cliente | Marina | Teste | - | - | x | y",
    "Cadastrar cliente | Marina | Teste | 123 | - | ref",
  ])
    assert.equal(crmRequest(bad).invalid, true);
});
test("Mary uses shared demo inventory, cannot approve, produces tasks and notices", () => {
  let s = initialDemo();
  const ask = (message) => {
    s = demoAction(s, { type: "chat", message });
    return s.chat.at(-1).text;
  };
  ask("Cadastrar cliente | Teste");
  ask("Disponibilidade de Jet ski em 2027-01-10 às 09:00");
  assert.match(ask("E às 10h?"), /5 de 5/);
  ask("Reservar | Teste");
  assert.equal(s.bookings[0].client, s.clients.at(-1).id);
  assert.equal(s.bookings[0].slot, "10:00");
  ask("Reagendar | " + s.bookings[0].id + " | 2027-01-11 | 11:00");
  assert.equal(s.bookings[0].slot, "11:00");
  ask("Aprovar");
  assert.equal(s.bookings[0].status, "Aguardando aprovação");
  assert.equal(s.records.length, 2);
  ask("Solicitar descida | Valentina");
  ask("Criar tarefa | Conferir limpeza");
  assert.equal(s.tasks.length, 2);
  assert.match(ask("Notificações"), /gerente e operador/);
  assert.equal(s.fleet[0].stage, "Descida solicitada");
});

import { retrieveWhatsAppMedia } from "../apps/web/lib/meta-media-download.mjs";
import { createHash } from "node:crypto";
test("WhatsApp MP4 review verifies digest and container before local decoding", async () => {
  const ref = { account: "1", recipient: "2", media: "3", kind: "video" };
  const config = {
    account: "1",
    recipient: "2",
    version: "v22.0",
    token: "fixture",
  };
  const download = (bytes) =>
    retrieveWhatsAppMedia(ref, config, async (url) =>
      url.includes("graph.facebook.com")
        ? Response.json({
            id: "3",
            messaging_product: "whatsapp",
            url: "https://lookaside.fbsbx.com/whatsapp_business/test",
            mime_type: "video/mp4",
            file_size: bytes.length,
            sha256: createHash("sha256").update(bytes).digest("hex"),
          })
        : new Response(bytes, { headers: { "Content-Type": "video/mp4" } }),
    );
  assert.equal(
    (await download(Buffer.from("0000ftypisom0000"))).mime,
    "video/mp4",
  );
  await assert.rejects(
    download(Buffer.from("0000ftypM4A 0000")),
    /Invalid MP4/,
  );
});

test("Launch menu follows the selected demo customer and never the full fleet", () => {
  let s = initialDemo();
  const ask = (message) => {
    s = demoAction(s, { type: "chat", message });
    return s.chat.at(-1).text;
  };
  const menu = ask("Solicitar descida");
  assert.match(menu, /Valentina.*\n2\. Viva a Vida/);
  assert.doesNotMatch(menu, /Pérola|Jean/);
  assert.equal(s.tasks.length, 0);
  ask("9");
  assert.equal(s.tasks.length, 0);
  ask("2");
  assert.equal(s.tasks[0].title, "Preparar Viva a Vida");
  s = demoAction(s, { type: "viewer", id: "c2" });
  assert.doesNotMatch(ask("Solicitar descida | Valentina"), /Valentina/);
  assert.match(ask("Solicitar descida"), /Pérola do Bonfim/);
  assert.equal(s.tasks.length, 2);
  s = demoAction(s, { type: "client", name: "Sem embarcação" });
  s = demoAction(s, { type: "viewer", id: s.clients.at(-1).id });
  assert.match(ask("Solicitar descida"), /Não encontrei/);
  assert.equal(s.tasks.length, 2);
});
