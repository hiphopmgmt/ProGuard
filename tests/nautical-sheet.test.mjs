import test from 'node:test';import assert from 'node:assert/strict';import {readFileSync} from 'node:fs';
import {GARAGE_PLANS,GARAGE_LEVELS,FUEL_STOPS,snapFuel,validBerth,berthIntent,validDocument,inspectBytes,jetSki,heatLevel,fuelPriority,slipPending} from '../apps/web/lib/nautical-sheet.mjs';
test('garage prices stay aligned with the field catalog',()=>{
 const ts=readFileSync(new URL('../apps/web/lib/nautical-technical-fields.ts',import.meta.url),'utf8');
 const sql=readFileSync(new URL('../supabase/migrations/20261215153000_nautical_berth_owner_and_garage.sql',import.meta.url),'utf8');
 for(const plan of GARAGE_PLANS){assert.equal(ts.includes(plan),true);assert.equal(sql.includes(plan),true);}
 assert.equal(sql.includes('fuel_request'),true);assert.equal(sql.includes('berth_block'),true);
});
test('fuel slider locks to the five marks',()=>{
 assert.deepEqual(FUEL_STOPS.map(stop=>stop.value),[0,25,50,75,100]);
 assert.equal(snapFuel(0),0);assert.equal(snapFuel(12),0);assert.equal(snapFuel(13),25);assert.equal(snapFuel(62),50);assert.equal(snapFuel(100),100);
});
test('berth code follows the block letter',()=>{
 assert.equal(validBerth('',' ').ok,true);
 assert.equal(validBerth('b','B10').ok,true);
 assert.equal(validBerth('A','B10').ok,false);
 assert.equal(validBerth('LANCHA-ESTACAO','LE1').ok,true);
 assert.equal(validBerth('BOX','BOX-1').code,'BOX-1');
 assert.equal(validBerth('A','A').ok,false);
 assert.equal(validBerth('C','C4').code,'C4');
 assert.equal(slipPending({finance:1,engine:true}),'1 financeira(s) · Giro Motor');
 assert.equal(slipPending({}),'Nenhuma');
 const levels=readFileSync(new URL('../supabase/migrations/20261215193000_nautical_garage_levels.sql',import.meta.url),'utf8');
 for(const level of GARAGE_LEVELS){assert.equal(levels.includes(level.label),true);assert.equal(levels.includes("'"+level.code+"'"),true);}
 assert.equal(berthIntent('','box 3'),null);
 assert.equal(berthIntent('B','B10').ok,true);
});
test('owner document accepts a real CPF or CNPJ',()=>{
 const cpf=[5,2,9,9,8,2,2,4,7];
 const digit=sum=>sum%11<2?0:11-sum%11;
 cpf.push(digit(cpf.reduce((sum,item,index)=>sum+item*(10-index),0)));
 cpf.push(digit(cpf.reduce((sum,item,index)=>sum+item*(11-index),0)));
 assert.equal(validDocument(cpf.join('')),true);
 assert.equal(validDocument('11111111111'),false);
 assert.equal(validDocument('123'),false);
 const cnpj=[1,1,4,4,4,7,7,7,0,0,0,1];
 const w1=[5,4,3,2,9,8,7,6,5,4,3,2],w2=[6,5,4,3,2,9,8,7,6,5,4,3,2];
 cnpj.push(digit(cnpj.reduce((sum,item,index)=>sum+item*w1[index],0)));
 cnpj.push(digit(cnpj.reduce((sum,item,index)=>sum+item*w2[index],0)));
 assert.equal(validDocument(cnpj.join('')),true);
});
test('file gate rejects executables and active PDFs',()=>{
 assert.equal(inspectBytes(Uint8Array.from([0x4d,0x5a,...new Array(20).fill(0)])).ok,false);
 const clean=new Uint8Array(32);clean.set([0x25,0x50,0x44,0x46,0x2d]);assert.equal(inspectBytes(clean).kind,'pdf');
 const active=new TextEncoder().encode('%PDF-1.7\n/JavaScript (alert)\n'+' '.repeat(20));
 assert.equal(inspectBytes(active).ok,false);
});
test('heat map ranks recorded trips and fuel stays on recorded signals',()=>{
 assert.equal(heatLevel(0,8),0);
 assert.equal(heatLevel(1,8),1);
 assert.equal(heatLevel(3,8),2);
 assert.equal(heatLevel(5,8),3);
 assert.equal(heatLevel(8,8),4);
 assert.equal(fuelPriority(null,0,false),'Sem registro');
 assert.equal(fuelPriority(20,1,false),'Comprar agora');
 assert.equal(fuelPriority(80,2,'Solicitado'),'Comprar agora');
 assert.equal(fuelPriority(40,4,false),'Comprar neste mês');
 assert.equal(fuelPriority(90,1,false),'Estoque confortável');
 const fields=readFileSync(new URL('../apps/web/lib/nautical-technical-fields.ts',import.meta.url),'utf8');
 const digest=readFileSync(new URL('../supabase/migrations/20261215180000_nautical_usage_digest.sql',import.meta.url),'utf8');
 assert.equal(fields.includes('lifejackets_expiry'),true);
 assert.equal(digest.includes('lifejackets_expiry'),true);
 assert.equal(digest.includes("'trips'"),true);
 assert.equal(jetSki('Moto aquática'),true);assert.equal(jetSki('Lancha'),false);
});
