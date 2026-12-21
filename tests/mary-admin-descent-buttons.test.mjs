import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';

const sql = readFileSync(new URL('../supabase/migrations/20261221194000_mary_admin_descent_buttons.sql', import.meta.url), 'utf8');

test('a customer descent notifies the admin with vessel details and the two action buttons', () => {
  assert.equal(sql.includes('mary_notify_admin_descent'), true);
  assert.equal(sql.includes('Preparação Iniciada'), true);
  assert.equal(sql.includes('Descida Concluída'), true);
  assert.equal(sql.includes('Inscrição:'), true);
  assert.equal(sql.includes("stage='preparing'"), true);
  assert.equal(sql.includes("stage='ready'"), true);
  assert.equal(sql.includes("kind='interactive'"), true);
});
