import { createHash } from "node:crypto";
import type { supabase } from "./supabase";
import { normalize, slotQuery, crmRequest } from "./mary-dialogue.mjs";
import { availabilityReply, parseLocal } from "./mary-sales.mjs";
type DB = Awaited<ReturnType<typeof supabase>>;
export async function staffDialogue(
  message: string,
  db: DB,
  actor: string,
  role: string,
  thread?: string,
) {
  const crm = crmRequest(message),
    slot = slotQuery(message);
  const [op, booking, version, date, key, ...extra] = message
    .split("|")
    .map((s) => s.trim());
  const reschedule = normalize(op) === "solicitar reagendamento";
  if (!crm && !slot && !reschedule) return null;
  if (!["operator", "manager", "admin"].includes(role))
    return { reply: "Perfil sem acesso comercial.", status: 403 };
  if (thread) {
    const clear = await db.rpc("remember_mary_context", {
      p_thread: thread,
      p_intent: "none",
      p_period: "today",
    });
    if (clear.error || clear.data !== true)
      return { reply: "Contexto indisponível.", status: 503 };
  }
  if (reschedule) {
    const uuid = /^[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}$/i;
    const start = parseLocal(date);
    if (
      extra.length ||
      !uuid.test(booking) ||
      !/^\d{1,15}$/.test(version) ||
      !start ||
      !uuid.test(key)
    )
      return {
        reply:
          "Solicitar reagendamento | ID reserva | versão | AAAA-MM-DDTHH:MM (Fortaleza) | referência UUID",
        status: 400,
      };
    const task = await db.rpc("mary_reschedule_review", {
      p_booking: booking,
      p_version: Number(version),
      p_start: start,
      p_key: key,
    });
    if (task.error || !uuid.test(task.data))
      return {
        reply:
          "Solicitação não confirmada. Confira a reserva, versão, horário e acesso.",
        status: 409,
      };
    return {
      reply:
        "Tarefa de revisão registrada: " +
        task.data +
        ". A reserva original permanece inalterada até a análise da equipe.",
    };
  }
  if (crm) {
    if (crm.invalid)
      return {
        reply:
          "Cadastrar cliente | departamento | nome | telefone ou - | e-mail ou - | referência única",
        status: 400,
      };
    const { data, error } = await db.from("departments").select("id,name");
    if (error)
      return { reply: "Não consegui consultar os departamentos.", status: 503 };
    const matches = data?.filter(
      (d) =>
        d.id === crm.department ||
        normalize(d.name) === normalize(crm.department),
    );
    if (matches?.length !== 1)
      return {
        reply: "Informe um departamento acessível pelo nome exato ou ID.",
        status: 409,
      };
    const h = createHash("sha256")
      .update(JSON.stringify([actor, "mary-crm", crm.reference]))
      .digest("hex");
    const id = [
      h.slice(0, 8),
      h.slice(8, 12),
      "4" + h.slice(13, 16),
      "8" + h.slice(17, 20),
      h.slice(20, 32),
    ].join("-");
    const row = {
      id,
      department_id: matches[0].id,
      name: crm.name,
      email: crm.email,
      phone: crm.phone,
    };
    const insert = await db.from("customers").insert(row).select("id").single();
    if (!insert.error && insert.data?.id === id)
      return { reply: "Cliente cadastrado no CRM. ID " + id };
    if (insert.error?.code === "23505") {
      const old = await db
        .from("customers")
        .select("id,department_id,name,email,phone")
        .eq("id", id)
        .is("archived_at", null)
        .maybeSingle();
      const saved = old.data;
      if (
        !old.error &&
        saved &&
        (Object.keys(row) as (keyof typeof row)[]).every(
          (k) => saved[k] === row[k],
        )
      )
        return { reply: "Cadastro já registrado. ID " + id };
    }
    return {
      reply:
        "Cadastro não confirmado. Confira os dados, o acesso e a referência no CRM.",
      status: 409,
    };
  }
  if (!slot) return null;
  const catalog = await db.rpc("list_staff_services");
  if (catalog.error || !Array.isArray(catalog.data))
    return { reply: "Catálogo indisponível.", status: 503 };
  const matches = catalog.data.filter(
    (s: { id: string; name: string }) =>
      s.id === slot.service || normalize(s.name) === slot.service,
  );
  if (matches.length !== 1)
    return {
      reply:
        "Use o nome exato ou ID de um serviço acessível. Não identifiquei um único serviço.",
      status: 409,
    };
  const result = await db.rpc("mary_sales_availability", {
    p_service: matches[0].id,
    p_start: slot.start,
    p_end: slot.end,
    p_party: slot.party,
  });
  if (result.error || !result.data)
    return {
      reply: "Não consegui verificar esse horário no ERP.",
      status: 409,
    };
  return {
    reply:
      slot.date +
      " às " +
      slot.slot +
      " · Fortaleza · 1 hora · " +
      slot.party +
      " pessoa(s)\n" +
      availabilityReply(result.data),
  };
}
