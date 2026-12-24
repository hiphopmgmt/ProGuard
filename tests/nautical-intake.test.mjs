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
test('an insurance policy reads the coverage start and end printed under the 24-hour labels',()=>{
 const page=readIntakePage(`Apólice de seguro náutico
Seguradora: Seguros Exemplo
Apólice: DEMO-5001
Início de vigência às 24 horas de:
01/02/2026
Término de vigência às 24 horas de:
01/02/2027`);
 assert.equal(page.kind,'insurance');
 assert.equal(page.fields.insurance_company,'Seguros Exemplo');
 assert.equal(page.fields.insurance_policy,'DEMO-5001');
 assert.equal(page.fields.insurance_start,'2026-02-01');
 assert.equal(page.fields.insurance_expiry,'2027-02-01');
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

test('photographed TIEM maps captions to their own cells despite interleaved columns',()=>{
 const b=(text,x,y,w)=>({text,x,y,w,h:10});
 const words=[
  b('TÍTULO DE INSCRIÇÃO DE EMBARCAÇÃO MIÚDA',20,20,300),
  b('PROPRIETÁRIO',570,50,108),b('Nº DE INSCRIÇÃO',50,70,92),
  b('NOME: CLIENTE EXEMPLO',480,71,170),b('181M2017000377',45,86,104),
  b('NOME',140,118,33),b('DA',177,118,15),b('EMBARCAÇÃO',198,118,78),
  b('ENDEREÇO: RUA EXEMPLO',480,118,190),b('SEA',176,134,23),b('HORSE',202,134,40),
  b('CIDADE: TESTE',488,134,80),b('TIPO DE PROPULSÃO',35,156,120),b('Motor',76,171,35),
  b('POTÊNCIA (HP)',12,200,87),b('Nº DO 1º MOTOR/SÉRIE',123,200,128),b('NOME FABRICANTE',290,200,115),
  b('90,00',40,216,30),b('MN002336',158,216,50),b('BOMBARDIER',304,216,88),
  b('CONSTRUTOR: BOMBARDIER',470,232,180),b('ANO DE CONSTRUÇÃO: 2017',470,252,185),
  b('COMPRIMENTO TOTAL: 3,37',470,272,167),b('MAT. CONSTRUÇÃO CASCO: Fibra de vidro',470,292,240),
  b('QTD. DE TRIPULANTES',30,324,120),b('QTD. DE PASSAGEIROS',266,324,128),
  b('1',88,340,7),b('2',326,340,7),b('COR PREDOMINANTE DO CASCO: BRANCA E AZUL',470,340,302)
 ];
 const read=boxes=>readIntakePage(boxes.map(b=>b.text).join('\n'),boxes).fields;
 const fields=read(words);
 for(const [key,value] of Object.entries({name:'SEA HORSE',registration:'181M2017000377',owner_name:'CLIENTE EXEMPLO',
  owner_address:'RUA EXEMPLO, TESTE',motor_1_power_hp:'90.00',motor_1_serial:'MN002336',motor_1_brand:'BOMBARDIER',
  manufacturer:'BOMBARDIER',build_year:'2017',length_m:'3.37',hull_material:'Fibra de vidro',crew_limit:'1',
  passenger_limit:'2',hull_color:'BRANCA E AZUL'}))assert.equal(fields[key],value,key);
 assert.equal(read(words.filter(w=>!['SEA','HORSE'].includes(w.text))).name,'');
 assert.equal(read(words.map(w=>({...w,x:w.x*2+45,y:w.y*2+95,w:w.w*2,h:w.h*2,text:w.text==='HORSE'?'WIND':w.text}))).name,'SEA WIND');
});
test('a photographed small-craft title keeps the inscription, owner and dates from noisy OCR',()=>{
 const page=readIntakePage(`TÍTULO DE INSCRIÇÃO DE EMBARCAÇÃO MIÚDA
PROPRIETÁRIO
Nomi: CLIENTE EXEMPLO
CPF/CNPJ:123.456.789-09
ENDEREÇO: RUA EXEMPLO
NÚMERO:10
| 181IM2017000377 |
20/12/2017
13/10/2027
NOME DA EMBARCAÇÃO
SEAHORSE
SEA HORSE
Potência (HP): 90,00
MN002336
BOMBARDIER
CONSTRUTOR: BOMBARDIER
Fibra de vidro
Navegação Interior
Esporte e Recreio
BRANCA E AZUL`);
 assert.equal(page.fields.registration,'181M2017000377');
 assert.equal(page.fields.owner_name,'CLIENTE EXEMPLO');
 assert.equal(page.fields.owner_document,'12345678909');
 assert.equal(page.fields.registration_date,'2017-12-20');
 assert.equal(page.fields.title_expiry,'2027-10-13');
 assert.equal(page.fields.name,'SEA HORSE');
 assert.equal(page.fields.motor_1_power_hp,'90.00');
 assert.equal(page.fields.manufacturer,'BOMBARDIER');
});
