'use client';

import {memo, useEffect, useId, useMemo, useRef, useState} from 'react';
import {baySummary, clampPan, clampZoom, composeScene, panToCenter, type JetStamp, type Scene, type SceneBay} from './models.mjs';
import {jetBitmap, peekJetBitmap} from './jet-bitmap.mjs';
import './scene.css';
import {LaunchImage} from './launch-art';

import {noticeCount, mismatch, type Slot} from './data';
import {ArrowDownToLine, LockKeyhole, Plus, Ship, Warehouse} from 'lucide-react';

export function invalidDrop(source: Slot, target: Slot) {
  if (target.restricted) return 'Vaga restrita.';
  if (target.occupied || target.vessel_id) return 'Vaga já ocupada.';
  return mismatch(target,source);
}

function canDrag(slot: Slot) {
  return slot.occupied && !slot.restricted && !!slot.vessel_id && !!slot.version;
}

type SceneProps = {
  slots: Slot[];
  pair: boolean;
  zoom: number;
  focusCode: string | null;
  onMove?: (source: Slot, target: Slot) => void;
  onDragStart: () => void;
  onOpen: (code: string) => void;
  onPreview: (code: string | null, rect?: DOMRect) => void;
  selected: string[];
  highlighted: string[];
  heat: boolean;
  resetKey: number;
};

