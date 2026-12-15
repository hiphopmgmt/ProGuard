'use client';

import {stages, type GarageData} from './data';

export type GarageEvent = GarageData['schedule'][number];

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

export function GarageSchedule({events, onSelect}: {events: GarageEvent[]; onSelect: (event: GarageEvent) => void}) {
  return <details className="gm-card" open>
    <summary className="gm-card-head">
      <strong>Agenda de hoje · Fortaleza</strong>
      <b>{events.length}</b>
    </summary>
    {events.length ? <ol className="gm-agenda">
      {events.map(event => {
        const done = event.label.endsWith('realizada') || event.label.endsWith('realizado');
        const planned = done && event.planned && event.planned !== event.time ? event.planned : null;
        return <li key={event.vessel_id + event.time + event.label}>
          <button type="button" onClick={() => onSelect(event)}>
            <time dateTime={event.time}>{fortalezaLabel(event.time)}</time>
            <span>
              <strong>{event.name}</strong>
              <small>{event.label} · {event.code || 'Sem vaga'}</small>
              {planned && <small>Previsto {fortalezaLabel(planned)}</small>}
              {!done && <small>{stages[event.stage]}</small>}
            </span>
            <em>
              {event.late ? <i>Atrasada</i> : null}
              {done ? <i>Concluída</i> : null}
            </em>
          </button>
        </li>;
      })}
    </ol> : <p className="gm-empty-copy">Nenhuma saída ou retorno na agenda de hoje.</p>}
  </details>;
}
