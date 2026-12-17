'use client';

import {useEffect, useMemo, useState} from 'react';
import {ArrowDownLeft, ArrowUpRight, ChevronDown, Clock3, FileText, LocateFixed, CalendarDays} from 'lucide-react';
import type {GarageEvent} from './schedule';

const format = (options: Intl.DateTimeFormatOptions) =>
  new Intl.DateTimeFormat('pt-BR', {timeZone: 'America/Fortaleza', ...options});
const month = format({month: 'short'});
const weekday = format({weekday: 'short'});
const day = format({day: '2-digit'});
const clock = format({hour: '2-digit', minute: '2-digit', hourCycle: 'h23'});

function DateSheet({date}: {date: Date}) {
  return <div className="ga-sheet" aria-hidden="true">
    <b>{month.format(date).replace('.', '')}</b>
    <strong>{day.format(date)}</strong>
    <span>{weekday.format(date).replace('.', '')}</span>
  </div>;
}

type Props = {
  events: GarageEvent[];
  onSelect: (event: GarageEvent, open?: boolean) => void;
};

export function GarageAgenda({events, onSelect}: Props) {
  const [now, setNow] = useState<Date | null>(null);
  const [expanded, setExpanded] = useState<string | null>(null);
  useEffect(() => {
    setNow(new Date());
    const timer = window.setInterval(() => setNow(new Date()), 15000);
    return () => window.clearInterval(timer);
  }, []);
  const rows = useMemo(() => events.flatMap(event => {
    const date = new Date(event.time);
    if (!Number.isFinite(date.getTime())) return [];
    return [{event, date, id: [event.vessel_id,event.time,event.label,event.code].join('|')}];
  }).sort((a,b) => a.date.getTime() - b.date.getTime()), [events]);
  const next = now ? rows.find(row => !row.event.late && row.date >= now) : null;
  return <section className="ga-card" aria-label="Agenda de hoje">
    <header>
      {now ? <DateSheet key={day.format(now)} date={now}/> : <CalendarDays size={32}/>}
      <div><h2>Agenda de hoje</h2>
        <p>{rows.length} {rows.length === 1 ? 'movimento' : 'movimentos'} · {now ? clock.format(now) : '–:–'}</p>
      </div>
    </header>
    {rows.length ? <ol className="ga-feed">
      {rows.map(({event, date, id}, index) => {
        const returning = event.label.startsWith('Retorno');
        const Icon = event.late ? Clock3 : returning ? ArrowDownLeft : ArrowUpRight;
        const open = (expanded ?? next?.id ?? rows[0].id) === id;
        const label = event.late ? 'Atrasado' : next?.id === id ? 'Próximo' : '';
        return <li key={id} data-kind={event.late ? 'late' : returning ? 'return' : 'departure'}
          style={{animationDelay: Math.min(index,5) * 55 + 'ms'}}>
          <button type="button" className="ga-summary" aria-expanded={open} onClick={() => setExpanded(open ? '' : id)}>
            <i><Icon size={18} aria-hidden/></i>
            <span>
              <small>{event.label}</small>
              <strong>{event.name}</strong>
              <small>{event.code ? 'Vaga ' + event.code : 'Sem vaga'}{label && <em> · {label}</em>}</small>
            </span>
            <time dateTime={event.time}>{clock.format(date)}</time>
            <ChevronDown size={15} aria-hidden/>
          </button>
          {open && <div className="ga-actions">
            {event.code && <button type="button" onClick={() => onSelect(event)}><LocateFixed size={14}/>Na planta</button>}
            <button type="button" onClick={() => onSelect(event,true)}><FileText size={14}/>Abrir ficha</button>
          </div>}
        </li>;
      })}
    </ol> : <p className="ga-empty">Nenhuma saída ou retorno na agenda de hoje.</p>}
  </section>;
}
