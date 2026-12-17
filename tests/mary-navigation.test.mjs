import test from 'node:test';
import assert from 'node:assert/strict';
import { maryModules, maryReadAlias, executeMaryErp } from '../apps/web/lib/mary-erp.mjs';
import { askMary } from '../apps/web/lib/garage.mjs';

test('Mary routes every visible module to a read handler without invoking a write', async () => {
  const calls = [];
  const query = new Proxy(
    {},
    {
      get(_, k) {
        if (k === 'data') return [];
        if (k === 'error' || k === 'then') return undefined;
        return () => query;
      },
    },
  );
  const db = {
    from() {
      return query;
    },
    rpc(name) {
      calls.push(name);
      return { data: [], error: null };
    },
  };
  for (const role of ['admin', 'manager', 'operator', 'finance']) {
    const modules = maryModules(role);
    assert.ok(modules.length);
    if (role === 'admin') assert.ok(modules.length >= 35);
    for (const m of modules) {
      if (['resumo operacional', 'resumo alertas', 'kanban náutico'].includes(m.read)) continue;
      const reply = await executeMaryErp(db, role, m.read.replace('início | fim', '2026-12-01 | 2026-12-10'));
      assert.equal(reply?.status, 200, role + ' ' + m.label + ' ' + reply?.reply);
    }
  }
  assert.ok(!calls.some((c) => /create|update|delete/.test(c)));
});
test('Natural requests preserve exact names and explicit commands', () => {
  assert.equal(maryReadAlias('Mary, quais são as tarefas?', 'operator'), 'consultar | tarefas');
  assert.equal(maryReadAlias('Busque a embarcação São João', 'admin'), 'embarcação | São João');
  assert.equal(maryReadAlias('Consultar | tarefas', 'admin'), 'Consultar | tarefas');
  assert.equal(maryReadAlias('Apague as tarefas', 'admin'), 'Apague as tarefas');
  assert.equal(maryReadAlias('Auditoria', 'operator'), 'Auditoria');
  assert.equal(maryReadAlias('Mostre as embarcações', 'manager'), 'kanban náutico');
  assert.equal(maryReadAlias('Mostre os jets', 'admin'), 'jet skis na garagem');
  assert.deepEqual(
    askMary('jet skis na garagem', [
      { vessel_type: 'Jet ski', vessel_id: '1', code: 'A1' },
      { vessel_type: 'Lancha', vessel_id: '2', code: 'C1' },
    ]).codes,
    ['A1'],
  );
});
