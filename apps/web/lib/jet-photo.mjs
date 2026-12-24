// Work on a small sRGB raster. Border colours downweight water, sky and pavement.
// Sample real colours from the winning cluster instead of averaging across paint lines.
export function photoPaint(data, width, height) {
  if (width < 8 || height < 8 || data.length !== width * height * 4) return null;
  const clusters = new Map();
  const samples = [];
  for (let y=0; y<height; y++) for (let x=0; x<width; x++) {
    const i = (y*width+x)*4;
    if (data[i+3]<180) continue;
    const r=data[i], g=data[i+1], b=data[i+2];
    const key=(r>>5)*64+(g>>5)*8+(b>>5);
    const bin=clusters.get(key) ?? {count:0, edge:0, r:0, g:0, b:0};
    clusters.set(key,bin);
    const u=(x+.5)/width, v=(y+.5)/height;
    if (u<.075 || u>.925 || v<.075 || v>.925) bin.edge++;
    bin.count++;
    bin.r+=r; bin.g+=g; bin.b+=b;
    samples.push({u,v,bin});
  }
  for (const bin of clusters.values()) {
    const rgb=[bin.r,bin.g,bin.b].map(c=>Math.round(c/bin.count));
    bin.hex='#'+rgb.map(c=>c.toString(16).padStart(2,'0')).join('');
    bin.chroma=(Math.max(...rgb)-Math.min(...rgb))/255;
    bin.light=(rgb[0]*.3+rgb[1]*.6+rgb[2]*.1)/255;
    bin.foreground=1/(1+30*bin.edge/bin.count);
  }
  const body=samples.filter(p=>p.bin.foreground>.35 && p.u>.05 && p.u<.95 && p.v>.1 && p.v<.9);
  if (body.length<width*height*.035) return null;
  // Trim isolated outliers before locating the saddle, bow and lower body.
  function bounds(axis) {
    const sorted=body.map(p=>p[axis]).sort((a,b)=>a-b);
    return [.03,.97].map(q=>sorted[Math.floor(q*sorted.length)]);
  }
  const [left,right]=bounds('u'), [top,bottom]=bounds('v');
  if (right-left<.17 || bottom-top<.09) return null;
  const points=samples.map(({u,v,bin})=>({x:(u-left)/(right-left),y:(v-top)/(bottom-top),bin}))
    .filter(p=>p.x>=0 && p.x<=1 && p.y>=0 && p.y<=1);
  // Follow the local silhouette to compensate for a tilted bow or a three-quarter view.
  const columns=new Map();
  for (const {x,y,bin} of points) {
    if (bin.foreground<=.35) continue;
    const column=columns.get(x)??{min:1,max:0};
    column.min=Math.min(column.min,y);
    column.max=Math.max(column.max,y);
    columns.set(x,column);
  }
  for (const p of points) {
    const col=columns.get(p.x);
    if(col && col.max-col.min>.24) p.y=(p.y-col.min)/(col.max-col.min);
  }
  // The darker saddle usually sits behind the brighter bow. Mirror the zones as needed.
  let direction=0;
  for (const {x,y,bin} of points) {
    if (y<.42) direction+=(x-.5)*bin.foreground*(bin.chroma+bin.light-.55);
  }
  function zone(x0,x1,y0,y1,accent=false) {
    const scores=new Map();
    for (const point of points) {
      const {bin,y}=point, x=direction>=0 ? point.x : 1-point.x;
      if (x<x0 || x>x1 || y<y0 || y>y1) continue;
      const weight=bin.foreground*(1+(accent?2:.25)*bin.chroma);
      scores.set(bin,(scores.get(bin)??0)+weight);
    }
    let best=0, color=null;
    for (const [bin,score] of scores) if (score>best) { best=score; color=bin.hex; }
    return color;
  }
  const hull=zone(.12,.93,.61,.81);
  if (!hull) return null;
  return {hull, panel:zone(.18,.87,.29,.56,true)??hull, seat:zone(.18,.50,.02,.28)??'#1c1f25',
    hood:zone(.66,.93,0,.095,true)??hull};
}

export function validPhotoPaint(value) {
  return value !== null && typeof value==='object' && Object.keys(value).length===4 &&
    ['hull','panel','seat','hood'].every(k=>typeof value[k]==='string' && /^#[0-9a-f]{6}$/i.test(value[k]));
}
