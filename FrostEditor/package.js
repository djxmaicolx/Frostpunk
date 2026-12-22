// ZIP sin compresión. Solo se empaquetan nombres validados y texto generado aquí.
function frostZip(files){
  const local=[],central=[],utf8=new TextEncoder();
  let offset=0,size=0;
  function header(length,values){
    const view=new DataView(new ArrayBuffer(length));
    for(const [pos,n,width] of values){
      if(width===2)view.setUint16(pos,n,true);
      else view.setUint32(pos,n,true);
    }
    return view;
  }
  for(const [name,body] of files){
    const path=utf8.encode(name),data=utf8.encode(body);
    let crc=-1;
    for(const byte of data){
      crc^=byte;
      for(let j=0;j<8;j++)crc=(crc>>>1)^((crc&1)?0xedb88320:0);
    }
    const fields=[[4,20,2],[6,0x800,2],[12,0x21,2],[14,~crc],[18,data.length],[22,data.length],[26,path.length,2]];
    local.push(header(30,[[0,0x04034b50],...fields]),path,data);
    central.push(header(46,[[0,0x02014b50],[4,20,2],...fields.map(([i,...r])=>[i+2,...r]),[42,offset]]),path);
    offset+=30+path.length+data.length;
    size+=46+path.length;
  }
  const end=header(22,[[0,0x06054b50],[8,files.length,2],[10,files.length,2],[12,size],[16,offset]]);
  return new Blob([...local,...central,end],{type:'application/zip'});
}
async function frostPackage(model,mods){
  const plan=JSON.parse(model.write(mods,true)),files=[];
  const meta=new Map([...mods].map(([id,m])=>[id,model.metadata(m)]));
  const encode=data=>JSON.stringify(data,null,2)+'\n';
  const utf8=new TextEncoder();
  if(!globalThis.crypto?.subtle)throw Error('El navegador no ofrece SHA-256 local. Abre el panel en Safari o Chrome.');
  for(const [id,entry] of Object.entries(plan.mods)){
    const {version,dependencies}=meta.get(id);
    const body=encode({...plan,mods:{[id]:{...entry,enabled:true}}});
    const digest=await globalThis.crypto.subtle.digest('SHA-256',utf8.encode(body));
    const sha256=Array.from(new Uint8Array(digest),n=>n.toString(16).padStart(2,'0')).join('');
    const manifest=encode({id,name:id,version,type:'bundle',gameVersion:'1.6.1',framework:'>=0.5',
      dependencies,content:{'Gameplay/Gameplay.json':sha256}});
    if(utf8.encode(manifest).length>16384)throw Error('El manifiesto de '+id+' supera 16384 bytes.');
    const deps=dependencies.map(d=>d.id+' '+d.version).join(', ')||'Ninguna';
    const readme=[id+' '+version,'FrostFramework 0.5 AUTO · macOS y Windows',
      'Dependencias · '+deps,'Con el juego cerrado, extrae la carpeta '+id+' en FrostFramework/Mods.',
      'Para desactivar, renómbrala a '+id+'.disabled. Retira la carpeta para desinstalar.',
      'Los cambios pueden afectar a todas las ciudades. La retirada no revierte partidas guardadas.',''].join('\n');
    files.push([id+'/mod.json',manifest],[id+'/Gameplay/Gameplay.json',body],[id+'/README.txt',readme]);
  }
  const id=Object.keys(plan.mods)[0];
  return {name:id+'-'+meta.get(id).version+(mods.size>1?'-pack':'')+'.zip',blob:frostZip(files)};
}
if(typeof module!=='undefined')module.exports=frostPackage;
