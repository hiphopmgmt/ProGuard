'use client';

import {useEffect, useId, useState, useTransition} from 'react';
import {CheckSquare, Filter, Flame, List, Map as MapIcon, Maximize2, Minimize2, Minus, Plus, RefreshCw, RotateCcw, Search, Ship, X} from 'lucide-react';
import {nauticalAddBlock, nauticalAddSlip} from '../embarcacoes/actions';

export type LevelOption = {code: string; label: string};
export type FilterOption = {id: string; label: string};

export function GarageZoom({zoom, onStep, onReset, fullscreen, onFullscreen}: {zoom: number; onStep: (delta: number) => void; onReset: () => void; fullscreen: boolean; onFullscreen: () => void}) {
  const percent = Math.round(zoom * 100);
  return <div className="gm-zoom" role="group" aria-label="Zoom da planta">
    <button type="button" onClick={() => onStep(-0.1)} disabled={zoom <= 0.6} aria-label="Reduzir zoom"><Minus size={16} aria-hidden /></button>
    <span aria-live="polite">{percent}%</span>
    <button type="button" onClick={() => onStep(0.1)} disabled={zoom >= 2} aria-label="Ampliar zoom"><Plus size={16} aria-hidden /></button>
    <i aria-hidden />
    <button type="button" onClick={onReset} aria-label="Redefinir zoom e posição"><RotateCcw size={16} aria-hidden /></button>
    <button type="button" onClick={onFullscreen} aria-label={fullscreen ? 'Sair da tela cheia' : 'Tela cheia'}>{fullscreen ? <Minimize2 size={16} aria-hidden /> : <Maximize2 size={16} aria-hidden />}</button>
  </div>;
}

export function GarageStats({items, active, onPick}: {items: {id: string; label: string; value: string; hint: string}[]; active: string; onPick: (id: string) => void}) {
  return <div className="gm-stats" role="group" aria-label="Ocupação da garagem">
    {items.map(item => {
      const pressed = item.id === 'total' ? active === '' : item.id === 'percent' ? active === 'occupied' : active === item.id;
      return <button key={item.id} type="button" aria-pressed={pressed} title={item.hint} aria-label={`${item.label}: ${item.value}. ${item.hint}`} onClick={() => onPick(item.id)}>
        <b>{item.value}</b>
        <span>{item.label}</span>
      </button>;
    })}
  </div>;
}

