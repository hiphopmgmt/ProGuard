import test from 'node:test';
import assert from 'node:assert/strict';
import {composeOwnerAddress,formatCep,parseOwnerAddress,planKind,monthlyPlanAmount,proportionalUntilNextFirst,formatBrl} from '../apps/web/lib/owner-address.mjs';

test('CEP keeps the Brazilian mask',()=>{
 assert.equal(formatCep('01310100'),'01310-100');
 assert.equal(formatCep('01310-100'),'01310-100');
});

test('owner address joins CEP, number, unit and complement',()=>{
 assert.equal(composeOwnerAddress({cep:'01310100',street:'Avenida Paulista',number:'1000',unit:'Apto 12',complement:'Bloco B',district:'Bela Vista',city:'São Paulo',region:'SP'}),'Avenida Paulista, 1000 · Apto 12, Bloco B · Bela Vista, São Paulo/SP · CEP 01310-100');
});

test('parsed owner address keeps the CEP and street number',()=>{
 const parsed=parseOwnerAddress('Rua Fictícia, 100, CEP 60165-121');
 assert.equal(parsed.cep,'60165-121');
 assert.equal(parsed.number,'100');
 assert.equal(parsed.street,'Rua Fictícia');
});

test('proportional payment uses the days until the next first day',()=>{
 const noon=new Date('2026-12-24T15:00:00.000Z');
 const monthly=proportionalUntilNextFirst(monthlyPlanAmount('Avulso — R$ 600,00 por mês'),noon);
 const annual=proportionalUntilNextFirst(monthlyPlanAmount('Anual — R$ 420,00 por mês'),noon);
 assert.equal(planKind(''),'Mensal');
 assert.equal(planKind('Anual — R$ 420,00 por mês'),'Anual');
 assert.equal(monthly.remainingDays,8);
 assert.equal(monthly.daysInMonth,31);
 assert.equal(monthly.nextFirst,'2027-01-01');
 assert.equal(monthly.amount,154.84);
 assert.equal(annual.amount,108.39);
 assert.equal(formatBrl(monthly.amount).replace(/\s/g,' '),'R$ 154,84');
 const first=proportionalUntilNextFirst(600,new Date('2026-12-01T15:00:00.000Z'));
 assert.equal(first.remainingDays,31);
 assert.equal(first.amount,600);
});
