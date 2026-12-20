'use client';

import {useEffect, useMemo, useState} from 'react';
import {ArrowDownLeft, ArrowUpRight, Clock3, FileText, LocateFixed, CalendarDays, UserRound, X} from 'lucide-react';
import {garageDetail, type Detail} from './actions';
import {stages} from './data';
import type {GarageEvent} from './schedule';
import type {Slot} from './data';

const format = (options: Intl.DateTimeFormatOptions) =>
  new Intl.DateTimeFormat('pt-BR', {timeZone: 'America/Fortaleza', ...options});
const month = format({month: 'short'});
const weekday = format({weekday: 'short'});
const day = format({day: '2-digit'});
const clock = format({hour: '2-digit', minute: '2-digit', hourCycle: 'h23'});
const stamp = format({day: '2-digit', month: '2-digit', hour: '2-digit', minute: '2-digit', hourCycle: 'h23'});

function DateSheet({date}: {date: Date}) {
  return <div className="ga-sheet" aria-hidden="true">
    <b>{month.format(date).replace('.', '')}</b>
    <strong>{day.format(date)}</strong>
    <span>{weekday.format(date).replace('.', '')}</span>
  </div>;
}

function when(value: string | null | undefined) {
  if (!value) return 'Não informado';
  const date = new Date(value);
  return Number.isFinite(date.getTime()) ? stamp.format(date) : 'Não informado';
}

function text(value: string | null | undefined) {
  return value && value.trim() ? value.trim() : 'Não informado';
}

type Props = {
  events: GarageEvent[];
  slots: Slot[];
  onSelect: (event: GarageEvent, open?: boolean) => void;
};

export function GarageAgenda({events, slots, onSelect}: Props) {
  const [now, setNow] = useState<Date | null>(null);
  const [expanded, setExpanded] = useState<string | null>(null);
  const [details, setDetails] = useState<Record<string, Detail | null>>({});
  useEffect(() => {
    setNow(new Date());
    const timer = window.setInterval(() => setNow(new Date()), 15000);
    return () => window.clearInterval(timer);
  }, []);
  const rows = useMemo(() => events.flatMap(event => {
    const date = new Date(event.time);
    if (!Number.isFinite(date.getTime())) return [];
    return [{event, date, id: [event.vessel_id, event.time, event.label, event.code].join('|')}];
  }).sort((a, b) => a.date.getTime() - b.date.getTime()), [events]);
  const next = now ? rows.find(row => !row.event.late && row.date >= now) : null;
  const openId = expanded ?? next?.id ?? rows[0]?.id ?? null;
  const openRow = rows.find(row => row.id === openId);
  useEffect(() => {
    const vesselId = openRow?.event.vessel_id;
    if (!vesselId || openRow?.event.responsible !== undefined || vesselId in details) return;
    let active = true;
    garageDetail(vesselId).then(detail => { if (active) setDetails(current => ({...current, [vesselId]: detail})); })
      .catch(() => { if (active) setDetails(current => ({...current, [vesselId]: null})); });
    return () => { active = false; };
  }, [openRow, details]);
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
        const open = openId === id;
        const label = event.late ? 'Atrasado' : next?.id === id ? 'Próximo' : event.label.endsWith('realizada') || event.label.endsWith('realizado') ? 'Concluído' : '';
        const slot = slots.find(item => item.vessel_id === event.vessel_id);
        const detail = details[event.vessel_id];
        const responsible = event.responsible !== undefined ? event.responsible : detail?.responsible;
        const destination = event.destination !== undefined ? event.destination : detail?.destination;
        const occupancy = event.occupancy !== undefined ? event.occupancy : detail?.occupancy;
        const owner = event.owner_name || slot?.owner_name;
        return <li key={id} data-kind={event.late ? 'late' : returning ? 'return' : 'departure'}
          style={{animationDelay: Math.min(index, 5) * 55 + 'ms'}}>
          <button type="button" className="ga-summary" aria-expanded={open} onClick={() => setExpanded(open ? '' : id)}>
            <time dateTime={event.time}>{clock.format(date)}</time>
            <i><Icon size={18} aria-hidden/></i>
            <span>
              <small>{event.label}{label ? ' · ' + label : ''}</small>
              <strong>{event.name}</strong>
              <small><UserRound size={12} aria-hidden/> {text(responsible)}</small>
              <small>{event.code ? 'Vaga ' + event.code : 'Sem vaga'} · {stages[event.stage] || 'Etapa não informada'}</small>
            </span>
          </button>
          {open && <div className="ga-detail">
            <dl>
              <div><dt>Hora</dt><dd>{clock.format(date)}</dd></div>
              <div><dt>Responsável</dt><dd>{responsible === undefined && detail === undefined ? 'Carregando…' : text(responsible)}</dd></div>
              <div><dt>Proprietário</dt><dd>{text(owner)}</dd></div>
              <div><dt>Destino</dt><dd>{destination === undefined && detail === undefined ? 'Carregando…' : text(destination)}</dd></div>
              <div><dt>Ocupação</dt><dd>{occupancy == null ? (detail === undefined && event.occupancy === undefined ? 'Carregando…' : 'Não informado') : String(occupancy)}</dd></div>
              <div><dt>Saída prevista</dt><dd>{when(event.planned_departure || slot?.planned_departure)}</dd></div>
              <div><dt>Retorno previsto</dt><dd>{when(event.planned_return || slot?.planned_return)}</dd></div>
              <div><dt>Etapa</dt><dd>{stages[event.stage] || 'Não informado'}</dd></div>
            </dl>
            <div className="ga-actions">
              {event.code && <button type="button" onClick={() => onSelect(event)}><LocateFixed size={14}/>Na planta</button>}
              <button type="button" onClick={() => onSelect(event, true)}><FileText size={14}/>Abrir ficha</button>
              <button type="button" className="ga-close" onClick={() => setExpanded('')}><X size={14}/>Fechar</button>
            </div>
          </div>}
        </li>;
      })}
    </ol> : <p className="ga-empty">Nenhuma saída ou retorno na agenda de hoje.</p>}
  </section>;
}
