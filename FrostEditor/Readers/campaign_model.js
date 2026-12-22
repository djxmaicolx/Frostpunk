'use strict';
function campaignModel(atlas){
const {sin,cos,sqrt,PI,min,max,hypot}=Math;
const unpack=s=>Uint8Array.from(atob(s),c=>c.charCodeAt(0)).buffer;
const identity=[1,0,0,0,1,0,0,0,1,0,0,0];
const matrix=m=>[...m.slice(0,3),0,...m.slice(3,6),0,...m.slice(6,9),0,...m.slice(9),1];
const colors={deposit:[.39,.42,.45],land:[.68,.78,.85],road:[.35,.37,.38],grass:[.39,.51,.36],rock:[.47,.60,.7],forest:[.26,.39,.43],pine:[.13,.32,.28],city:[.48,.46,.43],ruin:[.36,.3,.28],wood:[.66,.44,.28],coal:[.21,.26,.31],steel:[.37,.54,.67],core:[.84,.53,.27],water:[.17,.43,.50],tower:[.58,.42,.29]};
const groups={road:'city',ruin:'city',tower:'city',wood:'stock',coal:'stock',core:'stock',steel:'stock',deposit:'stock',pine:'forest'};
function ground(land){
  const n=land.side,uv=new Float32Array(n*n*2);
  const grid=new Int16Array(unpack(land.v)),v=new Float32Array(n*n*3),f=new Uint32Array((n-1)*(n-1)*6);
  let k=0;
  for(let i=0;i<n*n;i++){
    const x=i%n,z=Math.floor(i/n);
    v[i*3]=land.x+(x+.5)*land.width/n;v[i*3+1]=grid[i]/256;v[i*3+2]=land.z+(z+.5)*land.depth/n;
    uv[i*2]=20*(x+.5)/n;uv[i*2+1]=20*(z+.5)/n;
    if(x&&z)for(const j of [i-n-1,i-1,i,i-n-1,i,i-n])f[k++]=j;
  }
  return {v,f,uv,parts:[[0,f.length,land.color]]};
}
const decoded=new Map();
function half(h){
  const e=h>>10&31;
  if(e===31)throw Error('UV fuera de rango');
  return (h&32768?-1:1)*((e?1:0)+(h&1023)/1024)*2**((e||1)-15);
}
function decode(key){
  if(!decoded.has(key)){
    const {v,f,o,u,uv,parts,normals}=atlas.meshes[key];
    decoded.set(key,{v:Float32Array.from(new Int16Array(unpack(v)),(x,i)=>o[i%3]+u*x),
      f:new Uint16Array(unpack(f)),normals:new Int8Array(unpack(normals)),uv:Float32Array.from(new Uint16Array(unpack(uv)),half),parts});
  }
  return decoded.get(key);
}
// Inversa de la cámara sobre una cota fija, compartida con el arrastre en el editor.
function plane(cam,x,y,h){
  const [a,s,e,,f,cx,cz,mid]=cam,c=cos(a*PI/180),r=sin(a*PI/180),l=sqrt(1-e*e);
  const dy=(y-mid)/s,d=(dy*(1-s*e*h/f)+l*h)/(e+dy*s*l/f);
  const u=(x-756)*(1-s*(l*d+e*h)/f)/s;
  return [cx+u*c+d*r,cz+u*r-d*c];
}
function sample(land,mesh,x,z){
  const n=land.side;
  const u=min(n-1.001,max(0,(x-land.x)*n/land.width-.5)),w=min(n-1.001,max(0,(z-land.z)*n/land.depth-.5));
  const i=Math.floor(u),j=Math.floor(w),a=u-i,b=w-j;
  const h=(dx,dz)=>mesh.v[((j+dz)*n+i+dx)*3+1];
  return (1-b)*((1-a)*h(0,0)+a*h(1,0))+b*((1-a)*h(0,1)+a*h(1,1));
}
// El sentido positivo del arco cruza 360° en redes que mezclan ángulos negativos y positivos.
function roadLayout({nodes,links,center:[cx,cz]}){
  const directions=nodes.map(()=>[]),pieces=[],paths=[];
  const pointAngle=([x,z])=>Math.atan2(z-cz,x-cx);
  for(const [a,b,r] of links){
    const p=nodes[a],q=nodes[b],start=pointAngle(p);
    const sweep=a===b?2*PI:(pointAngle(q)-start+2*PI)%(2*PI);
    const dx=q[0]-p[0],dz=q[1]-p[1],length=r?r*sweep:hypot(dx,dz);
    if(!(length>0))throw Error('Tramo de calle sin longitud');
    const angle=t=>r?start+sweep*t+PI/2:Math.atan2(dz,dx);
    const at=t=>r?[cx+r*cos(start+sweep*t),cz+r*sin(start+sweep*t)]:[p[0]+dx*t,p[1]+dz*t];
    directions[a].push(angle(0));directions[b].push(angle(1)+PI);
    const count=Math.ceil(length/atlas.environment.step);
    paths.push(Array.from({length:count+1},(_,i)=>at(i/count)));
    // Los cruces ocupan los extremos. En los tramos muy cortos basta con las dos piezas de nodo.
    const spacing=length/count;
    for(let i=1;i<count;i++)pieces.push([...at(i/count),angle(i/count),'straight',spacing]);
  }
  directions.forEach((arms,i)=>{
    if(!arms.length)return;
    const [a,b]=arms;
    let angle=a,kind='end';
    if(arms.length>=4)kind='cross';
    else if(arms.length===3){
      const stem=arms.reduce((x,y)=>arms.reduce((s,t)=>s+cos(y-t)-cos(x-t),0)>0?y:x);
      kind='tee';angle=stem-PI/2;
    }else if(arms.length===2){
      if(cos(a-b)<-.78){kind='straight';angle=Math.atan2(sin(a)-sin(b),cos(a)-cos(b))}
      else {kind='turn';angle=Math.atan2(sin(a)+sin(b),cos(a)+cos(b))-3*PI/4}
    }
    pieces.push([...nodes[i],angle,kind,3.8]);
  });
  return {pieces,paths};
}
const masks=new Map();
function melt(land,objects,layout,mesh,radius){
  const n=land.side,grid=new Float32Array(n*n),{v}=mesh;
  function stamp(name,tile,[px,py,pz],ax,az,bx,bz,strength){
    const det=ax*bz-az*bx;
    if(Math.abs(det)<.001)return;
    const mask=atlas.environment.masks[name];
    if(!masks.has(name))masks.set(name,new Uint8Array(unpack(mask.v)));
    const data=masks.get(name),w=mask.side,side=name==='buildings'?w/8:w;
    const u0=tile%8*side,v0=Math.floor(tile/8)*side;
    const dx=(Math.abs(ax)+Math.abs(bx))/2,dz=(Math.abs(az)+Math.abs(bz))/2;
    const tx=x=>max(0,min(n-1,Math.floor((x-land.x)*n/land.width)));
    const tz=z=>max(0,min(n-1,Math.floor((z-land.z)*n/land.depth)));
    const x1=tx(px+dx),z1=tz(pz+dz);
    for(let j=tz(pz-dz);j<=z1;j++)for(let i=tx(px-dx);i<=x1;i++){
      const index=j*n+i,x=v[3*index]-px,z=v[3*index+2]-pz;
      const u=.5-(x*bz-z*bx)/det,t=.5+(z*ax-x*az)/det;
      if(u<0||u>=1||t<0||t>=1)continue;
      const value=data[(v0+Math.floor(t*side))*w+u0+Math.floor(u*side)];
      grid[index]=max(grid[index],min(1,value*strength/255));
    }
  }
  stamp('generator',0,[0,0,0],radius*2.7,0,0,radius*2.7,1.35);
  for(const [kind,,p,,,effects] of objects){
    for(const [type,position,key,tile,...axes] of effects)if(type==='melt')stamp(key,tile,position,...axes,1.16);
    if(kind==='ruin'||kind==='city'&&!effects.some(e=>e[0]==='melt')&&Math.abs(p[1])<.5)
      stamp('street',0,p,16,0,0,16,1.8);
  }
  for(const path of layout.paths)for(let i=1;i<path.length;i++){
    const [x,z]=path[i-1],[u,v]=path[i];
    for(const t of [0,.5,1])stamp('street',0,[x+(u-x)*t,0,z+(v-z)*t],10,0,0,10,2.4);
  }
  for(let i=0;i<grid.length;i++){
    const y=v[3*i+1],k=grid[i];
    // Limitar el despeje a la capa superficial, sin recortar los acantilados.
    v[3*i+1]=y-min(2.5,max(0,y-.045))*k*k*(3-2*k);
  }
  return grid;
}
function streets(map,meshes,nodes,layout){
  const height=(x,z)=>sample(map.land,meshes.get('land'),x,z);
  let seq=0;
  for(const [x,z,a,type,length] of layout.pieces){
    const variants=atlas.street[type],key=variants[seq++%variants.length];
    if(!meshes.has(key))meshes.set(key,decode(key));
    const c=cos(a),s=sin(a),k=length/4+.055;
    const slope=(height(x+1.6*c,z+1.6*s)-height(x-1.6*c,z-1.6*s))/3.2;
    nodes.push([key,'road',[c*k,slope*k,s*k,0,1,0,-s,0,c,x,height(x,z)+.16,z],'Calle · '+type]);
  }
}
function sceneData(map,clear=true,roads=true,moves={}){
  const objects=map.objects.map(o=>{
    const change=moves[o[4]];
    if(!change)return o;
    const [kind,name,[x,y,z],parts,id,effects]=o;
    const dx=change.after[0]-change.before[0],dz=change.after[1]-change.before[1];
    return [kind,name,[x+dx,y,z+dz],parts.map(([k,m])=>[k,[...m.slice(0,9),m[9]+dx,m[10],m[11]+dz]]),id,
      effects.map(([type,[u,h,v],...rest])=>[type,[u+dx,h,v+dz],...rest])];
  });
  const summer=map.id==='0d8ed6c5',meshes=new Map([['land',ground(map.land)]]);
  const nodes=[['land',summer?'grass':'land',identity,'Terreno']];
  const layout=roads?roadLayout(map.streets):{paths:[],pieces:[]};
  const mask=clear&&!summer?melt(map.land,objects,layout,meshes.get('land'),map.streets.radius):null;
  if(roads)streets(map,meshes,nodes,layout);
  if(summer){
    // La bahía no atraviesa el pozo central, aunque su fondo quede bajo el mar.
    const v=[],f=[];
    for(let i=0;i<96;i++){
      const a=i*PI/48,k=i*2,j=(k+2)%192;
      for(const r of [25,360])v.push(r*cos(a),map.water.level,r*sin(a));
      f.push(k,j+1,k+1,k,j,j+1);
    }
    meshes.set('sea',{v:new Float32Array(v),f:new Uint16Array(f)});
    nodes.push(['sea','water',identity,'Mar']);
  }
  for(const [kind,name,p,parts,id] of objects)for(const [key,m] of parts){
    if(!meshes.has(key))meshes.set(key,decode(key));
    let color=kind;
    if(summer&&kind==='forest')color='pine';
    if(/^(Generator|silo|CentralReloading)/.test(name))color='tower';
    nodes.push([key,color,m,name,id]);
  }
  for(const key of decoded.keys())if(!meshes.has(key))decoded.delete(key);
  const generator=new Set(objects.find(o=>o[1]==='Generator_000')?.[5]||[]);
  return {meshes,nodes,mask,paths:layout.paths,generator,effects:objects.flatMap(o=>o[5]).filter(e=>e[0]!=='melt')};
}
// GLB con instancias compartidas, posición local y origen de la escena en extras.
function glb(scene,map,include=()=>true){
  const doc={asset:{version:'2.0',generator:'FrostResearch F7'},scene:0,scenes:[{name:map.title,nodes:[],extras:{origin:map.origin,scene:map.id,sha:map.sha,lightSources:map.lights}}],
    nodes:[],meshes:[],materials:[],buffers:[],bufferViews:[],accessors:[]};
  const blocks=[],models=new Map(),materials=new Map(),geometry=new Map();
  let length=0;
  function buffer(a,vertex,uv=false){
    const idx=doc.bufferViews.length;
    doc.bufferViews.push({buffer:0,byteOffset:length,byteLength:a.byteLength,target:vertex===null?undefined:vertex?34962:34963});
    const acc={bufferView:idx,componentType:vertex?5126:a.BYTES_PER_ELEMENT===4?5125:5123,count:vertex?a.length/(uv?2:3):a.length,type:vertex?(uv?'VEC2':'VEC3'):'SCALAR'};
    if(vertex&&!uv){
      acc.min=[Infinity,Infinity,Infinity];acc.max=acc.min.map(x=>-x);
      for(let i=0;i<a.length;i++){const j=i%3;acc.min[j]=min(acc.min[j],a[i]);acc.max[j]=max(acc.max[j],a[i])}
    }
    blocks.push(a);length+=a.byteLength;
    if(length%4){blocks.push(new Uint8Array(4-length%4));length+=4-length%4}
    return vertex===null?idx:doc.accessors.push(acc)-1;
  }
  const textures=new Map();
  function material(kind,tex){
    const id=tex||kind;
    if(materials.has(id))return materials.get(id);
    const pbr={metallicFactor:0,roughnessFactor:.9};
    if(tex){
      if(!textures.has(tex)){
        doc.images??=[];doc.textures??=[];
        const source=doc.images.push({mimeType:atlas.textures[tex].startsWith('iVBOR')?'image/png':'image/jpeg',bufferView:buffer(new Uint8Array(unpack(atlas.textures[tex])),null)})-1;
        textures.set(tex,doc.textures.push({source})-1);
      }
      pbr.baseColorTexture={index:textures.get(tex)};
    }else pbr.baseColorFactor=[...colors[kind].map(x=>x*x),1];
    const index=doc.materials.push({name:id,doubleSided:true,...(tex&&atlas.textures[tex].startsWith('iVBOR')?{alphaMode:'MASK',alphaCutoff:.36}:{}),pbrMetallicRoughness:pbr})-1;
    materials.set(id,index);return index;
  }
  for(const [key,kind,m,name] of scene.nodes){
    if(!include(kind))continue;
    if(!geometry.has(key)){
      const {v,f,uv,parts}=scene.meshes.get(key),attributes={POSITION:buffer(v,true)};
      if(uv)attributes.TEXCOORD_0=buffer(uv,true,true);
      geometry.set(key,(parts||[[0,f.length]]).map(([start,count,tex])=>({attributes,indices:buffer(f.subarray(start,start+count),false),tex})));
    }
    const id=key+kind;
    if(!models.has(id)){
      const primitives=geometry.get(key).map(({attributes,indices,tex})=>({attributes,indices,material:material(kind,tex)}));
      models.set(id,doc.meshes.length);doc.meshes.push({name:atlas.meshes[key]?.name||name,primitives});
    }
    doc.scenes[0].nodes.push(doc.nodes.length);doc.nodes.push({name,mesh:models.get(id),matrix:matrix(m)});
  }
  // Liquid usa el sentido opuesto de Z al de la cámara de glTF. Una raíz
  // común conserva las matrices de instancia, incluidas las escalas negativas.
  const root=doc.nodes.length;
  doc.nodes.push({name:map.title,scale:[1,1,-1],children:doc.scenes[0].nodes});
  doc.scenes[0].nodes=[root];
  doc.cameras=map.views.map(({cam},index)=>{
    const [angle,s,e,,f,x,z,cy]=cam,a=angle*PI/180,c=sqrt(1-e*e);
    const height=index?949:982,delta=Math.atan((cy-height/2)/f);
    const right=[cos(a),0,-sin(a)],up=[-e*sin(a),c,-e*cos(a)],back=[c*sin(a),e,c*cos(a)];
    const origin=back.map((v,k)=>[x,0,-z][k]+v*f/s);
    const y=up.map((v,k)=>v*cos(delta)+back[k]*sin(delta));
    const axis=back.map((v,k)=>v*cos(delta)-up[k]*sin(delta));
    const name=index?'Fotograma '+(index===2?map.seconds:map.chapters[0][0])+' s':'Inicio';
    doc.scenes[0].nodes.push(doc.nodes.length);
    doc.nodes.push({name,camera:index,matrix:matrix([...right,...y,...axis,...origin])});
    return {name,type:'perspective',perspective:{aspectRatio:1512/height,yfov:2*Math.atan(height/(2*f)),znear:.3,zfar:1200}};
  });
  doc.buffers.push({byteLength:length});
  const json=new TextEncoder().encode(JSON.stringify(doc)),pad=new Uint8Array((4-json.length%4)%4).fill(32),n=json.length+pad.length;
  return new Blob([new Uint32Array([0x46546c67,2,28+n+length,n,0x4e4f534a]),json,pad,new Uint32Array([length,0x004e4942]),...blocks],{type:'model/gltf-binary'});
}
return {sceneData,plane,sample,glb,colors,groups,matrix,decode};
}
if(typeof module!=='undefined')module.exports=campaignModel;
