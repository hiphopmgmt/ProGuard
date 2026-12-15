import test from 'node:test';
import assert from 'node:assert/strict';
import {askMary,garageData,matches,mismatch,vesselKind} from '../apps/web/lib/garage.mjs';

const snapshot={
  blocks:[{code:'A',label:'Bloco A'},{code:'C',label:'Bloco C'}],
  slips:[
    {code:'A10',block:'A',occupied:true,vessel_id:'1',finance_pending:1,trips:7},
    {code:'A2',block:'A',occupied:true,vessel_id:null},
    {code:'A1',block:'A',occupied:false,vessel_id:null},
    {code:'C2',block:'C',occupied:true,vessel_id:'2',trips:2},
    {code:'C3',block:'C',occupied:false,vessel_id:null,rules:{length_m:9}},
    {code:'C4',block:'C',occupied:false,vessel_id:null,rules:{length_m:8}},
    {code:'C5',block:'C',occupied:false,vessel_id:null}
  ],
  vessels:[
    {vessel_id:'1',name:'Pérola',owner_name:'Inês Sá',registration:'CE-1',vessel_type:'Lancha',last_use:'2026-01-01'},
    {vessel_id:'2',name:'Vento',manufacturer:'Yamaha',model:'VX',vessel_type:'Moto aquática',hull_color:'Azul',fuel_alert:true,engine_due:true},
    {vessel_id:'3',name:'Estela',vessel_type:'Lancha'}
  ],
  care:{2:{pending:3,maintenance:1,overdue:2}},schedule:[]
};
const {slips,unslotted}=garageData(snapshot,'operator');

test('snapshot differentiates free, restricted, unplaced and legacy incompatible vessels',()=>{
  assert.equal(garageData(null,'admin'),null);
  assert.equal(garageData({...snapshot,care:null},'admin'),null);
  assert.deepEqual(slips.slice(0,3).map(s=>s.code),['A1','A2','A10']);
  assert.equal(slips[0].occupied,false);
  assert.equal(slips[1].restricted,true);
  assert.equal(slips[1].name,null);
  assert.ok(slips[2].incompatible);
  assert.equal(slips[2].finance_pending,0);
  assert.equal(garageData(snapshot,'admin').slips[2].finance_pending,1);
  assert.equal(slips[2].heat,4);
  assert.equal(slips[3].hull_color,'Azul');
  assert.equal(slips[3].maintenance,1);
  assert.deepEqual(unslotted.map(s=>s.name),['Estela']);
});

test('A and B require a positive match, not just a substring',()=>{
  for(const block of ['A','B']){
    for(const type of ['Lancha','Jet boat','Sem jet ski','',null,'Barco','Catamarã']){
      assert.ok(mismatch({block},{vessel_type:type}));
    }
    for(const type of ['Jet Ski','JET-SKI','Moto aquática','moto aquatica']){
      assert.equal(mismatch({block},{vessel_type:type}),null);
    }
  }
  assert.equal(vesselKind('Catamarã'),'catamaran');
});

test('recommendations check type, all dimensions and trailer, including missing measurements',()=>{
  const rules={types:['boat'],length_m:9,height_m:3,displacement_kg:1000,beam_m:2.5,trailer:'required'};
  const vessel={vessel_type:'Lancha',length_m:'8,5',height_m:'3',beam_m:2.5,displacement_kg:950,trailer:'own'};
  assert.equal(mismatch({block:'C',rules},vessel),null);
  for(const field of ['length_m','height_m','beam_m','displacement_kg']){
    assert.ok(mismatch({rules},{...vessel,[field]:rules[field]+0.01}));
    assert.ok(mismatch({rules},{...vessel,[field]:null}));
  }
  assert.ok(mismatch({rules},{...vessel,trailer:'unknown'}));
  assert.ok(mismatch({rules},{...vessel,trailer:'none'}));
  assert.ok(mismatch({rules},{...vessel,vessel_type:'Jet ski'}));
});

test('cross-level search and Mary answer against the same scoped data, with no implied clearance',()=>{
  assert.ok(matches(slips[2],'ines perola CE-1'));
  assert.ok(matches(slips[3],'yamaha vx'));
  assert.ok(matches(slips[3],'moto aquatica'));
  assert.deepEqual(askMary('Quais vagas disponíveis para lancha de 28 pés?',slips).codes,['C3']);
  assert.deepEqual(askMary('Vagas livres',slips).codes,['A1','C3','C4','C5']);
  assert.deepEqual(askMary('Jetskis que precisam de abastecimento',slips).codes,['C2']);
  assert.deepEqual(askMary('Giro motor hoje',slips).codes,['C2']);
  assert.deepEqual(askMary('Manutenção',slips).codes,['C2']);
  assert.deepEqual(askMary('Paradas há mais de 30 dias',slips,Date.parse('2026-02-01')).codes,['A10']);
  assert.deepEqual(askMary('Paradas há mais de 30 dias',slips,Date.parse('2026-01-31')).codes,[]);
  assert.deepEqual(askMary('Cancelar operação',slips).codes,[]);
});
