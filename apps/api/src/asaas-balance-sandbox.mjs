import { sandboxPixCode } from "./asaas-pix-sandbox.mjs";

// The trusted store must resolve the verified thread and read all approved
// receivables and reconciled payments in one snapshot. Never accept chat data.
function snapshot(thread, data) {
  const reject = () => {
    throw Error("Balance requires review");
  };
  if (
    !thread ||
    data?.thread !== thread ||
    data.authorized !== true ||
    data.complete !== true ||
    !data.customer_id ||
    !Array.isArray(data.items)
  )
    reject();
  const seen = new Set(),
    lines = [];
  let total = 0;
  for (const {
    id,
    customer_id,
    currency,
    amount_minor,
    paid_minor,
  } of data.items) {
    if (
      typeof id !== "string" ||
      !id ||
      seen.has(id) ||
      customer_id !== data.customer_id ||
      currency !== "BRL" ||
      !Number.isSafeInteger(amount_minor) ||
      !Number.isSafeInteger(paid_minor) ||
      paid_minor < 0 ||
      paid_minor > amount_minor
    )
      reject();
    seen.add(id);
    const due = amount_minor - paid_minor;
    if (due) lines.push([id, due]);
    total += due;
  }
  if (!total) return null;
  const job = data.job;
  if (
    !Number.isSafeInteger(total) ||
    job?.approved !== true ||
    job.mode !== "sandbox" ||
    job.customer_id !== data.customer_id ||
    job.amount_minor !== total ||
    !Array.isArray(job.allocations) ||
    !job.allocations.every(
      (line) =>
        Array.isArray(line) &&
        line.length === 2 &&
        typeof line[0] === "string" &&
        Number.isSafeInteger(line[1]) &&
        line[1] > 0,
    )
  )
    reject();
  const order = ([a], [b]) => (a < b ? -1 : a > b ? 1 : 0);
  const allocation = JSON.stringify(lines.sort(order));
  if (allocation !== JSON.stringify([...job.allocations].sort(order))) reject();
  return {
    job,
    total,
    key: JSON.stringify([
      job.customer_id,
      job.id,
      job.provider_payment_id,
      job.due_date,
      job.hold_until,
      allocation,
    ]),
  };
}

export async function approvedBalancePix(
  thread,
  store,
  config,
  fetcher = fetch,
  now = Date.now,
) {
  const read = async () => snapshot(thread, await store.readBalance(thread));
  const initial = await read();
  if (!initial) return null;
  const clock = typeof now === "function" ? now : () => now;
  const start = clock();
  const hold =
    initial.job.hold_until == null
      ? Infinity
      : Date.parse(initial.job.hold_until);
  if (!Number.isFinite(start) || !(hold > start))
    throw Error("Expired allocation");
  const code = await sandboxPixCode(initial.job, config, fetcher, start);
  if ((await read())?.key !== initial.key) throw Error("Balance changed");
  const checked = clock();
  // Provider acceptance may outlast the booking hold. Never imply that a
  // late payment preserves the resource or automatically confirms a booking.
  const usableUntil = Math.min(
    Date.parse(code.expires_at),
    hold,
    Date.parse(initial.job.due_date + "T00:00:00-03:00") + 86400000,
  );
  if (!Number.isFinite(checked) || checked < start || !(usableUntil > checked))
    throw Error("Expired Pix request");
  return {
    ...code,
    use_before: new Date(usableUntil).toISOString(),
    amount_minor: initial.total,
  };
}
