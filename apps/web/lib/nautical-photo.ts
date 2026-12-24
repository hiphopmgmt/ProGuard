// Detect ruled documents at low resolution. Vote for a rotation only when
// several long horizontal strokes agree, so a single background edge cannot win.
export function preparePhoto(source:HTMLCanvasElement){
 const sample=document.createElement('canvas');
 const ratio=Math.min(1,900/Math.max(source.width,source.height));
 const w=sample.width=Math.max(1,Math.round(source.width*ratio)),h=sample.height=Math.max(1,Math.round(source.height*ratio));
 const small=sample.getContext('2d')!;
 small.drawImage(source,0,0,w,h);
 const pixels=small.getImageData(0,0,w,h).data;
 const points:number[]=[];
 for(let y=3;y<h-3;y++)for(let x=0;x<w;x+=2){
  const i=(y*w+x)*4+1;
  if(pixels[i]<165&&Math.min(pixels[i-w*12],pixels[i+w*12])>pixels[i]+42)points.push(x,y);
 }
 let best=0,angle=0,top=0,bottom=h;
 for(let step=-40;step<=40;step++){
  const a=step*Math.PI/900,slope=Math.tan(a);
  const bins=new Uint16Array(h+2*w);
  for(let j=0;j<points.length;j+=2)bins[w+Math.round(points[j+1]-slope*(points[j]-w/2))]++;
  let score=0,lo=h,hi=0;
  for(let i=1;i<bins.length;i++){
   const votes=bins[i]+bins[i-1];
   if(votes>w*.095){score+=votes*votes;lo=Math.min(lo,i-w);hi=Math.max(hi,i-w);}
  }
  if(score>best&&hi-lo>h*.2){best=score;angle=a;top=lo;bottom=hi;}
 }
 // Keep clean digital pages on the original segmentation path.
 if(!best){
  let white=0;
  for(let i=1;i<pixels.length;i+=4)if(pixels[i]>244)white++;
  if(white>w*h*.8)return source;
 }
 const start=Math.max(0,top-h*.105),end=Math.min(h,bottom+h*.105);
 const out=document.createElement('canvas');
 out.width=source.width;out.height=Math.ceil((end-start)/ratio);
 const ctx=out.getContext('2d')!;
 ctx.fillStyle='white';ctx.fillRect(0,0,out.width,out.height);
 ctx.translate(source.width/2,source.height/2-start/ratio);
 ctx.rotate(-angle);ctx.drawImage(source,-source.width/2,-source.height/2);
 ctx.resetTransform();
 const image=ctx.getImageData(0,0,out.width,out.height),p=image.data;
 // Local paper brightness compensates for shadows, colour casts and folds.
 const stride=out.width+1,sum=new Uint32Array(stride*(out.height+1));
 for(let y=0;y<out.height;y++){
  let row=0;
  for(let x=0;x<out.width;x++){
   const i=(y*out.width+x)*4,k=y*stride+x+1;
   row+=(p[i]+2*p[i+1]+p[i+2])>>2;
   sum[k+stride]=sum[k]+row;
  }
 }
 const radius=Math.max(18,Math.round(Math.max(out.width,out.height)/50));
 for(let y=0;y<out.height;y++){
  const t=Math.max(0,y-radius),b=Math.min(out.height,y+radius+1);
  for(let x=0;x<out.width;x++){
   const l=Math.max(0,x-radius),r=Math.min(out.width,x+radius+1),i=(y*out.width+x)*4;
   const avg=(sum[b*stride+r]-sum[t*stride+r]-sum[b*stride+l]+sum[t*stride+l])/((r-l)*(b-t));
   const gray=(p[i]+2*p[i+1]+p[i+2])/4;
   p[i]=p[i+1]=p[i+2]=avg<55?255:255+(gray-avg+6)*2.25;
  }
 }
 ctx.putImageData(image,0,0);
 return out;
}
