'use client';

import {Layers, Bell, Ship, UserRound, FileText, ListChecks, Wallet, Copy, LocateFixed, List, Hash} from 'lucide-react';
import {useCallback, useEffect, useMemo, useRef, useState, useTransition} from 'react';
import {useRouter} from 'next/navigation';
import {fuelStop} from '../../../lib/nautical-sheet.mjs';
import {alerts, askMary, matches, stages, type GarageData, type Slot} from './data';
import {Brand} from './brand';
import {GarageDrawer} from './drawer';
import {GarageScene, invalidDrop} from './scene';
import {saveSpace} from './actions';
import {useToast} from '../../../components/ui/toaster';
import {readLaunchPaints} from './launch-paint';
import {isLaunch,kindOf,paintOf} from './models.mjs';
import {readJetPaints,jetPaintKey} from './jet-paint';
import type {JetOverride} from './models.mjs';
import {type GarageEvent} from './schedule';
import {GarageAgenda} from './garage-agenda';
import {GarageNotices, noticesOf} from './garage-notices';
import {FuelGauge} from '../../../components/ui/fuel-gauge';
import {GarageStats, GarageToolbar, GarageZoom} from './toolbar';
import './map.css';
import {LockerMap} from './lockers';

type Match = (slot: Slot, query: string) => boolean;
type Hit = {code: string; block: string};
const slotKey=(slot:Slot)=>slot.code || slot.vessel_id!;
type Aim = {level: string; code: string};
type Labels = Record<string, string>;
type Counts = {total: number; available: number; occupied: number; percent: number; navigating: number; departures: number; maintenance: number; issues: number; care: number; restricted: number};

export function clampZoom(value: number): number {
  if (!Number.isFinite(value)) return 1;
  const stepped = Math.round(value * 10) / 10;
  if (stepped < 0.6) return 0.6;
  if (stepped > 2) return 2;
  return stepped;
}

export function slotOnLevel(block: string, level: string): boolean {
  if (level === 'A+B') return block === 'A' || block === 'B';
  return block === level;
}

export function levelForBlock(block: string): string {
  if (block === 'A' || block === 'B') return 'A+B';
  return block || 'A+B';
}

export function isOccupied(slot: Slot): boolean {
  return slot.occupied === true || !!slot.vessel_id;
}

export function isAvailable(slot: Slot): boolean {
  return slot.occupied !== true && !slot.vessel_id && slot.restricted !== true;
}

export function isStored(slot: Slot): boolean {
  if (!isOccupied(slot)) return false;
  return !slot.stage || slot.stage === 'stored';
}

export function isIssue(slot: Slot): boolean {
  return slot.warning === true || !!slot.incompatible || slot.overdue > 0 || slot.expired > 0 || slot.fuel_alert === true || slot.engine_due === true;
}

export function stageText(slot: Slot, labels: Labels): string {
  if (slot.restricted) return 'Ocupação restrita';
  if (!isOccupied(slot)) return slot.restricted ? 'Restrita' : 'Livre';
  if (slot.stage && labels[slot.stage]) return labels[slot.stage];
  if (slot.stage) return slot.stage;
  return 'Armazenada';
}

export function slotMatchesFilter(slot: Slot, filter: string, departureIds: Set<string>): boolean {
  if (!filter || filter === 'total') return true;
  if (filter === 'available') return isAvailable(slot);
  if (filter === 'occupied') return isOccupied(slot);
  if (filter === 'navigating') return slot.stage === 'navigating';
  if (filter === 'departures') return !!slot.vessel_id && departureIds.has(slot.vessel_id);
  if (filter === 'maintenance') return slot.maintenance > 0;
  if (filter === 'care') return slot.pending > 0;
  if (filter === 'restricted') return slot.restricted === true;
  if (filter === 'incompatible') return !!slot.incompatible;
  if (filter === 'issues') return isIssue(slot);
  if (filter === 'stage:stored') return isStored(slot);
  if (filter.startsWith('stage:')) return slot.stage === filter.slice(6);
  return true;
}

export function occupancy(slips: Slot[], departures: number): Counts {
  let available = 0;
  let occupied = 0;
  let navigating = 0;
  let maintenance = 0;
  let issues = 0;
  let care = 0;
  let restricted = 0;
  for (const slot of slips) {
    if (isOccupied(slot)) occupied += 1;
    if (isAvailable(slot)) available += 1;
    if (slot.restricted) restricted += 1;
    if (slot.stage === 'navigating') navigating += 1;
    if (slot.maintenance > 0) maintenance += 1;
    if (slot.pending > 0) care += 1;
    if (isIssue(slot)) issues += 1;
  }
  const total = slips.length;
  const percent = total ? Math.round(occupied / total * 100) : 0;
  return {total, available, occupied, percent, navigating, departures, maintenance, issues, care, restricted};
}

export function highlightCodes(slots: Slot[], query: string, mary: string[] | null, filter: string, departureIds: Set<string>, match: Match): string[] {
  const text = query.trim();
  const filtering = !!filter && filter !== 'total';
  if (!text && !mary && !filtering) return [];
  let pool = slots;
  if (text) pool = pool.filter(slot => match(slot, text));
  if (mary) {
    const allowed = new Set(mary);
    pool = pool.filter(slot => allowed.has(slotKey(slot)));
  }
  if (filtering) pool = pool.filter(slot => slotMatchesFilter(slot, filter, departureIds));
  return pool.map(slotKey);
}

export function pickFocus(current: string, hits: Hit[]): Aim | null {
  if (!hits.length) return null;
  const here = hits.filter(hit => hit.block && slotOnLevel(hit.block, current));
  if (here.length) return {level: current, code: here[0].code};
  const slotted = hits.find(hit => hit.block);
  if (!slotted) return {level: current, code: hits[0].code};
  return {level: levelForBlock(slotted.block), code: slotted.code};
}

export function compareSlots(a: Slot, b: Slot): number {
  const block = String(a.block || '').localeCompare(String(b.block || ''), 'pt-BR');
  if (block) return block;
  return String(a.code || '').localeCompare(String(b.code || ''), 'pt-BR', {numeric: true});
}

const STATUS_FILTERS = [
  {id: 'available', label: 'Livres'},
  {id: 'occupied', label: 'Ocupadas'},
  {id: 'navigating', label: 'Navegando'},
  {id: 'departures', label: 'Saídas'},
  {id: 'maintenance', label: 'Manutenção'},
  {id: 'issues', label: 'Pendências'},
  {id: 'restricted', label: 'Restritas'},
  {id: 'incompatible', label: 'Incompatíveis'},
  {id: 'care', label: 'Cuidados'}
];

