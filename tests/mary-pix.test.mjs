import test from "node:test";
import assert from "node:assert/strict";
import {
  initialDemo,
  demoBalance,
  demoAction,
} from "../apps/web/app/demo/demo-domain.mjs";
test("Mary uses the current outstanding balance once per simulated payment", () => {
  const chat = (s, message) => demoAction(s, { type: "chat", message });
  assert.equal(demoBalance(chat(initialDemo(), "Pix")).code, null);
  const s = chat(
    demoAction(initialDemo(), { type: "viewer", id: "lucas" }),
    "Quero um código Pix de 1 real",
  );
  const { code, total } = demoBalance(s);
  assert.equal(total, 95000);
  assert.equal(s.subject, "pix-code");
  assert.equal(demoBalance(chat(s, "Já paguei via Pix")).total, total);
  const pay = { type: "simulatePix", code };
  const other = demoAction(s, { type: "viewer", id: "c2" });
  assert.equal(demoBalance(other).code, null);
  assert.throws(() => demoAction(other, pay));
  assert.throws(() => demoAction({ ...s, dues: s.dues.slice(1) }, pay));
  const paid = demoAction(s, pay);
  assert.equal(paid.records.at(-1).amount, total);
  assert.equal(demoBalance(chat(paid, "Pix")).code, null);
  assert.throws(() => demoAction(paid, pay));
});
