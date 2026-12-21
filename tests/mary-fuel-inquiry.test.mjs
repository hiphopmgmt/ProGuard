import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {spawnSync} from 'node:child_process';

const sql = readFileSync(new URL('../supabase/migrations/20261220223000_mary_fuel_inquiry.sql', import.meta.url), 'utf8');
const psql = (database, args) => spawnSync('sudo', ['-u', 'postgres', 'psql', '-d', database, '-v', 'ON_ERROR_STOP=1', ...args], {encoding: 'utf8'});
const postgresReady = psql('postgres', ['-c', 'select 1']).status === 0;

test('fuel inquiry migration keeps a level question off the refuel path', () => {
  assert.equal(sql.includes('mary_fuel_request'), true);
  assert.equal(sql.includes('mary_status_question'), true);
  assert.equal(sql.includes("mary_customer_status(t.id)"), true);
  assert.equal(sql.includes("minha|meu|nossa|nosso"), false);
});

test('normalized phrases separate a fuel question from a fuel request', {skip: !postgresReady}, () => {
  const db = 'mary_fuel_inquiry_' + process.pid;
  const dropped = psql('postgres', ['-c', `drop database if exists ${db};`]);
  assert.equal(dropped.status, 0, dropped.stderr);
  const setup = psql('postgres', ['-c', `create database ${db};`]);
  assert.equal(setup.status, 0, setup.stderr);
  try {
    const load = psql(db, ['-c', 'create schema proguard_private;']);
    assert.equal(load.status, 0, load.stderr);
    const intentSql = sql.split('CREATE OR REPLACE FUNCTION proguard_private.mary_contextual_turn')[0];
    const applied = psql(db, ['-c', intentSql]);
    assert.equal(applied.status, 0, applied.stderr);
    const query = `
      select phrase || '=' || coalesce(proguard_private.mary_operational_intent(phrase), 'null')
      from (values
        ('como esta a gasolina do meu jet'),
        ('qual o nivel de gasolina'),
        ('quanto tem de gasolina'),
        ('quero saber o nivel de gasolina'),
        ('quero encher o tanque'),
        ('abastecer o jet'),
        ('colocar gasolina'),
        ('quanto custa abastecer'),
        ('solicitar descida'),
        ('como esta a descida'),
        ('quero descer meu jet'),
        ('como esta a lavagem')
      ) p(phrase);
    `;
    const result = psql(db, ['-At', '-c', query]);
    assert.equal(result.status, 0, result.stderr);
    assert.deepEqual(result.stdout.trim().split('\n'), [
      'como esta a gasolina do meu jet=owner_support',
      'qual o nivel de gasolina=owner_support',
      'quanto tem de gasolina=owner_support',
      'quero saber o nivel de gasolina=owner_support',
      'quero encher o tanque=fuel',
      'abastecer o jet=fuel',
      'colocar gasolina=fuel',
      'quanto custa abastecer=fuel',
      'solicitar descida=launch',
      'como esta a descida=owner_support',
      'quero descer meu jet=launch',
      'como esta a lavagem=owner_support'
    ]);
  } finally {
    psql('postgres', ['-c', `drop database if exists ${db};`]);
  }
});
