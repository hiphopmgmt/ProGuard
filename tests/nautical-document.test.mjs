import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readVesselDocument,vesselTypes,manufacturers} from '../apps/web/lib/nautical-document.mjs';
const blank={name:'',registration:'',vessel_type:'',manufacturer:'',model:'',build_year:'',capacity:'',hull_number:'',regulatory_regime:'',owner_name:'',owner_phone:'',owner_email:''};
const sample=`TÍTULO DE INSCRIÇÃO DE EMBARCAÇÃO
Nome da embarcação: Atlântico
Inscrição: 392014567-8
Tipo de embarcação: Lancha
Fabricante: Fibrafort
Modelo: Focker 255
Ano de construção: 2019
Capacidade máxima: 12 pessoas
Número do casco: BR-ABC12345D606
NORMAM-211 — esporte e recreio
Proprietário: Lucas Nunes Mendes da Silva
CPF: 123.456.789-00
WhatsApp: (84) 98632-0000
E-mail: Lucazbeatz@gmail.com`;
test('reads a vessel document into form fields',()=>{
 const r=readVesselDocument(sample);
 assert.equal(r.name,'Atlântico');
 assert.equal(r.registration,'392014567-8');
 assert.equal(r.vessel_type,'Lancha');
 assert.equal(r.manufacturer,'Fibrafort');
 assert.equal(r.model,'Focker 255');
 assert.equal(r.build_year,'2019');
 assert.equal(r.capacity,'12');
 assert.equal(r.hull_number,'BR-ABC12345D606');
 assert.equal(r.regulatory_regime,'NORMAM-211 — Esporte e recreio');
 assert.equal(r.owner_name,'Lucas Nunes Mendes da Silva');
 assert.equal(r.owner_phone,'(84) 98632-0000');
 assert.equal(r.owner_email,'Lucazbeatz@gmail.com');
 assert.equal(r.registration.includes('123.456'),false);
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
test('reads a label on the line above its value',()=>{
 const r=readVesselDocument('Nome da embarcação\nAtlântico\nProprietário\nMarina Costa\nTelefone\n84986320000\nCapacidade\n8');
 assert.equal(r.name,'Atlântico');
 assert.equal(r.owner_name,'Marina Costa');
 assert.equal(r.owner_phone,'84986320000');
 assert.equal(r.capacity,'8');
});
test('ignores empty and unsafe text',()=>{
 assert.deepEqual(readVesselDocument(''),blank);
 assert.equal(readVesselDocument('Ano de construção: 1801\nNome da embarcação: Maré').build_year,'');
 assert.equal(vesselTypes.includes('Lancha'),true);
 assert.equal(manufacturers.includes('Fibrafort'),true);
});
