import { parseLocal } from "./mary-sales.mjs";
export const normalize = (s) =>
  s
    .normalize("NFD")
    .replace(/[\u0300-\u036f]/g, "")
    .trim()
    .toLowerCase()
    .replace(/\s+/g, " ");

// No executable command may be inferred from context. Only read-only date refinements.
export function slotQuery(message, previous = null) {
  const q = normalize(message).replace(/[?!.]+$/, "");
  const full =
    /^(?:disponibilidade(?: de)?|tem|consultar) (.{1,100}?) (?:em |dia |para )?(\d{4}-\d\d-\d\d|\d\d\/\d\d\/\d{4}) (?:as )?(\d\d?)(?::|h)(\d\d)?(?: para (\d{1,3}) pessoas?)?$/.exec(
      q,
    );
  const follow = previous && /^e (?:as )?(\d\d?)(?::|h)(\d\d)?$/.exec(q);
  if (!full && !follow) return null;
  const service = full ? full[1] : previous.service;
  if (service.includes("|")) return null;
  const date = full ? full[2].split("/").reverse().join("-") : previous.date;
  const party = full ? Number(full[5] || 1) : previous.party;
  const slot =
    (full ? full[3] : follow[1]).padStart(2, "0") +
    ":" +
    ((full ? full[4] : follow[2]) || "00");
  const start = parseLocal(date + "T" + slot);
  if (!start || party < 1 || party > 500) return null;
  return {
    service,
    date,
    slot,
    party,
    start,
    end: new Date(Date.parse(start) + 3600000).toISOString(),
  };
}
export function crmRequest(message) {
  const [op, department, name, phone, email, reference, ...extra] = message
    .split("|")
    .map((s) => s.trim());
  if (normalize(op) !== "cadastrar cliente") return null;
  if (
    extra.length ||
    !department ||
    !name ||
    name.length < 2 ||
    name.length > 150 ||
    !phone ||
    !email ||
    !reference ||
    !/^[\w.-]{1,100}$/.test(reference) ||
    /[\x00-\x1f]/.test(message) ||
    (phone !== "-" &&
      (!/^\+?[\d ()-]{7,30}$/.test(phone) ||
        phone.replace(/\D/g, "").length < 7)) ||
    (email !== "-" && (email.length > 254 || !/^\S+@\S+\.\S+$/.test(email)))
  )
    return { invalid: true };
  return {
    invalid: false,
    department,
    name,
    phone: phone === "-" ? null : phone,
    email: email === "-" ? null : email,
    reference,
  };
}
