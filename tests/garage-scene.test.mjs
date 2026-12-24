import {test} from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {
  paintOf, launchPaint, jetPaint, jetOverride, kindOf, stageLabel, heatStep, baySummary, luminance, hexToRgb,
  meshStats, craftMesh, culledCount, renderCraft,
  arrangeSlots, composeScene, clampPan, panToCenter, clampZoom, jetPicture,
} from '../apps/web/app/erp/garagem/models.mjs';

const slot = (code, block, extra = {}) => ({
  code, block, occupied: false, name: null, vessel_type: null, hull_color: null,
  stage: null, heat: 0, warning: false, restricted: false, ...extra,
});

test('unknown paint stays neutral and known Portuguese shades resolve', () => {
  for (const value of [null, undefined, '', '   ', 'desconhecida', 'sem cor', 'N/A', 'personalizada', 'cor especial']) {
    const paint = paintOf(value);
    assert.equal(paint.neutral, true, String(value));
    assert.ok(luminance(paint.hull) > 0.75);
  }
  const navy = paintOf('Azul marinho');
  assert.equal(navy.neutral, false);
  assert.ok(luminance(navy.hull) < 0.25);
  const lime = paintOf('Verde-limão');
  assert.ok(lime.hull.startsWith('#') && luminance(lime.hull) > 0.45);
  const orange = paintOf('laranja');
  assert.equal(orange.neutral, false);
  assert.ok(luminance(paintOf('branco').hull) > 0.9);
  assert.ok(luminance(paintOf('preto').hull) < 0.16);
  assert.equal(paintOf('grafite').neutral, false);
  assert.ok(luminance(paintOf('turquesa').hull) > 0.25);
  assert.ok(luminance(paintOf('vinho').hull) < 0.25);
  assert.ok(luminance(paintOf('azul claro').hull) > luminance(paintOf('azul escuro').hull));
  assert.equal(paintOf('#112233').hull, '#112233');
  assert.equal(paintOf('#112233').accent, null);
  assert.equal(paintOf('furta-cor').neutral, true);
  const split = paintOf('Branco e azul');
  assert.ok(luminance(split.hull) > 0.9);
  assert.equal(split.accent, paintOf('azul').hull);
  const reversed = paintOf('Azul e branco');
  assert.equal(reversed.hull, paintOf('azul').hull);
  assert.equal(reversed.accent, paintOf('branco').hull);
  assert.equal(paintOf('Azul marinho').accent, null);
  const yellow = jetPaint('amarelo');
  assert.equal(yellow.hull, paintOf('amarelo').hull);
  assert.equal(yellow.panel, yellow.hull);
  assert.equal(yellow.seat, '#1c1f25');
  const band = jetPaint('Branco e azul');
  assert.equal(band.panel, paintOf('azul').hull);
  const custom = jetPaint('amarelo', {panel: '#102a43', seat: 'nope', hood: '#112233'});
  assert.equal(custom.panel, '#102a43');
  assert.equal(custom.hood, '#112233');
  assert.equal(custom.seat, yellow.seat);
  assert.equal(jetOverride({hull: 'azul'}), null);
  assert.deepEqual(jetOverride({hull: 'azul', panel: '#AABBCC'}), {panel: '#aabbcc'});
  const neutral = jetPaint('');
  assert.equal(neutral.neutral, true);
  assert.equal(jetPaint('', {hull: '#336699'}).neutral, false);
});

test('classifies jet ski, boat and catamaran', () => {
  assert.equal(kindOf('Jet ski'), 'jetski');
  assert.equal(kindOf('jet-ski'), 'jetski');
  assert.equal(kindOf('Moto aquática'), 'jetski');
  assert.equal(kindOf('Lancha'), 'boat');
  assert.equal(kindOf('Veleiro'), 'boat');
  assert.equal(kindOf('Catamarã'), 'catamaran');
  assert.equal(kindOf(''), 'unknown');
  assert.equal(kindOf(null), 'unknown');
  assert.equal(kindOf('tipo livre'), 'unknown');
});

