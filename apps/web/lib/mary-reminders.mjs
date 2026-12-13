// Absolute offsets from the unanswered prompt. Skip missed steps on resume.
const minutes = [5, 20, 60];
export function startReminders(topic, now, detail = "") {
  const options = {
    "launch-menu": [
      "Oi! 😊 Qual embarcação você quer que a equipe prepare para a descida? Pode responder só com o número.",
      "Ainda quer seguir com a descida? Se quiser, toque no nome da embarcação na lista.",
      "Vou pausar os lembretes por aqui. ⚓ Quando quiser retomar a descida, é só escolher a embarcação.",
    ],
    "pix-offer": [
      "Posso facilitar pra você? 😊 Quer receber um único Pix com o total em aberto?",
      "Ficou alguma dúvida sobre os valores? Posso mostrar as pendências antes de você decidir.",
      "Vou pausar os lembretes. Se quiser retomar, escreva “Pix” e eu consulto o saldo atualizado.",
    ],
    "pix-code": [
      "Conseguiu copiar o código Pix? 😊 Se precisar, toque em “Copiar código Pix”.",
      "Precisa de ajuda com o Pix? Se já pagou, aguarde a confirmação. Não precisa pagar de novo.",
      "Vou pausar os lembretes por aqui. Se precisar de ajuda com o pagamento, pode me chamar quando quiser.",
    ],
    jet: [
      detail
        ? "O horário de " + detail + " para o jet ski funciona pra você? 🛟"
        : "Quer consultar um horário para o jet ski? Me diga a data e a hora que prefere.",
      "Ainda quer passear de jet ski? Posso consultar outro horário pra você.",
      "Vou pausar os lembretes. Quando quiser retomar o passeio de jet ski, me mande a data e o horário.",
    ],
    boats: [
      detail
        ? "Ficou alguma dúvida sobre o passeio na " + detail + "? 😊"
        : "Alguma das embarcações chamou sua atenção? Me diga o nome pra ver os detalhes.",
      "Ainda está planejando o passeio? Posso mostrar os valores e a capacidade das embarcações.",
      "Vou pausar os lembretes. Se quiser continuar planejando o passeio, é só me chamar. ⚓",
    ],
  };
  return Object.hasOwn(options, topic)
    ? { start: now, index: 0, messages: options[topic] }
    : null;
}
export function nextReminder(plan) {
  return {
    minute: minutes[plan.index],
    at: plan.start + minutes[plan.index] * 60000,
  };
}
export function dueReminder(plan, now) {
  if (!plan || now < nextReminder(plan).at) return null;
  const index = minutes.findLastIndex((m) => now >= plan.start + m * 60000);
  return {
    text: plan.messages[index],
    plan: index === 2 ? null : { ...plan, index: index + 1 },
  };
}
