function skin(r:number,g:number,b:number){
 return r>95&&g>40&&b>20&&r>g&&r>b&&Math.abs(r-g)>15&&r-b>15;
}

export async function licensePortrait(file:File):Promise<Blob|null>{
 if(file.type==='application/pdf'||file.name.toLowerCase().endsWith('.pdf'))return null;
 if(!file.type.startsWith('image/')&&!/\.(jpe?g|png|webp)$/i.test(file.name))return null;
 const bitmap=await createImageBitmap(file);
 try{
  const canvas=document.createElement('canvas');
  const scale=Math.min(1,900/Math.max(bitmap.width,bitmap.height));
  canvas.width=Math.max(1,Math.round(bitmap.width*scale));
  canvas.height=Math.max(1,Math.round(bitmap.height*scale));
  const ctx=canvas.getContext('2d');
  if(!ctx)return null;
  ctx.drawImage(bitmap,0,0,canvas.width,canvas.height);
  const {data,width,height}=ctx.getImageData(0,0,canvas.width,canvas.height);
  let minX=width,minY=height,maxX=0,maxY=0,hits=0;
  for(let y=0;y<height;y+=2)for(let x=0;x<width;x+=2){
   const i=(y*width+x)*4;
   if(!skin(data[i],data[i+1],data[i+2]))continue;
   hits++;minX=Math.min(minX,x);minY=Math.min(minY,y);maxX=Math.max(maxX,x);maxY=Math.max(maxY,y);
  }
  let left=Math.round(width*0.68),top=Math.round(height*0.16),right=Math.round(width*0.96),bottom=Math.round(height*0.62);
  if(hits>40&&maxX>minX&&maxY>minY){
   const padX=Math.round((maxX-minX)*0.35),padY=Math.round((maxY-minY)*0.45);
   left=Math.max(0,minX-padX);top=Math.max(0,minY-padY);right=Math.min(width,maxX+padX);bottom=Math.min(height,maxY+Math.round(padY*1.3));
  }
  const crop=document.createElement('canvas');
  const out=Math.max(160,Math.min(420,right-left,bottom-top));
  crop.width=out;crop.height=out;
  const cropCtx=crop.getContext('2d');
  if(!cropCtx)return null;
  cropCtx.fillStyle='#fff';cropCtx.fillRect(0,0,out,out);
  cropCtx.drawImage(canvas,left,top,Math.max(1,right-left),Math.max(1,bottom-top),0,0,out,out);
  const blob=await new Promise<Blob|null>(resolve=>crop.toBlob(resolve,'image/jpeg',0.86));
  return blob&&blob.size>=16&&blob.size<=350000?blob:null;
 }finally{bitmap.close();}
}

export async function portraitBase64(blob:Blob){
 const bytes=new Uint8Array(await blob.arrayBuffer());
 let binary='';
 for(const value of bytes)binary+=String.fromCharCode(value);
 return btoa(binary);
}
