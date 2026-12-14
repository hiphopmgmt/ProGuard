import {readVesselDocument} from './nautical-document.mjs';
export type VesselRead={name:string;registration:string;vessel_type:string;manufacturer:string;model:string;build_year:string;capacity:string;hull_number:string;regulatory_regime:string;owner_name:string;owner_phone:string;owner_email:string};
export async function scanVesselDocument(file:File,progress:(label:string)=>void):Promise<VesselRead>{
 if(file.size===0||file.size>10*1024*1024)throw Error('Use um documento de até 10 MB.');
 const bytes=await file.arrayBuffer();
 const ext=file.name.split('.').at(-1)?.toLowerCase();
 let source='';
 if(ext==='pdf'){
  progress('Lendo o PDF neste aparelho…');
  const pdfjs=await import('pdfjs-dist');
  pdfjs.GlobalWorkerOptions.workerSrc='/finance-assets/pdf.worker.min.mjs';
  const task=pdfjs.getDocument({data:new Uint8Array(bytes),isEvalSupported:false,enableXfa:false});
  try{
   const pdf=await task.promise;
   if(pdf.numPages>5)throw Error('Envie um PDF de até cinco páginas.');
   const canvases:HTMLCanvasElement[]=[];const pages:string[]=[];
   for(let i=1;i<=pdf.numPages;i++){
    const page=await pdf.getPage(i);
    const content=await page.getTextContent();
    const text=content.items.map(item=>'str' in item?item.str+(item.hasEOL?'\n':' '):'').join('');
    if(text.trim().length>=30)pages.push(text);
    else{
     const base=page.getViewport({scale:1});
     const viewport=page.getViewport({scale:Math.min(2,2200/Math.max(base.width,base.height))});
     const canvas=document.createElement('canvas');
     canvas.width=Math.ceil(viewport.width);canvas.height=Math.ceil(viewport.height);
     await page.render({canvas,viewport}).promise;canvases.push(canvas);
    }
   }
   if(canvases.length)pages.push(await recognize(canvases,progress));
   source=pages.join('\n');
  }finally{await task.destroy();}
 }else if(['png','jpg','jpeg','webp'].includes(ext||'')){
  if(!['image/png','image/jpeg','image/webp',''].includes(file.type))throw Error('Use JPG, PNG, WEBP ou PDF.');
  const bitmap=await createImageBitmap(file);
  try{
   const scale=Math.min(1,2400/Math.max(bitmap.width,bitmap.height));
   const canvas=document.createElement('canvas');
   canvas.width=Math.max(1,Math.round(bitmap.width*scale));canvas.height=Math.max(1,Math.round(bitmap.height*scale));
   canvas.getContext('2d')!.drawImage(bitmap,0,0,canvas.width,canvas.height);
   source=await recognize([canvas],progress);
  }finally{bitmap.close();}
 }else throw Error('Use JPG, PNG, WEBP ou PDF.');
 progress('Organizando os campos…');
 return readVesselDocument(source);
}
async function recognize(images:(Blob|HTMLCanvasElement)[],progress:(label:string)=>void){
 const {createWorker}=await import('tesseract.js');
 progress('Reconhecendo o texto neste aparelho…');
 const worker=await createWorker(['por','eng'],1,{workerPath:'/finance-assets/worker.min.js',corePath:'/finance-assets/core'});
 try{const out=[];for(const image of images){const r=await worker.recognize(image);out.push(r.data.text);}return out.join('\n');}
 finally{await worker.terminate();}
}