test('labels movement stages without inventing a vacancy', () => {
  assert.equal(stageLabel('stored'), 'Guardada');
  assert.equal(stageLabel('requested'), 'Solicitada');
  assert.equal(stageLabel('preparing'), 'Preparando');
  assert.equal(stageLabel('ready'), 'Pronta');
  assert.equal(stageLabel('navigating'), 'Navegando');
  assert.equal(stageLabel('ascending'), 'Subida');
  assert.equal(stageLabel('returned'), 'Retornada');
  assert.equal(stageLabel(null), '');
  assert.equal(heatStep(-2), 0);
  assert.equal(heatStep(3.2), 3);
  assert.equal(heatStep(9), 4);
});

test('summary names warnings instead of relying on color', () => {
  const text = baySummary(slot('A1', 'A', {
    occupied: true, name: 'Atlântico', vessel_type: 'Lancha', stage: 'navigating', warning: true, restricted: true, heat: 4,
  }), {heat: true, selected: true, highlighted: true});
  assert.match(text, /A1/);
  assert.match(text, /Atlântico/);
  assert.match(text, /Navegando/);
  assert.match(text, /alerta/);
  assert.match(text, /restrita/);
  assert.match(text, /uso 4/);
  assert.match(baySummary(slot('B2', 'B')), /livre/);
});

test('meshes are local, detailed and culled', () => {
  const jet = meshStats('jetski');
  const boat = meshStats('boat');
  const cat = meshStats('catamaran');
  assert.ok(jet.length > 2.8 && jet.length < 4.2);
  assert.ok(boat.length > jet.length + 2);
  assert.ok(cat.beam > boat.beam + 0.4);
  assert.ok(['seat', 'hull', 'hood', 'panel', 'rubber', 'traction'].every((mat) => jet.materials.includes(mat)));
  assert.ok(jet.beam > 0.9 && jet.beam < 1.7);
  assert.ok(jet.height > 0.7 && jet.height < 1.6);
  const pts = craftMesh('jetski').flatMap((face) => face.pts);
  const xs = pts.map((p) => p[0]);
  const minX = Math.min(...xs);
  const maxX = Math.max(...xs);
  const widthOf = (pred) => {
    const zs = pts.filter(pred).map((p) => p[2]);
    return Math.max(...zs) - Math.min(...zs);
  };
  const stern = widthOf((p) => p[0] < minX + 0.4);
  const bow = widthOf((p) => p[0] > maxX - 0.35);
  assert.ok(stern > 0.85, 'square swim platform');
  assert.ok(bow > 0.65 && stern > bow * 1.25, 'bow is narrower than the transom');
  assert.ok(boat.materials.includes('glass') && boat.materials.includes('upholstery') && boat.materials.includes('wood'));
  assert.ok(cat.materials.includes('glass'));
  for (const kind of ['jetski', 'boat', 'catamaran', 'unknown']) {
    const culled = culledCount(kind);
    assert.ok(culled.vis > 30 && culled.vis < culled.all, kind);
  }
});

test('paired blocks face the aisle and scale with the slot count', () => {
  const plan = arrangeSlots([
    slot('A10', 'A', {occupied: true, vessel_type: 'Jet ski', hull_color: 'amarelo'}),
    slot('A2', 'A', {occupied: true, vessel_type: 'Moto aquática'}),
    slot('B1', 'B'),
    slot('B2', 'B', {occupied: true, vessel_type: 'Lancha', restricted: true, hull_color: 'azul marinho'}),
  ], true);
  const sideA = plan.columns.filter((column) => column.block === 'A');
  const sideB = plan.columns.filter((column) => column.block === 'B');
  assert.equal(sideA.length, 2);
  assert.equal(sideB.length, 1);
  assert.deepEqual(sideA.flatMap((column) => column.slots.map((item) => item.code)).sort(), ['A10', 'A2']);
  assert.deepEqual(sideB[0].slots.map((item) => item.code), ['B1', 'B2']);
  for (const column of plan.columns) {
    for (const bay of column.slots) {
      assert.ok(Math.abs(bay.bowX - column.xAisle) < Math.abs(bay.sternX - column.xAisle));
    }
  }
  const filled = arrangeSlots([
    ...Array.from({length: 8}, (_, i) => slot('A' + (i + 1), 'A', {occupied: true, vessel_type: 'Jet ski'})),
    ...Array.from({length: 8}, (_, i) => slot('B' + (i + 1), 'B', {occupied: true, vessel_type: 'Jet ski'})),
  ], true);
  assert.equal(filled.columns.filter((column) => column.block === 'A').length, 2);
  assert.equal(filled.columns.filter((column) => column.block === 'B').length, 2);
  assert.equal(arrangeSlots(filled.columns.flatMap((column) => column.slots), true, true).columns.length, 2);
  const jets = arrangeSlots([slot('A1', 'A'), slot('A2', 'A')], true);
  const many = arrangeSlots(Array.from({length: 8}, (_, i) => slot('A' + (i + 1), 'A')), true);
  assert.ok(many.world.z1 - many.world.z0 > jets.world.z1 - jets.world.z0);
  assert.equal(arrangeSlots([], true).empty, true);
  assert.equal(arrangeSlots([], true).columns.length, 0);
});

