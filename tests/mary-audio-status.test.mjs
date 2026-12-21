import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {spawnSync} from 'node:child_process';

const sql = readFileSync(new URL('../supabase/migrations/20261221034500_mary_audio_status_reply.sql', import.meta.url), 'utf8');
const psql = (database, args) => spawnSync('sudo', ['-u', 'postgres', 'psql', '-d', database, '-v', 'ON_ERROR_STOP=1', ...args], {encoding: 'utf8'});
const postgresReady = psql('postgres', ['-c', 'select 1']).status === 0;

test('audio status migration qualifies the cycle stage and answers marina hours', () => {
  assert.equal(sql.includes('cycle.stage<>\'returned\''), true);
  assert.equal(sql.includes('horario|horarios|funcionamento'), true);
  assert.equal(sql.includes('mary_customer_status(t.id, selected_vessel)'), true);
});

test('a status reply can read the open cycle stage', {skip: !postgresReady}, () => {
  const result = psql('postgres', ['-At', '-c', `
    create temp table stage_bug_cycles(vessel_id int, stage text);
    insert into stage_bug_cycles values (1, 'navigating');
    create function pg_temp.good_status() returns text language plpgsql as $$
    declare stage text; c stage_bug_cycles%rowtype;
    begin
      select * into c from stage_bug_cycles cycle where cycle.vessel_id=1 and cycle.stage<>'returned';
      stage:=c.stage;
      return stage;
    end $$;
    select pg_temp.good_status();
  `]);
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.stdout.trim().split('\n').at(-1), 'navigating');
});
