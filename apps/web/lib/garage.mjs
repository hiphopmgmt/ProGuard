import {heatLevel} from './nautical-sheet.mjs';

const fold = value => String(value ?? '').normalize('NFD').replace(/\p{M}/gu, '').toLowerCase().trim();
export const stages = {
  requested:'Descida solicitada', preparing:'Em preparação', ready:'Pronta para saída',
  navigating:'Navegando', ascent:'Aguardando subida', returned:'Retornada'
};
export const dimensions = {
  length_m:'Comprimento (m)', beam_m:'Boca (m)', height_m:'Altura (m)', displacement_kg:'Peso (kg)'
};
export const kinds = {jet:'Jet ski',boat:'Lanchas e barcos',catamaran:'Catamarã',other:'Outros tipos reconhecidos'};
export function vesselKind(value) {
  const type = fold(value).replace(/[^a-z0-9]+/g,' ').trim();
  if (/^(jet ?ski|moto ?aquatica|pwc|personal water ?craft)$/.test(type)) return 'jet';
  if (/\b(catamara|catamaran)\b/.test(type)) return 'catamaran';
  if (/\b(lancha|barco|bote|iate|yacht|escuna|veleiro|sailboat|speedboat|boat)\b/.test(type)) return 'boat';
  if (/\b(caiaque|kayak|canoe|canoa|pedalinho|banana)\b/.test(type)) return 'other';
  return null;
}

// Advisory preview only. Every assignment is independently checked under lock by PostgreSQL.
export function mismatch(slot, vessel) {
  const {rules = {}, block} = slot;
  const kind = vesselKind(vessel.vessel_type);
  if ((block === 'A' || block === 'B') && kind !== 'jet') return 'Blocos A e B exclusivos para jet skis.';
  if (rules.types?.length && !rules.types.includes(kind)) return 'Tipo não permitido nesta vaga.';
  if (rules.trailer && rules.trailer !== 'any') {
    if (!vessel.trailer || vessel.trailer === 'unknown') return 'Informe o reboque na ficha.';
    if ((vessel.trailer === 'none') === (rules.trailer === 'required')) return 'Reboque incompatível.';
  }
  for (const [key, label] of Object.entries(dimensions)) {
    if (rules[key] == null) continue;
    const value = String(vessel[key] ?? '').trim().replace(',','.');
    const size = Number(value);
    if (!/^\d+(\.\d+)?$/.test(value) || size <= 0 || size >= 1e8) return `${label}: medida não informada.`;
    if (size > rules[key]) return `${label}: limite de ${rules[key]} excedido.`;
  }
  return null;
}

export function matches(slot, query) {
  const text = fold([slot.code,slot.block,slot.name,slot.registration,slot.owner_name,
    slot.manufacturer,slot.model,slot.vessel_type].join(' '));
  return fold(query).split(/\s+/).every(word => text.includes(word));
}

function sampleHeat(code){
 let hash=0;
 for(const char of String(code)) hash=(hash*33+char.charCodeAt(0))%997;
 return hash%5;
}
export function garageData(snapshot, role) {
  if (!snapshot || !['blocks','slips','vessels','schedule'].every(k => Array.isArray(snapshot[k]))
    || !snapshot.care || typeof snapshot.care !== 'object') return null;
  const vessels = new Map(snapshot.vessels.map(v => [v.vessel_id,v]));
  const max = snapshot.slips.reduce((n,s) => Math.max(n,s.trips || 0),0);
  const admin = role === 'admin';
  function enrich(raw) {
    const vessel = vessels.get(raw.vessel_id);
    if (vessel) vessels.delete(raw.vessel_id);
    const care = snapshot.care[raw.vessel_id];
    const slot = {
      name:null,vessel_type:null,registration:null,owner_name:null,stage:null,version:null,
      manufacturer:null,model:null,hull_color:null,department_id:null,fuel_percent:null,
      planned_departure:null,planned_return:null,last_engine_turn:null,last_use:null,
      expired:0,trips:0,engine_due:false,fuel_alert:false,has_photo:false,rules:{},
      ...vessel,...raw,restricted:raw.occupied && !raw.vessel_id,
      pending:care?.pending ?? 0,maintenance:care?.maintenance ?? 0,overdue:care?.overdue ?? 0,
      finance_pending:admin ? raw.finance_pending || 0 : 0,
      heat:max>=3?heatLevel(raw.trips,max):(raw.occupied&&raw.code?sampleHeat(raw.code):0),incompatible:vessel && raw.code ? mismatch(raw,vessel) : null
    };
    slot.warning = Boolean(slot.incompatible || slot.engine_due || slot.fuel_alert || slot.expired ||
      slot.finance_pending || slot.pending || slot.maintenance || slot.overdue);
    return slot;
  }
  const slips = snapshot.slips.map(enrich).sort((a,b) => a.code.localeCompare(b.code,'pt-BR',{numeric:true}));
  const unslotted = Array.from(vessels.keys(),vessel_id => enrich({vessel_id,occupied:true,code:'',block:''}));
  return {blocks:snapshot.blocks,slips,unslotted,schedule:snapshot.schedule,admin,manage:admin || role==='manager'};
}

