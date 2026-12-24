import {preparePhoto} from './nautical-photo';
import {readIntakePage,type IntakePage} from './nautical-intake.mjs';
export async function scanVesselDocument(file:File,progress:(label:string)=>void):Promise<IntakePage[]>{
 if(file.size===0)throw Error('O arquivo está vazio.');
 const bytes=await file.arrayBuffer();
 const ext=file.name.split('.').at(-1)?.toLowerCase();
 if(ext==='pdf'||file.type==='application/pdf'){
  progress('Lendo o PDF neste aparelho…');
  const pdfjs=await import('pdfjs-dist');
  pdfjs.GlobalWorkerOptions.workerSrc='/finance-assets/pdf.worker.min.mjs';
  const task=pdfjs.getDocument({data:new Uint8Array(bytes),isEvalSupported:false,enableXfa:false});
  try{
   const pdf=await task.promise;
   const canvases:HTMLCanvasElement[]=[];const reads:IntakePage[]=[];const pages:string[]=[];
   for(let i=1;i<=pdf.numPages;i++){
    const page=await pdf.getPage(i);
    const viewport=page.getViewport({scale:1});
    const content=await page.getTextContent();
    const text=content.items.map(item=>'str' in item?item.str+(item.hasEOL?'\n':' '):'').join('');
    pages.push(text);
    if(text.trim().length>=30){
     const boxes=content.items.flatMap(item=>'str' in item&&item.str.trim()?[{text:item.str,x:item.transform[4],y:viewport.height-item.transform[5],w:item.width||item.str.length*4,h:item.height||Math.abs(item.transform[3])||10}]:[]);
     const parsed=readIntakePage(text,boxes);
     if(parsed.kind!=='unknown'){reads.push(parsed);continue;}
    }
    const base=viewport;
     const painted=page.getViewport({scale:Math.min(2,2200/Math.max(base.width,base.height))});
     const canvas=document.createElement('canvas');
     canvas.width=Math.ceil(painted.width);canvas.height=Math.ceil(painted.height);
     await page.render({canvas,viewport:painted}).promise;canvases.push(canvas);
   }
   if(canvases.length)reads.push(...await recognize(canvases,progress));
   const joined=pages.join('\n');
   if(/vig[eê]ncia|seguradora|ap[oó]lice/i.test(joined)){
    const insurance=readIntakePage(joined);
    if(insurance.kind==='insurance'||insurance.fields?.insurance_expiry||insurance.fields?.insurance_start)reads.push(insurance);
   }
   progress('Organizando os campos…');
   return reads;
  }finally{await task.destroy();}
 }else if(['png','jpg','jpeg','webp'].includes(ext||'')||['image/png','image/jpeg','image/webp'].includes(file.type)){
  if(!['image/png','image/jpeg','image/webp',''].includes(file.type))throw Error('Use JPG, PNG, WEBP ou PDF.');
  const bitmap=await createImageBitmap(file);
  try{
   const longest=Math.max(bitmap.width,bitmap.height);
   const scale=longest<1800?Math.min(3,2400/longest):Math.min(1,2400/longest);
   const canvas=document.createElement('canvas');
   canvas.width=Math.max(1,Math.round(bitmap.width*scale));canvas.height=Math.max(1,Math.round(bitmap.height*scale));
   const ctx=canvas.getContext('2d')!;
   ctx.imageSmoothingQuality='high';
   ctx.drawImage(bitmap,0,0,canvas.width,canvas.height);
   const reads=await recognize([canvas],progress,true);
   progress('Organizando os campos…');
   return reads;
  }finally{bitmap.close();}
 }else throw Error('Use JPG, PNG, WEBP ou PDF.');
}
async function recognize(images:HTMLCanvasElement[],progress:(label:string)=>void,photo=false){
 const {createWorker,PSM}=await import('tesseract.js');
 progress('Reconhecendo o texto neste aparelho…');
 const worker=await createWorker(['por','eng'],1,{workerPath:'/finance-assets/worker.min.js',corePath:'/finance-assets/core',langPath:'/finance-assets',cachePath:'nautical-v1'});
 try{

  const reads:IntakePage[]=[];
  for(const original of images){
   let image=photo?preparePhoto(original):original;
   const scan=async(mode:import('tesseract.js').PSM)=>{
    await worker.setParameters({user_defined_dpi:'300',tessedit_pageseg_mode:mode});
    return worker.recognize(image,{},{text:true,blocks:true});
   };
   // Sparse segmentation keeps independent text boxes in adjacent columns.
   const enhanced=image!==original;
   let r=await scan(enhanced||image.width>image.height?PSM.SPARSE_TEXT:PSM.SINGLE_COLUMN);
   if(enhanced&&(!/embarca|inscri|vessel|construtor|propuls/i.test(r.data.text)||/habilita|carteira de amador/i.test(r.data.text))){
    image=original;
    r=await scan(PSM.SINGLE_COLUMN);
   }
   if(!enhanced&&image.width<=image.height&&/registration number|type of vessel|name of vessel/i.test(r.data.text)){
    const sparse=await scan(PSM.SPARSE_TEXT);
    if(/registration number|type of vessel|name of vessel/i.test(sparse.data.text))r=sparse;
   }
   const words=(r.data.blocks??[]).flatMap(block=>block.paragraphs.flatMap(paragraph=>paragraph.lines.flatMap(line=>line.words))).flatMap(word=>{
    const text=word.text?.trim();
    if(!text)return [];
    return [{text,x:word.bbox.x0,y:word.bbox.y0,w:Math.max(1,word.bbox.x1-word.bbox.x0),h:Math.max(1,word.bbox.y1-word.bbox.y0)}];
   });
   let page=readIntakePage(r.data.text||'',words);
   if(page.kind==='title'&&page.fields&&(!page.fields.registration||!page.fields.title_expiry||!page.fields.motor_1_power_hp||!page.fields.hull_number)){
    const recovered=await recoverTitleCells(worker,image,words,page.fields,PSM);
    if(recovered.text){
     const again=readIntakePage([r.data.text||'',recovered.text].join('\n'),[...words,...recovered.words]);
     if(again.kind==='title'&&again.fields){
      for(const [key,value] of Object.entries(again.fields))if(value&&!page.fields[key as keyof typeof page.fields])page.fields[key as keyof typeof page.fields]=value;
      if(again.fields.registration)page.fields.registration=again.fields.registration;
      if(again.fields.motor_1_serial&&page.fields.motor_1_serial&&again.fields.motor_1_serial!==page.fields.motor_1_serial&&/0/.test(again.fields.motor_1_serial))page.fields.motor_1_serial=again.fields.motor_1_serial;
     }
    }
   }
   reads.push({...page,ocr:true});
  }
  return reads;
 }finally{await worker.terminate();}
}
type ScanWord={text:string;x:number;y:number;w:number;h:number};
async function recoverTitleCells(worker:import('tesseract.js').Worker,image:HTMLCanvasElement,words:ScanWord[],fields:Record<string,string|undefined>,PSM:typeof import('tesseract.js').PSM){
 const fold=(value:string)=>value.normalize('NFD').replace(/\p{M}/gu,'').toLowerCase();
 const label=(pattern:RegExp)=>words.find(word=>pattern.test(fold(word.text)));
 const title=words.find(word=>/miuda|titulo|embarcacao/.test(fold(word.text)));
 const owner=words.find(word=>/proprietario/.test(fold(word.text)));
 const lines:string[]=[],extra:ScanWord[]=[];
 if(title&&(!fields.registration_date||!fields.title_expiry)){
  const left=Math.max(0,Math.min(...words.map(word=>word.x))-12);
  const top=Math.max(0,Math.round(title.y-title.h*8));
  const right=Math.min(image.width,Math.max(...words.map(word=>word.x+word.w))+12);
  const bottom=Math.min(image.height,Math.round(title.y+title.h*12));
  if(right-left>80&&bottom-top>60){
   const band=await readRegion(worker,image,{left,top,width:right-left,height:bottom-top},PSM,PSM.SINGLE_COLUMN);
   if(band)lines.push(band);
  }
 }
 if(title&&!fields.registration){
  const left=Math.max(0,Math.round(title.x-title.w*1.4));
  const top=Math.max(0,Math.round(title.y-title.h));
  const right=Math.min(image.width,Math.round((owner?.x||title.x+title.w*2)-8));
  const bottom=Math.min(image.height,Math.round(title.y+title.h*16));
  if(right-left>80&&bottom-top>60){
   const header=await readRegion(worker,image,{left,top,width:right-left,height:bottom-top},PSM,PSM.SINGLE_COLUMN);
   if(header)lines.push(header);
  }
 }
 const jobs:{key:string;pattern:RegExp;below:boolean;wide:number}[]=[
  {key:'motor_1_power_hp',pattern:/potencia|potência/,below:true,wide:4},
  {key:'hull_number',pattern:/chassi/,below:false,wide:8},
  {key:'hull_color',pattern:/predominante|doicasco/,below:false,wide:8},
  {key:'length_m',pattern:/comprimento/,below:false,wide:5},
  {key:'passenger_limit',pattern:/passageiros/,below:true,wide:4},
  {key:'crew_limit',pattern:/tripulante/,below:true,wide:4}
 ];
 for(const job of jobs){
  if(fields[job.key])continue;
  const anchor=label(job.pattern);
  if(!anchor)continue;
  const height=Math.max(18,Math.round(anchor.h*2.4));
  const left=Math.max(0,Math.round(anchor.x-(job.below?anchor.w*0.4:anchor.w)));
  const top=Math.max(0,Math.round(job.below?anchor.y+anchor.h*0.7:anchor.y-anchor.h*0.3));
  const width=Math.min(image.width-left,Math.round(Math.max(anchor.w*job.wide,anchor.h*job.wide*2)));
  const rectHeight=Math.min(image.height-top,job.below?height:Math.round(anchor.h*1.8));
  if(width<12||rectHeight<10)continue;
  const text=await readRegion(worker,image,{left,top,width,height:rectHeight},PSM,PSM.SINGLE_LINE);
  if(!text)continue;
  const prefix=job.key==='motor_1_power_hp'?'Potência (HP): ':job.key==='hull_number'?'Número de série do casco/chassi: ':job.key==='hull_color'?'Cor predominante do casco: ':job.key==='length_m'?'Comprimento total: ':job.key==='passenger_limit'?'Qtd. de passageiros: ':'Qtd. de tripulantes: ';
  lines.push(prefix+text);
  extra.push({text,x:left,y:top,w:width,h:rectHeight});
 }
 return {text:lines.join('\n'),words:extra};
}
async function readRegion(worker:import('tesseract.js').Worker,image:HTMLCanvasElement,rect:{left:number;top:number;width:number;height:number},PSM:typeof import('tesseract.js').PSM,mode:import('tesseract.js').PSM){
 const scale=2;
 const canvas=document.createElement('canvas');
 canvas.width=Math.max(1,Math.round(rect.width*scale));
 canvas.height=Math.max(1,Math.round(rect.height*scale));
 const ctx=canvas.getContext('2d');
 if(!ctx)return '';
 ctx.imageSmoothingEnabled=true;
 ctx.imageSmoothingQuality='high';
 ctx.filter='grayscale(1) contrast(1.45)';
 ctx.drawImage(image,rect.left,rect.top,rect.width,rect.height,0,0,canvas.width,canvas.height);
 await worker.setParameters({tessedit_pageseg_mode:mode,tessedit_char_whitelist:''});
 const result=await worker.recognize(canvas);
 return result.data.text.replace(/[ \t]+/g,' ').trim();
}
