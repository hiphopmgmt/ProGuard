// The provider selects a topic, never the wording, price or ERP operation.
const normalize = text => text.normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();
const subjects = [
  [/\bjet[ -]?skis?\b/, ['jetski']],
  [/\bvalentina\b/, ['valentina']],
  [/\bperola\b/, ['perola', 'perola_valor']],
  [/\bviva vida\b/, ['viva_vida']],
  [/\bjean mermoz\b/, ['jean_mermoz']],
  [/\brefugio\b/, ['refugio']],
  [/\b(restaurante|late ?28|almoco|cardapio)\b/, ['restaurante', 'restaurante_horario']],
  [/\b(pousada|hospedagem|diarias?|quartos?)\b/, ['hospedagem', 'hospedagem_valor']],
  [/\b(garagem|guarda nautica)\b/, ['garagem']],
  [/\b(eventos?|festas?|casamentos?)\b/, ['eventos']],
  [/\b(endereco|localizacao|como chegar|onde fica|onde voces ficam)\b/, ['localizacao']],
  [/\b(telefone|contato|whatsapp|email)\b/, ['contato']],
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
const price = /\b(valor|precos?|custa|custam|quanto fica|quanto sai|quanto e|tarifas?)\b/;
const capacity = /\b(capacidade|quantas pessoas|quantos passageiros|quantos cabem)\b/;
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
  if (/\b(disponivel|disponibilidade|tem vaga|tem horario|agendar|confirmar|reservar|reservado|pago|paguei|abastecer|lavar|descer|subir)\b/.test(current)) return {...review};
  if (price.test(current) && !/(r\$|\breais\b|gratuit|sem custo)/.test(answer)) return {...review};
  if (capacity.test(current) && !/\d+\s*(pessoas|passageiros|lugares|ocupantes)\b/.test(answer)) return {...review};
  if (hours.test(current) && !/\d{1,2}\s*(h|:)/.test(answer)) return {...review};
  if (!targets.length && (price.test(current) || capacity.test(current))) {
    return {goal:'information',action:'clarify',fact:'none',question:'service'};
  }
  if (!targets.length && !generalTopics[plan.fact]?.test(current)) return {...review};
  return plan;
}
