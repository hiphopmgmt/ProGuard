import assert from "node:assert/strict";
import { staffDialogue } from "../../apps/web/lib/mary-staff.ts";
const actor = "aaaaaaaa-aaaa-4aaa-aaaa-aaaaaaaaaaaa";
const dept = "bbbbbbbb-bbbb-4bbb-bbbb-bbbbbbbbbbbb";
const customers = new Map();
const db = {
  from(table) {
    if (table === "departments")
      return { select: () => ({ data: [{ id: dept, name: "Marina" }] }) };
    assert.equal(table, "customers");
    return {
      insert(row) {
        return {
          select: () => ({
            single() {
              if (customers.has(row.id)) return { error: { code: "23505" } };
              customers.set(row.id, row);
              return { data: row };
            },
          }),
        };
      },
      select() {
        return {
          eq: (_, id) => ({
            is: () => ({ maybeSingle: () => ({ data: customers.get(id) }) }),
          }),
        };
      },
    };
  },
  rpc(name, args) {
    if (name === "remember_mary_context") return { data: true };
    if (name === "list_staff_services")
      return { data: [{ id: dept, name: "Jet Ski" }] };
    if (name === "mary_reschedule_review") return { data: args.p_key };
    assert.equal(name, "mary_sales_availability");
    assert.equal(args.p_service, dept);
    assert.equal(args.p_party, 2);
    return {
      data: {
        status: "manual_review",
        reason: "policy_missing_or_manual_pricing",
      },
    };
  },
};
const ask = (message, role = "operator") =>
  staffDialogue(message, db, actor, role, dept);
const add = "Cadastrar cliente | Marina | Teste | - | - | teste1";
assert.equal((await ask(add, "finance")).status, 403);
assert.match((await ask(add)).reply, /cadastrado/);
assert.match((await ask(add)).reply, /já registrado/);
assert.equal((await ask(add.replace("Teste", "Novo"))).status, 409);
assert.equal(customers.size, 1);
assert.match(
  (await ask("Tem Jet ski em 2027-01-01 às 10h para 2 pessoas?")).reply,
  /revisão necessária/,
);
assert.match(
  (
    await ask(
      "Solicitar reagendamento | " +
        dept +
        " | 1 | 2027-01-01T12:00 | " +
        actor,
    )
  ).reply,
  /inalterada/,
);
console.log("Staff operations passed with local DB adapter");