export function GarageToolbar({
  blocks, level, onLevel, query, onQuery, filters, stages, filter, onFilter, view, onView, heat, onHeat, selecting, onSelecting,
  onRefresh, refreshing, fullscreen, onFullscreen, canCreate, ask, preferredBlock, onAskConsumed, onCreated
}: {
  blocks: LevelOption[];
  level: string;
  onLevel: (level: string) => void;
  query: string;
  onQuery: (value: string) => void;
  filters: FilterOption[];
  stages: FilterOption[];
  filter: string;
  onFilter: (id: string) => void;
  view: 'map' | 'list';
  onView: (view: 'map' | 'list') => void;
  heat: boolean;
  onHeat: () => void;
  selecting: boolean;
  onSelecting: () => void;
  onRefresh: () => void;
  refreshing: boolean;
  fullscreen: boolean;
  onFullscreen: () => void;
  canCreate: boolean;
  ask: 'block' | 'slip' | null;
  preferredBlock: string;
  onAskConsumed: () => void;
  onCreated: (block: {code: string; label: string} | null, focus: string | null) => void;
}) {
  const searchId = useId();
  const [panel, setPanel] = useState<'block' | 'slip' | null>(null);
  const [blockName, setBlockName] = useState('');
  const [slipBlock, setSlipBlock] = useState(preferredBlock);
  const [slipCode, setSlipCode] = useState('');
  const [note, setNote] = useState('');
  const [pending, start] = useTransition();
  useEffect(() => {
    if (!ask) return;
    const root = document.getElementById('gm-create');
    if (root instanceof HTMLDetailsElement) root.open = true;
    setPanel(ask);
    if (ask === 'slip') setSlipBlock(blocks.some(item => item.code === preferredBlock) ? preferredBlock : blocks[0]?.code || preferredBlock);
    onAskConsumed();
  }, [ask, blocks, onAskConsumed, preferredBlock]);
  const activeFilter = filters.find(item => item.id === filter)?.label || stages.find(item => item.id === filter)?.label || '';
  const addBlock = () => {
    const name = blockName.trim();
    if (name.length < 1) { setNote('Dê um nome ao bloco.'); return; }
    start(async () => {
      const result = await nauticalAddBlock(name);
      setNote(result.message);
      if (result.ok && result.code) {
        const label = /^[A-Z]$/.test(result.code) ? 'Bloco ' + result.code : name;
        onCreated({code: result.code, label}, result.code);
        setBlockName('');
        setPanel(null);
      }
    });
  };
  const addSlip = () => {
    start(async () => {
      const result = await nauticalAddSlip(slipBlock, slipCode);
      setNote(result.message);
      if (result.ok) {
        onCreated(null, slipBlock);
        setSlipCode('');
        setPanel(null);
      }
    });
  };
  return <div className="gm-toolbar">
    <label className="gm-level">
      <span className="gm-sr">Nível da garagem</span>
      <select aria-label="Nível da garagem" value={level} onChange={event => onLevel(event.target.value)}>
        <option value="A+B">Bloco A + Bloco B</option>
        {blocks.filter(item => item.code !== 'A' && item.code !== 'B').map(item => <option key={item.code} value={item.code}>{item.label}</option>)}
      </select>
    </label>
    <label className="gm-search" htmlFor={searchId}>
      <Search size={16} aria-hidden />
      <span className="gm-sr">Buscar por nome, registro, proprietário, vaga, fabricante, modelo ou tipo</span>
      <input id={searchId} type="search" placeholder="Buscar em todos os níveis" value={query} onChange={event => onQuery(event.target.value)} />
      {query ? <button type="button" className="gm-clear" aria-label="Limpar busca" onClick={() => onQuery('')}><X size={14} aria-hidden /></button> : null}
    </label>
    <details name="garage-menu" className="gm-menu">
      <summary aria-label={activeFilter ? 'Filtros, ' + activeFilter : 'Filtros'}><Filter size={15} aria-hidden /><span>Filtros{activeFilter ? ' · ' + activeFilter : ''}</span></summary>
      <div className="gm-pop" onClick={e=>{if((e.target as Element).closest('button'))e.currentTarget.closest('details')!.open=false;}} role="group"  aria-label="Filtros da planta">
        <button type="button" aria-pressed={filter === ''} onClick={() => onFilter('total')}>Todas as vagas</button>
        {filters.map(item => <button key={item.id} type="button" aria-pressed={filter === item.id} onClick={() => onFilter(item.id)}>{item.label}</button>)}
        <p>Etapas</p>
        {stages.map(item => <button key={item.id} type="button" aria-pressed={filter === item.id} onClick={() => onFilter(item.id)}>{item.label}</button>)}
      </div>
    </details>
    <div className="gm-segment" role="group" aria-label="Modo de visualização">
      <button type="button" aria-pressed={view === 'map'} onClick={() => onView('map')}><MapIcon size={15} aria-hidden /> Mapa</button>
      <button type="button" aria-pressed={view === 'list'} onClick={() => onView('list')}><List size={15} aria-hidden /> Lista</button>
    </div>
    <button type="button" className="gm-tool" aria-pressed={heat} onClick={onHeat}><Flame size={15} aria-hidden /><span>Calor de uso</span></button>
    <button type="button" className="gm-tool" aria-pressed={selecting} onClick={onSelecting}><CheckSquare size={15} aria-hidden /><span>Selecionar</span></button>
    <button type="button" className="gm-tool" onClick={onRefresh} disabled={refreshing}><RefreshCw size={15} aria-hidden /><span>{refreshing ? 'Atualizando' : 'Atualizar'}</span></button>
    <button type="button" className="gm-tool gm-fs-text" onClick={onFullscreen}><Maximize2 size={15} aria-hidden /><span>{fullscreen ? 'Sair da tela cheia' : 'Tela cheia'}</span></button>
    {canCreate ? <details name="garage-menu" className="gm-menu" id="gm-create">
      <summary><Plus size={15} aria-hidden /><span>Novo</span></summary>
      <div className="gm-pop">
        <a href="/erp/embarcacoes?create=1"><Ship size={15} aria-hidden /> Nova embarcação</a>
        <button type="button" onClick={() => setPanel(panel === 'block' ? null : 'block')}>Novo bloco</button>
        <button type="button" onClick={() => { setPanel(panel === 'slip' ? null : 'slip'); setSlipBlock(blocks.some(item => item.code === preferredBlock) ? preferredBlock : blocks[0]?.code || 'A'); }}>Nova vaga</button>
        {panel === 'block' ? <form onSubmit={event => { event.preventDefault(); addBlock(); }}>
          <label>Nome do bloco<input aria-label="Nome do bloco" value={blockName} maxLength={40} placeholder="Ex.: Pátio norte" onChange={event => setBlockName(event.target.value)} /></label>
          <button className="gm-primary" type="submit" disabled={pending || blockName.trim().length < 1}>Criar bloco</button>
        </form> : null}
        {panel === 'slip' ? <form onSubmit={event => { event.preventDefault(); addSlip(); }}>
          {blocks.length ? <label>Nível<select aria-label="Nível da vaga" value={slipBlock} onChange={event => setSlipBlock(event.target.value)}>{blocks.map(item => <option key={item.code} value={item.code}>{item.label}</option>)}</select></label> : <p>Crie um bloco antes da vaga.</p>}
          <label>Código<input aria-label="Código da vaga" value={slipCode} maxLength={17} placeholder={/^[A-Z]$/.test(slipBlock) ? slipBlock + '1' : 'BOX-1'} onChange={event => setSlipCode(event.target.value.toUpperCase().replace(/[^A-Z0-9-]/g, '').slice(0, 17))} /></label>
          <button className="gm-primary" type="submit" disabled={pending || !slipCode || !blocks.length}>Criar vaga</button>
        </form> : null}
        {note ? <p role="status">{note}</p> : null}
      </div>
    </details> : null}
  </div>;
}
