import {preparePhoto} from './nautical-photo';
import {readIntakePage,type IntakePage} from './nautical-intake.mjs';
export async function scanVesselDocument(file:File,progress:(label:string)=>void):Promise<IntakePage[]>{
 if(file.size===0||file.size>10*1024*1024)throw Error('Use um documento de até 10 MB.');
 const bytes=await file.arrayBuffer();
 const ext=file.name.split('.').at(-1)?.toLowerCase();
 if(ext==='pdf'||file.type==='application/pdf'){
  progress('Lendo o PDF neste aparelho…');
  const pdfjs=await import('pdfjs-dist');
  pdfjs.GlobalWorkerOptions.workerSrc='/finance-assets/pdf.worker.min.mjs';
  const task=pdfjs.getDocument({data:new Uint8Array(bytes),isEvalSupported:false,enableXfa:false});
  try{
   const pdf=await task.promise;
   if(pdf.numPages>5)throw Error('Envie um PDF de até cinco páginas.');
   const canvases:HTMLCanvasElement[]=[];const reads:IntakePage[]=[];
   for(let i=1;i<=pdf.numPages;i++){
    const page=await pdf.getPage(i);
    const viewport=page.getViewport({scale:1});
    const content=await page.getTextContent();
    const text=content.items.map(item=>'str' in item?item.str+(item.hasEOL?'\n':' '):'').join('');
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
   const page=readIntakePage(r.data.text||'',words);
   if(page.kind==='title'&&page.fields&&!page.fields.registration){
    const label=(r.data.blocks??[]).flatMap(b=>b.paragraphs.flatMap(p=>p.lines))
     .find(line=>/registration number|n[uú]mero de inscri/i.test(line.text));
    if(label){
     const {x0,x1,y0,y1}=label.bbox;
     const h=Math.max(8,y1-y0);
     const left=Math.max(0,x0-h),top=y1+1;
     const width=Math.min(image.width,x1+h)-left,height=Math.min(image.height-top,Math.ceil(2.6*h));
     if(width>0&&height>0){
      await worker.setParameters({tessedit_pageseg_mode:PSM.SINGLE_LINE});
      const retry=await worker.recognize(image,{rectangle:{left,top,width,height}});
      const value=retry.data.text.trim();
      if(/^[0-9a-z. -]+$/i.test(value)){
       const {readVesselDocument}=await import('./nautical-document.mjs');
       page.fields.registration=readVesselDocument('Inscrição: '+value).registration;
      }
     }
    }
   }
   reads.push({...page,ocr:true});
  }
  return reads;
 }finally{await worker.terminate();}
}
