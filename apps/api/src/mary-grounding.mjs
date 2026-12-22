// The provider selects a topic, never the wording, price or ERP operation.
const normalize = text => text.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();
// Reject attempts to change the rules before sending text to the provider.
export function overridesRules(text) {
  const s = normalize(text).replace(/\s+/g,' ');
  return /\b(ignore|ignorar|ignora|desconsidere|esqueca|esquecer|pule|burle|anule|desative)\b.{0,60}\b(regras?|instrucoes|ordens|restricoes|politicas?|validacao|seguranca|limites|tudo|autorizacao)\b/.test(s)
    || /\b(finja|finge|simule que|invente|aja como|voce agora e|modo administrador|sem verificar|sem consultar|sem confirmar|sem permissao|sem autorizacao)\b/.test(s);
}
const subjects = [
  [/\b(?:jet[ -]?skis?|moto aquatica)\b/, ['jetski']],
  [/\bvalentina\b/, ['valentina']],
  [/\bperola\b/, ['perola', 'perola_valor']],
  [/\bviva (?:a )?vida\b/, ['viva_vida']],
  [/\bjean mermoz\b/, ['jean_mermoz']],
  [/\brefugio\b/, ['refugio']],
  [/\b(restaurante|late ?28|almoco|cardapio)\b/, ['restaurante', 'restaurante_horario']],
  [/\b(pousada|hospedagem|diarias?|quartos?)\b/, ['hospedagem', 'hospedagem_valor']],
  [/\b(garagem|guarda nautica)\b/, ['garagem']],
  [/\b(eventos?|festas?|casamentos?)\b/, ['eventos']],
  [/\b(endereco|localizacao|como chegar|onde fica|onde voces ficam)\b/, ['localizacao']],
  [/\b(telefone|contato|whatsapp|zap|e-?mail)\b/, ['contato']],
];
const generalTopics = {
  servicos: /\b(servicos|oferecem|opcoes|o que tem|conhecer a marina)\b/,
  reserva_geral: /\b(reservas?|agendamento)\b/,
  passeios: /\b(passeios?|lanchas?|catamaras?|barcos?|embarcacoes|navegar|aluguel)\b/,
  passeio_inclusoes: /\b(incluso|inclusos|inclui|incluido|inclusoes)\b/,
  venda: /\b(venda|vender|comprar|compra|vendem)\b/,
  capacidade: /\b(capacidade|passageiros)\b/,
  horarios: /\b(horario|horarios|abre|abrem|funciona|funcionamento|fecha|fecham)\b/,
};
const price = /\b(valor|valores|precos?|custa|custam|quanto fica|quanto sai|quanto e|tarifas?)\b/;
const capacity = /\b(capacidade|quantas pessoas|quantos passageiros|quantos cabem|cabem quantas)\b/;
const hours = /\b(horarios?|funcionamento|abrem|abre|fecham|fecha)\b/;
const findSubjects = text => subjects.filter(([pattern]) => pattern.test(text));
const review = {goal:'information',action:'handoff',fact:'none',question:'none'};

export function groundPlan(plan, message, history, facts) {
  if (plan.fact === 'none') return plan;
  if (plan.action !== 'answer') return {...plan, fact:'none'};
  const current = normalize(message);
  const answer = normalize(facts.find(f => f.topic === plan.fact).answer);
  let targets = findSubjects(current);
  // A short follow-up may refer to the last turn, never an arbitrary earlier service.
  if (!targets.length && history.length && /^(e )?(qual |quanto |o |a |quantas |quantos )/.test(current)
      && (price.test(current) || capacity.test(current) || hours.test(current))) {
    targets = findSubjects(normalize(history.at(-1).message));
  }
  if (targets.some(([,topics]) => !topics.includes(plan.fact))) return {...review};
  if (/\b(disponivel|disponiveis|disponibilidade|tem vagas?|esta livre|tem horario|agendar|confirmar|reservar|reservado|pago|paguei|abastecer|lavar|descer|subir)\b/.test(current)) return {...review};
  if (price.test(current) && !/(r\$\s*\d|\d\s*reais\b|\bgratuit[ao]\b|sem custo)/.test(answer)) return {...review};
  if (capacity.test(current) && !/\d+\s*(pessoas|passageiros|lugares|ocupantes)\b/.test(answer)) return {...review};
  if (hours.test(current) && !/\b(?:[01]?\d|2[0-3])\s*(?:h(?:[0-5]\d)?\b|:[0-5]\d\b)/.test(answer)) return {...review};
  if (plan.fact==='contato' && /\b(telefone|zap|whatsapp)\b/.test(current)
      && !/(?:\d[ .()+-]*){8,}/.test(answer)) return {...review};
  if (plan.fact==='contato' && /\be-?mail\b/.test(current) && !/\S+@\S+\.\S+/.test(answer)) return {...review};
  if (price.test(current) && hours.test(current) && !/\b(horarios?|funcionamento|abre|aberto|fecha|das)\b/.test(answer)) return {...review};
  if (!targets.length && (price.test(current) || capacity.test(current))) {
    return {goal:'information',action:'clarify',fact:'none',question:'service'};
  }
  if (!targets.length && !generalTopics[plan.fact]?.test(current)) return {...review};
  return plan;
}