export function GarageScene({slots, pair, zoom, focusCode, onMove, onDragStart, onOpen, onPreview, selected, highlighted, heat, resetKey}: SceneProps) {
  const uid = useId().replace(/:/g, '');
  const rootRef = useRef<HTMLElement>(null);
  const viewRef = useRef<HTMLDivElement>(null);
  const [size, setSize] = useState({w: 0, h: 0, phone: false});
  const [pan, setPan] = useState({x: 0, y: 0});
  const [drag, setDrag] = useState(false);
  const [moving, setMoving] = useState(false);
  const [reduced, setReduced] = useState(false);
  const panRef = useRef(pan);
  const dragRef = useRef<{id: number; x: number; y: number; panX: number; panY: number; moved: boolean; source?: Slot} | null>(null);
  const [transfer, setTransfer] = useState<{source: Slot; code?: string; x: number; y: number} | null>(null);
  const suppressRef = useRef(false);
  const aimed = useRef<string | null>(null);
  const hoverRef = useRef<string | null>(null);
  const previewRef = useRef(onPreview);
  const openRef = useRef(onOpen);
  previewRef.current = onPreview;
  openRef.current = onOpen;
  panRef.current = pan;
  const scale = clampZoom(zoom);
  const list = Array.isArray(slots) ? slots : [];
  const byCode = useMemo(() => new Map(list.map(slot => [slot.code, slot])), [list]);
  const selectedSet = useMemo(() => new Set(selected || []), [selected]);
  const highlightedSet = useMemo(() => new Set(highlighted || []), [highlighted]);
  const scene = useMemo(
    () => size.w >= 40 && size.h >= 40 ? composeScene(list, pair, size.w, size.h, {heat, phone: size.phone}) : null,
    [list, pair, heat, size.w, size.h, size.phone],
  );
  const stampPaints = useMemo(() => {
    const seen = new Map();
    for (const stamp of scene?.stamps ?? []) if (!seen.has(stamp.key)) seen.set(stamp.key, stamp.paint);
    return [...seen.entries()];
  }, [scene]);
  const [bitmapsReady, setBitmapsReady] = useState(0);
  useEffect(() => {
    let stop = false;
    let index = 0;
    const draw = () => {
      if (stop) return;
      const started = performance.now();
      let made = 0;
      while (index < stampPaints.length && performance.now() - started < 12) {
        jetBitmap(stampPaints[index][1]);
        index += 1;
        made += 1;
      }
      if (made) setBitmapsReady(previous => previous + made);
      if (index < stampPaints.length) requestAnimationFrame(draw);
    };
    draw();
    return () => { stop = true; };
  }, [stampPaints]);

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
    const phone = window.matchMedia('(max-width: 560px), (max-height: 560px) and (max-width: 1024px) and (pointer: coarse)');
    const apply = () => setSize({phone: phone.matches, w: Math.round(node.clientWidth), h: Math.round(node.clientHeight)});
    apply();
    const observer = new ResizeObserver(apply);
    observer.observe(node);
    phone.addEventListener('change', apply);
    return () => {
      phone.removeEventListener('change', apply);
      observer.disconnect();
    };
  }, []);

  useEffect(() => {
    setMoving(!reduced);
    setPan({x: 0, y: 0});
    previewRef.current(null);
  }, [resetKey, reduced, slots[0]?.block]);

  useEffect(()=>{
    if(scene)setPan(old=>clampPan(old.x,old.y,size.w,size.h,scene.width,scene.height,scale));
  },[scene,scale,size]);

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

  // Pointer capture keeps the gesture alive, so event.target is not the drop target.
  function bayAt(x: number, y: number) {
    const bay = document.elementFromPoint(x, y)?.closest<SVGGElement>('.gs-bay');
    return bay && viewRef.current?.contains(bay) ? bay.dataset.code : undefined;
  }
  function stopGesture() {
    dragRef.current = null;
    setDrag(false);
    setTransfer(null);
  }
  useEffect(() => {
    const escape = (e: KeyboardEvent) => { if (e.key === 'Escape') stopGesture(); };
    window.addEventListener('blur', stopGesture);
    window.addEventListener('keydown', escape);
    return () => {
      window.removeEventListener('blur', stopGesture);
      window.removeEventListener('keydown', escape);
    };
  }, []);
  useEffect(() => { stopGesture(); }, [resetKey, slots[0]?.block, scale, size]);

  // Scroll a zoomed floor under a held pointer near the edge, including on touch.
  useEffect(() => {
    const view = viewRef.current;
    if (!transfer || !view || !scene) return;
    const box = view.getBoundingClientRect();
    if (transfer.x < box.left || transfer.x > box.right || transfer.y < box.top || transfer.y > box.bottom) return;
    const edge = (v: number, limit: number) => v < 32 ? 6 : v > limit - 32 ? -6 : 0;
    const dx = edge(transfer.x - box.left, box.width);
    const dy = edge(transfer.y - box.top, box.height);
    if (!dx && !dy) return;
    let frame = 0;
    function tick() {
      if (!dragRef.current?.source || !scene || !transfer) return;
      const current = panRef.current;
      const next = clampPan(current.x + dx, current.y + dy, box.width, box.height, scene.width, scene.height, scale);
      const code = bayAt(transfer.x, transfer.y);
      if (code !== transfer.code) setTransfer({...transfer, code});
      if (current.x === next.x && current.y === next.y) return;
      setPan(next);
      frame = requestAnimationFrame(tick);
    }
    frame = requestAnimationFrame(tick);
    return () => cancelAnimationFrame(frame);
  }, [transfer, scene, scale]);

  const destination = transfer?.code && transfer.code !== transfer.source.code ? byCode.get(transfer.code) : undefined;
  const reason = transfer && destination ? invalidDrop(transfer.source, destination) : null;
  const rect = transfer && viewRef.current?.getBoundingClientRect();
  return <section ref={rootRef} className={'gs-scene' + (drag ? ' is-dragging' : '')} style={{['--gs-zoom' as string]: String(scale)}} aria-label="Mapa tridimensional da garagem">
    <p className="gs-sr">Mapa esquemático. Arraste uma embarcação até uma vaga livre. Arraste o piso para mover a planta. Cada vaga é um botão: Enter abre o detalhe e o foco mostra o resumo.</p>
    <div
      ref={viewRef}
      className="gs-view"
      onPointerDown={(event) => {
        if (!event.isPrimary) { stopGesture(); return; }
        if (event.button !== 0) return;
        const bay = (event.target as Element).closest<SVGGElement>('.gs-bay');
        const source = onMove && list.find(s => s.code === bay?.dataset.code && canDrag(s));
        // Capture on the bay first to preserve the click target for a tap.
        (bay ?? event.currentTarget).setPointerCapture(event.pointerId);
        suppressRef.current = false;
        dragRef.current = {id: event.pointerId, x: event.clientX, y: event.clientY, panX: panRef.current.x, panY: panRef.current.y, moved: false, source};
      }}
      onPointerMove={(event) => {
        const current = dragRef.current;
        if (!current || current.id !== event.pointerId) return;
        const dx = event.clientX - current.x;
        const dy = event.clientY - current.y;
        if (!current.moved && Math.hypot(dx, dy) < 8) return;
        if (!current.moved) {
          event.currentTarget.setPointerCapture(event.pointerId);
          hoverRef.current = null;
          onDragStart();
        }
        current.moved = true;
        suppressRef.current = true;
        setDrag(true);
        setMoving(false);
        if (current.source) {
          const {clientX: x, clientY: y} = event;
          setTransfer({source: current.source, code: bayAt(x,y), x, y});
          return;
        }
        const box = bounds();
        if (!box) return;
        setPan(clampPan(current.panX + dx, current.panY + dy, box.viewW, box.viewH, box.stageW, box.stageH, scale));
      }}
      onPointerUp={(event) => {
        const current = dragRef.current;
        if (!current || current.id !== event.pointerId) return;
        stopGesture();
        if (!current.moved || !current.source || !onMove) return;
        const code = bayAt(event.clientX,event.clientY);
        const target = code && byCode.get(code);
        if (target && target.code !== current.source.code) onMove(current.source,target);
      }}
      onPointerCancel={stopGesture}
      onLostPointerCapture={event => {
        if (event.target === event.currentTarget && dragRef.current?.id === event.pointerId) stopGesture();
      }}
      onContextMenu={event => {
        if (dragRef.current?.source) { event.preventDefault(); event.stopPropagation(); }
      }}
      onClickCapture={(event) => {
        if (!suppressRef.current || event.detail === 0) return;
        event.preventDefault();
        event.stopPropagation();
        suppressRef.current = false;
      }}
    >
      {transfer && rect && <div className="gs-transfer" aria-hidden="true" data-invalid={!!reason}
        style={{left: Math.max(100, Math.min(rect.width-100,transfer.x-rect.left)), top: Math.max(8,transfer.y-rect.top-76)}}>
        <strong>{transfer.source.name || transfer.source.code}</strong>
        <span>{reason || (destination ? transfer.source.code+' → '+destination.code : 'Solte em uma vaga livre')}</span>
      </div>}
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
            <Geometry scene={scene} uid={uid} bitmapsReady={bitmapsReady}/>
            {scene.bays.map((bay: SceneBay) => {
              const slot = byCode.get(bay.code)!;
              const chosen = selectedSet.has(bay.code);
              const marked = highlightedSet.has(bay.code);
              const summary = baySummary(slot, {heat, selected: chosen, highlighted: marked});
              return <g
                key={bay.block + ':' + bay.code}
                data-draggable={onMove && canDrag(slot) ? 'true' : undefined}
                data-drop={destination?.code === bay.code ? (reason ? 'invalid' : 'valid') : undefined}
                className={'gs-bay' + (chosen ? ' is-selected' : '') + (marked ? ' is-highlighted' : '')}
                role="button"
                tabIndex={0}
                data-code={bay.code}
                data-kind={bay.kind}
                aria-label={summary}
                onClick={event => {event.currentTarget.focus({preventScroll:true});openRef.current(bay.code);}}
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
                  if (event.pointerType==='touch' || dragRef.current?.moved)return;
                  hoverRef.current = bay.code;
                  previewRef.current(bay.code, event.currentTarget.getBoundingClientRect());
                }}
                onPointerLeave={() => {
                  if (hoverRef.current === bay.code) hoverRef.current = null;
                  showPreview(null);
                }}
                onFocus={(event) => {
                  if(document.querySelector('dialog.gd[open]'))return;
                  const bounds=event.currentTarget.getBoundingClientRect();
                  const view=viewRef.current!.getBoundingClientRect();
                  if(event.currentTarget.matches(':focus-visible') && (bounds.right<view.left || bounds.left>view.right ||
                    bounds.bottom<view.top || bounds.top>view.bottom)){
                    setMoving(!reduced);
                    setPan(panToCenter(bay.center.x,bay.center.y,size.w,size.h,scene.width,scene.height,scale));
                  }
                  previewRef.current(bay.code, event.currentTarget.getBoundingClientRect());
                }}
                onBlur={() => {
                  showPreview(hoverRef.current);
                }}
              >
                <polygon className="gs-outline" points={bay.outline}/>
                <BayChips bay={bay} slot={slot} heat={heat} zoom={scale} compact={size.phone || size.w <= 560}/>
              </g>;
            })}
          </svg>
        </div>
      </div>}
    </div>
  </section>;
}

