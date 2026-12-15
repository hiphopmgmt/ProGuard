'use client';

import {useEffect, useId, useMemo, useRef, useState} from 'react';
import {baySummary, clampPan, clampZoom, composeScene, heatStep, panToCenter, stageLabel} from './models.mjs';
import './scene.css';

export type GarageSlot = {
  code: string;
  block: string;
  occupied: boolean;
  name: string | null;
  vessel_type: string | null;
  hull_color: string | null;
  stage: string | null;
  heat: number;
  warning: boolean;
  restricted: boolean;
};

type SceneProps = {
  slots: GarageSlot[];
  pair: boolean;
  zoom: number;
  focusCode: string | null;
  onOpen: (code: string) => void;
  onPreview: (code: string | null, rect?: DOMRect) => void;
  selected: string[];
  highlighted: string[];
  heat: boolean;
  resetKey: number;
};

type SceneBay = {
  code: string;
  block: string;
  kind: string;
  occupied: boolean;
  name: string | null;
  vesselType: string | null;
  stage: string | null;
  warning: boolean;
  restricted: boolean;
  heat: number;
  anchor: 'start' | 'end' | 'middle';
  label: {x: number; y: number};
  center: {x: number; y: number};
  outline: string;
  codePx: number;
};

function liveSlot(slots: GarageSlot[], bay: SceneBay): GarageSlot {
  return slots.find((slot) => slot.code === bay.code && slot.block === bay.block) || {
    code: bay.code,
    block: bay.block,
    occupied: bay.occupied,
    name: bay.name,
    vessel_type: bay.vesselType,
    hull_color: null,
    stage: bay.stage,
    heat: bay.heat,
    warning: bay.warning,
    restricted: bay.restricted,
  };
}

