// Standalone browser regression against an isolated, migrated PostgreSQL database.
const {build} = require('esbuild');
const {chromium} = require('playwright');
const {Client} = require('pg');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

async function bundle() {
  const result = await build({
    stdin: {resolveDir:path.resolve(__dirname,'../apps/web/app/erp/garagem'),loader:'tsx',contents:`
      import {createRoot} from 'react-dom/client';
      import {GarageMap} from './map';
      const root=createRoot(document.querySelector('main'));
      window.refreshMap=async()=>root.render(<GarageMap initial={await window.snapshot()}/>);
      window.refreshMap();
    `},
    bundle:true, jsx:'automatic', outfile:'map.js', write:false,
    define:{'process.env.NODE_ENV':'"production"'},
    plugins:[{name:'test-boundaries',setup(b) {
      b.onResolve({filter:/^(next\/navigation|.*\/actions|\.\/drawer|.*ui\/toaster)$/},args=>({path:args.path,namespace:'stub'}));
      b.onLoad({filter:/.*/,namespace:'stub'},()=>({contents:`
        export const useRouter=()=>({refresh:()=>window.refreshMap()}),
          useToast=()=>({success:console.log,error:console.log}),
          GarageDrawer=()=> 'Drawer opened',saveSpace=window.saveMove,
          nauticalAddBlock=null,nauticalAddSlip=null,garageDetail=null;
      `}));
    }}]
  });
  return Object.fromEntries(result.outputFiles.map(file=>[path.basename(file.path),file.text]));
}

async function run(browser, files, touch) {
  const host=process.env.MARY_DISPOSABLE_PG_SOCKET;
  assert(host?.startsWith('/'),'Supply a disposable PostgreSQL socket directory');
  const db=new Client({host});
  const page=await browser.newPage({viewport:touch?{width:390,height:844}:{width:1366,height:850},hasTouch:touch,isMobile:touch});
  page.setDefaultTimeout(3500);
  const errors=[];
  page.on('pageerror',error=>errors.push(error.message));
  await db.connect();
  try {
    await db.query("set request.jwt.claims='{}'");
    const fixture=fs.readFileSync(path.join(__dirname,'garage-operations.sql'),'utf8').split('do $$')[0];
    await db.query(fixture);
    const jet='00000000-0011-4000-8000-000000000003';
    await db.query("select public.garage_move($1,'A995',1,gen_random_uuid())",[jet]);
    let saves=0;
    await page.exposeFunction('snapshot',async()=>{
      const data=(await db.query('select public.garage_snapshot() as data')).rows[0].data;
      data.slips=data.slips.filter(s=>['A995','B995'].includes(s.code));
      const free=data.slips.find(s=>!s.occupied);
      data.slips.push({...free,code:'B996',block:'B',occupied:true},{...free,code:'B997',block:'B',rules:{types:['boat']}});
      return data;
    });
    await page.exposeFunction('saveMove',async({vessel,code,version,key})=>{
      saves++;
      return (await db.query('select public.garage_move($1,$2,$3,$4) as ok',[vessel,code,version,key])).rows[0];
    });
    await page.route('**/*',route=>{
      const name=new URL(route.request().url()).pathname.slice(1);
      if(!name) return route.fulfill({contentType:'text/html',body:'<meta name="viewport" content="width=device-width,initial-scale=1"><style>*{box-sizing:border-box}body{margin:0}</style><link rel="stylesheet" href="map.css"><main></main><script src="map.js"></script>'});
      if(!files[name]) return route.abort();
      return route.fulfill({contentType:name.endsWith('.css')?'text/css':'text/javascript',body:files[name]});
    });
    await page.goto('http://localhost/');
    const bay=code=>page.locator('.gs-bay[data-code="'+code+'"]');
    await bay('A995').waitFor();
    await page.locator('.gs-view').evaluate(el=>el.scrollIntoView({block:'center'}));
    const client=await page.context().newCDPSession(page);
    async function point(code) {
      const {x,y,width,height}=await bay(code).locator('.gs-outline').boundingBox();
      return {x:x+width/2,y:y+height/2};
    }
    async function input(type,p) {
      if(touch) return client.send('Input.dispatchTouchEvent',{type:'touch'+type,touchPoints:p?[p]:[]});
      if(p) await page.mouse.move(p.x,p.y,{steps:type==='Start'?1:8});
      if(type==='Start') await page.mouse.down();
      if(type==='End') await page.mouse.up();
    }
    await input('Start',await point('A995'));
    await input('Move',await point('B995'));
    await page.locator('.gs-transfer').waitFor();
    if(touch) await input('Cancel');
    else {
      await page.keyboard.press('Escape');
      await input('End');
    }
    await page.locator('.gs-transfer').waitFor({state:'hidden'});
    assert.equal(saves,0);
    for(const code of ['B996','B997','B995']) {
      await input('Start',await point('A995'));
      await input('Move',await point(code));
      await page.locator('.gs-transfer').waitFor();
      assert.equal(await bay(code).getAttribute('data-drop'),code==='B995'?'valid':'invalid');
      await input('End');
      if(code==='B995') break;
      assert.equal(saves,0);
    }
    await page.locator('[data-code="B995"][data-draggable]').waitFor();
    await page.reload();
    await page.locator('[data-code="B995"][data-draggable]').waitFor();
    await page.locator('.gs-view').evaluate(el=>el.scrollIntoView({block:'center'}));
    await input('Start',await point('B995'));
    await input('End');
    await (touch?page.locator('.gm-preview.is-sheet'):page.getByText('Drawer opened')).waitFor();
    assert.equal(saves,1);
    assert.deepEqual(errors,[]);
    console.log(touch?'Touch passed':'Mouse passed');
  } finally {
    await page.close();
    await db.query('rollback');
    await db.end();
  }
}

(async()=>{
  const files=await bundle();
  const browser=await chromium.launch({executablePath:process.env.CHROMIUM_PATH});
  try { for(const touch of [false,true]) await run(browser,files,touch); }
  finally {await browser.close();}
})().catch(error=>{console.error(error);process.exitCode=1;});
