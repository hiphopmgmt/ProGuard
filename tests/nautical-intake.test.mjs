import {test} from 'node:test';
import assert from 'node:assert/strict';
import {combineIntake,readIntakePage,ownerProposal} from '../apps/web/lib/nautical-intake.mjs';

const title=`Título de inscrição de embarcação
Nome da embarcação: Brisa Azul
Inscrição: 392014567-8
Tipo de embarcação: Lancha
Proprietário: Maria Silva Teste
CPF: 123.456.789-09
Endereço: Rua Fictícia, 100`;
const license=`Carteira de Habilitação de Amador
Nome: Pedro Oliveira Teste
Categoria: Arrais-Amador
Número de inscrição: 876543210
Validade: 18/10/2030`;
const insurance=`Seguro náutico
Seguradora: Seguros Exemplo
Apólice: DEMO-5001
Validade da apólice: 31/12/2030`;
test('license never supplies vessel or owner fields',()=>{
 const page=readIntakePage(license);
 assert.deepEqual(page.driver,{name:'Pedro Oliveira Teste',number:'876543210',category:'Arrais-Amador',expiry:'2030-10-18'});
 assert.deepEqual(combineIntake([page]).fields,{});
 assert.equal(readIntakePage(title+'\n'+license).kind,'mixed');
});
test('document order does not affect identity, policy or dates',()=>{
 const pages=[title,license,insurance].map(s=>readIntakePage(s));
 const data=combineIntake(pages);
 assert.deepEqual(combineIntake(pages.reverse()),data);
 assert.equal(data.fields.registration,'392014567-8');
 assert.equal(data.fields.owner_name,'Maria Silva Teste');
 assert.equal(data.fields.owner_document,'12345678909');
 assert.equal(data.fields.owner_address,'Rua Fictícia, 100');
 assert.equal(data.fields.insurance_company,'Seguros Exemplo');
 assert.equal(data.fields.insurance_policy,'DEMO-5001');
 assert.equal(data.fields.insurance_expiry,'2030-12-31');
 assert.equal(data.fields.title_expiry,undefined);
});
test('unidentified personal data, invalid taxpayer IDs and impossible dates are ignored',()=>{
 assert.equal(readIntakePage('Nome: Outra Pessoa\nInscrição: 12345678').kind,'unknown');
 assert.equal(readIntakePage(title.replace('789-09','789-01')).fields.owner_document,'');
 assert.equal(readIntakePage(insurance.replace('31/12','31/02')).fields.insurance_expiry,'');
});
test('incompatible titles cannot create a hybrid vessel',()=>{
 const a=readIntakePage(title),b=readIntakePage(title.replace('392014567','493014567'));
 assert.deepEqual(combineIntake([a,b]),{fields:{},conflicts:['registration']});
 assert.deepEqual(combineIntake([a,a]),combineIntake([a]));
});
test('split OCR labels preserve exact values',()=>{
 const page=readIntakePage(title.replace('Nome da embarcação','Nom e da em barcação'));
 assert.equal(page.fields.name,'Brisa Azul');
 assert.equal(readIntakePage(license.replace('Número','Núm ero')).driver.number,'876543210');
});
test('the owner dialog gets a compatible license identity without changing vessel data',()=>{
 const card=readIntakePage(license+'\nCPF: 123.456.789-09\nEndereço: Rua Fictícia, 100');
 assert.deepEqual(ownerProposal([card],{}),{owner_name:'Pedro Oliveira Teste',owner_document:'12345678909',owner_address:'Rua Fictícia, 100'});
 assert.equal(combineIntake([card]).fields.registration,undefined);
 assert.deepEqual(ownerProposal([card],{owner_name:'Maria Silva Teste'}),{});
 assert.deepEqual(ownerProposal([card],{owner_name:'Pedro Oliveira Teste',owner_document:'98765432100'}),{});
 assert.deepEqual(ownerProposal([card,card],{}),{});
 assert.equal(ownerProposal([card],{owner_name:'PEDRO OLIVEIRA TESTE'}).owner_document,'12345678909');
});
test('registration preserves separated digits, check digits and leading zeros',()=>{
 for(const [source,expected] of [['381 M 2023 0000007','381M20230000007'],['001 234 567 - 8','001234567-8'],['39.201.456 - 7','39201456-7']]){
  const r=readIntakePage('TÍTULO DE INSCRIÇÃO DE EMBARCAÇÃO\nNº DE INSCRIÇÃO / REGISTRATION NUMBER\n'+source);
  assert.equal(r.fields.registration,expected);
 }
});
test('a bilingual draft keeps the left registration and zeros apart from the engine column',()=>{
 const text='TÍTULO DE INSCRIÇÃO DE EMBARCAÇÃO\nNÚMERO DE INSCRIÇÃO / REGISTRATION NUMBER\nTIPO DE PROPULSÃO / TYPE OF PROPULSION';
 const box=(text,x,y,w)=>({text,x,y,w,h:10});
 const boxes=[box('NÚMERO DE INSCRIÇÃO / REGISTRATION NUMBER',90,100,220),
  box('381',160,118,18),box('M',180,118,7),box('20230000007',190,118,68),
  box('TIPO DE PROPULSÃO / TYPE OF PROPULSION',510,123,210),box('Motor',610,141,33),
  box('NOME DA EMBARCAÇÃO / NAME OF VESSEL',110,226,200),box('MESTRE LEO',164,247,85),
  box('FABRICANTE - MARCA - MODELO / MANUFACTURER - BRAND - MODEL',460,255,330),
  box('********',590,275,80),box('NÚMERO DE TRIPULANTES',42,448,130),box('NÚMERO DE PASSAGEIROS',240,448,134),
  box('0',100,476,8),box('0',304,476,8),box('COMPRIMENTO / LENGTH',54,546,117),box('4.00',98,564,24)];
 const {fields}=readIntakePage(text,boxes);
 assert.equal(fields.registration,'381M20230000007');
 assert.equal(fields.name,'MESTRE LEO');
 assert.equal(fields.propulsion,'Motor');
 assert.equal(fields.length_m,'4.00');
 assert.equal(fields.crew_limit,'0');
 assert.equal(fields.passenger_limit,'0');
 assert.equal(fields.manufacturer,'');
 assert.equal(fields.model,'');
});
