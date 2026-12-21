import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {spawnSync} from 'node:child_process';

const sql = readFileSync(new URL('../supabase/migrations/20261221153000_mary_descent_followup.sql', import.meta.url), 'utf8');
const psql = (database, args) => spawnSync('sudo', ['-u', 'postgres', 'psql', '-d', database, '-v', 'ON_ERROR_STOP=1', ...args], {encoding: 'utf8'});
const postgresReady = psql('postgres', ['-c', 'select 1']).status === 0;

test('a descent time answer stays on the launch and does not become a restaurant question', () => {
  assert.equal(sql.includes("prev.topic='launch'"), true);
  assert.equal(sql.includes("if topic='owner_support' then"), true);
  assert.equal(sql.includes('Sobre a reserva no restaurante'), true);
});

test('spoken descent times such as duas horas resolve to the afternoon hour', {skip: !postgresReady}, () => {
  const schema = psql('postgres', ['-c', 'create schema if not exists proguard_private;']);
  assert.equal(schema.status, 0, schema.stderr);
  const start = sql.indexOf('create or replace function proguard_private.mary_launch_minutes');
  const end = sql.indexOf('CREATE OR REPLACE FUNCTION proguard_private.mary_contextual_turn');
  const installed = psql('postgres', ['-c', sql.slice(start, end)]);
  assert.equal(installed.status, 0, installed.stderr);
  const result = psql('postgres', ['-At', '-c', `
    select proguard_private.mary_launch_minutes('para hoje, as duas horas', true) = 840
      and proguard_private.mary_launch_minutes('hoje duas da tarde', true) = 840
      and proguard_private.mary_launch_minutes('14:30', true) = 870
      and proguard_private.mary_launch_minutes('2 da manha', true) = 120
      and proguard_private.mary_launch_minutes('para hoje', true) is null;
  `]);
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.stdout.trim(), 't');
});
