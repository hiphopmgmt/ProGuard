import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readVesselDocument,vesselTypes,manufacturers} from '../apps/web/lib/nautical-document.mjs';
const sample=`TÍTULO DE INSCRIÇÃO DE EMBARCAÇÃO
Nome da embarcação: Atlântico
Inscrição: 392014567-8
Tipo de embarcação: Lancha
Fabricante: Fibrafort
Modelo: Focker 255
Ano de construção: 2019
Proprietário: Lucas Nunes Mendes da Silva`;
test('reads a vessel document into form fields',()=>{
 const r=readVesselDocument(sample);
 assert.equal(r.name,'Atlântico');
 assert.equal(r.registration,'392014567-8');
 assert.equal(r.vessel_type,'Lancha');
 assert.equal(r.manufacturer,'Fibrafort');
 assert.equal(r.model,'Focker 255');
 assert.equal(r.build_year,'2019');
 assert.equal(r.owner_name,'Lucas Nunes Mendes da Silva');
});
test('keeps a manufacturer that is not in the list',()=>{
 const r=readVesselDocument('Fabricante: Estaleiro Atlantis\nModelo: Oceano 30\nAno de construção: 2004');
 assert.equal(r.manufacturer,'Estaleiro Atlantis');
 assert.equal(r.model,'Oceano 30');
 assert.equal(r.build_year,'2004');
});
test('finds a catalog type without a label',()=>{
 const r=readVesselDocument('Contrato de locação de jet ski na lagoa, sem outros dados cadastrais.');
 assert.equal(r.vessel_type,'Jet ski');
 assert.equal(r.name,'');
});
test('reads the registration after a slash on the same label',()=>{
 const r=readVesselDocument('Inscrição / registro: 392014567-8\nTipo: Jet ski');
 assert.equal(r.registration,'392014567-8');
 assert.equal(r.vessel_type,'Jet ski');
});
test('ignores empty and unsafe text',()=>{
 assert.deepEqual(readVesselDocument(''),{name:'',registration:'',vessel_type:'',manufacturer:'',model:'',build_year:'',owner_name:''});
 assert.equal(readVesselDocument('Ano de construção: 1801\nNome da embarcação: Maré').build_year,'');
 assert.equal(vesselTypes.includes('Lancha'),true);
 assert.equal(manufacturers.includes('Fibrafort'),true);
});