// Camera transforms and hover highlights should not reconcile thousands of mesh faces.
const Geometry=memo(function Geometry({scene,uid,bitmapsReady}:{scene:Scene;uid:string;bitmapsReady:number}){
  return <g className="gs-draw" pointerEvents="none">
              {scene.ground.map((path, index) => <path key={'g' + index} d={path.d} fill={path.fill === '@floor' ? `url(#${uid}-floor)` : path.fill} fillOpacity={path.opacity}/>)}
              <g filter={`url(#${uid}-shadow)`}>
                {scene.shadows.map((path, index) => <path key={'s' + index} d={path.d} fill={path.fill} fillOpacity={path.opacity}/>)}
              </g>
              {scene.solids.map((path, index) => <path key={'v' + index} d={path.d} fill={path.fill} fillOpacity={path.opacity} stroke={path.fill} strokeWidth=".62" strokeLinejoin="round" strokeOpacity={path.opacity}/>)}
              {scene.launches.map((stamp,index)=><LaunchImage key={index} stamp={stamp}/>)}
              {(scene.stamps ?? []).map((stamp: JetStamp, index) => <JetStampImage key={stamp.key + ':' + index} stamp={stamp} ready={bitmapsReady}/>)}
            </g>;
});

function JetStampImage({stamp, ready}:{stamp:JetStamp;ready:number}){
  const href = ready >= 0 ? peekJetBitmap(stamp.key) : '';
  const flip = stamp.facing < 0;
  return <g opacity={stamp.opacity ?? 1} transform={flip ? `translate(${stamp.x + stamp.w} ${stamp.y}) scale(-1 1)` : `translate(${stamp.x} ${stamp.y})`}>
    {href
      ? <image href={href} xlinkHref={href} width={stamp.w} height={stamp.h} preserveAspectRatio="xMidYMid meet"/>
      : <rect width={stamp.w} height={stamp.h * 0.42} y={stamp.h * 0.4} rx={Math.min(8, stamp.h * 0.12)} fill={stamp.hull}/>}
  </g>;
}