export function GarageScene({slots, pair, zoom, focusCode, onOpen, onPreview, selected, highlighted, heat, resetKey}: SceneProps) {
  const uid = useId().replace(/:/g, '');
  const rootRef = useRef<HTMLElement>(null);
  const viewRef = useRef<HTMLDivElement>(null);
  const [size, setSize] = useState({w: 0, h: 0});
  const [pan, setPan] = useState({x: 0, y: 0});
  const [drag, setDrag] = useState(false);
  const [moving, setMoving] = useState(false);
  const [reduced, setReduced] = useState(false);
  const panRef = useRef(pan);
  const dragRef = useRef<{id: number; x: number; y: number; panX: number; panY: number; moved: boolean} | null>(null);
  const suppressRef = useRef(false);
  const aimed = useRef<string | null>(null);
  const hoverRef = useRef<string | null>(null);
  const focusRef = useRef<string | null>(null);
  const previewRef = useRef(onPreview);
  const openRef = useRef(onOpen);
  previewRef.current = onPreview;
  openRef.current = onOpen;
  panRef.current = pan;
  const scale = clampZoom(zoom);
  const list = Array.isArray(slots) ? slots : [];
  const selectedSet = useMemo(() => new Set(selected || []), [selected]);
  const highlightedSet = useMemo(() => new Set(highlighted || []), [highlighted]);
  const scene = useMemo(
    () => size.w >= 40 && size.h >= 40 ? composeScene(list, pair, size.w, size.h, {heat}) : null,
    [list, pair, heat, size.w, size.h],
  );

  useEffect(() => {
    const media = window.matchMedia('(prefers-reduced-motion: reduce)');
    const apply = () => setReduced(media.matches);
    apply();
    media.addEventListener('change', apply);
    return () => media.removeEventListener('change', apply);
  }, []);

  useEffect(() => {
    const node = rootRef.current;
    if (!node) return;
    const apply = () => setSize({w: Math.round(node.clientWidth), h: Math.round(node.clientHeight)});
    apply();
    const observer = new ResizeObserver(apply);
    observer.observe(node);
    return () => observer.disconnect();
  }, []);

  useEffect(() => {
    const node = viewRef.current;
    if (!node) return;
    const onWheel = (event: WheelEvent) => {
      event.preventDefault();
      const unit = event.deltaMode === 1 ? 16 : event.deltaMode === 2 ? node.clientHeight : 1;
      const dx = (event.shiftKey ? event.deltaY : event.deltaX) * unit;
      const dy = (event.shiftKey ? 0 : event.deltaY) * unit;
      const view = node.getBoundingClientRect();
      setPan((current) => clampPan(current.x - dx, current.y - dy, view.width, view.height, scene?.width || view.width, scene?.height || view.height, scale));
    };
    node.addEventListener('wheel', onWheel, {passive: false});
    return () => node.removeEventListener('wheel', onWheel);
  }, [scene?.width, scene?.height, scale]);

  useEffect(() => {
    setMoving(!reduced);
    setPan({x: 0, y: 0});
  }, [resetKey, reduced]);

  useEffect(() => {
    if (!focusCode) {
      aimed.current = null;
      return;
    }
    if (!scene || !viewRef.current || aimed.current === focusCode) return;
    const bay = scene.bays.find((item: SceneBay) => item.code === focusCode);
    if (!bay) return;
    aimed.current = focusCode;
    const view = viewRef.current.getBoundingClientRect();
    setMoving(!reduced);
    setPan(panToCenter(bay.center.x, bay.center.y, view.width, view.height, scene.width, scene.height, scale));
    const node = rootRef.current?.querySelector<SVGGElement>('[data-code="' + CSS.escape(focusCode) + '"]');
    node?.focus({preventScroll: true});
  }, [focusCode, scene, reduced, scale]);

  function showPreview(code: string | null) {
    if (!code || !rootRef.current) {
      previewRef.current(null);
      return;
    }
    const node = rootRef.current.querySelector<SVGGElement>('[data-code="' + CSS.escape(code) + '"]');
    if (!node) previewRef.current(null);
    else previewRef.current(code, node.getBoundingClientRect());
  }

  function moveFocus(code: string, key: string) {
    if (!scene) return;
    const columns = scene.columns;
    let column = 0;
    let row = 0;
    columns.forEach((codes, index) => {
      const found = codes.indexOf(code);
      if (found >= 0) { column = index; row = found; }
    });
    if (key === 'ArrowDown') row = Math.min(columns[column].length - 1, row + 1);
    if (key === 'ArrowUp') row = Math.max(0, row - 1);
    if (key === 'ArrowRight') {
      column = Math.min(columns.length - 1, column + 1);
      row = Math.min(row, columns[column].length - 1);
    }
    if (key === 'ArrowLeft') {
      column = Math.max(0, column - 1);
      row = Math.min(row, columns[column].length - 1);
    }
    if (key === 'Home') row = 0;
    if (key === 'End') row = columns[column].length - 1;
    const next = columns[column][row];
    rootRef.current?.querySelector<SVGGElement>('[data-code="' + CSS.escape(next) + '"]')?.focus();
  }

  const bounds = () => {
    const view = viewRef.current?.getBoundingClientRect();
    return view && scene ? {viewW: view.width, viewH: view.height, stageW: scene.width, stageH: scene.height} : null;
  };

  return <section ref={rootRef} className={'gs-scene' + (drag ? ' is-dragging' : '')} style={{['--gs-zoom' as string]: String(scale)}} aria-label="Mapa tridimensional da garagem">
    <p className="gs-sr">Mapa esquemático. Arraste para mover o piso. Cada vaga é um botão: Enter abre o detalhe e o foco mostra o resumo.</p>
    <div
      ref={viewRef}
      className="gs-view"
      onPointerDown={(event) => {
        if (event.button !== 0 || !event.isPrimary) return;
        const box = bounds();
        dragRef.current = {id: event.pointerId, x: event.clientX, y: event.clientY, panX: panRef.current.x, panY: panRef.current.y, moved: false};
        if (box) event.currentTarget.setPointerCapture(event.pointerId);
      }}
      onPointerMove={(event) => {
        const current = dragRef.current;
        if (!current || current.id !== event.pointerId) return;
        const dx = event.clientX - current.x;
        const dy = event.clientY - current.y;
        if (!current.moved && Math.hypot(dx, dy) < 8) return;
        current.moved = true;
        suppressRef.current = true;
        setDrag(true);
        setMoving(false);
        const box = bounds();
        if (!box) return;
        setPan(clampPan(current.panX + dx, current.panY + dy, box.viewW, box.viewH, box.stageW, box.stageH, scale));
      }}
      onPointerUp={(event) => {
        if (dragRef.current?.id === event.pointerId) dragRef.current = null;
        setDrag(false);
      }}
      onPointerCancel={() => { dragRef.current = null; setDrag(false); }}
      onClickCapture={(event) => {
        if (!suppressRef.current) return;
        event.preventDefault();
        event.stopPropagation();
        suppressRef.current = false;
      }}
    >
      {scene && <div className={'gs-pan' + (moving && !reduced ? ' is-moving' : '')} style={{transform: `translate(calc(-50% + ${pan.x}px), calc(-50% + ${pan.y}px))`}}>
        <div className="gs-zoom" style={{width: scene.width, height: scene.height, transform: `scale(${scale})`}}>
          <svg className="gs-svg" width={scene.width} height={scene.height} viewBox={`0 0 ${scene.width} ${scene.height}`} role="presentation">
            <defs>
              <linearGradient id={uid + '-floor'} x1="0" y1="0" x2="0" y2="1">
                <stop offset="0" stopColor="#c9d2dc"/>
                <stop offset="1" stopColor="#e4eaf1"/>
              </linearGradient>
              <filter id={uid + '-shadow'} x="-35%" y="-35%" width="170%" height="170%">
                <feGaussianBlur stdDeviation="7"/>
              </filter>
            </defs>
            <g className="gs-draw" pointerEvents="none">
              {scene.ground.map((path, index) => <path key={'g' + index} d={path.d} fill={path.fill === '@floor' ? `url(#${uid}-floor)` : path.fill} fillOpacity={path.opacity}/>)}
              <g filter={`url(#${uid}-shadow)`}>
                {scene.shadows.map((path, index) => <path key={'s' + index} d={path.d} fill={path.fill} fillOpacity={path.opacity}/>)}
              </g>
              {scene.solids.map((path, index) => <path key={'v' + index} d={path.d} fill={path.fill} fillOpacity={path.opacity}/>)}
            </g>
            {scene.bays.map((bay: SceneBay) => {
              const slot = liveSlot(list, bay);
              const chosen = selectedSet.has(bay.code);
              const marked = highlightedSet.has(bay.code);
              const summary = baySummary(slot, {heat, selected: chosen, highlighted: marked});
              return <g
                key={bay.block + ':' + bay.code}
                className={'gs-bay' + (chosen ? ' is-selected' : '') + (marked ? ' is-highlighted' : '')}
                role="button"
                tabIndex={0}
                data-code={bay.code}
                data-kind={bay.kind}
                aria-label={summary}
                onClick={() => openRef.current(bay.code)}
                onKeyDown={(event) => {
                  if (event.key === 'Enter' || event.key === ' ') {
                    event.preventDefault();
                    openRef.current(bay.code);
                  }
                  if (['ArrowUp', 'ArrowDown', 'ArrowLeft', 'ArrowRight', 'Home', 'End'].includes(event.key)) {
                    event.preventDefault();
                    moveFocus(bay.code, event.key);
                  }
                }}
                onPointerEnter={(event) => {
                  hoverRef.current = bay.code;
                  previewRef.current(bay.code, event.currentTarget.getBoundingClientRect());
                }}
                onPointerLeave={() => {
                  if (hoverRef.current === bay.code) hoverRef.current = null;
                  showPreview(focusRef.current);
                }}
                onFocus={(event) => {
                  focusRef.current = bay.code;
                  previewRef.current(bay.code, event.currentTarget.getBoundingClientRect());
                }}
                onBlur={() => {
                  if (focusRef.current === bay.code) focusRef.current = null;
                  showPreview(hoverRef.current);
                }}
              >
                <polygon className="gs-outline" points={bay.outline}/>
                <BayChips bay={bay} slot={slot} heat={heat} zoom={scale}/>
              </g>;
            })}
          </svg>
        </div>
      </div>}
      {scene?.empty && <p className="gs-empty" role="status">Nenhuma vaga neste nível.</p>}
    </div>
  </section>;
}

