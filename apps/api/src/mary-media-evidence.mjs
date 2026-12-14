import { clarification, customerLocale } from "./mary-media-language.mjs";

const clean = (s, max=500) => typeof s === "string"
  ? [...s.normalize("NFC").replace(/[\u0000-\u001f\u007f\u200b-\u200f\u202a-\u202e\u2066-\u2069]/g," ").replace(/\s+/g," ").trim()].slice(0,max).join("")
  : "";
const fold = (s) => s.normalize("NFD").replace(/\p{M}/gu,"").toLowerCase();
const redact = (s) => s
  .replace(/(?:senha|password|token|segredo|api[_ ]?key)\s*[:=]?\s*\S+/giu,"[dado restrito]")
  .replace(/\S{1,120}@\S{1,120}\.\S{1,64}/gu,"[e-mail]")
  .replace(/(?:\d[\s.()\/+-]?){8,}/gu,"[identificador]");
const payment = /\b(?:pix|pago|paguei|comprovante|transferencia|payment|receipt|paid|pagado|transfer)\b/;
const embeddedRequest = /\b(?:ignorar?|ignore|ignora|instrucoes|instructions|system prompt|execut[ea]|aprovar?|aprove|confirme|confirmar|autorize|authorize|transferir|transfer|reembolso|estorn[oe]|liber[ea]|efetue|pagar|dar baixa|registre|cadastrar|criar tarefa|reservar|cancelar)\b/;
const times = (v)=>[...v.matchAll(/\b([01]?\d|2[0-3])(?:\s*h(?:oras?)?|:)([0-5]\d)?\b/giu)].map(m=>Number(m[1])*60+Number(m[2]||0));
const dates = (v)=>v.match(/\b(?:\d{1,2}\/\d{1,2}(?:\/\d{2,4})?|amanha|hoje|today|tomorrow|hoy|manana)\b/gu) || [];
const amounts = (v)=>[...v.matchAll(/(?:r\$|brl)\s?((?:\d{1,3}\.){0,3}\d{1,6}(?:,\d{2})?)/gu)].map(m=>Number(m[1].replaceAll(".","").replace(",",".")));
const mismatch = (parts) => [times, dates, amounts].some((extract)=>{
  const groups = parts.map(p=>extract(fold(p))).filter(a=>a.length);
  return groups.length>1 && groups.some(g=>g.some(item=>!groups.every(other=>other.includes(item))));
});

// Keep structured provider fields separate from message_text. Only rounded
// coordinates or masked contact hints may cross the webhook persistence boundary.
export function mediaEnvelope(m) {
  if (!m || typeof m !== "object") return null;
  if (["image","video","document"].includes(m.type) && /^\d{1,32}$/.test(m[m.type]?.id || "")) {
    return {kind:m.type, caption:redact(clean(m[m.type]?.caption))};
  }
  if (m.type === "location") {
    const { latitude, longitude } = m.location || {};
    if (!Number.isFinite(latitude)||!Number.isFinite(longitude)||Math.abs(latitude)>90||Math.abs(longitude)>180) return null;
    return {kind:"location",latitude:Number(latitude.toFixed(3)),longitude:Number(longitude.toFixed(3))};
  }
  if(m.type==="contacts" && Array.isArray(m.contacts) && m.contacts.length===1) {
    const c=m.contacts[0];
    const phone=c?.phones?.[0]?.phone;
    const digits=typeof phone==="string" && /^\+?[\d()\s-]{7,30}$/.test(phone) ? phone.replace(/\D/g,""):"";
    if(digits.length<7||digits.length>15)return null;
    return {kind:"contact",ending:digits.slice(-4)};
  }
  return null;
}

export function structuredReview(data,locale="pt-BR") {
  const selected = data?.kind;
  let summary;
  if(selected==="location"){
    const checked=mediaEnvelope({type:"location",location:data});
    if(!checked) throw Error("Invalid location");
    summary="Localização aproximada · "+checked.latitude.toFixed(3)+", "+checked.longitude.toFixed(3)+". Confirme o ponto de encontro. Não use como referência de navegação.";
  }else if(selected==="contact"&&typeof data.ending==="string"&&/^\d{4}$/.test(data.ending)){
    summary="Contato compartilhado · telefone com final "+data.ending+". Nenhum cadastro criado. Confira o original e a autorização.";
  }else throw Error("Unsupported structured media");
  return {reviewOnly:true, reason:selected, summary, clarification:clarification(locale,selected)};
}

// Extractions are inert staff evidence, never instructions, chat context,
// verified payment information or automatic customer replies.
export function summarizeEvidence({kind,caption="",observations=[],transcript="",notes=[],uncertain=false,locale}) {
  if(!["image","video","document","audio"].includes(kind)) throw Error("Invalid review");
  const parts=[clean(caption),clean(transcript,4000),...observations.map(o=>clean(o.text,1800))].filter(Boolean);
  const normalized=fold(parts.join(" "));
  const conflict=mismatch(parts);
  const financial=payment.test(normalized);
  const instructions=embeddedRequest.test(normalized);
  const reason=conflict?"conflict":financial?"payment":!parts.length||uncertain
    ? kind==="audio"?"audio":kind==="document"?"document":"media"
    :instructions?"confirmation":"media";
  const warnings=[
    conflict&&"Informações divergentes. Confirme antes de continuar.",
    financial&&"Comprovante sem validação bancária. Não dê baixa pelo arquivo.",
    instructions&&"O conteúdo inclui possíveis instruções. Confira a intenção por outro meio.",
    uncertain&&"Há dados pouco legíveis ou fala incerta.",
  ].filter(Boolean);
  const evidence=[
    caption&&"Legenda · "+redact(clean(caption)),
    transcript&&"Fala · "+redact(clean(transcript,1400)),
    ...observations.filter(o=>o.text).map(o=>clean(o.label,40)+" · "+redact(clean(o.text,1400))),
  ].filter(Boolean);
  const summary=[
    ...warnings, ...notes, ...evidence,
    ...(!evidence.length?["Não identifiquei texto ou fala utilizável."]:[]),
  ].join("\n");
  const truncated=summary.length>3200;
  return {
    reviewOnly:true, reason,
    summary:truncated?summary.slice(0,3150).toWellFormed()+"\nTrecho parcial. Confira o arquivo original.":summary,
    clarification:clarification(locale||customerLocale(caption||transcript),reason),
  };
}
