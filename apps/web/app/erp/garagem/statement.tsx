'use client';
import { useState, useEffect } from 'react';
import { vesselStatement, type Statement } from './actions';
const brl = (n: number) => (n / 100).toLocaleString('pt-BR', { style: 'currency', currency: 'BRL' });
const date = (s: string) => s.split('-').reverse().join('/');
export function VesselStatement({ id, pending }: { id: string; pending: number }) {
  const [data, set] = useState<Statement | null | 'error'>();
  const [filter, choose] = useState('Todos');
  const [revision, retry] = useState(0);
  useEffect(() => {
    let active = true;
    set(undefined);
    vesselStatement(id)
      .then((r) => {
        if (active) set(r);
      })
      .catch(() => {
        if (active) set('error');
      });
    return () => {
      active = false;
    };
  }, [id, pending, revision]);
  if (data === undefined) return <p role="status">Consultando contas vinculadas…</p>;
  if (data === null) return <p>Seu perfil não tem acesso aos valores desta embarcação.</p>;
  if (data === 'error')
    return (
      <p role="alert">
        Extrato indisponível.{' '}
        <button type="button" onClick={() => retry((n) => n + 1)}>
          Tentar novamente
        </button>
      </p>
    );
  const rows = data.entries.map((e) => {
    const paid = e.payments.reduce((a, p) => a + p.amount, 0),
      balance = Math.max(0, e.amount - paid);
    return {
      ...e,
      paid,
      balance,
      status: !balance ? 'Quitado' : e.due && e.due < data.today ? 'Vencido' : 'Em aberto',
    };
  });
  const sum = (direction: string, key: 'balance' | 'paid') =>
    brl(rows.reduce((a, r) => a + (r.direction === direction ? r[key] : 0), 0));
  const visible = rows.filter((r) => filter === 'Todos' || filter === r.status);
  return (
    <section className="v-statement">
      <h3>Extrato da embarcação</h3>
      <small>Contas vinculadas visíveis para você · {date(data.today)}</small>
      <div>
        {[
          ['A receber', sum('receivable', 'balance')],
          ['Recebido', sum('receivable', 'paid')],
          ['A pagar', sum('payable', 'balance')],
          ['Pago', sum('payable', 'paid')],
        ].map(([label, value]) => (
          <article key={label}>
            <small>{label}</small>
            <strong>{value}</strong>
          </article>
        ))}
      </div>
      <select aria-label="Situação das contas" value={filter} onChange={(e) => choose(e.target.value)}>
        {['Todos', 'Em aberto', 'Vencido', 'Quitado'].map((k) => (
          <option key={k}>{k}</option>
        ))}
      </select>
      {!visible.length && <p>Nenhuma conta encontrada nesta seleção.</p>}
      {visible.map((r) => (
        <details key={r.id}>
          <summary>
            <strong>{r.description}</strong>
            <span data-state={r.status}>
              {r.status} · {brl(r.balance)}
            </span>
            <small>
              {r.direction === 'receivable' ? 'Receita' : 'Despesa'} ·{' '}
              {r.due ? 'Vencimento ' + date(r.due) : 'Sem vencimento'}
            </small>
          </summary>
          <p>
            Total {brl(r.amount)} · Liquidado {brl(r.paid)}
          </p>
          {r.payments.map((p, i) => (
            <p key={i}>
              {date(p.date)} · {brl(p.amount)}
            </p>
          ))}
        </details>
      ))}
      <a href="/erp/financeiro">Abrir Financeiro →</a>
    </section>
  );
}