function firstName(value:string|null){
  const name=(value||'').trim().split(/\s+/)[0]||'';
  return name.length>12?name.slice(0,11)+'…':name;
}
function BayChips({bay,slot,zoom,compact}:{bay:SceneBay;slot:Slot;zoom:number;heat:boolean;compact:boolean}){
  const known=slot.occupied && !slot.restricted;
  const navigating=known && slot.stage==='navigating';
  const requested=known && slot.stage==='requested';
  const Icon=slot.restricted?LockKeyhole:!slot.occupied?Plus:navigating?Ship:requested?ArrowDownToLine:Warehouse;
  const color=slot.restricted?'#566381':!slot.occupied?'#087661':navigating?'#0069a7':requested?'#9a6700':'#1d4ed8';
  const dense=compact && bay.labelRoom!==null && bay.labelRoom*zoom<58;
  const name=known&&!dense&&(!compact||zoom>=1.5)?firstName(slot.owner_name):'';
  const notices=known?noticeCount(slot):0;
  const codeW=slot.code.length*6.6;
  const nameW=name?name.length*5.5+6:0;
  const badgeW=!dense&&notices>0?Math.max(14,String(Math.min(notices,99)).length*7+8):0;
  const width=(dense?6:22)+codeW+nameW+badgeW+6;
  const unit=Math.min((compact ? .76 : 1)/Math.max(1,zoom),bay.rowHeight/20,(bay.labelRoom??Infinity)/width);
  const nameX=22+codeW;
  return <g className="gs-chips" transform={`translate(${bay.label.x} ${bay.label.y}) scale(${unit}) translate(${bay.anchor==='end'?-width:0} -9)`} aria-hidden>
    <rect width={width} height={18} rx={6} fill={dense&&notices?"#ffebc4":"white"} opacity=".96"/>
    {!dense&&<Icon x={4} y={3} width={12} height={12} stroke={color} strokeWidth={2.2}/>}
    <text x={dense?6:19} y={12.7} fill="#122c4e" fontSize={11} fontWeight={700}>{slot.code}</text>
    {name&&<text x={nameX} y={12.6} fill="#3d5270" fontSize={10} fontWeight={650}>{name}</text>}
    {!dense&&notices>0&&<>
      <rect x={width-badgeW-3} y={2} width={badgeW} height={14} rx={7} fill="#155eef"/>
      <text x={width-badgeW/2-3} y={12.3} textAnchor="middle" fill="white" fontSize={9} fontWeight={700}>{notices>99?'99+':notices}</text>
    </>}
  </g>;
}