test('a boat bay is deeper than a jet bay and empty floors invent nothing', () => {
  const jets = arrangeSlots([slot('A1', 'A', {occupied: true, vessel_type: 'Jet ski'})], true);
  const boats = arrangeSlots([slot('C1', 'C', {occupied: true, vessel_type: 'Catamarã'})], false);
  assert.ok(boats.columns[0].depth > jets.columns[0].depth);
  assert.ok(boats.columns[0].pitch > jets.columns[0].pitch);
  const mixed = arrangeSlots([
    slot('C1', 'C', {occupied: true, vessel_type: null, name: 'Sem tipo'}),
    slot('C2', 'C'),
  ], false);
  assert.equal(mixed.columns[0].slots[0].kind, 'unknown');
  assert.equal(mixed.columns[0].slots[1].kind, 'empty');
});

test('projection stays finite, frames every bay and keeps codes', () => {
  const slots = [
    slot('A1', 'A', {occupied: true, vessel_type: 'Jet ski', hull_color: 'ciano', name: 'Raio', stage: 'ready', warning: true}),
    slot('A2', 'A'),
    slot('B1', 'B', {occupied: true, vessel_type: 'Lancha', hull_color: 'azul marinho', restricted: true, heat: 3}),
    slot('B2', 'B', {occupied: true, vessel_type: 'Catamarã', hull_color: 'branco'}),
  ];
  const scene = composeScene(slots, true, 1100, 680, {heat: true});
  assert.equal(scene.bays.length, 4);
  assert.ok(scene.width >= 1100 && scene.height >= 680);
  const paths = [...scene.ground, ...scene.shadows, ...scene.solids];
  assert.ok(paths.length > 50);
  for (const path of paths) {
    assert.equal(path.d.includes('NaN'), false);
    assert.equal(Number.isFinite(path.opacity), true);
    assert.match(path.fill, /#|@floor/);
  }
  assert.ok(scene.solids.some((path) => path.opacity < 0.95));
  const boat = scene.bays.find((bay) => bay.code === 'B1');
  const empty = scene.bays.find((bay) => bay.code === 'A2');
  assert.equal(boat.restricted, true);
  assert.equal(boat.occupied, true);
  assert.equal(empty.occupied, false);
  assert.equal(empty.kind, 'empty');
  const navy = composeScene([slot('A1', 'A', {occupied: true, vessel_type: 'Jet ski', hull_color: 'azul marinho'})], false, 800, 600);
  const plain = composeScene([slot('A1', 'A', {occupied: true, vessel_type: 'Jet ski', hull_color: 'não informado'})], false, 800, 600);
  const yellow = composeScene([slot('A1', 'A', {occupied: true, vessel_type: 'Jet ski', hull_color: 'amarelo'})], false, 800, 600);
  const painted = yellow.solids.filter((path) => luminance(path.fill) > 0.45).length;
  const dark = yellow.solids.filter((path) => luminance(path.fill) < 0.22).length;
  assert.ok(painted > dark);
  const twoTone = composeScene([slot('A1', 'A', {occupied: true, vessel_type: 'Jet ski', hull_color: 'Branco e azul'})], false, 800, 600);
  assert.ok(twoTone.solids.some((path) => luminance(path.fill) > 0.75));
  assert.ok(twoTone.solids.some((path) => luminance(path.fill) < 0.35 && luminance(path.fill) > 0.05));
  const customPanel = composeScene([slot('A1', 'A', {occupied: true, vessel_type: 'Jet ski', hull_color: 'amarelo', paint: {panel: '#102a43'}})], false, 800, 600);
  const customFills = customPanel.solids.map((path) => path.fill);
  assert.ok(customFills.some((fill) => {
    const [r, g, b] = hexToRgb(fill);
    return b > r + 25 && b > g && luminance(fill) < 0.35;
  }));
  assert.equal(composeScene([slot('A1', 'A', {occupied: true, vessel_type: 'Jet ski', hull_color: 'amarelo', paint: {panel: 'azul'}})], false, 800, 600).solids.map((path) => path.fill).join(), yellow.solids.map((path) => path.fill).join());
  const side = renderCraft('jetski', {document: '#3ecfe0', paint: {panel: '#f5f7fb', seat: '#49d4e4', hood: '#35c6da'}}, 720, 300, 'side');
  assert.ok(side.paths.length > 80);
  assert.ok(side.paths.every((path) => path.d.includes('NaN') === false && Number.isFinite(path.opacity)));
  assert.ok(side.paths.some((path) => luminance(path.fill) > 0.9));
  assert.ok(side.paths.some((path) => {
    const [r, g, b] = hexToRgb(path.fill);
    return g > 140 && b > 150 && r < 170;
  }));
  assert.equal(renderCraft('jetski', '#3ecfe0', 720, 300, 'three').paths.length > 80, true);
  const navyFills = new Set(navy.solids.map((path) => path.fill));
  const plainFills = new Set(plain.solids.map((path) => path.fill));
  assert.ok([...navyFills].some((fill) => !plainFills.has(fill)));
  const centered = panToCenter(scene.width / 2, scene.height / 2, 1100, 680, scene.width, scene.height, 1);
  assert.equal(centered.x, 0);
  assert.equal(centered.y, 0);
  const shifted = panToCenter(scene.width / 2 + 80, scene.height / 2, 1100, 680, scene.width, scene.height, 1.5);
  assert.ok(shifted.x < 0);
  const bounded = clampPan(5000, -5000, 800, 600, 900, 700, 1);
  assert.ok(Math.abs(bounded.x) < 2000 && Math.abs(bounded.y) < 2000);
  assert.equal(clampZoom(4), 2);
  assert.equal(clampZoom(0.1), 0.6);
});

test('a fitted floor stays centered and phone layouts keep the desktop columns',()=>{
  assert.deepEqual(clampPan(-210,120,360,500,360,500,1),{x:0,y:0});
  const slots=['A','B'].flatMap(block=>Array.from({length:8},(_,i)=>slot(block+(i+1),block)));
  for (const width of [320,390,768,1200]) {
    const layout=composeScene(slots,true,width,520);
    assert.equal(layout.columns.filter((column) => column[0]?.startsWith('A')).length, 2);
    assert.equal(layout.columns.filter((column) => column[0]?.startsWith('B')).length, 2);
    assert.ok(layout.width<=width+.01);
    assert.equal(new Set(layout.columns.flat()).size,slots.length);
    for(const bay of layout.bays) assert.ok(bay.label.x>=0 && bay.label.x<=layout.width);
  }
});

test('a twenty-row jet floor stamps the full model instead of rebuilding every face', () => {
  const colors = ['amarelo', 'azul', 'vermelho', 'verde', 'laranja', 'turquesa', 'branco e azul', 'vinho'];
  const slots = ['A', 'B'].flatMap((block) => Array.from({length: 40}, (_, i) => slot(block + (i + 1), block, {
    occupied: true, vessel_type: 'Jet ski', hull_color: colors[i % colors.length], name: colors[i % colors.length] + ' ' + block + (i + 1),
  })));
  const started = Date.now();
  const scene = composeScene(slots, true, 1100, 680, {heat: false});
  assert.ok(Date.now() - started < 800);
  assert.equal(scene.bays.length, 80);
  assert.equal(scene.stamps.length, 80);
  assert.ok(scene.stamps.every((stamp) => stamp.w > 2 && stamp.h > 2));
  assert.ok(new Set(scene.stamps.map((stamp) => stamp.key)).size > 6);
  assert.equal(scene.columns.filter((column) => column[0]?.startsWith('A')).length, 2);
  assert.ok(scene.columns.filter((column) => column[0]?.startsWith('A')).every((column) => column.length === 20));
  assert.ok(scene.solids.length < 50);
  const picture = jetPicture('amarelo');
  assert.ok(picture.paths.length > 400);
  assert.equal(jetPicture('amarelo'), picture);
});

test('a navigating jet is drawn fainter than one that is still in the bay', () => {
  const base = {occupied: true, vessel_type: 'Jet ski', hull_color: 'amarelo', owner_name: 'João Alves'};
  const stored = composeScene([slot('A1', 'A', {...base, stage: 'stored'})], false, 800, 600);
  const away = composeScene([slot('A1', 'A', {...base, stage: 'navigating'})], false, 800, 600);
  const peak = (scene) => Math.max(...scene.solids.map((path) => path.opacity));
  assert.ok(peak(away) < peak(stored) * 0.5);
  assert.match(baySummary(slot('A1', 'A', {...base, stage: 'navigating'})), /João/);
  const fleet = ['A', 'B'].flatMap((block) => Array.from({length: 5}, (_, i) => slot(block + (i + 1), block, {
    occupied: true, vessel_type: 'Jet ski', hull_color: 'azul', stage: block === 'A' && i === 0 ? 'navigating' : 'stored',
  })));
  const stamped = composeScene(fleet, true, 1100, 680);
  assert.equal(stamped.stamps.find((stamp) => stamp.opacity < 1)?.opacity, 0.34);
  assert.ok(stamped.stamps.filter((stamp) => stamp.opacity === 1).length >= 8);
});

test('scene sources stay local', () => {
  for (const file of ['apps/web/app/erp/garagem/models.mjs', 'apps/web/app/erp/garagem/scene.tsx', 'apps/web/app/erp/garagem/scene.css']) {
    const source = fs.readFileSync(new URL('../' + file, import.meta.url), 'utf8');
    assert.equal(/https?:|webgl|three\.js|from 'three'|from "three"/i.test(source), false, file);
  }
});

test('Jet Sport uses the registered paint in both A and B', () => {
  for (const block of ['A', 'B']) {
    const render = hull_color => composeScene([
      slot(block + '1', block, {occupied: true, vessel_type: 'Jet ski', hull_color}),
    ], false, 800, 600).solids.map(path => path.fill);
    assert.notDeepEqual(render('vermelho'), render('azul'));
  }
});

test('white deck never paints through the dark foot pads on either side of the aisle', () => {
  const {solids} = composeScene(['A', 'B'].map(block => slot(block+'1', block,
    {occupied: true, vessel_type: 'Jet ski', hull_color: 'branco'})), true, 1400, 800);
  const faces = solids.flatMap(({d, fill}) => d.split('M').slice(1).map(path => ({
    fill, pts: path.replace(/Z$/, '').split('L').map(pair => pair.trim().split(' ').map(Number)),
  })));
  const points = faces.flatMap(face => face.pts);
  const xs = points.map(p => p[0]), ys = points.map(p => p[1]);
  const left = Math.min(...xs), right = Math.max(...xs);
  const y = Math.min(...ys) + 0.78 * (Math.max(...ys) - Math.min(...ys));
  // Sample the final visible fill, not merely the presence of a dark path.
  for (const side of [1, -1]) {
    for (const t of [0.07, 0.09, 0.11, 0.13, 0.15]) {
      const x = (side === 1 ? left : right) + side * t * (right - left);
      const top = faces.findLast(({pts}) => pts.reduce((inside, [a,b], i) => {
        const [c,d] = pts[(i+1) % pts.length];
        return (b > y) !== (d > y) && x < a + (c-a)*(y-b)/(d-b) ? !inside : inside;
      }, false));
      assert.ok(top && luminance(top.fill) < 0.3, 'continuous foot pad');
    }
  }
});

test('launch uses registered hull paint while preserving fixed fittings and existing bays', () => {
  const scene = (hull_color, vessel_type = 'Lancha') => composeScene([
    slot('C1','C',{occupied:true, vessel_type, hull_color})
  ], false, 1100, 680);
  const blue = scene('azul marinho'), red = scene('vermelho');
  assert.deepEqual(blue.bays, red.bays);
  assert.equal(blue.launches.length,1);
  assert.equal(blue.launches[0].hull,paintOf('azul marinho').hull);
  assert.equal(red.launches[0].hull,paintOf('vermelho').hull);
  assert.equal(scene('azul marinho','Veleiro').launches.length,0);
  const registered = launchPaint('branco e azul');
  assert.notEqual(registered.hull, registered.panel);
  assert.deepEqual(launchPaint('branco e azul',{hull:'bad'}),registered);
  assert.deepEqual(launchPaint('branco e azul',{hull:'#10365e'}),{hull:'#10365e',panel:'#10365e'});
});

test('launch map uses one lightweight image per occupied bay and faces the aisle',()=>{
  const paint={hull:'#123456',panel:'#abcdef'};
  const fleet=Array.from({length:60},(_,i)=>slot('C'+(i+1),'C',{
    occupied:true,vessel_type:'Lancha',paint,stage:i===0?'navigating':'stored'
  }));
  for(const [width,height] of [[390,440],[1366,780]]){
    const scene=composeScene(fleet,false,width,height);
    assert.equal(scene.solids.length,0);
    assert.equal(scene.launches.length,60);
    assert.equal(scene.launches.filter(s=>s.opacity===.34).length,1);
    assert.deepEqual(new Set(scene.launches.map(s=>s.facing)),new Set([1,-1]));
    for(const {x,y,w,h,hull,panel} of scene.launches){
      assert.deepEqual({hull,panel},paint);
      assert.ok(w>0&&h>0&&x>=0&&y>=0&&x+w<=scene.width&&y+h<=scene.height);
    }
  }
  for(const view of ['map','three','side']){
    const file=fs.readFileSync(new URL('../apps/web/public/garage-dayboat/'+view+'.webp',import.meta.url));
    assert.equal(file.toString('ascii',8,12),'WEBP');
    assert.ok(file.length<(view==='map'?40000:80000));
  }
});

test('phone overview fits long uneven rows and the external jet block',()=>{
 const slots=['A','B','JET-FORA'].flatMap((block,k)=>Array.from({length:[24,25,1][k]},(_,i)=>slot(block+(i+1),block,{occupied:k!==0||i<16,vessel_type:'Jet ski',hull_color:'azul'})));
 for(const width of [320,375,390,430]){
 const scene=composeScene(slots,true,width,440);
 assert.equal(scene.stamps.length,42);
 assert.equal(scene.bays.length,50);
 assert.ok(scene.width<=width+.01&&scene.height<=440.01);
 for(const jet of scene.stamps)assert.ok(jet.x>=0&&jet.y>=0&&jet.x+jet.w<=width&&jet.y+jet.h<=440);
 }
});

test('A and B keep two lanes per side on phones and on desktop',()=>{
  const slots=['A','B'].flatMap(block=>Array.from({length:9},(_,i)=>slot(block+(i+1),block,{occupied:true,vessel_type:'Jet ski'})));
  for(const [width,height,phone] of [[320,510,false],[390,620,false],[560,510,false],[844,390,true],[932,430,true],[1100,680,false]]){
    const {columns,bays}=composeScene(slots,true,width,height,{phone});
    assert.equal(bays.length,slots.length);
    assert.equal(columns.length,4);
    for(const block of ['A','B']){
      const lanes=columns.filter(c=>c[0]?.startsWith(block));
      assert.equal(lanes.length,2);
      assert.deepEqual(lanes.flat().sort(),slots.filter(s=>s.block===block).map(s=>s.code).sort());
    }
  }
});
