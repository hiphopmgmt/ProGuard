import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {spawnSync} from 'node:child_process';

const sql = readFileSync(new URL('../supabase/migrations/20261221041000_mary_inbound_delay.sql', import.meta.url), 'utf8');
const worker = readFileSync(new URL('../apps/api/src/runtime-worker.mjs', import.meta.url), 'utf8');
const psql = (database, args) => spawnSync('sudo', ['-u', 'postgres', 'psql', '-d', database, '-v', 'ON_ERROR_STOP=1', ...args], {encoding: 'utf8'});
const postgresReady = psql('postgres', ['-c', 'select 1']).status === 0;

test('inbound delay migration isolates a failed message and lets an owner balance question through', () => {
  assert.equal(sql.includes('processing_error'), true);
  assert.equal(sql.includes('mary_money_question'), true);
  assert.equal(sql.includes('exception when others'), true);
  assert.equal(/\bcontinue\b/.test(sql), false);
});

test('worker retries on the normal interval after a failed cycle', () => {
  assert.equal(worker.includes('plan.intervalMs*Math.max(1,failures)'), false);
  assert.equal(worker.includes('delay(plan.intervalMs'), true);
});

test('the delay migration compiles', {skip: !postgresReady}, () => {
  const dropped = psql('postgres', ['-c', 'drop database if exists mary_delay_test;']);
  assert.equal(dropped.status, 0, dropped.stderr);
  const created = psql('postgres', ['-c', 'create database mary_delay_test;']);
  assert.equal(created.status, 0, created.stderr);
  const schema = psql('mary_delay_test', ['-c', 'create schema proguard_private; create table proguard_private.channel_inbox(); create table proguard_private.mary_threads();']);
  assert.equal(schema.status, 0, schema.stderr);
  const compiled = psql('mary_delay_test', ['-f', new URL('../supabase/migrations/20261221041000_mary_inbound_delay.sql', import.meta.url).pathname]);
  assert.equal(compiled.status, 0, compiled.stderr);
});
