'use client';

import {useCallback, useEffect, useMemo, useRef, useState, useTransition} from 'react';
import {useRouter} from 'next/navigation';
import {Sparkles} from 'lucide-react';
import {fuelStop} from '../../../lib/nautical-sheet.mjs';
import {alerts, askMary, matches, stages, type GarageData, type Slot} from './data';
import {Brand} from './brand';
import {GarageDrawer} from './drawer';
import {GarageScene} from './scene';
import {GarageSchedule, movementKind, type GarageEvent} from './schedule';
import {GarageStats, GarageToolbar, GarageZoom} from './toolbar';
import './map.css';

type Match = (slot: Slot, query: string) => boolean;
type Hit = {code: string; block: string};
type Aim = {level: string; code: string};
type Labels = Record<string, string>;
type Counts = {total: number; available: number; occupied: number; percent: number; navigating: number; departures: number; maintenance: number; issues: number; care: number; restricted: number};
type Paint = {label: string; swatch: string};

// @garage-rules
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
    pool = pool.filter(slot => allowed.has(slot.code));
  }
  if (filtering) pool = pool.filter(slot => slotMatchesFilter(slot, filter, departureIds));
  return pool.map(slot => slot.code);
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

export function hullPaint(value: string | null): Paint {
  if (!value || !value.trim()) return {label: 'Cor não informada', swatch: '#e6ebf1'};
  const key = value.normalize('NFD').replace(/[\u0300-\u036f]/g, '').toLowerCase().trim();
  const pairs = ['branco', '#f4f7fb', 'branca', '#f4f7fb', 'azul', '#1d4ed8', 'azul marinho', '#183a75', 'vermelho', '#d64545', 'vermelha', '#d64545', 'preto', '#1f2933', 'preta', '#1f2933', 'amarelo', '#e6b325', 'amarela', '#e6b325', 'verde', '#2f9e6b', 'laranja', '#ef7d32', 'cinza', '#8b97a6', 'prata', '#c5ced8', 'bege', '#e6d3b3', 'marrom', '#8a5a3b', 'vinho', '#7a2348', 'bordo', '#6e2430', 'roxo', '#6d4aa8', 'rosa', '#e58ab0', 'dourado', '#c6a15b', 'dourada', '#c6a15b', 'grafite', '#4b5563', 'creme', '#f3ead7'];
  for (let index = 0; index < pairs.length; index += 2) {
    if (pairs[index] === key) return {label: value.trim(), swatch: pairs[index + 1] || '#d5dbe3'};
  }
  return {label: value.trim(), swatch: '#d5dbe3'};
}
// @garage-rules-end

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

function previewStyle(rect?: DOMRect): {top: number; left: number} {
  const width = 288;
  const height = 280;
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
  const paint = hullPaint(slot.hull_color);
  return <span className="gm-hull"><i style={{background: paint.swatch}} aria-hidden /><span>{paint.label}</span></span>;
}

function SlotFacts({slot}: {slot: Slot}) {
  const occupied = isOccupied(slot);
  return <>
    <strong>{slot.name || (occupied ? 'Embarcação sem nome' : 'Vaga livre')}</strong>
    <small>{slot.code}{slot.registration ? ' · ' + slot.registration : ''}{slot.vessel_type ? ' · ' + slot.vessel_type : ''}</small>
    {occupied ? <span className="gm-id"><Brand name={slot.manufacturer} />{slot.model ? <span>{slot.model}</span> : null}</span> : null}
    {occupied ? <HullLine slot={slot} /> : null}
    <span className="gm-chips">
      <em className="gm-stage">{stageText(slot, stages)}</em>
      {slot.pending > 0 ? <em className="gm-care">Cuidado · {slot.pending}</em> : null}
      {slot.maintenance > 0 ? <em className="gm-work">Manutenção · {slot.maintenance}</em> : null}
      {slot.restricted ? <em>Restrita</em> : null}
    </span>
    {occupied ? <span>Combustível: {fuelText(slot.fuel_percent)}</span> : <span>Sem embarcação nesta vaga.</span>}
    {occupied && slot.owner_name ? <span>{slot.owner_name}</span> : null}
    <AlertNames slot={slot} />
    {slot.restricted ? <span>Ocupação restrita não é vaga livre.</span> : null}
    {slot.incompatible ? <span>{slot.incompatible}</span> : null}
    {slot.stage === 'navigating' ? <span>A embarcação continua na vaga atribuída.</span> : null}
  </>;
}