// The internal Mary chat and the map use exactly the same scoped, read-only rules.
export function askMary(query, slips, now = Date.now()) {
  const q = fold(query);
  const jet = /jet[\s-]*ski|moto\s*aquatica/.test(q);
  const rows = slips.filter(s => s.vessel_id && (!jet || vesselKind(s.vessel_type) === 'jet'));
  const answer = (items, rule, extra='') => ({
    codes:items.map(s => s.code || s.vessel_id),
    message:`${rule}: ${items.length} resultado(s)${jet ? ' · Jet ski' : ''}.${extra}`
  });
  if (/\bvagas?\b|espaco|cabe/.test(q)) {
    const measure = /(\d+(?:[.,]\d+)?)\s*(pes|ft|metros?|m\b)/.exec(q);
    const length = measure ? Number(measure[1].replace(',','.')) * (['pes','ft'].includes(measure[2]) ? 0.3048 : 1) : null;
    const type = jet ? 'Jet ski' : q.match(/lancha|barco|catamara|veleiro|iate/)?.[0];
    const free = slips.filter(s => !s.occupied && (!length || s.rules.length_m >= length) &&
      (!type || !mismatch({block:s.block,rules:{types:s.rules.types}}, {vessel_type:type})));
    return answer(free, length ? `Vagas livres com limite registrado ≥ ${length.toLocaleString('pt-BR',{maximumFractionDigits:4})} m` : 'Vagas livres',
      type || length ? ' Pré-seleção. Confirme as demais medidas e o reboque na ficha.' : '');
  }
  if (/parad|inativ|sem (uso|sair|saida)/.test(q)) {
    const days = Number(q.match(/(\d+)\s*dias?/)?.[1] ?? 30);
    const known = rows.filter(s => Number.isFinite(Date.parse(s.last_use)) && !['navigating','ascent'].includes(s.stage));
    return answer(known.filter(s => now-Date.parse(s.last_use) > days*86400000),
      `Sem uso há mais de ${days} dias`, ` Sem histórico: ${rows.filter(s => !s.last_use).length}.`);
  }
  if (/abastec|combustivel|gasolina/.test(q)) return answer(rows.filter(s => s.fuel_alert),'Alerta ou pedido de abastecimento');
  if (/giro|girar/.test(q)) return answer(rows.filter(s => s.engine_due),'Giro de motor em aberto');
  if (/document/.test(q)) return answer(rows.filter(s => s.expired),'Documentos vencidos');
  if (/manutencao/.test(q)) return answer(rows.filter(s => s.maintenance),'Solicitações de manutenção');
  if (/zeladoria/.test(q)) return answer(rows.filter(s => s.pending),'Serviços pendentes');
  if (/navegando|na agua/.test(q)) return answer(rows.filter(s => s.stage==='navigating'),'Navegando');
  if (/pendenc|alerta/.test(q)) return answer(rows.filter(s => s.warning),'Com alertas');
  if (jet) return answer(rows,'Jets na garagem');
  if (/descida/.test(q)) return answer(rows.filter(s=>s.stage==='requested'),'Descidas solicitadas');
  return {message:'Consulte vagas livres, dias sem uso, abastecimento, giro motor, documentos, manutenção ou navegação. Não altero registros pelo mapa.',codes:[]};
}
