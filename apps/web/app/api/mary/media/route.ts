import {
  localReady,
  transcribeLocal,
} from "../../../../../api/src/mary-local-stt.mjs";
import { NextResponse } from "next/server";
import { createHash } from "node:crypto";
import { supabase, configured } from "../../../../lib/supabase";
import { uuid } from "../../../../lib/mary-core.mjs";
import {
  MAX_REQUEST_BYTES,
  MAX_MEDIA_BYTES,
  readBounded,
  inspectMedia,
  mediaOperation,
  decodeText,
  visionText,
} from "../../../../lib/mary-media-policy.mjs";
import {
  providerReady,
  transcribe,
  analyzeImage,
  synthesize,
} from "../../../../lib/mary-media-provider.mjs";
export const runtime = "nodejs";
export const dynamic = "force-dynamic";
export const maxDuration = 60;
const headers = {
  "Cache-Control": "no-store",
  "X-Content-Type-Options": "nosniff",
};
const response = (reply: string, status = 200) =>
  NextResponse.json({ reply }, { status, headers });
export async function POST(request: Request) {
  if (!configured()) return response("ERP indisponível.", 503);
  const origin = request.headers.get("origin");
  if (origin && origin !== new URL(request.url).origin)
    return response("Origem inválida.", 403);
  if (Number(request.headers.get("content-length") || 0) > MAX_REQUEST_BYTES)
    return response("Arquivo acima do limite de 3,5 MB.", 413);
  const type = request.headers.get("content-type") || "";
  if (!type.startsWith("multipart/form-data;"))
    return response("Formato de requisição inválido.", 400);
  const db = await supabase();
  const { data: auth, error: ae } = await db.auth.getUser();
  if (ae || !auth.user) return response("Sessão inválida.", 401);
  const { data: m, error: me } = await db
    .from("memberships")
    .select("role,active")
    .eq("user_id", auth.user.id)
    .eq("active", true)
    .maybeSingle();
  if (me || !m || !["admin", "manager", "operator", "finance"].includes(m.role))
    return response("Acesso negado.", 403);
  if (m.role !== "operator") {
    const { data: aal, error } =
      await db.auth.mfa.getAuthenticatorAssuranceLevel();
    if (error || aal?.currentLevel !== "aal2")
      return response("Validação MFA necessária.", 403);
  }
  let form: FormData;
  try {
    const raw = await readBounded(request.body, MAX_REQUEST_BYTES);
    form = await new Response(raw.buffer, {
      headers: { "Content-Type": type },
    }).formData();
  } catch {
    return response("Envio inválido ou acima do limite.", 413);
  }
  const allowed = [
    "operation",
    "file",
    "text",
    "consent",
    "inbox",
    "digest",
    "bytes",
  ];
  const seen = new Set<string>();
  for (const k of form.keys()) {
    if (!allowed.includes(k) || seen.has(k))
      return response("Parâmetros inválidos.", 400);
    seen.add(k);
  }
  const operation = form.get("operation"),
    inbox = form.get("inbox") || null,
    consent = form.get("consent") === "true";
  if (
    typeof operation !== "string" ||
    !["transcription", "vision", "text", "local_scan", "speech"].includes(
      operation,
    ) ||
    (inbox !== null && !uuid(inbox))
  )
    return response("Operação inválida.", 400);
  const config = {
    enabled: process.env.MARY_MULTIMODAL_ENABLED === "true",
    privacyApproved: process.env.MARY_MULTIMODAL_PRIVACY_APPROVED === "true",
    key: process.env.MARY_OPENAI_API_KEY,
    transcriptionModel: process.env.MARY_TRANSCRIPTION_MODEL,
    visionModel: process.env.MARY_VISION_MODEL,
    speechModel: process.env.MARY_SPEECH_MODEL,
    voice: process.env.MARY_SPEECH_VOICE || "coral",
  };
  const backend = process.env.MARY_TRANSCRIPTION_BACKEND ?? "openai";
  const local = operation === "transcription" && backend === "local";
  if (operation === "transcription" && !["local", "openai"].includes(backend))
    return response("Configuração de áudio inválida.", 503);
  if (
    local &&
    (!config.enabled ||
      !config.privacyApproved ||
      !consent ||
      !localReady(process.env))
  )
    return response("Transcrição local indisponível ou sem autorização.", 503);
  const cloud = ["transcription", "vision", "speech"].includes(operation);
  if (cloud && !local && !providerReady(config, operation, consent))
    return response(
      "Processamento externo desativado ou não autorizado. Use a leitura local quando disponível.",
      503,
    );
  let digest: string | null = null,
    bytes = 0,
    buffer: Uint8Array<ArrayBuffer> | null = null,
    info: ReturnType<typeof inspectMedia> | null = null,
    spoken = "";
  try {
    if (operation === "speech") {
      const t = form.get("text");
      if (
        inbox ||
        form.has("file") ||
        typeof t !== "string" ||
        !t.trim() ||
        t.length > 1200
      )
        throw Error();
      spoken = t.trim();
      bytes = Buffer.byteLength(spoken);
    } else if (operation === "local_scan") {
      const d = form.get("digest");
      bytes = Number(form.get("bytes"));
      if (
        form.has("file") ||
        typeof d !== "string" ||
        !/^[a-f0-9]{64}$/.test(d) ||
        !Number.isSafeInteger(bytes) ||
        bytes < 1 ||
        bytes > MAX_MEDIA_BYTES
      )
        throw Error();
      digest = d;
    } else {
      const file = form.get("file");
      if (
        !(file instanceof File) ||
        file.size < 1 ||
        file.size > MAX_MEDIA_BYTES
      )
        throw Error();
      buffer = new Uint8Array(await file.arrayBuffer());
      info = inspectMedia(buffer, file.name, file.type);
      if (mediaOperation(info, operation === "vision") !== operation)
        throw Error();
      digest = createHash("sha256").update(buffer).digest("hex");
      bytes = buffer.byteLength;
    }
  } catch {
    return response(
      "Arquivo, formato ou parâmetros inválidos. Limite: 3,5 MB.",
      400,
    );
  }
  const limit = Number(process.env.MARY_MEDIA_DAILY_LIMIT || 20);
  if (cloud && (!Number.isSafeInteger(limit) || limit < 1 || limit > 30))
    return response("Limite de processamento externo não configurado.", 503);
  const start = await db.rpc("begin_mary_media", {
    p_operation: operation,
    p_inbox: inbox,
    p_digest: digest,
    p_bytes: bytes,
    p_limit: cloud ? limit : 20,
  });
  if (start.error)
    return response(
      "Não foi possível autorizar a análise.",
      start.error.code === "42501" ? 403 : 503,
    );
  if (!start.data) return response("Limite de processamento atingido.", 429);
  const job = start.data;
  try {
    let reply = "",
      transcript: string | undefined,
      vision: unknown,
      voice: Uint8Array<ArrayBuffer> | undefined;
    if (operation === "local_scan")
      reply =
        "Leitura local registrada como declaração da equipe. Conteúdo não armazenado.";
    else if (operation === "text")
      reply =
        "Texto extraído · revise antes de utilizar\n\n" + decodeText(buffer!);
    else if (operation === "transcription") {
      transcript = local
        ? await transcribeLocal(buffer!, info!.mime, process.env)
        : await transcribe(buffer!, info!, config, consent);
      reply =
        (local ? "Transcrição local" : "Transcrição externa") +
        " preliminar · revise antes de consultar o ERP\n\n" +
        transcript;
    } else if (operation === "vision") {
      vision = await analyzeImage(buffer!, info!, config, consent);
      reply = visionText(vision);
    } else voice = await synthesize(spoken, config, consent);
    const completed = await db.rpc("finish_mary_media", {
      p_id: job,
      p_success: true,
    });
    if (completed.error || completed.data !== true)
      throw Error("Audit unavailable");
    if (voice)
      return new Response(voice.buffer, {
        headers: {
          ...headers,
          "Content-Type": "audio/mpeg",
          "Content-Disposition": 'inline; filename="mary.mp3"',
          "X-Mary-AI-Voice": "true",
        },
      });
    return NextResponse.json(
      { reply, transcript, vision, job, reviewOnly: true },
      { headers },
    );
  } catch (error) {
    await db.rpc("finish_mary_media", { p_id: job, p_success: false });
    const code = (error as { code?: string })?.code;
    if (local && code === "duration")
      return response(
        "O áudio ultrapassa dois minutos. Divida a gravação em partes.",
        422,
      );
    if (local && code === "empty")
      return response(
        "Não identifiquei fala. Grave novamente em um local silencioso.",
        422,
      );
    if (local && code === "busy")
      return response(
        "Transcrição em andamento. Aguarde e tente novamente.",
        429,
      );
    return response(
      "Não foi possível concluir a análise. Confira o arquivo e tente novamente.",
      503,
    );
  }
}