function BayChips({bay, slot, heat, zoom}: {bay: SceneBay; slot: GarageSlot; heat: boolean; zoom: number}) {
  const stage = stageLabel(slot.stage);
  const rows: {kind: string; text: string}[] = [{kind: 'code', text: slot.code}];
  if (!slot.occupied) rows.push({kind: 'free', text: 'Livre'});
  else {
    if (stage) rows.push({kind: 'stage', text: stage});
    if (slot.warning) rows.push({kind: 'warn', text: 'Alerta'});
    if (slot.restricted) rows.push({kind: 'stop', text: 'Restrita'});
    if (heat) rows.push({kind: 'heat', text: 'Uso ' + heatStep(slot.heat)});
  }
  const codeSize = bay.codePx;
  const chip = 15;
  const gap = 3;
  const widths = rows.map((row) => row.kind === 'code' ? Math.max(18, row.text.length * codeSize * 0.62) : row.text.length * 6.6 + (row.kind === 'warn' || row.kind === 'stop' ? 22 : 12));
  const stackW = Math.max(...widths);
  const stackH = codeSize + 2 + (rows.length - 1) * (chip + gap);
  const unit = 1 / zoom;
  const x = bay.anchor === 'end' ? bay.label.x - stackW * unit : bay.anchor === 'middle' ? bay.label.x - stackW * unit / 2 : bay.label.x;
  const y = bay.label.y - stackH * unit / 2;
  let cursor = 0;
  return <g className="gs-chips" transform={`translate(${x} ${y}) scale(${unit})`} aria-hidden="true">
    {rows.map((row) => {
      const top = cursor;
      cursor += (row.kind === 'code' ? codeSize + 2 : chip + gap);
      const width = widths[rows.indexOf(row)];
      const left = bay.anchor === 'end' ? stackW - width : 0;
      if (row.kind === 'code') {
        return <text key={row.kind} className="gs-code" x={left} y={top + codeSize * 0.82} fontSize={codeSize}>{row.text}</text>;
      }
      const labelX = left + (row.kind === 'warn' || row.kind === 'stop' ? 18 : 6);
      return <g key={row.kind + row.text} transform={`translate(0 ${top})`}>
        <rect className="gs-pill" x={left} y={0} width={width} height={chip} rx={7}/>
        {row.kind === 'warn' && <g transform={`translate(${left + 8} 7.5)`}>
          <circle className="gs-icon" r="5.2"/>
          <text className="gs-icon-text" y="3.1" textAnchor="middle">!</text>
        </g>}
        {row.kind === 'stop' && <g transform={`translate(${left + 8} 7.5)`}>
          <circle className="gs-icon" r="5.2"/>
          <line className="gs-icon" x1="-3.2" y1="3.2" x2="3.2" y2="-3.2"/>
        </g>}
        <text className={row.kind === 'free' ? 'gs-free' : 'gs-pill-text'} x={labelX} y={11}>{row.text}</text>
      </g>;
    })}
  </g>;
}
