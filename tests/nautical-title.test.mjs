import assert from 'node:assert/strict';
import test from 'node:test';
import {cardLines,titleRows} from '../apps/web/lib/nautical-title.mjs';

test('the card and the sheet show the stored title, including zero passengers',()=>{
 const vessel={capacity:null,technical_profile:{vessel_type:'Lancha',length_m:'7.30',passenger_limit:'0',engine_count:'1',motor_1_brand:'SUZUKI',motor_1_power_hp:'90.00',title_expiry:'2028-07-31',manufacturer:''}};
 assert.deepEqual(cardLines(vessel),{identity:['Lancha'],measure:['7,30 m','0 passageiros','1 motor']});
 const rows=Object.fromEntries(titleRows(vessel));
 assert.equal(rows['Comprimento'],'7,30 m');
 assert.equal(rows['Passageiros'],'0');
 assert.equal(rows['Marca do motor 1'],'SUZUKI');
 assert.equal(rows['Validade do título'],'31/07/2028');
 assert.equal(rows['Potência do motor 1'],'90,00 HP');
 assert.equal(rows['Fabricante'],undefined);
});

test('an empty title stays empty',()=>{
 assert.deepEqual(cardLines({capacity:null,technical_profile:{}}),{identity:[],measure:[]});
 assert.deepEqual(titleRows({capacity:null,technical_profile:{}}),[]);
});
