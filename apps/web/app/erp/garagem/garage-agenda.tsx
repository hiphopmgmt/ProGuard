'use client';

import {useEffect, useMemo, useState} from 'react';
import type {GarageEvent} from './schedule';

function hoursOf(value: string) {
  const date = new Date(value);
  if (Number.isNaN(date.getTime())) return null;
  const parts = new Intl.DateTimeFormat('en-GB', {timeZone: 'America/Fortaleza', hour: '2-digit', minute: '2-digit', hourCycle: 'h23'}).formatToParts(date);
  const hour = Number(parts.find(part => part.type === 'hour')?.value);
  const minute = Number(parts.find(part => part.type === 'minute')?.value);
  if (!Number.isFinite(hour) || !Number.isFinite(minute)) return null;
  return hour + minute / 60;
}
function clock(hours: number) {
  const total = Math.round(hours * 60);
  const hour = Math.floor(total / 60) % 24;
  const minute = total % 60;
  return String(hour).padStart(2, '0') + ':' + String(minute).padStart(2, '0');
}
function fortalezaNow() {
  const parts = new Intl.DateTimeFormat('en-GB', {timeZone: 'America/Fortaleza', hour: '2-digit', minute: '2-digit', second: '2-digit', hourCycle: 'h23'}).formatToParts(new Date());
  const hour = Number(parts.find(part => part.type === 'hour')?.value);
  const minute = Number(parts.find(part => part.type === 'minute')?.value);
  const second = Number(parts.find(part => part.type === 'second')?.value);
  return hour + minute / 60 + second / 3600;
}
function todayLabel() {
  return new Intl.DateTimeFormat('pt-BR', {timeZone: 'America/Fortaleza', weekday: 'long', day: '2-digit', month: 'long'}).format(new Date());
}

export function GarageAgenda({events, onSelect}: {events: GarageEvent[]; onSelect: (event: GarageEvent) => void}) {
  const [now, setNow] = useState(fortalezaNow);
  useEffect(() => {
    const timer = window.setInterval(() => setNow(fortalezaNow()), 1000);
    return () => window.clearInterval(timer);
  }, []);
  const rows = useMemo(() => events.flatMap(event => {
    const start = hoursOf(event.time);
    if (start == null) return [];
    return [{event, start, color: event.late ? '#c75c7a' : event.label.startsWith('Retorno') ? '#c98a3a' : '#2a8a80'}];
  }).sort((a, b) => a.start - b.start), [events]);
  const left = rows.filter(row => row.start > now).length;
  return <section className="ga-card" aria-label="Agenda de hoje">
    <header>
      <div>
        <h2>Hoje</h2>
        <p>{todayLabel()} · {left ? left + (left === 1 ? ' movimento restante' : ' movimentos restantes') : 'Nenhum movimento restante'}</p>
      </div>
      <b><i />{clock(now)}</b>
    </header>
    {rows.length ? <ol className="ga-flow">
      {rows.map(({event,start,color}, i) => {
        const next = start >= now && (i === 0 || rows[i-1].start < now);
        return <li key={[event.vessel_id,event.time,event.label,i].join(':')}>
          <button type="button" className={next ? 'is-next' : ''} onClick={() => onSelect(event)}>
            <time dateTime={event.time}>{clock(start)}</time>
            <span style={{borderColor: color}}>
              <small>{event.late ? 'Atrasado · ' : next ? 'Próximo · ' : ''}{event.label}</small>
              <strong>{event.name}</strong>
            </span>
            <b>{event.code || 'Sem vaga'}</b>
          </button>
        </li>;
      })}
    </ol> : <p className="ga-empty">Nenhuma saída ou retorno na agenda de hoje.</p>}
  </section>;
}
