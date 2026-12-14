// PostgreSQL autocommit repository. Connect only with a dedicated, reviewed
// principal. No deployment, listeners, schedulers or credentials are implicit.
import { approvedBalancePix } from "./asaas-balance-sandbox.mjs";
import { asaasSandboxConfig } from "./asaas-pix-sandbox.mjs";
import {
  sandboxChargeTick,
  sandboxEventTick,
} from "./asaas-sandbox-coordinator.mjs";
import { sandboxWebhookHandler } from "./asaas-sandbox-http.mjs";

function identifier(value) {
  if (
    typeof value !== "string" ||
    !/^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i.test(value)
  )
    throw Error("Invalid finance identifier");
  return value.toLowerCase();
}

async function one(query, sql, args = []) {
  const result = await query(sql, args);
  if (
    !Array.isArray(result?.rows) ||
    result.rows.length !== 1 ||
    result.rows[0]?.value === undefined
  )
    throw Error("Invalid finance repository response");
  return result.rows[0].value;
}

// The environment is deliberately hard-coded in SQL. Even a compromised
// sandbox webhook cannot submit events against live provider references.
export function maryFinanceStore(query, { obligationId = null } = {}) {
  const selected = obligationId === null ? null : identifier(obligationId);
  if (typeof query !== "function") throw Error("Finance repository required");
  const invoke = (action, args = {}) => one(query,
    "select proguard_private.mary_pix_sandbox($1::text,$2::jsonb) as value",
    [action, JSON.stringify(args)]);
  return Object.freeze({
    readBalance: (thread) => invoke("balance", {thread: identifier(thread), obligation: selected}),
    statement: (thread) => invoke("statement", {thread: identifier(thread)}),
    claimCharge: () => invoke("claim_charge"),
    finishCharge: (charge, lease, payment) => invoke("finish_charge", {
      charge: identifier(charge), lease: identifier(lease), payment,
    }),
    enqueueEvent(event) {
      if (event?.mode !== "sandbox") throw Error("Invalid finance environment");
      return invoke("enqueue_event", {event: event.event_id, payment: event.provider_payment_id, kind: event.kind});
    },
    claimEvent: () => invoke("claim_event"),
    finishEvent: (event, lease, status, amount, paidOn) => invoke("finish_event", {
      event, lease: identifier(lease), status, amount, paid_on: paidOn,
    }),
  });
}

export function maryFinanceReceipt(query, thread, charge) {
  // Separate, read-only access. The database verifies the current holder,
  // disclosure, policy, dispute state and every reconciled movement.
  return one(
    query,
    "select proguard_private.mary_pix_receipt($1::uuid,$2::uuid) as value",
    [identifier(thread), identifier(charge)],
  );
}

export function maryFinanceSandbox({
  env = {},
  query,
  fetcher,
  clock = Date.now,
} = {}) {
  const config = asaasSandboxConfig(env);
  if (!config) return null;
  if (typeof fetcher !== "function" || typeof clock !== "function")
    throw Error("Sandbox transport required");
  const store = maryFinanceStore(query);
  return Object.freeze({
    webhook: sandboxWebhookHandler(config, store),
    create: () => sandboxChargeTick(store, config, fetcher, clock()),
    verify: () => sandboxEventTick(store, config, fetcher, clock()),
    statement: store.statement,
    copy: (thread, obligationId = null) =>
      approvedBalancePix(
        identifier(thread),
        maryFinanceStore(query, { obligationId }),
        config,
        fetcher,
        clock,
      ),
  });
}
