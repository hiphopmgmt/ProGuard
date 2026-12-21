import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {spawnSync} from 'node:child_process';
const nautical = readFileSync(new URL('../apps/web/lib/mary-nautica.ts', import.meta.url), 'utf8');

const sql = readFileSync(new URL('../supabase/migrations/20261220230000_mary_intelligence.sql', import.meta.url), 'utf8');
const psql = (database, args) => spawnSync('sudo', ['-u', 'postgres', 'psql', '-d', database, '-v', 'ON_ERROR_STOP=1', ...args], {encoding: 'utf8'});
const postgresReady = psql('postgres', ['-c', 'select 1']).status === 0;

test('intelligence migration keeps questions, orders and owner balance on separate paths', () => {
  assert.equal(sql.includes('mary_customer_open_care'), true);
  assert.equal(sql.includes('mary_customer_balance'), true);
  assert.equal(sql.includes("case when p_kind='fuel' then task end"), true);
  assert.equal(sql.includes('mary_money_question'), true);
});

test('normalized marina phrases keep a question from becoming an order', {skip: !postgresReady}, () => {
  const db = 'mary_intelligence_' + process.pid;
  assert.equal(psql('postgres', ['-c', `drop database if exists ${db};`]).status, 0);
  assert.equal(psql('postgres', ['-c', `create database ${db};`]).status, 0);
  try {
    assert.equal(psql(db, ['-c', 'create schema proguard_private;']).status, 0);
    const intentSql = sql.slice(sql.indexOf('create or replace function proguard_private.mary_money_question'), sql.indexOf('create or replace function proguard_private.mary_brl'));
    const applied = psql(db, ['-c', intentSql]);
    assert.equal(applied.status, 0, applied.stderr);
    const query = `
      select phrase || '=' || coalesce(proguard_private.mary_operational_intent(phrase), 'null')
      from (values
        ('como esta a gasolina do meu jet'),
        ('quero encher o tanque'),
        ('como esta a lavagem'),
        ('ja lavaram o jet'),
        ('quero lavar o jet'),
        ('como esta a subida'),
        ('quero subir'),
        ('qual minha pendencia'),
        ('como pago'),
        ('solicitar descida'),
        ('como esta a descida')
      ) p(phrase);
    `;
    const result = psql(db, ['-At', '-c', query]);
    assert.equal(result.status, 0, result.stderr);
    assert.deepEqual(result.stdout.trim().split('\n'), [
      'como esta a gasolina do meu jet=owner_support',
      'quero encher o tanque=fuel',
      'como esta a lavagem=owner_support',
      'ja lavaram o jet=owner_support',
      'quero lavar o jet=maintenance',
      'como esta a subida=owner_support',
      'quero subir=ascent',
      'qual minha pendencia=owner_support',
      'como pago=owner_support',
      'solicitar descida=launch',
      'como esta a descida=owner_support'
    ]);
  } finally {
    psql('postgres', ['-c', `drop database if exists ${db};`]);
  }
});

test('ERP chat recognizes a care question', () => {
  assert.equal(nautical.includes('careQuery(message)||garageQuery(message)'), true);
  assert.equal(nautical.includes('garage_care_read'), true);
  assert.equal(nautical.includes('zeladoria|lavagem|lavagens'), true);
});
