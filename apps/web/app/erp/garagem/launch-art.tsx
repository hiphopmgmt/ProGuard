'use client';

import {memo, useEffect, useRef, useState} from 'react';
import type {LaunchStamp} from './models.mjs';

type View = 'map' | 'three' | 'side';
type Layers = {width:number;height:number;data:Uint8ClampedArray};
type Paint = {hull:string;panel:string};
const textures = new Map<View,Promise<Layers>>();
const pictures = new Map<string,Promise<string>>();

// Each WebP stacks fixed lighting, upper contribution and lower contribution.
// Decode once per camera. Everything outside the two masks stays untouched.
function layers(view:View) {
  const existing=textures.get(view);
  if(existing)return existing;
  const image=new Image();
  image.src='/garage-dayboat/'+view+'.webp';
  const task=image.decode().then(()=>{
    const canvas=document.createElement('canvas');
    canvas.width=image.naturalWidth;
    canvas.height=image.naturalHeight;
    const ctx=canvas.getContext('2d');
    if(!ctx||canvas.height%3)throw Error('Invalid texture');
    ctx.drawImage(image,0,0);
    const {data}=ctx.getImageData(0,0,canvas.width,canvas.height);
    return {data,width:canvas.width,height:canvas.height/3};
  }).catch(error=>{textures.delete(view);throw error;});
  textures.set(view,task);
  return task;
}

function draw(canvas:HTMLCanvasElement,source:Layers,{hull,panel}:Paint) {
  const {width,height,data}=source;
  const size=width*height*4;
  const rgb=(hex:string)=>[1,3,5].map(i=>parseInt(hex.slice(i,i+2),16)/255);
  const upper=rgb(hull),lower=rgb(panel);
  canvas.width=width;
  canvas.height=height;
  const ctx=canvas.getContext('2d');
  if(!ctx)throw Error('Canvas unavailable');
  const pixels=new ImageData(data.slice(0,size),width,height);
  for(let i=0;i<size;i+=4){
    const a=data[i+size],b=data[i+2*size];
    if(a<5&&b<5)continue;
    for(let j=0;j<3;j++)pixels.data[i+j]+=a*upper[j]+b*lower[j];
  }
  ctx.putImageData(pixels,0,0);
}

function mapPicture(paint:Paint){
  const key=paint.hull+paint.panel;
  const hit=pictures.get(key);
  if(hit)return hit;
  const task=layers('map').then(texture=>{
    const canvas=document.createElement('canvas');
    draw(canvas,texture,paint);
    return canvas.toDataURL('image/png');
  }).catch(error=>{pictures.delete(key);throw error;});
  if(pictures.size>=32)pictures.delete(pictures.keys().next().value!);
  pictures.set(key,task);
  return task;
}

export const LaunchImage=memo(function LaunchImage({stamp}:{stamp:LaunchStamp}){
  const {hull,panel,x,y,w,h,opacity,facing}=stamp;
  const [url,setUrl]=useState('');
  useEffect(()=>{
    let live=true;
    mapPicture({hull,panel}).then(value=>{if(live)setUrl(value);}).catch(()=>{if(live)setUrl('');});
    return ()=>{live=false;};
  },[hull,panel]);
  return <g opacity={opacity} transform={facing<0?'translate('+(x+w)+' '+y+') scale(-1 1)':'translate('+x+' '+y+')'}>
    {url?<image href={url} width={w} height={h}/>:<path transform={'scale('+w/100+' '+h/40+')'} d="M4 6 Q74 -2 98 18 Q74 42 4 34Z" fill={hull}/>}
  </g>;
});

export function LaunchPreview({view,hull,panel}:{view:View}&Paint){
  const ref=useRef<HTMLCanvasElement>(null);
  const [failed,setFailed]=useState(false);
  useEffect(()=>{
    let live=true,frame=0;
    layers(view).then(texture=>{
      if(!live)return;
      frame=requestAnimationFrame(()=>{
        if(!ref.current)return;
        try{draw(ref.current,texture,{hull,panel});setFailed(false);}
        catch{setFailed(true);}
      });
    }).catch(()=>{if(live)setFailed(true);});
    return ()=>{live=false;cancelAnimationFrame(frame);};
  },[view,hull,panel]);
  return <div className="gd-launch-art">
    <canvas ref={ref} role="img" aria-label="Prévia da pintura lateral da lancha"/>
    {failed&&<span role="alert">Não foi possível carregar a prévia.</span>}
  </div>;
}
