import { NextResponse } from "next/server";
import { supabase, configured } from "../../../../lib/supabase";
import { uuid } from "../../../../lib/mary-core.mjs";

export const dynamic = "force-dynamic";
const reply = (data: unknown, status = 200) =>
  NextResponse.json(data, {
    status,
    headers: { "Cache-Control": "private, no-store" },
  });
export async function POST(request: Request) {
  try {
    if (!configured()) return reply(null, 503);
    if (request.headers.get("origin") !== new URL(request.url).origin)
      return reply(null, 403);
    const { action, thread, before } = await request.json();
    if (
      !["list", "read", "delete"].includes(action) ||
      (action !== "list" && !uuid(thread)) ||
      (before !== undefined && (!Number.isSafeInteger(before) || before < 1))
    )
      return reply(null, 400);
    const db = await supabase();
    const auth = await db.auth.getUser();
    if (auth.error || !auth.data.user) return reply(null, 401);
    // The RPC derives the actor and checks active membership, MFA and department on every access.
    const { data, error } = await db.rpc("mary_history", {
      p_action: action,
      p_thread: thread ?? null,
      p_before: before ?? null,
    });
    return error
      ? reply(null, error.code === "42501" ? 403 : 503)
      : reply(data);
  } catch {
    return reply(null, 503);
  }
}
