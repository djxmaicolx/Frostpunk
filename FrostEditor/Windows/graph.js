'use strict';
// Presentación esquemática sin importar recursos de la caché de Mac.
let DATA,campaign,landDrag=null,vanilla=false,books=false,fitted=false;
function available(r){return !campaign||(changes.get(r.id)?.campaigns?.[campaign.id]?.available??campaign.available.includes(r.id))}
function techTabs(){
  const tabs=all('tab');if(!campaign)return tabs;
  const used=new Set(all('tech').filter(available).map(x=>x.tab));
  return tabs.filter(t=>used.has(t.id)||changes.get(t.id)?.copy);
}
function pickGroup(id){group=id;books=fitted=false;camera=selected=link=null;render()}
function cleanStage(){
  for(const n of view.querySelectorAll(':scope > :not(#map)'))n.remove();
  view.className=isGraph()?'':'list';map.style.transform='none';map.replaceChildren();
}
function drawBooks(){
  view.className='list';camera=null;
  for(const x of catalog.category)button(map,title(x),()=>pickGroup(x.id),'story');
}
function viewButtons(){
  button(tools,'Centrar selección',()=>{if(!isGraph()||!selected||type(selected)!==kind)return;
    const [x,y]=pos(row(selected));camera={x:view.clientWidth/2-x,y:view.clientHeight/2-y,z:1};transform();
  });
}
async function script(src){
  return new Promise((resolve,reject)=>{
    const tag=document.createElement('script');tag.src=src;tag.onload=resolve;tag.onerror=()=>reject(Error(src));document.head.append(tag);
  });
}
(async()=>{
  DATA=await (await fetch('trees')).json();if(DATA.error)throw Error(DATA.error);
  campaign=DATA.campaigns.find(x=>x.name==='Nuevo hogar');
  await script('Trees.js');await script('Stories.js');
  parent.frostGraphReady(window);
})().catch(e=>{document.getElementById('hint').textContent='No se pudieron cargar los árboles · '+e.message});