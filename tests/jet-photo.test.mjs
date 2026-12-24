import test from 'node:test';
import assert from 'node:assert/strict';
import {photoPaint,validPhotoPaint} from '../apps/web/lib/jet-photo.mjs';
import {composeScene,renderCraft} from '../apps/web/app/erp/garagem/models.mjs';
import {garageData} from '../apps/web/lib/garage.mjs';

const paint={hull:'#f2f2f2',seat:'#171717',hood:'#eb381a',panel:'#fbc200'};
function sample(mirror,background) {
  const pixels=new Uint8ClampedArray(160*100*4);
  for(let y=0;y<100;y++) for(let x=0;x<160;x++){
    let color=background;
    if(x>=20&&x<140&&y>=25&&y<75){
      if(y>=60)color=paint.hull;
      else if(y>=47)color=paint.panel;
      else if(x<90)color=paint.seat;
      else if(y>=31)color=paint.hood;
    }
    const rgb=color.slice(1).match(/../g).map(hex=>parseInt(hex,16));
    pixels.set([...rgb,255],(y*160+(mirror?159-x:x))*4);
  }
  return photoPaint(pixels,160,100);
}

test('reads four materials against sky or water from either side',()=>{
  assert.deepEqual(sample(false,'#428edd'),paint);
  assert.deepEqual(sample(true,'#069bb3'),paint);
});
test('unreadable or blank images do not override document colours',()=>{
  assert.equal(photoPaint(new Uint8ClampedArray(80*80*4).fill(255),80,80),null);
  assert.equal(photoPaint(new Uint8ClampedArray(16),8,8),null);
  assert.equal(validPhotoPaint(paint),true);
  for(const p of [null,{}, {...paint,hull:'red'}, {...paint,seat:null}, {...paint,extra:1}]) assert.equal(validPhotoPaint(p),false);
});
test('the scoped garage keeps the title colour and passes the photo paint through to 3D',()=>{
  const snap={blocks:[],schedule:[],care:{},slips:[{code:'A1',block:'A',occupied:true,vessel_id:'jet',rules:{}}],
    vessels:[{vessel_id:'jet',vessel_type:'Moto aquática',hull_color:'Verde',jet_paint:paint,photo_revision:'v2'}]};
  const [slot]=garageData(snap,'admin').slips;
  assert.equal(slot.hull_color,'Verde');
  const scene=composeScene(Array.from({length:9},(_,i)=>({...slot,code:'A'+(i+1),paint:slot.jet_paint})),true,800,500);
  for(const [part,hex] of Object.entries(paint))assert.equal(scene.stamps[0].paint[part],hex);
  assert.ok(renderCraft('jetski',{paint},640,260,'three').paths.length>80);
});
