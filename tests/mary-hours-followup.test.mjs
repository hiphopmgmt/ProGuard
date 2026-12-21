import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {spawnSync} from 'node:child_process';

const sql = readFileSync(new URL('../supabase/migrations/20261221174000_mary_hours_followup.sql', import.meta.url), 'utf8');
const psql = (database, args) => spawnSync('sudo', ['-u', 'postgres', 'psql', '-d', database, '-v', 'ON_ERROR_STOP=1', ...args], {encoding: 'utf8'});
const postgresReady = psql('postgres', ['-c', 'select 1']).status === 0;

test('a tomorrow follow-up stays on the hours answer', () => {
  assert.equal(sql.includes("prev.topic='hours' and proguard_private.mary_hours_followup(s)"), true);
  assert.equal(sql.includes('Sim. Amanhã ficamos abertos até as'), false);
  assert.equal(sql.includes('mary_open_day_reply'), true);
});

test('tomorrow after a closed Monday answers with the next open day', {skip: !postgresReady}, () => {
  const schema = psql('postgres', ['-c', 'create schema if not exists proguard_private;']);
  assert.equal(schema.status, 0, schema.stderr);
  const today = psql('postgres', ['-c', `
    create or replace function proguard_private.mary_open_today_reply(p_local_now timestamp) returns text
    language plpgsql immutable set search_path='' as $$
    declare h int; close_h int;
    begin
     h:=extract(isodow from p_local_now);
     close_h:=case h when 6 then 19 when 7 then 18 else 17 end;
     if h=1 then return 'Não. Hoje a marina fica fechada.'; end if;
     if p_local_now::time < time '09:00' then return 'Ainda não. Hoje ficamos abertos até as '||close_h||'h.'; end if;
     if p_local_now::time < make_time(close_h,0,0) then return 'Sim. Ficamos abertos até as '||close_h||'h.'; end if;
     return 'Não. Hoje ficamos abertos até as '||close_h||'h.';
    end;
    $$;
  `]);
  assert.equal(today.status, 0, today.stderr);
  const start = sql.indexOf('create or replace function proguard_private.mary_hours_followup');
  const end = sql.indexOf('CREATE OR REPLACE FUNCTION proguard_private.mary_contextual_turn');
  const helpers = psql('postgres', ['-c', sql.slice(start, end)]);
  assert.equal(helpers.status, 0, helpers.stderr);
  const result = psql('postgres', ['-At', '-c', `
    select proguard_private.mary_hours_followup('e amanha')
      and not proguard_private.mary_hours_followup('quero descida')
      and proguard_private.mary_hours_followup_day('e amanha', date '2026-12-21') = date '2026-12-22'
      and proguard_private.mary_open_day_reply(timestamp '2026-12-21 14:33', date '2026-12-22') = 'Sim. Amanhã ficamos abertos até as 17h.'
      and proguard_private.mary_open_day_question('esta aberto amanha');
  `]);
  assert.equal(result.status, 0, result.stderr);
  assert.equal(result.stdout.trim(), 't');
});
