import test from "node:test";
import assert from "node:assert/strict";
import { initialDemo, demoAction } from "../apps/web/app/demo/demo-domain.mjs";
const chat = (s, message) => demoAction(s, { type: "chat", message }, 0);
const tick = (s, t) => demoAction(s, { type: "reminder" }, t * 60000);
const menu = chat(initialDemo(), "Solicitar descida");
const lucas = demoAction(initialDemo(), { type: "viewer", id: "lucas" });
test("three absolute deadlines with no duplicate or burst", () => {
  let state = menu;
  for (const minute of [5, 20, 60]) {
    assert.equal(tick(state, minute - 0.01), state);
    const next = tick(state, minute);
    assert.equal(next.chat.length, state.chat.length + 1);
    assert.match(next.chat.at(-1).text, /descida/);
    assert.equal(tick(next, minute), next);
    state = next;
  }
  assert.equal(tick(state, 120), state);
  assert.equal(tick(menu, 61).chat.length, menu.chat.length + 1);
  assert.equal(tick(menu, 61).plan, null);
});
test("reply, user switch, completion and reset cancel the pending prompt", () => {
  for (const s of [
    chat(menu, "1"),
    chat(menu, "Cancelar"),
    chat(menu, "sim"),
    demoAction(menu, { type: "viewer", id: "lucas" }),
    demoAction(menu, { type: "reset" }),
    chat(tick(menu, 5), "agora não"),
  ]) {
    assert.equal(tick(s, 60), s);
  }
});
test("Pix, payment and trip prompts stay in their own context", () => {
  const offer = chat(lucas, "Solicitar descida");
  assert.match(tick(offer, 5).chat.at(-1).text, /único Pix/);
  const code = chat(offer, "sim");
  assert.match(tick(code, 5).chat.at(-1).text, /copiar/);
  assert.equal(chat(code, "Já paguei").plan, null);
  assert.match(tick(chat(menu, "Jet ski"), 20).chat.at(-1).text, /jet ski/);
  assert.match(
    tick(chat(initialDemo(), "Valentina"), 5).chat.at(-1).text,
    /Valentina/,
  );
});
