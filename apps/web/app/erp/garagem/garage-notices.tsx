'use client';

import {Ship, CalendarDays, RotateCw, Fuel, Wallet, Wrench} from 'lucide-react';
import {useEffect, useRef} from 'react';
import {noticeCount, type Slot} from './data';

type Notice = {id: string; app: string; title: string; body: string; time: string; accent: string; kind: string};

function planned(value:string|null){
  if(!value||!Number.isFinite(Date.parse(value)))return 'sem horário';
  return new Date(value).toLocaleString('pt-BR',{timeZone:'America/Fortaleza',day:'2-digit',month:'2-digit',hour:'2-digit',minute:'2-digit'});
}
function age(value: string | null) {
  if (!value) return 'agora';
  const then = Date.parse(value);
  if (!Number.isFinite(then)) return 'agora';
  const minutes = Math.max(0, Math.round((Date.now() - then) / 60000));
  if (minutes < 1) return 'agora';
  if (minutes < 60) return minutes + ' min';
  const hours = Math.round(minutes / 60);
  return hours < 24 ? hours + ' h' : Math.round(hours / 24) + ' d';
}

export function noticesOf(slots: Slot[]): Notice[] {
  const items: Notice[] = [];
  for (const slot of slots) {
    if (!slot.occupied || !slot.vessel_id) continue;
    const who = (slot.owner_name || '').trim().split(/\s+/)[0] || 'Cliente';
    if (slot.stage === 'navigating') items.push({id: slot.vessel_id + ':nav', app: 'Movimento', title: slot.name + ' está navegando', body: slot.code + ' · ' + who + ' · a vaga continua ocupada', time: planned(slot.planned_return), accent: '#0ea5e9', kind: 'ride'});
    if (slot.stage === 'requested') items.push({id: slot.vessel_id + ':req', app: 'Descida', title: 'Descida solicitada', body: slot.name + ' · ' + slot.code + ' · ' + who, time: planned(slot.planned_departure), accent: '#f59e0b', kind: 'calendar'});
    if (slot.engine_due) items.push({id: slot.vessel_id + ':engine', app: 'Giro motor', title: 'Giro do motor pendente', body: slot.name + ' · ' + slot.code, time: age(slot.last_engine_turn), accent: '#ec4899', kind: 'fitness'});
    if (slot.fuel_alert) items.push({id: slot.vessel_id + ':fuel', app: 'Combustível', title: 'Abastecimento em atenção', body: slot.name + ' · ' + (slot.fuel_percent == null ? 'nível não informado' : slot.fuel_percent + '%'), time: 'agora', accent: '#f59e0b', kind: 'delivery'});
    if (slot.finance_pending > 0) items.push({id: slot.vessel_id + ':pay', app: 'Financeiro', title: 'Pendência financeira', body: slot.name + ' · ' + slot.finance_pending + ' conta(s) em aberto', time: 'agora', accent: '#10b981', kind: 'payment'});
    if (slot.pending + slot.maintenance + slot.overdue > 0) items.push({id: slot.vessel_id + ':care', app: 'Zeladoria', title: noticeCount(slot) + ' aviso(s)', body: slot.name + ' · ' + slot.code, time: 'agora', accent: '#6366f1', kind: 'message'});
  }
  return items;
}

export function GarageNotices({items, onOpen}: {items: Notice[]; onOpen: (id: string) => void}) {
  const played = useRef(false);
  useEffect(() => {
    if (played.current || !items.length) return;
    played.current = true;
    const audio = new Audio('/sounds/fears-to-fathom-notification.mp3');
    audio.volume = 0.35;
    void audio.play().catch(() => undefined);
  }, [items.length]);
  return <section className="gn-feed" aria-label="Notificações da garagem">
    <header><strong>Notificações</strong><b>{items.length}</b></header>
    {items.length ? <ul>{items.map(item => <li key={item.id} style={{['--gn' as string]: item.accent}}>
      <button type="button" onClick={() => onOpen(item.id.split(':')[0])}>
        <i>{item.kind==="ride"?<Ship/>:item.kind==="calendar"?<CalendarDays/>:item.kind==="fitness"?<RotateCw/>:item.kind==="delivery"?<Fuel/>:item.kind==="payment"?<Wallet/>:<Wrench/>}</i>
        <span>
          <small>{item.app} · {item.time}</small>
          <strong>{item.title}</strong>
          <em>{item.body}</em>
        </span>
      </button>
    </li>)}</ul> : <p>Nenhuma notificação neste recorte.</p>}
  </section>;
}
