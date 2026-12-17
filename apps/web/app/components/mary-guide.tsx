'use client';
import { useState } from 'react';
import { maryCatalog } from './mary-actions';
type Catalog = Awaited<ReturnType<typeof maryCatalog>>;
export function MaryGuide({ prepare }: { prepare: (text: string) => void }) {
  const [catalog, set] = useState<Catalog>(),
    [open, toggle] = useState(false),
    [selected, select] = useState(''),
    [error, fail] = useState(false);
  async function show() {
    toggle(!open);
    if (open || catalog) return;
    fail(false);
    try {
      const c = await maryCatalog();
      set(c);
      select(
        c.modules.find((m) => m.slug === (location.pathname.split('/')[2] || ''))?.read ??
          c.modules[0]?.read ??
          '',
      );
    } catch {
      fail(true);
    }
  }
  const tool = catalog?.tools.find((t) => t.template === selected);
  const isModule = catalog?.modules.some((m) => m.read === selected);
  const parts = selected.split(' | '),
    offset = isModule ? (selected.includes('relatórios') ? 2 : parts.length) : 1;
  return (
    <div className="mary-guide">
      <button type="button" aria-expanded={open} onClick={show}>
        {open ? 'Fechar ações' : 'Consultar módulos ou preparar uma ação'} <span>{open ? '−' : '+'}</span>
      </button>
      {open &&
        (!catalog ? (
          <p>{error ? 'Falha ao carregar. Feche e tente novamente.' : 'Buscando ações…'}</p>
        ) : (
          <form
            key={selected}
            onSubmit={(e) => {
              e.preventDefault();
              const data = new FormData(e.currentTarget);
              const fields = parts.slice(offset).map((label, i) => {
                const value = String(data.get(String(i)) ?? '').trim();
                if (label === 'referência única') return crypto.randomUUID();
                if (
                  value &&
                  value.includes('T') &&
                  (/ISO/.test(label) || tool?.fields[i]?.kind === 'timestamp')
                )
                  return value + ':00-03:00';
                return value || '-';
              });
              prepare([...parts.slice(0, offset), ...fields].join(' | '));
              toggle(false);
            }}
          >
            <select aria-label="Módulo ou ação" value={selected} onChange={(e) => select(e.target.value)}>
              <optgroup label="Consultar módulo">
                {catalog.modules.map((m) => (
                  <option key={m.slug} value={m.read}>
                    {m.label}
                  </option>
                ))}
              </optgroup>
              <optgroup label="Operações e buscas">
                {[...catalog.extra, ...catalog.tools.map((t) => t.template)].sort().map((t) => (
                  <option key={t} value={t}>
                    {t.split(' | ')[0]}
                  </option>
                ))}
              </optgroup>
            </select>
            {parts.slice(offset).map((label, i) => {
              const f = tool?.fields[i];
              if (label === 'referência única') return null;
              const type =
                f?.kind === 'timestamp' || label.includes('ISO')
                  ? 'datetime-local'
                  : f?.kind === 'date' || ['início', 'fim', 'vencimento'].includes(label)
                    ? 'date'
                    : 'text';
              return (
                <label key={i}>
                  {label.replace(' ISO', '')}
                  {type === 'datetime-local' ? ' (Brasília)' : ''}
                  {f?.choices ? (
                    <select name={String(i)} required defaultValue="">
                      <option value="">Escolha</option>
                      {f.choices.map((c) => (
                        <option key={c}>{c}</option>
                      ))}
                    </select>
                  ) : (
                    <input
                      name={String(i)}
                      type={type}
                      required={!f?.optional && !label.includes('ou -')}
                      pattern={label === 'CONFIRMO' ? 'CONFIRMO' : '[^|]+'}
                    />
                  )}
                </label>
              );
            })}
            {(tool?.approval ||
              /^(criar despesa|criar conta a receber|preparar fechamento)/.test(selected)) && (
              <small>Esta ação precisa de autorização.</small>
            )}
            <button type="submit">Revisar no chat</button>
          </form>
        ))}
    </div>
  );
}
