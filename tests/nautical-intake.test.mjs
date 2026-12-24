import {test} from 'node:test';
import assert from 'node:assert/strict';
import {combineIntake,readIntakePage} from '../apps/web/lib/nautical-intake.mjs';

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