function SlotPreview({slot, rect}: {slot: Slot; rect?: DOMRect}) {
  const place = previewStyle(rect);
  return <div className="gm-preview" style={place} aria-hidden="true">
    <h3>{isOccupied(slot) ? 'Resumo da embarcação' : 'Resumo da vaga'}</h3>
    <SlotFacts slot={slot} />
  </div>;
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
  const [maryText, setMaryText] = useState('');
  const [mary, setMary] = useState<{asked: string; message: string; codes: string[]} | null>(null);
  const [ask, setAsk] = useState<'block' | 'slip' | null>(null);
  const [fullscreen, setFullscreen] = useState(false);
  const [status, setStatus] = useState('');
  const [reveal, setReveal] = useState(0);
  const [pending, start] = useTransition();
  const shellRef = useRef<HTMLElement>(null);
  const stageRef = useRef<HTMLDivElement>(null);
  const opener = useRef<HTMLElement | null>(null);
  const slipRef = useRef<Slot[]>([]);
  const selectingRef = useRef(false);
  const openRef = useRef<(slots: Slot[], source?: HTMLElement | null) => void>(() => {});
  slipRef.current = slips;
  selectingRef.current = selecting;
  const blocks = useMemo(() => {
    const source = base?.blocks ?? [];
    return [...source, ...extra.filter(item => !source.some(block => block.code === item.code))];
  }, [base, extra]);
  const departureIds = useMemo(() => new Set(schedule.filter(event => movementKind(event.label) === 'departure').map(event => event.vessel_id)), [schedule]);
  const departureCount = useMemo(() => schedule.filter(event => movementKind(event.label) === 'departure').length, [schedule]);
  const counts = useMemo(() => occupancy(slips, departureCount), [slips, departureCount]);
  const pool = useMemo(() => [...slips, ...unslotted], [slips, unslotted]);
  const maryCodes = mary ? mary.codes : null;
  const marks = useMemo(() => {
    const baseMarks = highlightCodes(pool, query, maryCodes, filter, departureIds, matches);
    if (pin && !baseMarks.includes(pin)) return [...baseMarks, pin];
    return baseMarks;
  }, [pool, query, maryCodes, filter, departureIds, pin]);
  const active = level === 'A+B' || blocks.some(block => block.code === level) ? level : 'A+B';
  const pair = active === 'A+B';
  const placed = useMemo(() => slips.filter(slot => slotOnLevel(slot.block, active)).sort(compareSlots), [slips, active]);
  const sceneMarks = marks.filter(code => placed.some(slot => slot.code === code));
  const sceneSelected = selected.filter(code => placed.some(slot => slot.code === code));
  const levelLabel = pair ? 'Bloco A + Bloco B' : blocks.find(block => block.code === active)?.label || active;
  const preferredBlock = pair ? (blocks.some(block => block.code === 'A') ? 'A' : blocks[0]?.code || 'A') : active;
  const canCreate = !!(base?.manage || base?.admin);
  const stageFilters = useMemo(() => [
    ...(!stages.stored ? [{id: 'stage:stored', label: 'Armazenada'}] : []),
    ...Object.entries(stages).map(([key, label]) => ({id: key === 'stored' ? 'stage:stored' : 'stage:' + key, label}))
  ], [stages]);
  const consumeAsk = useCallback(() => setAsk(null), []);
  const showPreview = useCallback((code: string | null, rect?: DOMRect) => {
    if (!code) { setPreview(null); return; }
    setPreview({code, rect});
  }, []);
  const openFromScene = useCallback((code: string) => {
    const slot = slipRef.current.find(item => item.code === code);
    if (!slot) return;
    if (selectingRef.current) {
      setSelected(current => current.includes(code) ? current.filter(item => item !== code) : [...current, code]);
      return;
    }
    openRef.current([slot]);
  }, []);
  const commitOpen = useCallback((slots: Slot[], source?: HTMLElement | null) => {
    setPreview(null);
    opener.current = source ?? (document.activeElement instanceof HTMLElement ? document.activeElement : null);
    setDrawerSlots(slots);
  }, []);
  openRef.current = commitOpen;
  const closeDrawer = useCallback(() => {
    const back = opener.current;
    opener.current = null;
    setDrawerSlots(null);
    requestAnimationFrame(() => {
      if (back && document.contains(back)) back.focus();
      else shellRef.current?.focus();
    });
  }, []);

  useEffect(() => {
    const codes = new Set(pool.map(slot => slot.code));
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

  useEffect(() => {
    if (!drawerSlots) return;
    const onKey = (event: KeyboardEvent) => {
      if (event.key !== 'Escape') return;
      event.preventDefault();
      event.stopPropagation();
      closeDrawer();
    };
    window.addEventListener('keydown', onKey);
    return () => window.removeEventListener('keydown', onKey);
  }, [drawerSlots, closeDrawer]);

  if (!base) return <BrokenMap />;
  const data: GarageData = {...base, blocks};
  const previewSlot = preview ? pool.find(slot => slot.code === preview.code) || null : null;
  const chosen = pool.filter(slot => selected.includes(slot.code)).sort(compareSlots);

  function aimAt(hits: Slot[]) {
    const ordered = [...hits].sort(compareSlots);
    const aim = pickFocus(active, ordered.map(slot => ({code: slot.code, block: slot.block || ''})));
    if (!aim) { setFocusCode(null); return; }
    const target = ordered.find(slot => slot.code === aim.code && slotOnLevel(slot.block || '', aim.level)) || ordered.find(slot => slot.code === aim.code);
    const onMap = !!target && slips.some(slot => slot.code === target.code && slot.block === target.block);
    if (!onMap) { setView('list'); setReveal(value => value + 1); }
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
    setPin(slot.code);
    setFocusCode(slot.code);
    if (slot.block && slips.some(item => item.code === slot.code && item.block === slot.block)) setLevel(levelForBlock(slot.block));
    if (list) {
      setView('list');
      setReveal(value => value + 1);
    }
  }

  function locateEvent(event: GarageEvent) {
    const slot = slips.find(item => item.vessel_id && item.vessel_id === event.vessel_id) || (event.code ? slips.find(item => item.code === event.code) : undefined) || unslotted.find(item => item.vessel_id === event.vessel_id);
    if (!slot) { setStatus('Essa embarcação não está nas vagas autorizadas.'); return; }
    setStatus('');
    locate(slot, !slips.some(item => item.code === slot.code && item.block === slot.block));
  }

  function runMary(text: string) {
    const asked = text.trim();
    if (!asked) return;
    try {
      const result = askMary(asked, pool);
      const codes = Array.isArray(result.codes) ? result.codes.filter((code): code is string => typeof code === 'string') : [];
      setMary({asked, message: typeof result.message === 'string' && result.message.trim() ? result.message : 'A Mary não devolveu uma regra.', codes});
      const known = codes.map(code => pool.find(slot => slot.code === code)).filter((slot): slot is Slot => !!slot);
      const first = known.find(slot => slot.block && slips.some(item => item.code === slot.code && item.block === slot.block));
      if (first) locate(first, false);
      else if (known[0]) locate(known[0], true);
    } catch {
      setMary({asked, message: 'A Mary não conseguiu responder com os dados deste mapa.', codes: []});
    }
  }

  function toggle(code: string) {
    setSelected(current => current.includes(code) ? current.filter(item => item !== code) : [...current, code]);
  }

  function selectVisible() {
    const source = marks.length ? placed.filter(slot => marks.includes(slot.code)) : placed;
    setSelected(current => [...new Set([...current, ...source.map(slot => slot.code)])]);
    setSelecting(true);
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
    {id: 'departures', label: 'Saídas', value: String(counts.departures), hint: 'Saídas da agenda de hoje.'},
    {id: 'maintenance', label: 'Manutenção', value: String(counts.maintenance), hint: 'Manutenção é diferente da etapa de movimento.'},
    {id: 'issues', label: 'Pendências', value: String(counts.issues), hint: 'Alertas registrados. Leitura ausente não vira pendência.'}
  ];

  return <section className={'gm' + (view === 'map' ? ' is-map' : ' is-list')} ref={shellRef} tabIndex={-1} aria-labelledby="gm-title" onKeyDown={onKeyDown}>
    <h2 id="gm-title" className="gm-sr">Mapa da garagem</h2>
    <p className="gm-sr">Os números contam cada vaga uma vez. Embarcação navegando continua na vaga. Ocupação restrita não é vaga livre. Aviso não depende só da cor.</p>
    <GarageToolbar
      blocks={blocks}
      level={active}
      levelLabel={levelLabel}
      onLevel={setLevel}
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
      <span>{selecting ? 'No mapa, o clique marca a vaga.' : 'A seleção permanece até você limpar.'}</span>
      <button type="button" onClick={selectVisible}>{marks.length ? 'Selecionar resultados' : 'Selecionar este nível'}</button>
      <button type="button" className="gm-primary" disabled={!chosen.length} onClick={() => commitOpen(chosen)}>Abrir seleção</button>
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
        <div className={'gm-stage' + (view === 'list' ? ' is-inert' : '')} ref={stageRef} inert={view === 'list'} aria-label={pair ? 'Planta pareada dos blocos A e B' : 'Planta de ' + levelLabel}>
          <GarageScene slots={placed} pair={pair} zoom={zoom} focusCode={focusCode} onOpen={openFromScene} onPreview={showPreview} selected={sceneSelected} highlighted={sceneMarks} heat={heat} resetKey={resetKey} />
        </div>
        {view === 'map' && heat ? <div className="gm-legend">
          <span>Calor de uso</span>
          {HEAT.map((label, index) => <i key={label} className={'gm-heat gm-heat-' + index} title={label} />)}
          <small>Do menor para o maior. Vaga livre fica neutra. O alerta também tem nome.</small>
        </div> : null}
        {view === 'map' && !placed.length ? <div className="gm-floor-empty">
          <strong>Nenhuma vaga neste nível.</strong>
          <p>O piso permanece vazio. Nenhuma posição é inventada.</p>
          {canCreate ? <button type="button" className="gm-primary" onClick={() => setAsk('slip')}>Nova vaga</button> : null}
        </div> : null}
        {view === 'map' ? <GarageZoom zoom={zoom} onStep={delta => setZoom(current => clampZoom(current + delta))} onReset={resetView} fullscreen={fullscreen} onFullscreen={toggleFullscreen} /> : null}
        {view === 'list' ? <div className="gm-list">
          <p className="gm-list-note">{placed.length ? 'A ordem é a da planta. O destaque não esconde vaga.' : 'Nenhuma vaga neste nível.'}</p>
          <ul>
            {placed.map(slot => {
              const hit = marks.includes(slot.code);
              const quiet = narrowing && !hit;
              const on = selected.includes(slot.code);
              return <li key={slot.block + slot.code} className={(quiet ? 'is-quiet ' : '') + (on ? 'is-selected' : '')}>
                {selecting ? <input type="checkbox" checked={on} onChange={() => toggle(slot.code)} aria-label={'Selecionar ' + (slot.name || slot.code)} /> : null}
                <button
                  type="button"
                  id={focusCode === slot.code ? 'gm-focus' : undefined}
                  className={hit ? 'is-hit' : undefined}
                  aria-label={described(slot)}
                  onClick={event => selecting ? toggle(slot.code) : commitOpen([slot], event.currentTarget)}
                  onMouseEnter={event => setPreview({code: slot.code, rect: event.currentTarget.getBoundingClientRect()})}
                  onMouseLeave={() => setPreview(current => current?.code === slot.code ? null : current)}
                  onFocus={event => setPreview({code: slot.code, rect: event.currentTarget.getBoundingClientRect()})}
                  onBlur={() => setPreview(current => current?.code === slot.code ? null : current)}
                >
                  <b>{slot.code}</b>
                  <span>
                    <strong>{slot.name || (isOccupied(slot) ? 'Embarcação sem nome' : 'Vaga livre')}</strong>
                    <span className="gm-meta">{isOccupied(slot) ? <Brand name={slot.manufacturer} /> : 'Sem embarcação'}{slot.model ? ' · ' + slot.model : ''}</span>
                    <span className="gm-chips">
                      <em className="gm-stage">{stageText(slot, stages)}</em>
                      {isOccupied(slot) ? <em>Combustível: {fuelText(slot.fuel_percent)}</em> : null}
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
        <GarageSchedule events={schedule} slips={[...slips, ...unslotted]} onSelect={locateEvent} />
        <section className="gm-card" aria-labelledby="gm-mary">
          <header className="gm-card-head">
            <div>
              <h2 id="gm-mary">Perguntar à Mary</h2>
              <p>Sobre {levelLabel}: paradas, combustível, giros de hoje ou uma medida. A Mary destaca e explica. Ela não grava nada.</p>
            </div>
            <Sparkles size={18} aria-hidden />
          </header>
          <form onSubmit={event => { event.preventDefault(); runMary(maryText); }}>
            <label>
              <span className="gm-sr">Pergunta para a Mary</span>
              <input value={maryText} placeholder="Ex.: quais vagas cabem 8 metros?" onChange={event => setMaryText(event.target.value)} />
            </label>
            <button className="gm-primary" type="submit" disabled={!maryText.trim()}>Perguntar</button>
          </form>
          <div className="gm-prompts">
            {PROMPTS.map(item => <button key={item.label} type="button" onClick={() => { setMaryText(item.text); if (item.ask) runMary(item.text); }}>{item.label}</button>)}
          </div>
          {mary ? <div className="gm-mary" role="status">
            <p>{mary.message}</p>
            <b>{qty(mary.codes.length, 'correspondência', 'correspondências')}</b>
            {query.trim() ? <small>A busca também estreita o destaque no mapa.</small> : null}
            <ul>
              {mary.codes.map(code => {
                const slot = pool.find(item => item.code === code);
                if (!slot) return <li key={code}><span>{code}</span><small>Sem embarcação neste recorte</small></li>;
                return <li key={slot.block + code}><button type="button" onClick={() => locate(slot, !slips.some(item => item.code === slot.code && item.block === slot.block))}><span>{slot.name || slot.code}</span><small>{slot.block ? (blocks.find(block => block.code === slot.block)?.label || slot.block) + ' · ' + slot.code : 'Sem vaga'}</small></button></li>;
              })}
            </ul>
            <button type="button" onClick={() => setMary(null)}>Limpar resposta</button>
          </div> : null}
        </section>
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
              {selecting ? <input type="checkbox" checked={selected.includes(slot.code)} onChange={() => toggle(slot.code)} aria-label={'Selecionar ' + (slot.name || slot.code)} /> : null}
              <button type="button" id={focusCode === slot.code ? 'gm-focus' : undefined} onClick={event => selecting ? toggle(slot.code) : commitOpen([slot], event.currentTarget)}>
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
    {previewSlot ? <SlotPreview slot={previewSlot} rect={preview?.rect} /> : null}
    {drawerSlots ? <GarageDrawer data={data} slots={drawerSlots} onClose={closeDrawer} /> : null}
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
    const loose = unslotted.find(slot => slot.code === code);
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
  const slot = slips.find(item => item.code === code) || unslotted.find(item => item.code === code);
  if (!slot) return;
  locate(slot, group.kind !== 'level');
}