const HEAT = ['Sem uso registrado', 'Uso baixo', 'Uso moderado', 'Uso alto', 'Uso intenso'];
const PROMPTS = [
  {label: 'Embarcações paradas', text: 'Quais embarcações estão paradas?', ask: true},
  {label: 'Combustível', text: 'Como está o combustível?', ask: true},
  {label: 'Giros de hoje', text: 'Quais giros de motor são de hoje?', ask: true},
  {label: 'Vaga por medida', text: 'Quais vagas são compatíveis com 8 metros?', ask: false}
];

function normalize(initial: GarageData | null | undefined): GarageData | null {
  if (!initial || typeof initial !== 'object' || !Array.isArray(initial.blocks) || !Array.isArray(initial.slips)) return null;
  return {
    blocks: initial.blocks.filter(block => block && typeof block.code === 'string' && block.code),
    slips: initial.slips,
    unslotted: Array.isArray(initial.unslotted) ? initial.unslotted : [],
    schedule: Array.isArray(initial.schedule) ? initial.schedule : [],
    manage: initial.manage === true,
    admin: initial.admin === true
  };
}

function fuelText(percent: number | null): string {
  if (percent == null || !Number.isFinite(percent)) return 'Não informado';
  return fuelStop(percent).label + ' · ' + percent + '%';
}

function heatText(value: number): string {
  const index = Number.isFinite(value) ? Math.max(0, Math.min(4, Math.trunc(value))) : 0;
  return HEAT[index];
}

function qty(count: number, one: string, many: string): string {
  return count + ' ' + (count === 1 ? one : many);
}

function described(slot: Slot): string {
  const parts = [slot.name || (isOccupied(slot) ? 'Embarcação sem nome' : 'Vaga livre'), slot.code, stageText(slot, stages)];
  if (isOccupied(slot)) parts.push('Combustível ' + fuelText(slot.fuel_percent));
  if (slot.registration) parts.push(slot.registration);
  if (slot.owner_name) parts.push(slot.owner_name);
  if (slot.pending > 0) parts.push(qty(slot.pending, 'cuidado pendente', 'cuidados pendentes'));
  if (slot.maintenance > 0) parts.push(qty(slot.maintenance, 'manutenção', 'manutenções'));
  if (slot.restricted) parts.push('Ocupação restrita');
  if (slot.incompatible) parts.push(slot.incompatible);
  if (slot.stage === 'navigating') parts.push('A embarcação continua na vaga atribuída');
  for (const item of alerts(slot)) parts.push(item.label);
  return parts.join(', ');
}

const PHONE_QUERY = '(max-width: 800px), (max-height: 560px) and (max-width: 1024px) and (pointer: coarse)';

function phoneLayout() {
  return typeof window !== 'undefined' && window.matchMedia(PHONE_QUERY).matches;
}

function previewStyle(rect?: DOMRect): {top: number; left: number} {
  const width = 288;
  const height = 530;
  if (typeof window === 'undefined') return {top: 16, left: 16};
  if (!rect) return {top: 76, left: Math.max(16, Math.round(window.innerWidth / 2 - width / 2))};
  let left = rect.right + 12;
  if (left + width > window.innerWidth - 12) left = rect.left - width - 12;
  if (left < 12) left = 12;
  let top = rect.top;
  if (top + height > window.innerHeight - 12) top = Math.max(12, window.innerHeight - height - 12);
  return {top, left};
}

function AlertNames({slot}: {slot: Slot}) {
  const items = alerts(slot);
  if (!items.length) return null;
  return <span className="gm-alerts">{items.map((item, index) => {
    const Icon = item.icon;
    return <em key={item.label + index}>{Icon ? <Icon size={13} aria-hidden /> : null}{item.label}</em>;
  })}</span>;
}

function HullLine({slot}: {slot: Slot}) {
  const paint = paintOf(slot.hull_color);
  return <span className="gm-hull"><i style={{background: paint.hull}} aria-hidden /><span>{slot.hull_color || 'Cor não informada'}</span></span>;
}

function SlotFacts({slot, onFinance, admin}: {slot: Slot; admin:boolean; onFinance?: (slot: Slot) => void}) {
  const occupied = isOccupied(slot);
  return <>
    <strong>{slot.name || (occupied ? 'Embarcação sem nome' : 'Vaga livre')}</strong>
    <small>{slot.code}{slot.registration ? ' · ' + slot.registration : ''}{slot.vessel_type ? ' · ' + slot.vessel_type : ''}</small>
    {occupied ? <span className="gm-id"><Brand name={slot.manufacturer} compact />{slot.model ? <span>{slot.model}</span> : null}</span> : null}
    {occupied ? <HullLine slot={slot} /> : null}
    <span className="gm-chips">
      <em className="gm-stage">{stageText(slot, stages)}</em>
      {slot.pending > 0 ? <em className="gm-care">Cuidado · {slot.pending}</em> : null}
      {slot.maintenance > 0 ? <em className="gm-work">Manutenção · {slot.maintenance}</em> : null}
      {slot.restricted ? <em>Restrita</em> : null}
    </span>
    {occupied ? <FuelGauge value={slot.fuel_percent} size={84} /> : <span>Sem embarcação nesta vaga.</span>}
    {occupied ? <span>Giro motor: {slot.engine_due ? 'Pendente' : slot.last_engine_turn ? 'Em dia' : 'Não registrado'}</span> : null}
    {occupied && admin && !slot.restricted ? <button type="button" className={'gm-pay' + (slot.finance_pending > 0 ? ' is-late' : '')} onClick={event => { event.stopPropagation(); onFinance?.(slot); }}>{slot.finance_pending > 0 ? 'Em aberto · ' + slot.finance_pending + ' pendência(s)' : 'Sem pendências'}</button> : null}
    {occupied ? <span>Vaga {['A', 'B', 'BOX', 'JET-FORA'].includes(slot.block) ? 'seca' : 'molhada'}</span> : null}
    {occupied && slot.owner_name ? <span>{slot.owner_name}</span> : null}
    <AlertNames slot={slot} />
    {slot.restricted ? <span>Ocupação restrita não é vaga livre.</span> : null}
    {slot.incompatible ? <span>{slot.incompatible}</span> : null}
    {slot.stage === 'navigating' ? <span>A embarcação continua na vaga atribuída.</span> : null}
  </>;
}

