// Deterministic clarification prompts only. No account data, inferred identity,
// service promises or authority to act. Ambiguous messages retain the chosen locale.
const messages = {
  "pt-BR": {
    general: "Pode me contar um pouco mais sobre o que você precisa?",
    handoff: "Quer que alguém da equipe continue este atendimento?",
    audio:
      "Não consegui entender o áudio com segurança. Pode repetir em um local tranquilo ou escrever a mensagem?",
    media: "Pode me dizer o que devo conferir nesse arquivo?",
    conflict:
      "Encontrei informações diferentes. Pode confirmar por escrito qual delas devo considerar?",
    payment:
      "O comprovante precisa de conferência. Se já pagou, aguarde a confirmação antes de pagar novamente.",
    document:
      "Não consegui ler todos os dados. Pode enviar uma cópia mais nítida, sem informações sensíveis?",
    location:
      "Você quer usar essa localização como referência? Pode confirmar o ponto de encontro por escrito?",
    contact:
      "Recebi um contato. Como posso ajudar? Só compartilhe dados com autorização.",
    confirmation:
      "Confirme os dados por escrito antes de prosseguirmos, por favor.",
    unsupported:
      "Ainda não consigo ler esse formato. Pode enviar sua pergunta por escrito?",
  },
  en: {
    general: "Could you tell me a little more about what you need?",
    handoff: "Would you like a member of our team to take over?",
    audio:
      "I couldn't make out the audio clearly. Could you record it again in a quiet place or type your message?",
    media: "What would you like me to check in this file?",
    conflict:
      "I found conflicting details. Could you confirm in writing which ones to use?",
    payment:
      "The payment receipt needs verification. If you've already paid, please wait for confirmation before paying again.",
    document:
      "I couldn't read all the details. Could you send a clearer copy without sensitive information?",
    location:
      "Would you like to use this location as a reference? Please confirm the meeting point in writing.",
    contact:
      "I received a contact. How can I help? Please share personal details only with permission.",
    confirmation: "Please confirm the details in writing before we continue.",
    unsupported: "I can't read this format yet. Could you type your question?",
  },
  es: {
    general: "¿Podrías contarme un poco más sobre lo que necesitas?",
    handoff: "¿Quieres que alguien del equipo continúe la atención?",
    audio:
      "No pude entender bien el audio. ¿Puedes repetirlo en un lugar tranquilo o escribir tu mensaje?",
    media: "¿Qué te gustaría que revisara en este archivo?",
    conflict:
      "Encontré datos distintos. ¿Puedes confirmar por escrito cuáles debo considerar?",
    payment:
      "El comprobante requiere verificación. Si ya pagaste, espera la confirmación antes de volver a pagar.",
    document:
      "No pude leer todos los datos. ¿Puedes enviar una copia más clara sin información sensible?",
    location:
      "¿Quieres usar esta ubicación como referencia? Confirma por escrito el punto de encuentro, por favor.",
    contact:
      "Recibí un contacto. ¿Cómo puedo ayudarte? Comparte datos personales solo con autorización.",
    confirmation:
      "Por favor, confirma los datos por escrito antes de continuar.",
    unsupported:
      "Aún no puedo leer este formato. ¿Puedes escribir tu pregunta?",
  },
};
const validLocale = (locale) =>
  typeof locale === "string" && Object.hasOwn(messages, locale)
    ? locale
    : "pt-BR";

export function customerLocale(message, fallback = "pt-BR") {
  const text =
    typeof message === "string"
      ? message.slice(0, 2000).normalize("NFC").toLowerCase()
      : "";
  const tokens = new Set(text.match(/[\p{L}]+/gu) || []);
  const options = [
    [
      "pt-BR",
      [
        "oi",
        "olá",
        "obrigada",
        "obrigado",
        "gostaria",
        "quero",
        "você",
        "posso",
        "amanhã",
        "horário",
        "preço",
      ],
    ],
    [
      "en",
      [
        "hello",
        "hi",
        "thanks",
        "would",
        "like",
        "want",
        "can",
        "please",
        "book",
        "tomorrow",
        "price",
        "could",
        "where",
        "english",
      ],
    ],
    [
      "es",
      [
        "hola",
        "gracias",
        "quisiera",
        "quiero",
        "puedo",
        "mañana",
        "cuánto",
        "precio",
        "necesito",
        "dónde",
        "español",
      ],
    ],
  ];
  const scores = options
    .map(([locale, words]) => ({
      locale,
      score: words.filter((word) => tokens.has(word)).length,
    }))
    .sort((a, b) => b.score - a.score);
  return scores[0].score > scores[1].score
    ? scores[0].locale
    : validLocale(fallback);
}

export function clarification(locale, reason = "general") {
  const copy = messages[validLocale(locale)];
  return typeof reason === "string" && Object.hasOwn(copy, reason)
    ? copy[reason]
    : copy.general;
}
