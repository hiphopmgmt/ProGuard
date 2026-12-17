'use client';
import { useEffect, useRef, useState } from 'react';
import './typography.css';
const fonts = [
  'Geist',
  'Inter',
  'Manrope',
  'DM Sans',
  'Plus Jakarta Sans',
  'Outfit',
  'Urbanist',
  'Mulish',
  'Rubik',
  'Nunito Sans',
  'Montserrat',
  'Raleway',
  'Work Sans',
  'Public Sans',
  'Figtree',
  'Space Grotesk',
  'Sora',
  'Onest',
  'Libre Franklin',
  'Source Sans 3',
];
const key = 'pg:font-preview';
export function FontSwitch() {
  const [choice, set] = useState('Geist'),
    [sidebar, scope] = useState(true);
  const ref = useRef<HTMLDetailsElement>(null);
  function apply(name: string, nav: boolean) {
    set(name);
    scope(nav);
    document.documentElement.dataset.pgType = nav ? 'nav' : 'all';
    document.documentElement.style.setProperty(
      '--pg-preview-face',
      name === 'Geist' ? 'var(--font-geist-sans)' : JSON.stringify(name),
    );
    try {
      localStorage.setItem(key, JSON.stringify({ name, nav }));
    } catch {}
  }
  useEffect(() => {
    try {
      const saved = JSON.parse(localStorage.getItem(key) || 'null');
      if (fonts.includes(saved?.name)) apply(saved.name, saved.nav !== false);
    } catch {}
    const dismiss = (e: Event) => {
      if (ref.current && !ref.current.contains(e.target as Node)) ref.current.open = false;
    };
    const escape = (e: KeyboardEvent) => {
      if (e.key === 'Escape' && ref.current) ref.current.open = false;
    };
    document.addEventListener('pointerdown', dismiss);
    document.addEventListener('keydown', escape);
    return () => {
      document.removeEventListener('pointerdown', dismiss);
      document.removeEventListener('keydown', escape);
      delete document.documentElement.dataset.pgType;
    };
  }, []);
  return (
    <details ref={ref} className="pg-type">
      <summary aria-label="Testar fontes" title="Testar fontes">
        Aa
      </summary>
      <section>
        <strong>Tipografia</strong>
        <label>
          <input type="checkbox" checked={sidebar} onChange={(e) => apply(choice, e.target.checked)} /> Só no
          menu lateral
        </label>
        <div>
          {fonts.map((name) => (
            <button
              type="button"
              key={name}
              aria-pressed={choice === name}
              onClick={() => apply(name, sidebar)}
              style={{ fontFamily: name === 'Geist' ? 'var(--font-geist-sans)' : name }}
            >
              {name}
              <span>{choice === name ? '✓' : 'Ag'}</span>
            </button>
          ))}
        </div>
      </section>
    </details>
  );
}
