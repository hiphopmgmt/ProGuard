import test from "node:test";
import assert from "node:assert/strict";
import {
  customerLocale,
  clarification,
} from "../apps/web/lib/mary-language.mjs";

test("language selection respects context for neutral or ambiguous replies", () => {
  assert.equal(customerLocale("Olá, quero uma reserva."), "pt-BR");
  assert.equal(customerLocale("Hi! I'd like a boat tomorrow."), "en");
  assert.equal(customerLocale("¿Cuánto cuesta mañana?"), "es");
  assert.equal(customerLocale("OK! 12:00", "es"), "es");
  assert.equal(customerLocale("Oi, hello!", "en"), "en");
  assert.equal(customerLocale(null, "constructor"), "pt-BR");
  assert.equal(clarification("toString", "__proto__"), clarification("pt-BR"));
});
test("all media clarifications have pt-BR, en and es variants and avoid automatic claims", () => {
  for (const reason of [
    "general",
    "handoff",
    "audio",
    "media",
    "conflict",
    "payment",
    "document",
    "location",
    "contact",
    "confirmation",
    "unsupported",
  ]) {
    const translated = ["pt-BR", "en", "es"].map((locale) =>
      clarification(locale, reason),
    );
    assert.equal(new Set(translated).size, 3);
    for (const text of translated) {
      assert.ok(text.trim().length > 10 && text.length < 360);
      if (reason !== "general")
        assert.notEqual(text, clarification(customerLocale(text)));
    }
  }
});
