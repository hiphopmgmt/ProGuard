'use client';

import {useMemo, useState} from 'react';
import type {Slot} from './data';
import {jetOverride, jetPaint, renderCraft, type JetOverride} from './models.mjs';

const STORAGE = 'pg-jet-paint:';
const FIELDS = [
  ['hull', 'Casco'],
  ['panel', 'Faixa'],
  ['seat', 'Banco'],
  ['hood', 'Capô'],
] as const;
const REFERENCE = {hull: '#3ecfe0', panel: '#f5f7fb', seat: '#49d4e4', hood: '#35c6da'};

export function readJetPaints(): Record<string, JetOverride> {
  const paints: Record<string, JetOverride> = {};
  if (typeof window === 'undefined') return paints;
  try {
    for (let i = 0; i < localStorage.length; i++) {
      const key = localStorage.key(i);
      if (!key?.startsWith(STORAGE)) continue;
      const paint = jetOverride(JSON.parse(localStorage.getItem(key) || 'null'));
      if (paint) paints[key.slice(STORAGE.length)] = paint;
    }
  } catch { /* a blocked store keeps the documented colors */ }
  return paints;
}

// Scope local edits to one primary photo, not to every future photo of this vessel.
export function jetPaintKey(slot:Slot) {
  return slot.jet_paint && slot.photo_revision ? slot.vessel_id+':'+slot.photo_revision : slot.vessel_id!;
}

function choiceFrom(hullColor: string | null, saved: JetOverride | null) {
  const base = jetPaint(hullColor, saved);
  return {hull: base.hull, panel: base.panel, seat: base.seat, hood: base.hood};
}

function changed(hullColor: string | null, photo: JetOverride | null, choice: Record<(typeof FIELDS)[number][0], string>) {
  const base = jetPaint(hullColor, photo);
  const paint: JetOverride = {};
  for (const [key] of FIELDS) {
    if (choice[key].toLowerCase() !== base[key].toLowerCase()) paint[key] = choice[key].toLowerCase();
  }
  return jetOverride(paint);
}

function remember(vesselId: string, paint: JetOverride | null) {
  try {
    if (!paint) localStorage.removeItem(STORAGE + vesselId);
    else localStorage.setItem(STORAGE + vesselId, JSON.stringify(paint));
  } catch { /* the preview still updates for this visit */ }
}

type Props = {
  vesselId: string;
  hullColor: string | null;
  photo: JetOverride | null;
  onChange: (vesselId: string, paint: JetOverride | null) => void;
};

export function JetPaintStudio({vesselId, hullColor, photo, onChange}: Props) {
  const [view, setView] = useState<'side' | 'three'>('side');
  const [choice, setChoice] = useState(() => {
    if (typeof window === 'undefined') return choiceFrom(hullColor, photo);
    let saved: JetOverride | null = null;
    try { saved = jetOverride(JSON.parse(localStorage.getItem(STORAGE + vesselId) || 'null')); } catch { saved = null; }
    return choiceFrom(hullColor, {...photo,...saved});
  });
  const art = useMemo(
    () => renderCraft('jetski', {document: hullColor, paint: choice}, 720, 300, view),
    [hullColor, choice, view],
  );

  function apply(next: typeof choice) {
    const paint = changed(hullColor, photo, next);
    setChoice(next);
    remember(vesselId, paint);
    onChange(vesselId, paint);
  }

  return <section className="gd-jet" aria-label="Cores do jet ski">
    <div className="gd-jet-views">
      <button type="button" aria-pressed={view === 'side'} onClick={() => setView('side')}>Lateral</button>
      <button type="button" aria-pressed={view === 'three'} onClick={() => setView('three')}>Três quartos</button>
    </div>
    <svg viewBox={`0 0 ${art.width} ${art.height}`} role="img" aria-label={view === 'side' ? 'Jet ski visto de lado' : 'Jet ski em três quartos'}>
      <rect width={art.width} height={art.height} fill="#f4f7fb"/>
      {art.paths.map((path, index) => <path key={index} d={path.d} fill={path.fill} fillOpacity={path.opacity} stroke={path.fill} strokeWidth="1" strokeLinejoin="round" strokeOpacity={path.opacity}/>)}
    </svg>
    <div className="gd-jet-colors">
      {FIELDS.map(([key, label]) => <label key={key}>{label}
        <input type="color" value={choice[key]} aria-label={'Cor do ' + label.toLowerCase()} onChange={(event) => apply({...choice, [key]: event.target.value})}/>
      </label>)}
    </div>
    <div className="gd-jet-views">
      {photo&&<button type="button" onClick={()=>apply(choiceFrom(hullColor,photo))}>Restaurar cores da foto</button>}
      <button type="button" onClick={() => apply(REFERENCE)}>Cores da referência</button>
      <button type="button" onClick={() => apply(choiceFrom(hullColor, null))}>Restaurar cor do documento</button>
    </div>
    <p>A cor do título continua na ficha. Estas escolhas ficam só neste navegador.</p>
  </section>;
}
