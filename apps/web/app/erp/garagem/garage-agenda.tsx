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
  const [picked, setPicked] = useState(events[0]?.vessel_id + events[0]?.time || '');
  useEffect(() => {
    const timer = window.setInterval(() => setNow(fortalezaNow()), 1000);
    return () => window.clearInterval(timer);
  }, []);
  const rows = useMemo(() => events.flatMap(event => {
    const start = hoursOf(event.time);
    if (start == null) return [];
    return [{event, start, minutes: 45, color: event.late ? '#c75c7a' : event.label.startsWith('Retorno') ? '#c98a3a' : '#2a8a80'}];
  }).sort((a, b) => a.start - b.start), [events]);
  const startHour = Math.max(6, Math.min(8, ...rows.map(row => Math.floor(row.start)), 8));
  const endHour = Math.min(22, Math.max(19, ...rows.map(row => Math.ceil(row.start + 1)), 19));
  const selected = rows.find(row => row.event.vessel_id + row.event.time === picked) || rows[0] || null;
  const left = rows.filter(row => row.start > now).length;
  return <section className="ga-card" aria-label="Agenda de hoje">
    <header>
      <div>
        <h2>Hoje</h2>
        <p>{todayLabel()} · {left ? left + (left === 1 ? ' movimento restante' : ' movimentos restantes') : 'Nenhum movimento restante'}</p>
      </div>
      <b><i />{clock(now)}</b>
    </header>
    {rows.length ? <div className="ga-grid">
      <div className="ga-time" style={{height: (endHour - startHour) * 42}}>
        {Array.from({length: endHour - startHour + 1}, (_, index) => startHour + index).map(hour => <span key={hour} style={{top: (hour - startHour) * 42}}>{clock(hour)}</span>)}
        {now >= startHour && now <= endHour ? <em className="ga-now" style={{top: (now - startHour) * 42}} /> : null}
        {rows.map(row => <button key={row.event.vessel_id + row.event.time + row.event.label} type="button" aria-pressed={selected?.event === row.event} style={{top: (row.start - startHour) * 42 + 6, borderColor: row.color, background: row.color + '22'}} onClick={() => { setPicked(row.event.vessel_id + row.event.time); onSelect(row.event); }}>
          <strong>{row.event.name}</strong>
          <small>{clock(row.start)}</small>
        </button>)}
      </div>
      {selected ? <article style={{borderColor: selected.color}}>
        <small>{selected.event.late ? 'Atrasado' : selected.start <= now ? 'Em andamento' : 'Próximo'}</small>
        <h3>{selected.event.name}</h3>
        <p>{clock(selected.start)} · {selected.event.label}</p>
        <p>{selected.event.code || 'Sem vaga'}</p>
        <button type="button" onClick={() => onSelect(selected.event)}>Abrir na planta</button>
      </article> : null}
    </div> : <p className="ga-empty">Nenhuma saída ou retorno na agenda de hoje.</p>}
  </section>;
}
