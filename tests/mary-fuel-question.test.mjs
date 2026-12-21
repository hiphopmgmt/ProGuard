import test from 'node:test';
import assert from 'node:assert/strict';
import {readFileSync} from 'node:fs';
import {spawnSync} from 'node:child_process';

const sql = readFileSync(new URL('../supabase/migrations/20261221010000_mary_fuel_question.sql', import.meta.url), 'utf8');
const psql = (database, args) => spawnSync('sudo', ['-u', 'postgres', 'psql', '-d', database, '-v', 'ON_ERROR_STOP=1', ...args], {encoding: 'utf8'});
const postgresReady = psql('postgres', ['-c', 'select 1']).status === 0;

test('a fuel need question stays a read and an explicit order still requests fuel', {skip: !postgresReady}, () => {
  const db = 'mary_fuel_question_' + process.pid;
  assert.equal(psql('postgres', ['-c', `drop database if exists ${db};`]).status, 0);
  assert.equal(psql('postgres', ['-c', `create database ${db};`]).status, 0);
  try {
    assert.equal(psql(db, ['-c', 'create schema proguard_private;']).status, 0);
    const intentSql = sql.split('create or replace function proguard_private.mary_customer_fuel_need')[0];
    const applied = psql(db, ['-c', intentSql]);
    assert.equal(applied.status, 0, applied.stderr);
    const query = `
      select phrase || '=' || coalesce(proguard_private.mary_operational_intent(phrase), 'null')
      from (values
        ('precisa abastecer'),
        ('precisa lavar'),
        ('precisa descer'),
        ('o jet precisa abastecer'),
        ('quero abastecer'),
        ('pode abastecer'),
        ('quero encher o tanque'),
        ('como esta a gasolina do meu jet'),
        ('tenho contas em aberto'),
        ('gostaria de saber se eu tenho alguma pendencia financeira alguma conta em aberto')
      ) p(phrase);
    `;
    const result = psql(db, ['-At', '-c', query]);
    assert.equal(result.status, 0, result.stderr);
    assert.deepEqual(result.stdout.trim().split('\n'), [
      'precisa abastecer=owner_support',
      'precisa lavar=owner_support',
      'precisa descer=owner_support',
      'o jet precisa abastecer=owner_support',
      'quero abastecer=fuel',
      'pode abastecer=fuel',
      'quero encher o tanque=fuel',
      'como esta a gasolina do meu jet=owner_support',
      'tenho contas em aberto=owner_support',
      'gostaria de saber se eu tenho alguma pendencia financeira alguma conta em aberto=owner_support'
    ]);
  } finally {
    psql('postgres', ['-c', `drop database if exists ${db};`]);
  }
});
