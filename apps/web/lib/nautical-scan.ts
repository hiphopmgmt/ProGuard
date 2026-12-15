import {mergeVesselReads,readVesselDocument,readVesselLayout} from './nautical-document.mjs';
export type VesselRead={name:string;registration:string;vessel_type:string;manufacturer:string;model:string;build_year:string;capacity:string;hull_number:string;regulatory_regime:string;owner_name:string;owner_phone:string;owner_email:string;length_m:string;beam_m:string;gross_tonnage:string;passenger_limit:string;crew_limit:string;engine_count:string;propulsion:string;hull_material:string;navigation_area:string;activity:string;title_expiry:string;registration_date:string;jurisdiction:string;motor_1_brand:string;motor_1_serial:string;motor_2_brand:string;motor_2_serial:string;motor_3_brand:string;motor_3_serial:string;motor_4_brand:string;motor_4_serial:string};
export async function scanVesselDocument(file:File,progress:(label:string)=>void):Promise<VesselRead>{
 if(file.size===0||file.size>10*1024*1024)throw Error('Use um documento de até 10 MB.');
 const bytes=await file.arrayBuffer();
 const ext=file.name.split('.').at(-1)?.toLowerCase();
 if(ext==='pdf'){
  progress('Lendo o PDF neste aparelho…');
  const pdfjs=await import('pdfjs-dist');
  pdfjs.GlobalWorkerOptions.workerSrc='/finance-assets/pdf.worker.min.mjs';
  const task=pdfjs.getDocument({data:new Uint8Array(bytes),isEvalSupported:false,enableXfa:false});
  try{
   const pdf=await task.promise;
   if(pdf.numPages>5)throw Error('Envie um PDF de até cinco páginas.');
   const canvases:HTMLCanvasElement[]=[];const reads:VesselRead[]=[];
   for(let i=1;i<=pdf.numPages;i++){
    const page=await pdf.getPage(i);
    const viewport=page.getViewport({scale:1});
    const content=await page.getTextContent();
    const text=content.items.map(item=>'str' in item?item.str+(item.hasEOL?'\n':' '):'').join('');
    if(text.trim().length>=30){
     const boxes=content.items.flatMap(item=>'str' in item&&item.str.trim()?[{text:item.str,x:item.transform[4],y:viewport.height-item.transform[5],w:item.width||item.str.length*4,h:item.height||Math.abs(item.transform[3])||10}]:[]);
     reads.push(readVesselLayout(boxes));
    }else{
     const base=viewport;
     const painted=page.getViewport({scale:Math.min(2,2200/Math.max(base.width,base.height))});
     const canvas=document.createElement('canvas');
     canvas.width=Math.ceil(painted.width);canvas.height=Math.ceil(painted.height);
     await page.render({canvas,viewport:painted}).promise;canvases.push(canvas);
    }
   }
   if(canvases.length)reads.push(...await recognize(canvases,progress));
   progress('Organizando os campos…');
   return mergeVesselReads(reads);
  }finally{await task.destroy();}
 }else if(['png','jpg','jpeg','webp'].includes(ext||'')){
  if(!['image/png','image/jpeg','image/webp',''].includes(file.type))throw Error('Use JPG, PNG, WEBP ou PDF.');
  const bitmap=await createImageBitmap(file);
  try{
   const longest=Math.max(bitmap.width,bitmap.height);
   const scale=longest<1800?Math.min(3,2200/longest):Math.min(1,2400/longest);
   const canvas=document.createElement('canvas');
   canvas.width=Math.max(1,Math.round(bitmap.width*scale));canvas.height=Math.max(1,Math.round(bitmap.height*scale));
   const ctx=canvas.getContext('2d')!;
   if(scale>1)ctx.filter='grayscale(1) contrast(1.35)';
   ctx.drawImage(bitmap,0,0,canvas.width,canvas.height);
   const reads=await recognize([canvas],progress);
   progress('Organizando os campos…');
   return mergeVesselReads(reads);
  }finally{bitmap.close();}
 }else throw Error('Use JPG, PNG, WEBP ou PDF.');
}
async function recognize(images:(Blob|HTMLCanvasElement)[],progress:(label:string)=>void){
 const {createWorker,PSM}=await import('tesseract.js');
 progress('Reconhecendo o texto neste aparelho…');
 const worker=await createWorker(['por','eng'],1,{workerPath:'/finance-assets/worker.min.js',corePath:'/finance-assets/core'});
 await worker.setParameters({user_defined_dpi:'300',tessedit_pageseg_mode:PSM.SINGLE_COLUMN});
 try{
  const reads:VesselRead[]=[];
  for(const image of images){
   const r=await worker.recognize(image,{},{text:true,blocks:true});
   const words=(r.data.blocks??[]).flatMap(block=>block.paragraphs.flatMap(paragraph=>paragraph.lines.flatMap(line=>line.words))).flatMap(word=>{
    const text=word.text?.trim();
    if(!text)return [];
    return [{text,x:word.bbox.x0,y:word.bbox.y0,w:Math.max(1,word.bbox.x1-word.bbox.x0),h:Math.max(1,word.bbox.y1-word.bbox.y0)}];
   });
   const layout=words.length?readVesselLayout(words):null;
   reads.push(mergeVesselReads([layout,readVesselDocument(r.data.text||'')]));
  }
  return reads;
 }finally{await worker.terminate();}
}
