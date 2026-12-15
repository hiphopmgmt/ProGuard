'use client';

import {type Slot} from './data';

export type GarageEvent = {
  vessel_id: string;
  name: string;
  code: string | null;
  time: string;
  label: string;
  late: boolean;
};

type Timed = {time: string; name: string};

// @garage-schedule
export function movementKind(label: string): string {
  if (/sa[ií]da|descida|partida/i.test(label)) return 'departure';
  if (/retor|subida|chegada/i.test(label)) return 'return';
  return 'other';
}

export function tripDone(label: string, stage: string | null): boolean {
  return stage === 'returned' || /conclu|realizad|retornad/i.test(label);
}

export function plannedKey(label: string): string {
  const kind = movementKind(label);
  if (kind === 'return') return 'planned_return';
  if (kind === 'departure') return 'planned_departure';
  return '';
}

export function fortalezaLabel(value: string | null): string {
  if (!value) return 'Não informado';
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return value;
  return new Intl.DateTimeFormat('pt-BR', {
    timeZone: 'America/Fortaleza',
    day: '2-digit',
    month: '2-digit',
    hour: '2-digit',
    minute: '2-digit'
  }).format(date);
}

export function sortEvents(events: Timed[]): Timed[] {
  return [...events].sort((a, b) => {
    const at = Date.parse(a.time);
    const bt = Date.parse(b.time);
    const av = Number.isNaN(at) ? Number.POSITIVE_INFINITY : at;
    const bv = Number.isNaN(bt) ? Number.POSITIVE_INFINITY : bt;
    if (av !== bv) return av - bv;
    return a.name.localeCompare(b.name, 'pt-BR');
  });
}
// @garage-schedule-end

function slotFor(event: GarageEvent, slips: Slot[]) {
  return slips.find(slot => slot.vessel_id && slot.vessel_id === event.vessel_id) || (event.code ? slips.find(slot => slot.code === event.code) : undefined);
}

export function GarageSchedule({events, slips, onSelect}: {events: GarageEvent[]; slips: Slot[]; onSelect: (event: GarageEvent) => void}) {
  const ordered = sortEvents(events) as GarageEvent[];
  return <section className="gm-card" aria-labelledby="gm-agenda">
    <header className="gm-card-head">
      <div>
        <h2 id="gm-agenda">Agenda de hoje</h2>
        <p>Horário de Fortaleza (UTC−3). Previsto é o plano da vaga; a agenda mostra o horário registrado.</p>
      </div>
      <b>{ordered.length}</b>
    </header>
    {ordered.length ? <ol className="gm-agenda">
      {ordered.map(event => {
        const slot = slotFor(event, slips);
        const key = plannedKey(event.label);
        const planned = key === 'planned_return' ? slot?.planned_return : key === 'planned_departure' ? slot?.planned_departure : null;
        const done = tripDone(event.label, slot?.stage ?? null);
        const where = event.code || slot?.code || 'Sem vaga';
        return <li key={event.vessel_id + event.time + event.label}>
          <button type="button" onClick={() => onSelect(event)} aria-label={`${event.label}, ${event.name}, ${where}, agenda ${fortalezaLabel(event.time)}, previsto ${fortalezaLabel(planned ?? null)}${event.late ? ', atrasada' : ''}${done ? ', concluída' : ''}`}>
            <time dateTime={event.time}>{fortalezaLabel(event.time)}</time>
            <span>
              <strong>{event.name}</strong>
              <small>{event.label} · {where}</small>
              <small>Previsto {fortalezaLabel(planned ?? null)}</small>
              <small>Agenda {fortalezaLabel(event.time)}</small>
            </span>
            <em>
              {event.late ? <i>Atrasada</i> : null}
              {done ? <i>Concluída</i> : null}
            </em>
          </button>
        </li>;
      })}
    </ol> : <p className="gm-empty-copy">Nenhuma saída ou retorno na agenda de hoje.</p>}
  </section>;
}
