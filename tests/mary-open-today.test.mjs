import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {spawnSync} from 'node:child_process';

const sql = readFileSync(new URL('../supabase/migrations/20261221144500_mary_open_today.sql', import.meta.url), 'utf8');
const psql = (database, args) => spawnSync('sudo', ['-u', 'postgres', 'psql', '-d', database, '-v', 'ON_ERROR_STOP=1', ...args], {encoding: 'utf8'});
const postgresReady = psql('postgres', ['-c', 'select 1']).status === 0;

test('open-today questions answer yes or no and the closing time', () => {
  assert.equal(sql.includes('mary_open_today_question'), true);
  assert.equal(sql.includes('Sim. Ficamos abertos até as '), true);
  assert.equal(sql.includes('Não. Hoje a marina fica fechada.'), true);
  assert.equal(sql.includes('O horário regular da marina é terça a sexta'), true);
});

test('open-today matching ignores balance questions and full schedule questions', {skip: !postgresReady}, () => {
  const schema = psql('postgres', ['-c', 'create schema if not exists proguard_private;']);
  assert.equal(schema.status, 0, schema.stderr);
  const start = sql.indexOf('create or replace function proguard_private.mary_open_today_question');
  const end = sql.indexOf('CREATE OR REPLACE FUNCTION proguard_private.mary_contextual_turn');
  const helpers = psql('postgres', ['-c', sql.slice(start, end)]);
  assert.equal(helpers.status, 0, helpers.stderr);
  const result = psql('postgres', ['-At', '-c', `
    select proguard_private.mary_open_today_question('esta aberto hoje?')
      and proguard_private.mary_open_today_question('a marina funciona hoje?')
      and not proguard_private.mary_open_today_question('qual o horario de funcionamento hoje?')
      and not proguard_private.mary_open_today_question('tenho contas em aberto?')
      and proguard_private.mary_open_today_reply(timestamp '2026-12-22 10:00') = 'Sim. Ficamos abertos até as 17h.'
      and proguard_private.mary_open_today_reply(timestamp '2026-12-21 11:00') = 'Não. Hoje a marina fica fechada.'
      and proguard_private.mary_open_today_reply(timestamp '2026-12-26 18:30') = 'Sim. Ficamos abertos até as 19h.';
  `]);
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.stdout.trim(), 't');
});
