import {test} from 'node:test';
import assert from 'node:assert/strict';
import {readVesselDocument,readVesselLayout,hullPaint,vesselTypes,manufacturers} from '../apps/web/lib/nautical-document.mjs';
const blank={name:'',registration:'',vessel_type:'',manufacturer:'',model:'',build_year:'',capacity:'',hull_number:'',regulatory_regime:'',owner_name:'',owner_phone:'',owner_email:'',length_m:'',beam_m:'',gross_tonnage:'',passenger_limit:'',crew_limit:'',engine_count:'',propulsion:'',hull_material:'',navigation_area:'',activity:'',title_expiry:'',registration_date:'',jurisdiction:'',motor_1_brand:'',motor_1_power_hp:'',motor_1_serial:'',motor_2_brand:'',motor_2_serial:'',motor_3_brand:'',motor_3_serial:'',motor_4_brand:'',motor_4_serial:'',hull_color:''};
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
const lancha=`TÍTULO DE INSCRIÇÃO DE EMBARCAÇÃO
NÚMERO DE INSCRIÇÃO / REGISTRATION NUMBER
4019909971
TIPO DA EMBARCAÇÃO / TYPE OF VESSEL
Lancha
NOME DA EMBARCAÇÃO / NAME OF VESSEL
CORRE COSTA
ATIVIDADE / ACTIVITY
Esporte e Recreio
NÚMERO DE PASSAGEIROS / NUMBER OF PASSENGERS
9
ANO DE CONSTRUÇÃO / YEAR OF BUILD
2009
Nº DO CASCO / HULL NUMBER
BRFBB23969D909
DATA DE VALIDADE / EXPIRATION DATE
31/07/2028
FABRICANTE - MARCA - MODELO / MANUFACTURER - BRAND - MODEL
SUZUKI
PROPRIETÁRIO / OWNER
NOME: PRISCILA DAS NEVES MORAES
CPF/CNPJ: 39505047808
CO-PROPRIETÁRIO / CO-OWNER
NOME: ********`;
test('reads a Marinha title with the value under the bilingual label',()=>{
 const r=readVesselDocument(lancha);
 assert.equal(r.name,'CORRE COSTA');
 assert.equal(r.registration,'4019909971');
 assert.equal(r.vessel_type,'Lancha');
 assert.equal(r.build_year,'2009');
 assert.equal(r.hull_number,'BRFBB23969D909');
 assert.equal(r.capacity,'9');
 assert.equal(r.regulatory_regime,'NORMAM-211 — Esporte e recreio');
 assert.equal(r.owner_name,'PRISCILA DAS NEVES MORAES');
 assert.equal(r.manufacturer,'');
 assert.equal(r.model,'');
 assert.equal(r.owner_phone,'');
 assert.equal(r.owner_email,'');
 assert.equal(r.registration.includes('39505047808'),false);
});
test('reads an alphanumeric inscription and a personal water craft',()=>{
 const r=readVesselDocument(`NÚMERO DE INSCRIÇÃO / REGISTRATION NUMBER
381M20230000007
TIPO DA EMBARCAÇÃO / TYPE OF VESSEL
Moto-Aquática/similar - Personal Water Craft
NOME DA EMBARCAÇÃO / NAME OF VESSEL
MESTRE LEO
DATA DE VALIDADE / EXPIRATION DATE
01/03/2028
ATIVIDADE / ACTIVITY
Esporte e Recreio
NÚMERO DE PASSAGEIROS / NUMBER OF PASSENGERS
0
ANO DE CONSTRUÇÃO / YEAR OF BUILD
2022
Nº DO CASCO / HULL NUMBER
********`);
 assert.equal(r.name,'MESTRE LEO');
 assert.equal(r.registration,'381M20230000007');
 assert.equal(r.vessel_type,'Moto aquática');
 assert.equal(r.build_year,'2022');
 assert.equal(r.capacity,'');
 assert.equal(r.passenger_limit,'0');
 assert.equal(r.title_expiry,'2028-03-01');
 assert.equal(r.hull_number,'');
 assert.equal(r.regulatory_regime,'NORMAM-211 — Esporte e recreio');
});
test('pairs each title field with the box in its own column',()=>{
 const row=(text,x,y,w)=>({text,x,y,w,h:12});
 const r=readVesselLayout([
  row('NÚMERO DE INSCRIÇÃO / REGISTRATION NUMBER',40,40,280),
  row('TIPO DA EMBARCAÇÃO / TYPE OF VESSEL',420,40,280),
  row('4019909971',40,70,120),
  row('Lancha',420,70,80),
  row('NOME DA EMBARCAÇÃO / NAME OF VESSEL',420,110,280),
  row('CORRE',420,140,50),
  row('COSTA',478,140,60),
  row('ANO DE CONSTRUÇÃO / YEAR OF BUILD',40,180,220),
  row('2009',40,210,40),
  row('31/07/2028',420,210,90),
  row('Nº DO CASCO / HULL NUMBER',40,250,220),
  row('BRFBB23969D909',40,280,140),
  row('NÚMERO DE PASSAGEIROS / NUMBER OF PASSENGERS',40,320,260),
  row('9',40,350,20),
  row('Esporte e Recreio',40,390,140),
  row('FABRICANTE - MARCA - MODELO',40,430,240),
  row('SUZUKI',40,460,70),
  row('PROPRIETÁRIO / OWNER',40,500,200),
  row('NOME:',40,530,50),
  row('PRISCILA',100,530,80),
  row('DAS',190,530,36),
  row('NEVES',236,530,52),
  row('MORAES',298,530,70),
  row('CPF/CNPJ:',40,560,80),
  row('39505047808',130,560,100),
  row('MINUTA',200,20,80)
 ]);
 assert.equal(r.name,'CORRE COSTA');
 assert.equal(r.registration,'4019909971');
 assert.equal(r.vessel_type,'Lancha');
 assert.equal(r.build_year,'2009');
 assert.equal(r.hull_number,'BRFBB23969D909');
 assert.equal(r.capacity,'9');
 assert.equal(r.owner_name,'PRISCILA DAS NEVES MORAES');
 assert.equal(r.manufacturer,'');
 assert.equal(r.regulatory_regime,'NORMAM-211 — Esporte e recreio');
 assert.equal(r.registration.includes('39505047808'),false);
});
test('keeps a value under its label when a tall box shares the row',()=>{
 const box=(text,x,y,w,h)=>({text,x,y,w,h});
 const r=readVesselLayout([
  box('NOME',940,634,50,12),box('DA',1008,633,24,12),box('EMBARCAÇÃO',1038,632,120,15),box('/',1171,626,12,29),box('NAME',1187,634,48,12),box('OF',1247,634,20,12),box('VESSEL',1278,634,52,12),
  box('[',1600,639,40,61),
  box('|',1000,656,8,14),box('CORRE',1040,656,70,14),box('COSTA',1152,656,60,14),
  box('ANO',184,1039,36,12),box('EC',230,1039,24,12),box('CONSTRUÇÃO',266,1037,110,14),
  box('2009',257,1075,48,16),box('31/07/2028',900,1075,90,16),
  box('NÚMERO',1014,822,70,12),box('DC',1104,822,24,12),box('PASSAGEIROS',1134,822,110,12),
  box('9',1137,864,16,16),
  box('NY',645,1048,24,12),box('DO',676,1037,24,12),box('CASCO',705,1047,52,12),
  box('BRFBB23969D909',656,1075,160,16),
  box('BRASILEIRA',200,180,110,14),
  box('MARCA',230,1425,50,12),box('-',290,1425,10,12),box('MODELO',314,1425,70,12),box('SUZUKI',365,1433,70,14)
 ]);
 assert.equal(r.name,'CORRE COSTA');
 assert.equal(r.build_year,'2009');
 assert.equal(r.capacity,'9');
 assert.equal(r.hull_number,'BRFBB23969D909');
 assert.equal(r.manufacturer,'');
 assert.equal(r.model,'');
});
test('does not use the authority name or the engine as vessel data',()=>{
 const r=readVesselDocument('AUTORIDADE MARITIMA BRASILEIRA\nANO EC CONSTRUÇÃO / YEAR OF BUILD\n2009\nDATA DE VALIDADE\n31/07/2028\nNÚMERO DC PASSAGEIROS\n9\nFABRICANTE - MARCA - MODELO\nSUZUKI\nBRFBB23969D909');
 assert.equal(r.build_year,'2009');
 assert.equal(r.capacity,'9');
 assert.equal(r.hull_number,'BRFBB23969D909');
 assert.equal(r.manufacturer,'');
 assert.equal(r.model,'');
});
test('reads the measurements, people, and engine from a Marinha title',()=>{
 const r=readVesselDocument(`NOME DA EMBARCAÇÃO / NAME OF VESSEL
CORRE COSTA
TIPO DA EMBARCAÇÃO / TYPE OF VESSEL
Lancha
COMPRIMENTO / LENGTH
7,30
BOCA / BREADTH
2,76
AB / GT
3,52
NÚMERO DE TRIPULANTES / NUMBER OF CREW MEMBERS
1
NÚMERO DE PASSAGEIROS / NUMBER OF PASSENGERS
9
TIPO DE PROPULSÃO / TYPE OF PROPULSION
Motor
QUANTIDADE DE MOTORES / QUANTITY OF ENGINES
1
MATERIAL DO CASCO / HULL MATERIAL
Fibra de vidro
ÁREA DE NAVEGAÇÃO / NAVIGATION AREA
Navegação Interior
ATIVIDADE / ACTIVITY
Esporte e Recreio
DATA DE VALIDADE / EXPIRATION DATE
31/07/2028
LOCAL DE EMISSÃO / PLACE OF ISSUE
São Sebastião
DATA DE EMISSÃO / DATE OF ISSUE
31/07/2023
MOTOR 1 / ENGINE 1
FABRICANTE - MARCA - MODELO / MANUFACTURER - BRAND - MODEL
SUZUKI
Nº DE SÉRIE DO MOTOR / ENGINE SERIAL NUMBER
20003F-342539
MOTOR 2 / ENGINE 2
FABRICANTE - MARCA - MODELO / MANUFACTURER - BRAND - MODEL
********`);
 assert.equal(r.name,'CORRE COSTA');
 assert.equal(r.vessel_type,'Lancha');
 assert.equal(r.length_m,'7.30');
 assert.equal(r.beam_m,'2.76');
 assert.equal(r.gross_tonnage,'3.52');
 assert.equal(r.capacity,'9');
 assert.equal(r.passenger_limit,'9');
 assert.equal(r.crew_limit,'1');
 assert.equal(r.engine_count,'1');
 assert.equal(r.propulsion,'Motor');
 assert.equal(r.hull_material,'Fibra de vidro');
 assert.equal(r.navigation_area,'Navegação Interior');
 assert.equal(r.activity,'Esporte e Recreio');
 assert.equal(r.regulatory_regime,'NORMAM-211 — Esporte e recreio');
 assert.equal(r.title_expiry,'2028-07-31');
 assert.equal(r.registration_date,'2023-07-31');
 assert.equal(r.jurisdiction,'São Sebastião');
 assert.equal(r.motor_1_brand,'SUZUKI');
 assert.equal(r.motor_1_serial,'20003F-342539');
 assert.equal(r.motor_2_brand,'');
 assert.equal(r.manufacturer,'');
 assert.equal(r.hull_color,'');
});
test('reads a Portuguese hull color and does not take it from the brand',()=>{
 const r=readVesselDocument(`Nome da embarcação: Atlântico
Fabricante: Yamaha
Cor do casco: Azul marinho
Material do casco: Fibra de vidro`);
 assert.equal(r.name,'Atlântico');
 assert.equal(r.manufacturer,'Yamaha');
 assert.equal(r.hull_material,'Fibra de vidro');
 assert.equal(r.hull_color,'Azul marinho');
 assert.equal(readVesselDocument('Cor do casco: Branco e azul').hull_color,'Branco e azul');
 assert.deepEqual(hullPaint(r.hull_color),{hex:'#0c2340',known:true});
 assert.deepEqual(hullPaint('Yamaha'),{hex:'#e4e4e4',known:false});
});
test('reads a bilingual hull color without using the vessel name',()=>{
 const r=readVesselDocument(`COR DO CASCO / HULL COLOR
Branco / White
NOME DA EMBARCAÇÃO / NAME OF VESSEL
CORRE COSTA
MATERIAL DO CASCO / HULL MATERIAL
Fibra de vidro`);
 assert.equal(r.hull_color,'Branco / White');
 assert.equal(r.name,'CORRE COSTA');
 assert.equal(r.hull_material,'Fibra de vidro');
 assert.equal(r.manufacturer,'');
 assert.equal(readVesselDocument('Hull color: White').hull_color,'White');
 assert.equal(readVesselDocument('Colour of the hull: Navy blue').hull_color,'Navy blue');
 assert.equal(hullPaint('Branco / White').known,true);
 assert.equal(hullPaint('Navy blue').hex,'#0c2340');
});
test('does not invent a hull color from a short label, a place, or the boat name',()=>{
 assert.equal(readVesselDocument('Nome da embarcação: CORRE COSTA\nFabricante: Schaefer').hull_color,'');
 assert.equal(readVesselDocument('Cor: Azul\nColor: blue\nNome da embarcação: Atlântico').hull_color,'');
 assert.equal(readVesselDocument('Cor do casco: São Paulo').hull_color,'');
 assert.equal(readVesselDocument('Cor do casco: ********').hull_color,'');
 assert.equal(readVesselDocument('Cor do casco: Ver observações').hull_color,'');
 assert.equal(readVesselDocument('Cor do casco: Branco e Yamaha').hull_color,'');
 assert.equal(hullPaint('').hex,'#e4e4e4');
 assert.equal(hullPaint('São Paulo').known,false);
});
test('reads hull color under a bilingual label in the title layout',()=>{
 const row=(text,x,y,w)=>({text,x,y,w,h:12});
 const r=readVesselLayout([
  row('COR DO CASCO / HULL COLOR',40,40,240),
  row('Azul',40,70,40),
  row('NOME DA EMBARCAÇÃO / NAME OF VESSEL',40,110,280),
  row('CORRE',40,140,60),
  row('COSTA',110,140,60)
 ]);
 assert.equal(r.hull_color,'Azul');
 assert.equal(r.name,'CORRE COSTA');
});
