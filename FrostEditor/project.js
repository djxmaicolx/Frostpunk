function parseFrostJSON(text,limit=262144){
  if(new TextEncoder().encode(text).length>limit)throw Error('Archivo demasiado grande.');
  const doc=JSON.parse(text);
  // JSON.parse conserva solo la última aparición. Revisar también claves escapadas.
  const stack=[];
  for(const token of text.matchAll(/"(?:[^"\\]|\\.)*"\s*:?|[{}]/g)){
    const s=token[0];
    if(s==='{')stack.push(new Set());
    else if(s==='}')stack.pop();
    else if(s.endsWith(':')){
      const key=JSON.parse(s.slice(0,-1));
      if(stack.at(-1).has(key))throw Error('Clave repetida · '+key);
      stack.at(-1).add(key);
    }
  }
  return doc;
}

// Un proyecto conserva los originales. Gameplay solo recibe los valores finales.
function frostProject(catalog){
  const fields=new Map();
  for(const [guid,item] of Object.entries(catalog.objects)){
    for(const f of item.fields){
      const key=[guid,f.group,f.resource].join('.');
      fields.set(key,{...f,key,guid,name:item.name});
    }
  }
  const fail=message=>{throw new Error(message)};
  function owner(id){
    if(!/^[a-z][a-z0-9_]{0,63}$/.test(id))
      fail('Usa de 1 a 64 caracteres. Empieza por una letra minúscula y usa solo a–z, números y guion bajo.');
    return id;
  }
  function value(field,n){
    if(!field)fail('Campo ajeno al perfil.');
    if(typeof n!=='number'||!(n>0&&n<=16777215))fail('El valor debe ser positivo y como máximo 16.777.215.');
    if(field.type==='int32'){
      if(!Number.isInteger(n))fail('Introduce un número entero.');
      return n;
    }
    if(n<2**-126)fail('El valor es demasiado pequeño para float32.');
    return Math.fround(n);
  }
  function decimal(raw){
    const text=raw.trim().replace(',','.');
    if(!/^(?:\d+(?:\.\d*)?|\.\d+)(?:e[+-]?\d+)?$/i.test(text))fail('Introduce un número decimal.');
    return Number(text);
  }
  function record(obj,keys){
    if(!obj||typeof obj!=='object'||Array.isArray(obj)||
       (keys&&(Object.keys(obj).length!==keys.length||keys.some(k=>!Object.hasOwn(obj,k)))))
      fail('Estructura JSON incompatible.');
    return Object.entries(obj);
  }
  function version(text){
    if(typeof text!=='string'||!/^\d{1,6}\.\d{1,6}\.\d{1,6}$/.test(text))fail('Versión inválida. Usa tres números como 1.0.0.');
    return text.split('.').map(Number);
  }
  function metadata(changes){
    const {release='1.0.0',requires=''}=changes;
    version(release);
    if(typeof requires!=='string')fail('Dependencias inválidas.');
    const seen=new Set(),dependencies=[];
    for(const token of requires.split(',').map(s=>s.trim()).filter(Boolean)){
      const match=/^([A-Za-z][A-Za-z0-9_-]{0,63})@([0-9.]+)$/.exec(token);
      if(!match)fail('Dependencia inválida. Usa nombre@1.0.0.');
      const [,id,min]=match;
      version(min);
      if(seen.has(id)||seen.size>=32)fail('Dependencias repetidas o más de 32.');
      seen.add(id);dependencies.push({id,version:'>='+min});
    }
    return {version:release,dependencies};
  }
  function checkDependencies(mods){
    const pending=new Set(),done=new Set();
    function visit(id){
      if(done.has(id))return;
      if(pending.has(id))fail('Dependencia circular en '+id);
      pending.add(id);
      for(const dep of metadata(mods.get(id)).dependencies){
        if(!mods.has(dep.id))continue; // AUTO comprueba las externas instaladas.
        const actual=version(metadata(mods.get(dep.id)).version),min=version(dep.version.slice(2));
        if((actual.map((n,i)=>n-min[i]).find(n=>n!==0)||0)<0)fail(id+' necesita '+dep.id+' '+dep.version);
        visit(dep.id);
      }
      pending.delete(id);done.add(id);
    }
    for(const id of mods.keys())visit(id);
  }
  function validate(mods,exporting=false){
    if(!mods.size||mods.size>64)fail('El proyecto admite entre 1 y 64 mods.');
    checkDependencies(mods);
    const used=new Map();
    for(const [id,changes] of mods){
      owner(id);
      if(exporting&&!changes.size)fail('El mod '+id+' no tiene cambios. Edítalo o retíralo.');
      for(const [key,n] of changes){
        const field=fields.get(key);
        if(used.has(key))fail('Conflicto entre '+used.get(key)+' y '+id+' · '+key);
        const after=value(field,n);
        if(after===field.base||after!==n)fail('Valor sin cambio efectivo o sin normalizar · '+key);
        used.set(key,id);
      }
    }
    return used;
  }
  function read(text,existing=new Map()){
    const doc=parseFrostJSON(text);
    const current=doc?.schema==='FrostProject/2';
    record(doc,current?['schema','profile','mods','gameVersion']:['schema','profile','mods']);
    if(current&&doc.gameVersion!==catalog.game)fail('Versión de juego incompatible.');
    const plan=doc.schema==='FrostGameplay/1';
    if(!current&&!plan&&doc.schema!=='FrostProject/1')fail('Formato desconocido. Abre un proyecto o un plan de jugabilidad.');
    if(doc.profile!==catalog.profile)fail('Perfil incompatible. Se requiere el perfil base de 418 campos.');
    if(plan&&new TextEncoder().encode(text).length>131072)fail('El plan supera 128 KiB.');
    const result=new Map(existing);
    const entries=record(doc.mods);
    if(!entries.length)fail('Archivo sin mods.');
    for(const [id,spec] of entries){
      owner(id);
      if(result.has(id))fail('Mod repetido · '+id);
      record(spec,plan?['enabled','changes']:current?['changes','version','dependencies']:['changes']);
      if(plan&&typeof spec.enabled!=='boolean')fail('Estado de activación inválido.');
      const changes=new Map();
      if(current){
        version(spec.version);
        if(!Array.isArray(spec.dependencies))fail('Lista de dependencias inválida.');
        if(spec.version!=='1.0.0')changes.release=spec.version;
        if(spec.dependencies.length){
          changes.requires=spec.dependencies.map(d=>{
            record(d,['id','version']);
            if(typeof d.id!=='string'||typeof d.version!=='string'||!d.version.startsWith('>='))fail('Dependencia inválida.');
            return d.id+'@'+d.version.slice(2);
          }).join(', ');
          const normalized=metadata(changes).dependencies;
          if(normalized.length!==spec.dependencies.length||normalized.some((d,i)=>
            d.id!==spec.dependencies[i].id||d.version!==spec.dependencies[i].version))fail('Dependencia inválida.');
        }
      }
      for(const [key,change] of record(spec.changes)){
        const field=fields.get(key);
        if(!field)fail('Campo desconocido · '+key);
        if(!plan){
          record(change,['before','after']);
          if(change.before!==field.base)fail('El original difiere · '+key);
        }
        changes.set(key,value(field,plan?change:change.after));
      }
      if(plan&&!changes.size)fail('Plan con mod vacío · '+id);
      result.set(id,changes);
    }
    validate(result);
    return result;
  }
  function write(mods,plan=false){
    validate(mods,plan);
    const output={schema:plan?'FrostGameplay/1':'FrostProject/2',profile:catalog.profile,mods:Object.create(null)};
    if(!plan)output.gameVersion=catalog.game;
    for(const id of [...mods.keys()].sort()){
      const changes=Object.create(null);
      for(const key of [...mods.get(id).keys()].sort()){
        const after=mods.get(id).get(key);
        changes[key]=plan?after:{before:fields.get(key).base,after};
      }
      output.mods[id]=plan?{enabled:false,changes}:{...metadata(mods.get(id)),changes};
    }
    const text=JSON.stringify(output,null,2)+'\n';
    if(new TextEncoder().encode(text).length>(plan?131072:262144))fail('Archivo demasiado grande.');
    return text;
  }
  return {fields,metadata,owner,value,decimal,validate,read,write};
}
if(typeof module!=='undefined')module.exports=frostProject;