type DrawerMode = 'info' | 'request' | 'finance';
function SlotPreview({slot, rect, open, onHold, onLeave,admin}: {slot: Slot; admin:boolean; rect?: DOMRect; open: (mode: DrawerMode) => void; onHold: () => void; onLeave: () => void}) {
  const canLaunch = slot.vessel_id && !slot.restricted && (!slot.stage || slot.stage==='returned' || slot.stage==='stored');
  const [sheet, setSheet] = useState(false);
  useEffect(() => {
    const media = window.matchMedia(PHONE_QUERY);
    const apply = () => setSheet(media.matches);
    apply();
    media.addEventListener('change', apply);
    return () => media.removeEventListener('change', apply);
  }, []);
  useEffect(() => {
    if (!sheet) return;
    const onKey = (event: KeyboardEvent) => { if (event.key === 'Escape') onLeave(); };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [sheet, onLeave]);
  return <>
    {sheet ? <button type="button" className="gm-preview-scrim" aria-label="Fechar resumo" onClick={onLeave} /> : null}
    <div className={'gm-preview' + (sheet ? ' is-sheet' : '')} style={sheet ? undefined : previewStyle(rect)} role={sheet ? 'dialog' : undefined} aria-modal={sheet ? true : undefined} aria-label={sheet ? 'Resumo da embarcação' : undefined} onPointerEnter={onHold} onPointerLeave={sheet ? undefined : onLeave} onFocus={onHold}>
    <header><Ship size={16}/> Vaga {slot.code}<span>{slot.block}</span>{sheet ? <button type="button" className="gm-preview-close" aria-label="Fechar resumo" onClick={onLeave}>Fechar</button> : null}</header>
    <SlotFacts admin={admin} slot={slot} onFinance={() => open('finance')} />
    {!slot.restricted && <footer>
      <button type="button" onClick={()=>open('info')}>Gerenciar</button>
      {slot.vessel_id && <button type="button" disabled={!canLaunch} title={canLaunch?'Abrir solicitação':'Já há uma operação em andamento'} onClick={()=>open('request')}>Solicitar Descida</button>}
    </footer>}
  </div>
  </>;
}

function BrokenMap() {
  return <section className="gm gm-broken" role="alert">
    <h2>Mapa da garagem</h2>
    <p>Não foi possível ler a garagem. Nenhuma vaga foi marcada como livre.</p>
  </section>;
}

export function GarageMap({initial}: {initial: GarageData}) {
  const router = useRouter();
  const base = useMemo(() => normalize(initial), [initial]);
  const slips = base?.slips ?? [];
  const unslotted = base?.unslotted ?? [];
  const schedule = base?.schedule ?? [];
  const [extra, setExtra] = useState<{code: string; label: string}[]>([]);
  const [level, setLevel] = useState('A+B');
  const [savedLevel, setSavedLevel] = useState<string | null>(null);
  const [query, setQuery] = useState('');
  const [filter, setFilter] = useState('');
  const [view, setView] = useState<'map' | 'list'>('map');
  const [heat, setHeat] = useState(false);
  const [selecting, setSelecting] = useState(false);
  const [selected, setSelected] = useState<string[]>([]);
  const [zoom, setZoom] = useState(1);
  const [resetKey, setResetKey] = useState(0);
  const [focusCode, setFocusCode] = useState<string | null>(null);
  const [pin, setPin] = useState<string | null>(null);
  const [preview, setPreview] = useState<{code: string; rect?: DOMRect} | null>(null);
  const [drawerSlots, setDrawerSlots] = useState<Slot[] | null>(null);
  const [drawerMode,setDrawerMode] = useState<DrawerMode>('info');
  const [menu, setMenu] = useState<{x: number; y: number; code: string} | null>(null);
  const [marquee, setMarquee] = useState<{x: number; y: number; w: number; h: number} | null>(null);
  const [maryText, setMaryText] = useState('');
  const [asked, setAsked] = useState('');
  const [ask, setAsk] = useState<'block' | 'slip' | null>(null);
  const [fullscreen, setFullscreen] = useState(false);
  const [status, setStatus] = useState('');
  const [reveal, setReveal] = useState(0);
  const [pending, start] = useTransition();
  const [paints, setPaints] = useState<Record<string, JetOverride>>({});
  const shellRef = useRef<HTMLElement>(null);
  const stageRef = useRef<HTMLDivElement>(null);
  const opener = useRef<HTMLElement | SVGElement | null>(null);
  const blocks = useMemo(() => {
    const source = base?.blocks ?? [];
    return [...source, ...extra.filter(item => !source.some(block => block.code === item.code))];
  }, [base, extra]);
  const departureIds = useMemo(() => new Set(schedule.filter(event => event.label === 'Saída prevista').map(event => event.vessel_id)), [schedule]);
  const departureCount = useMemo(() => schedule.filter(event => event.label === 'Saída prevista').length, [schedule]);
  const counts = useMemo(() => occupancy(slips, departureCount), [slips, departureCount]);
  const pool = useMemo(() => [...slips, ...unslotted], [slips, unslotted]);
  const mary = useMemo(()=>asked ? askMary(asked,pool) : null,[pool,asked]);
  const maryCodes = mary?.codes ?? null;
  const marks = useMemo(() => {
    const baseMarks = highlightCodes(pool, query, maryCodes, filter, departureIds, matches);
    if (pin && !baseMarks.includes(pin)) return [...baseMarks, pin];
    return baseMarks;
  }, [pool, query, maryCodes, filter, departureIds, pin]);
  const active = level === 'lockers' || level === 'all-jets' || level === 'A+B' || blocks.some(block => block.code === level) ? level : 'A+B';
  const pair = active === 'A+B' || active==='all-jets';
  const levelLabel = active==='all-jets'?'Todos os jets':pair ? 'Bloco A + Bloco B' : blocks.find(block => block.code === active)?.label || active;
  const placed = useMemo(() => slips.filter(slot => active==='all-jets'?slot.occupied&&!slot.restricted&&kindOf(slot.vessel_type)==='jetski':slotOnLevel(slot.block, active)).sort(compareSlots).map(slot => {
    if (!slot.vessel_id || slot.restricted) return slot;
    const paint = isLaunch(slot.vessel_type) ? paints['launch:'+slot.vessel_id]
      : kindOf(slot.vessel_type)==='jetski' ? {...slot.jet_paint,...paints[jetPaintKey(slot)]} : null;
    return paint ? {...slot, paint} : slot;
  }), [slips, active, paints]);
  const sceneMarks = marks.filter(code => placed.some(slot => slot.code === code));
  const sceneSelected = placed.filter(slot => slot.vessel_id && selected.includes(slot.vessel_id)).map(slot => slot.code);
  const preferredBlock = pair ? (blocks.some(block => block.code === 'A') ? 'A' : blocks[0]?.code || 'A') : active;
  const canCreate = !!(base?.manage || base?.admin);
  const stageFilters = useMemo(() => [
    ...(!stages.stored ? [{id: 'stage:stored', label: 'Armazenada'}] : []),
    ...Object.entries(stages).map(([key, label]) => ({id: key === 'stored' ? 'stage:stored' : 'stage:' + key, label}))
  ], [stages]);
  const consumeAsk = useCallback(() => setAsk(null), []);
  const previewHold = useRef(0);
  const previewPinned = useRef(false);
  const showPreview = useCallback((code: string | null, rect?: DOMRect) => {
    window.clearTimeout(previewHold.current);
    if (phoneLayout()) {
      setPreview(null);
      return;
    }
    if (!code) {
      if (previewPinned.current) return;
      previewHold.current = window.setTimeout(() => setPreview(null), 220);
      return;
    }
    setPreview({code, rect});
  }, []);
  const closePreview = useCallback(() => {
    previewPinned.current = false;
    window.clearTimeout(previewHold.current);
    setPreview(null);
  }, []);
  const toast = useToast();
  const [savingSpace,setSavingSpace] = useState(false);
  const submitting = useRef(false);
  async function moveVessel(source: Slot, target: Slot) {
    if (submitting.current || selecting || !source.vessel_id || !source.version) return;
    const latest = slips.find(s => s.code === source.code);
    if (!latest || latest.restricted || latest.vessel_id !== source.vessel_id || latest.version !== source.version) {
      toast.error('A origem mudou. Confira o mapa antes de mover.');
      router.refresh();
      return;
    }
    const reason = invalidDrop(latest,target);
    if (reason) { toast.error(reason); return; }
    submitting.current = true;
    setSavingSpace(true);
    try {
      const result = await saveSpace({vessel:source.vessel_id, version:source.version, code:target.code, key:crypto.randomUUID()});
      if (result.ok) toast.success((source.name || 'Embarcação')+' movida de '+source.code+' para '+target.code+'.');
      else toast.error(result.message);
    } catch {
      toast.error('Não foi possível confirmar a mudança. Confira o mapa antes de tentar novamente.');
    } finally {
      submitting.current = false;
      setSavingSpace(false);
      start(() => router.refresh());
    }
  }
  function openFromScene(code:string) {
    const slot=placed.find(s=>s.code===code);
    if(!slot)return;
    if(selecting)toggle(slot);
    else commitOpen([slot]);
  }
  const commitOpen = useCallback((slots: Slot[], source?: HTMLElement | null, mode:DrawerMode='info') => {
    previewPinned.current = false;
    setDrawerMode(mode);
    setPreview(null);
    opener.current = source ?? (document.activeElement instanceof HTMLElement || document.activeElement instanceof SVGElement ? document.activeElement : null);
    setDrawerSlots(slots);
  }, []);
  const closeDrawer = useCallback(() => {
    const back = opener.current;
    opener.current = null;
    setDrawerSlots(null);
    requestAnimationFrame(() => {
      if (back && document.contains(back)) back.focus({preventScroll:true});
      else shellRef.current?.focus();
      setPreview(null);
    });
  }, []);

  useEffect(() => { setPaints({...readJetPaints(),...readLaunchPaints()}); }, []);

  useEffect(() => {
    const codes = new Set(pool.map(slot => slot.vessel_id));
    setSelected(current => {
      const next = current.filter(code => codes.has(code));
      return next.length === current.length ? current : next;
    });
  }, [pool]);

  useEffect(() => {
    const sync = () => setFullscreen(document.fullscreenElement === shellRef.current);
    document.addEventListener('fullscreenchange', sync);
    return () => document.removeEventListener('fullscreenchange', sync);
  }, []);

  useEffect(() => {
    const node = stageRef.current;
    if (!node || view !== 'map') return;
    const onWheel = (event: WheelEvent) => {
      if (event.target instanceof Element && event.target.closest(".gm-tools")) return;
      setMenu(null);
      event.preventDefault();
      event.stopPropagation();
      setZoom(current => clampZoom(current + (event.deltaY < 0 ? 0.1 : -0.1)));
    };
    node.addEventListener('wheel', onWheel, {passive: false, capture: true});
    return () => node.removeEventListener('wheel', onWheel, {capture: true});
  }, [view]);

  useEffect(() => {
    if (!reveal) return;
    const node = document.getElementById('gm-focus');
    if (!(node instanceof HTMLElement)) return;
    const reduce = window.matchMedia('(prefers-reduced-motion: reduce)').matches;
    node.scrollIntoView({block: 'nearest', behavior: reduce ? 'auto' : 'smooth'});
    node.focus({preventScroll: true});
  }, [reveal]);

  const [panel, setPanel] = useState<'levels' | 'notices' | null>(null);
  const notifications = useMemo(() => noticesOf(slips), [slips]);
  const targetSlot = placed.find(item => item.code === menu?.code);
  const toolsRef = useRef<HTMLDivElement>(null);
  const popup = useRef<HTMLDivElement>(null);
  useEffect(() => {
    if (!panel && !menu) return;
    const close = () => {setMenu(null); setPanel(null);};
    const outside = (e: PointerEvent) => {
      if (!popup.current?.contains(e.target as Node)) setMenu(null);
      if (!toolsRef.current?.contains(e.target as Node)) setPanel(null);
    };
    const escape = (e: KeyboardEvent) => {if (e.key === 'Escape') close();};
    let interacting = false;
    const move = (e: PointerEvent) => {
      if (!menu) return;
      if (popup.current?.contains(e.target as Node)) interacting = true;
      else setMenu(null);
    };
    window.addEventListener("pointermove", move);
    const timer = window.setTimeout(() => {
      if (menu && !popup.current?.matches(':focus-within') && !interacting) setMenu(null);
    }, 1000);
    window.addEventListener('pointerdown', outside, true);
    window.addEventListener('keydown', escape);
    window.addEventListener('blur', close);
    window.addEventListener('resize', close);
    return () => {
      window.clearTimeout(timer);
      window.removeEventListener('pointermove', move);
      window.removeEventListener('pointerdown', outside, true);
      window.removeEventListener('keydown', escape);
      window.removeEventListener('blur', close);
      window.removeEventListener('resize', close);
    };
  }, [menu, panel]);
  if (!base) return <BrokenMap />;
  const data: GarageData = {...base, blocks};
  const previewSlot = preview ? pool.find(slot => slot.code === preview.code) || null : null;
  const chosen = pool.filter(slot => slot.vessel_id && selected.includes(slot.vessel_id)).sort(compareSlots);
  // Keep each selection on the vessel, even if another operator reassigns its space.
  const currentDrawer = drawerSlots?.map(old => pool.find(slot => old.vessel_id
    ? slot.vessel_id === old.vessel_id
    : slot.code === old.code && slot.occupied === old.occupied)).filter((slot):slot is Slot => !!slot);

  function aimAt(hits: Slot[]) {
    const ordered = [...hits].sort(compareSlots);
    const aim = pickFocus(active, ordered.map(slot => ({code: slotKey(slot), block: slot.block || ''})));
    if (!aim) { setFocusCode(null); return; }
    const target = ordered.find(slot => slotKey(slot) === aim.code);
    const onMap = !!target && slips.some(slot => slot.code === target.code && slot.block === target.block);
    if (!onMap) setView('list');
    if (aim.level !== active) setLevel(aim.level);
    setFocusCode(aim.code);
  }

  function onQuery(value: string) {
    const opening = !query.trim() && !!value.trim();
    const closing = !!query.trim() && !value.trim();
    if (opening) setSavedLevel(active);
    setQuery(value);
    setPin(null);
    if (closing) {
      if (savedLevel) setLevel(savedLevel);
      setSavedLevel(null);
      setFocusCode(null);
      return;
    }
    if (!value.trim()) return;
    aimAt(pool.filter(slot => matches(slot, value.trim())));
  }

  function onFilter(id: string) {
    const resolved = id === 'total' ? '' : id === 'percent' ? 'occupied' : id;
    const next = resolved === filter && id !== 'total' ? '' : resolved;
    setFilter(next);
    setPin(null);
    if (!next) return;
    aimAt(slips.filter(slot => slotMatchesFilter(slot, next, departureIds)));
  }

  function locate(slot: Slot, list: boolean) {
    setPin(slotKey(slot));
    setFocusCode(slotKey(slot));
    if (slot.block && slips.some(item => item.code === slot.code && item.block === slot.block)) setLevel(levelForBlock(slot.block));
    if (list) {
      setView('list');
      setReveal(value => value + 1);
    }
  }

  function locateEvent(event: GarageEvent, open = false) {
    const slot = slips.find(item => item.vessel_id && item.vessel_id === event.vessel_id) || (event.code ? slips.find(item => item.code === event.code) : undefined) || unslotted.find(item => item.vessel_id === event.vessel_id);
    if (!slot) { setStatus('Essa embarcação não está nas vagas autorizadas.'); return; }
    setStatus('');
    if (open) { commitOpen([slot]); return; }
    setView("map");
    locate(slot, !slips.some(item => item.code === slot.code && item.block === slot.block));
  }

  function runMary(text: string) {
    const asked = text.trim();
    if (!asked) return;
    try {
      const result = askMary(asked, pool);
      const codes = Array.isArray(result.codes) ? result.codes.filter((code): code is string => typeof code === 'string') : [];
      setAsked(asked);
      setPin(null);
      const known = codes.map(code => pool.find(slot => slotKey(slot) === code)).filter((slot): slot is Slot => !!slot);
      const first = known.find(slot => slot.block && slips.some(item => item.code === slot.code && item.block === slot.block));
      if (first) locate(first, false);
      else if (known[0]) locate(known[0], true);
    } catch {
      setStatus('A Mary não conseguiu responder com os dados deste mapa.');
    }
  }

  function toggle(slot:Slot) {
    const id=slot.vessel_id;
    if(!id)return;
    setSelected(current => current.includes(id) ? current.filter(item => item!==id) : [...current,id]);
  }

  function selectVisible() {
    const source = narrowing ? pool.filter(slot => marks.includes(slotKey(slot))) : placed;
    setSelected(current => [...new Set([...current, ...source.flatMap(slot => slot.vessel_id ? [slot.vessel_id] : [])])]);
  }

  function resetView() {
    setZoom(1);
    setResetKey(value => value + 1);
    setFocusCode(null);
  }

  async function toggleFullscreen() {
    try {
      if (document.fullscreenElement) await document.exitFullscreen();
      else await shellRef.current?.requestFullscreen();
    } catch {
      setStatus('Não foi possível usar a tela cheia neste navegador.');
    }
  }

  function startMarquee(event: React.PointerEvent<HTMLDivElement>) {
    if (!selecting || event.button !== 0) return;
    if ((event.target as Element).closest('.gs-bay, .gm-dock, button')) return;
    const host = event.currentTarget.getBoundingClientRect();
    const startX = event.clientX;
    const startY = event.clientY;
    const move = (pointer: PointerEvent) => {
      setMarquee({x: Math.min(startX, pointer.clientX) - host.left, y: Math.min(startY, pointer.clientY) - host.top, w: Math.abs(pointer.clientX - startX), h: Math.abs(pointer.clientY - startY)});
    };
    const up = (pointer: PointerEvent) => {
      window.removeEventListener('pointermove', move);
      window.removeEventListener('pointerup', up);
      const rect = {left: Math.min(startX, pointer.clientX), right: Math.max(startX, pointer.clientX), top: Math.min(startY, pointer.clientY), bottom: Math.max(startY, pointer.clientY)};
      if (rect.right - rect.left < 8 && rect.bottom - rect.top < 8) { setMarquee(null); return; }
      const ids = [...stageRef.current?.querySelectorAll('[data-code]') || []].flatMap(node => {
        const box = node.getBoundingClientRect();
        const hit = box.left < rect.right && box.right > rect.left && box.top < rect.bottom && box.bottom > rect.top;
        const code = node.getAttribute('data-code');
        const slot = hit && code ? placed.find(item => item.code === code) : null;
        return slot?.vessel_id ? [slot.vessel_id] : [];
      });
      setSelected(current => [...new Set([...current, ...ids])]);
      setMarquee(null);
    };
    window.addEventListener('pointermove', move);
    window.addEventListener('pointerup', up);
  }
  async function copyValue(value: string) {
    try { await navigator.clipboard.writeText(value); setStatus('Copiado para a área de transferência.'); }
    catch { setStatus('Não foi possível copiar.'); }
  }
  function openMenu(event: React.MouseEvent<HTMLDivElement>) {
    event.preventDefault();
    const code = (event.target as Element).closest('[data-code]')?.getAttribute('data-code');
    if (!code) { setMenu(null); return; }
    setPanel(null);
    setPreview(null);
    setMenu({x: Math.max(8, Math.min(event.clientX, window.innerWidth - 288)), y: Math.max(8, Math.min(event.clientY, window.innerHeight - 388)), code});
  }
  function onKeyDown(event: React.KeyboardEvent) {
    if (event.key === 'Escape') {
      if (preview) setPreview(null);
      return;
    }
    const target = event.target;
    if (target instanceof HTMLInputElement || target instanceof HTMLTextAreaElement || target instanceof HTMLSelectElement) return;
    if (event.key === '+' || event.key === '=') { event.preventDefault(); setZoom(current => clampZoom(current + 0.1)); }
    if (event.key === '-' || event.key === '_') { event.preventDefault(); setZoom(current => clampZoom(current - 0.1)); }
  }

  const groups = groupMarks(marks, slips, unslotted, blocks);
  const narrowing = !!(query.trim() || filter || mary);
  const stats = [
    {id: 'total', label: 'Total', value: String(counts.total), hint: 'Cada vaga entra uma vez, em todos os níveis, sem depender do zoom.'},
    {id: 'occupied', label: 'Ocupadas', value: String(counts.occupied), hint: 'Embarcação navegando ou incompatível continua ocupando a vaga.'},
    {id: 'available', label: 'Livres', value: String(counts.available), hint: 'Ocupação restrita não entra como vaga livre.'},
    {id: 'percent', label: 'Ocupação', value: counts.percent + '%', hint: 'Ocupadas divididas pelo total de vagas.'},
    {id: 'navigating', label: 'Navegando', value: String(counts.navigating), hint: 'A vaga atribuída permanece ocupada.'},
    {id: 'departures', label: 'Saídas', value: String(counts.departures), hint: 'Saídas previstas ainda não realizadas.'},
    {id: 'maintenance', label: 'Manutenção', value: String(counts.maintenance), hint: 'Manutenção é diferente da etapa de movimento.'},
    {id: 'issues', label: 'Pendências', value: String(counts.issues), hint: 'Alertas registrados. Leitura ausente não vira pendência.'}
  ];

  if(active==='lockers')return <section className="gm" ref={shellRef}>
    <LockerMap onBack={()=>{setLevel('A+B');resetView();}}/>
  </section>;

  return <section className={'gm' + (view === 'map' ? ' is-map' : ' is-list')} ref={shellRef} tabIndex={-1} aria-labelledby="gm-title" onKeyDown={onKeyDown}>
    <h2 id="gm-title" className="gm-sr">Mapa da garagem</h2>
    <p className="gm-sr">Os números contam cada vaga uma vez. Embarcação navegando continua na vaga. Ocupação restrita não é vaga livre. Aviso não depende só da cor.</p>
    <GarageToolbar
      blocks={blocks.filter(block=>block.code!=='BOX')}
      query={query}
      onQuery={onQuery}
      filters={STATUS_FILTERS}
      stages={stageFilters}
      filter={filter}
      onFilter={onFilter}
      view={view}
      onView={setView}
      heat={heat}
      onHeat={() => setHeat(value => !value)}
      selecting={selecting}
      onSelecting={() => setSelecting(value => !value)}
      onRefresh={() => start(() => { router.refresh(); })}
      refreshing={pending}
      fullscreen={fullscreen}
      onFullscreen={toggleFullscreen}
      canCreate={canCreate}
      ask={ask}
      preferredBlock={preferredBlock}
      onAskConsumed={consumeAsk}
      onCreated={(block, focus) => {
        if (block) setExtra(current => current.some(item => item.code === block.code) ? current : [...current, block]);
        if (focus) setLevel(levelForBlock(focus));
        start(() => { router.refresh(); });
      }}
    />
    <GarageStats items={stats} active={filter} onPick={onFilter} />
    {selecting || chosen.length ? <div className="gm-selection" aria-live="polite">
      <b>{qty(chosen.length, 'selecionada', 'selecionadas')}</b>
      <span>{selecting ? 'Selecione até 20 embarcações.' : 'A seleção permanece até você limpar.'}</span>
      <button type="button" onClick={selectVisible}>{narrowing ? 'Selecionar resultados' : 'Selecionar este nível'}</button>
      <button type="button" className="gm-primary" disabled={!chosen.length || chosen.length>20} onClick={() => commitOpen(chosen)}>Abrir seleção</button>
      <button type="button" onClick={() => setSelected([])} disabled={!chosen.length}>Limpar</button>
    </div> : null}
    {narrowing ? <div className="gm-results" aria-live="polite">
      <p>{resultCopy(marks.length, groups.filter(group => group.kind === 'level').length)}</p>
      <div>
        {groups.map(group => group.kind === 'missing'
          ? <span key={group.id}>{group.label} · {group.codes.length}</span>
          : <button key={group.id} type="button" onClick={() => jumpGroup(group, slips, unslotted, locate)}>{group.label} · {group.codes.length}</button>)}
      </div>
    </div> : null}
    {status ? <p className="gm-status" role="status">{status}</p> : null}
    <div className="gm-body">
      <div className="gm-canvas">
        <div className={'gm-stage' + (view === 'list' ? ' is-inert' : '')} ref={stageRef} inert={view === 'list'} aria-label={active==='A+B' ? 'Planta pareada dos blocos A e B' : 'Planta de ' + levelLabel}
          onPointerDown={event => startMarquee(event)}
          onContextMenu={event => openMenu(event)}>
          <GarageScene onDragStart={() => {closePreview();setMenu(null);setPanel(null);}}
            onMove={selecting || savingSpace || pending || active === 'all-jets' ? undefined : moveVessel}
            slots={placed} pair={pair} zoom={zoom} focusCode={focusCode} onOpen={openFromScene} onPreview={showPreview} selected={sceneSelected} highlighted={sceneMarks} heat={heat} resetKey={resetKey} />
          {savingSpace && <span className="gm-hint" role="status">Salvando mudança de vaga…</span>}
          <div className="gm-tools" ref={toolsRef} onPointerDown={e => e.stopPropagation()}>
            <div className="gm-switches">
              <button type="button" aria-label={'Níveis · ' + levelLabel} title={levelLabel} aria-expanded={panel === 'levels'} onClick={() => setPanel(panel === 'levels' ? null : 'levels')}><Layers size={19}/></button>
              <button type="button" aria-label={'Notificações · ' + notifications.length} title="Notificações" aria-expanded={panel === 'notices'} onClick={() => setPanel(panel === 'notices' ? null : 'notices')}><Bell size={19}/>{notifications.length > 0 && <b>{notifications.length}</b>}</button>
            </div>
          <div className="gm-dock" hidden={panel !== "levels"} role="listbox" aria-label="Blocos da garagem">
            {[{code: 'A+B', label: 'A + B'}, {code:'all-jets',label:'Todos os jets'}, ...blocks.filter(block => block.code !== 'A' && block.code !== 'B' && block.code !== 'BOX'),
              {code:'lockers',label:'Box de Armazenamento'},
              ...(slips.some(s=>s.block==='BOX')?[{code:'BOX',label:'Vagas antigas · BOX'}]:[])].map(item => {
              const rows = slips.filter(slot => item.code==='all-jets'?slot.occupied&&!slot.restricted&&kindOf(slot.vessel_type)==='jetski':slotOnLevel(slot.block, item.code));
              const used = rows.filter(slot => slot.occupied).length;
              const warn = rows.some(slot => slot.warning || slot.pending > 0 || slot.maintenance > 0 || slot.engine_due || slot.fuel_alert);
              return <button key={item.code} type="button" role="option" aria-selected={active === item.code} className={warn ? 'is-warn' : ''} onClick={() => {setLevel(item.code); resetView(); setPanel(null);}}>
                <span>{item.label}</span>
                <b>{item.code==='lockers'?'5 boxes':used+'/'+rows.length}</b>
                {warn ? <i aria-label="Há ocorrências neste bloco" /> : null}
              </button>;
            })}
          </div>
            <div className="gm-notifications" hidden={panel !== 'notices'}>
        <GarageNotices items={notifications} onOpen={id => {
          setPanel(null);
          const slot = pool.find(item => item.vessel_id === id);
          if (slot) locate(slot, !slips.some(item => item.code === slot.code && item.block === slot.block));
        }} />
            </div>
          </div>
          {marquee ? <span className="gm-marquee" style={{left: marquee.x, top: marquee.y, width: marquee.w, height: marquee.h}} /> : null}
        </div>
        {view === 'map' && heat ? <div className="gm-legend">
          <span>Calor de uso</span>
          {HEAT.map((label, index) => <i key={label} className={'gm-heat gm-heat-' + index} title={label} />)}
          <small>Sem saídas registradas, as cores são uma amostra estável da vaga para o mapa aparecer. Com saídas, a escala usa o histórico.</small>
        </div> : null}
        {view === 'map' && !placed.length ? <div className="gm-floor-empty">
          <strong>Nenhuma vaga neste nível.</strong>
          {canCreate ? <button type="button" className="gm-primary" onClick={() => setAsk('slip')}>Nova vaga</button> : null}
        </div> : null}
        {view === 'map' ? <GarageZoom zoom={zoom} onStep={delta => setZoom(current => clampZoom(current + delta))} onReset={resetView} fullscreen={fullscreen} onFullscreen={toggleFullscreen} /> : null}
        {view === 'list' ? <div className="gm-list">
          <p className="gm-list-note">{placed.length ? 'A ordem é a da planta. O destaque não esconde vaga.' : 'Nenhuma vaga neste nível.'}</p>
          <ul>
            {placed.map(slot => {
              const hit = marks.includes(slot.code);
              const quiet = narrowing && !hit;
              const on = !!slot.vessel_id && selected.includes(slot.vessel_id);
              return <li key={slot.block + slot.code} className={(quiet ? 'is-quiet ' : '') + (on ? 'is-selected' : '')}>
                {selecting ? <input type="checkbox" disabled={!slot.vessel_id} checked={on} onChange={() => toggle(slot)} aria-label={'Selecionar ' + (slot.name || slot.code)} /> : null}
                <button
                  type="button"
                  id={focusCode === slot.code ? 'gm-focus' : undefined}
                  className={hit ? 'is-hit' : undefined}
                  aria-label={described(slot)}
                  onClick={event => selecting ? toggle(slot) : commitOpen([slot], event.currentTarget)}
                  onMouseEnter={event => showPreview(slot.code,event.currentTarget.getBoundingClientRect())}
                  onMouseLeave={() => showPreview(null)}
                  onFocus={event => showPreview(slot.code,event.currentTarget.getBoundingClientRect())}
                  onBlur={() => showPreview(null)}
                >
                  <b>{slot.code}</b>
                  <span>
                    <strong>{slot.name || (isOccupied(slot) ? 'Embarcação sem nome' : 'Vaga livre')}</strong>
                    <span className="gm-meta">{isOccupied(slot) ? <Brand name={slot.manufacturer} /> : 'Sem embarcação'}{slot.model ? ' · ' + slot.model : ''}</span>
                    <span className="gm-chips">
                      <em className="gm-stage">{stageText(slot, stages)}</em>
                      {isOccupied(slot) ? <FuelGauge value={slot.fuel_percent} size={58} /> : null}
                      {slot.pending > 0 ? <em className="gm-care">Cuidado · {slot.pending}</em> : null}
                      {slot.maintenance > 0 ? <em className="gm-work">Manutenção · {slot.maintenance}</em> : null}
                      {slot.restricted ? <em>Restrita</em> : null}
                      {hit && narrowing ? <em className="gm-hit">Resultado</em> : null}
                      {heat && isOccupied(slot) ? <em className={'gm-heat-label gm-heat-' + Math.max(0, Math.min(4, Math.trunc(slot.heat) || 0))}>{heatText(slot.heat)}</em> : null}
                    </span>
                    <AlertNames slot={slot} />
                    {slot.incompatible ? <small>{slot.incompatible}</small> : null}
                  </span>
                </button>
                {selecting ? <button type="button" onClick={event => commitOpen([slot], event.currentTarget)}>Abrir</button> : null}
              </li>;
            })}
          </ul>
        </div> : null}
      </div>
      <aside className="gm-aside">
        <GarageAgenda events={schedule} slots={[...slips, ...unslotted]} onSelect={locateEvent} />
        {unslotted.length ? <section className="gm-card" aria-labelledby="gm-loose">
          <header className="gm-card-head">
            <div>
              <h2 id="gm-loose">Sem vaga atribuída</h2>
              <p>Estas embarcações não ocupam uma vaga livre.</p>
            </div>
            <b>{unslotted.length}</b>
          </header>
          <ul className="gm-loose">
            {unslotted.map(slot => <li key={slot.vessel_id || slot.code}>
              {selecting ? <input type="checkbox" checked={!!slot.vessel_id && selected.includes(slot.vessel_id)} onChange={() => toggle(slot)} aria-label={'Selecionar ' + (slot.name || slot.code)} /> : null}
              <button type="button" id={focusCode === slotKey(slot) ? 'gm-focus' : undefined} aria-pressed={selecting ? selected.includes(slot.vessel_id!) : undefined} className={marks.includes(slotKey(slot))?'is-hit':''} onClick={event => selecting ? toggle(slot) : commitOpen([slot], event.currentTarget)}>
                <Brand name={slot.manufacturer} />
                <span>{slot.name || 'Embarcação sem nome'}</span>
                <small>{stageText(slot, stages)}</small>
              </button>
              {selecting ? <button type="button" onClick={event => commitOpen([slot], event.currentTarget)}>Abrir</button> : null}
            </li>)}
          </ul>
        </section> : null}
      </aside>
    </div>
    {previewSlot && !drawerSlots ? <SlotPreview admin={data.admin} slot={previewSlot} rect={preview?.rect} onHold={() => window.clearTimeout(previewHold.current)} onLeave={closePreview} open={mode=>commitOpen([previewSlot],null,mode)} /> : null}
    {menu && targetSlot ? <div ref={popup} className="gm-context" style={{left: menu.x, top: menu.y}} role="group" aria-label={'Ações da vaga ' + menu.code}
      onPointerLeave={() => setMenu(null)} onClick={e => {if ((e.target as Element).closest('button')) setMenu(null);}}>
      <header>
        <small>Vaga {menu.code}</small>
        <strong><Ship size={16}/>{targetSlot.restricted ? 'Acesso restrito' : targetSlot.name || (targetSlot.occupied ? 'Embarcação' : 'Vaga livre')}</strong>
        {targetSlot.occupied && !targetSlot.restricted && <span><UserRound size={14}/>{targetSlot.owner_name || 'Proprietário não informado'}</span>}
      </header>
      <button type="button" onClick={() => commitOpen([targetSlot])}><FileText/>Abrir ficha</button>
      <button type="button" onClick={() => {locate(targetSlot,false); setZoom(z => Math.max(z,1.4));}}><LocateFixed/>Destacar na planta</button>
      <button type="button" onClick={() => locate(targetSlot,true)}><List/>Ver na lista</button>
      {targetSlot.vessel_id && !targetSlot.restricted && <>
        <button type="button" onClick={() => {toggle(targetSlot); setSelecting(true);}}><ListChecks/>{selected.includes(targetSlot.vessel_id) ? 'Desmarcar' : 'Selecionar'}</button>
        <button type="button" onClick={() => commitOpen([targetSlot], null, 'finance')}><Wallet/>Financeiro</button>
        {targetSlot.registration && <button type="button" onClick={() => copyValue(targetSlot.registration!)}><Hash/>Copiar inscrição</button>}
      </>}
      <button type="button" onClick={() => copyValue(menu.code)}><Copy/>Copiar vaga</button>
    </div> : null}
    {currentDrawer?.length === drawerSlots?.length && currentDrawer ? <GarageDrawer paints={paints} mode={drawerMode} data={data} slots={currentDrawer} onClose={closeDrawer} onPaint={(id, paint) => setPaints(current => {
      const next = {...current};
      if (paint) next[id] = paint;
      else delete next[id];
      return next;
    })} /> : null}
  </section>;
}

function resultCopy(count: number, levels: number): string {
  if (!count) return 'Nenhum resultado. As vagas continuam na planta.';
  const place = levels > 1 ? count + ' resultados em ' + levels + ' níveis' : qty(count, 'resultado neste recorte', 'resultados neste recorte');
  return place + '. A planta mantém todas as vagas.';
}

type MarkGroup = {id: string; label: string; codes: string[]; kind: 'level' | 'loose' | 'missing'};

function groupMarks(codes: string[], slips: Slot[], unslotted: Slot[], blocks: {code: string; label: string}[]): MarkGroup[] {
  const groups = new Map<string, MarkGroup>();
  const push = (id: string, label: string, code: string, kind: MarkGroup['kind']) => {
    const current = groups.get(id) || {id, label, codes: [], kind};
    current.codes.push(code);
    groups.set(id, current);
  };
  for (const code of codes) {
    const placed = slips.find(slot => slot.code === code);
    const loose = unslotted.find(slot => slotKey(slot) === code);
    if (placed?.block) push(levelForBlock(placed.block), placed.block === 'A' || placed.block === 'B' ? 'Bloco A + Bloco B' : blocks.find(block => block.code === placed.block)?.label || placed.block, code, 'level');
    else if (loose || placed) push('unslotted', 'Sem vaga', code, 'loose');
    else push('missing', 'Fora do recorte', code, 'missing');
  }
  const order = ['A+B', ...blocks.map(block => block.code), 'unslotted', 'missing'];
  return [...groups.values()].sort((a, b) => {
    const ai = order.indexOf(a.id);
    const bi = order.indexOf(b.id);
    return (ai < 0 ? 99 : ai) - (bi < 0 ? 99 : bi);
  });
}

function jumpGroup(group: MarkGroup, slips: Slot[], unslotted: Slot[], locate: (slot: Slot, list: boolean) => void) {
  const code = group.codes[0];
  const slot = slips.find(item => item.code === code) || unslotted.find(item => slotKey(item) === code);
  if (!slot) return;
  locate(slot, group.kind !== 'level');
}
