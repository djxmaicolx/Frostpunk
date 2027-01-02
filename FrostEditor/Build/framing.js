// Geometría compartida por el catálogo privado y la Biblioteca nativa. Sin DOM.
const sceneNames={
 '54bb3b7f':'El último otoño · El destino de los presos',
 '27762478':'Ciudad muerta',
 '82c8e86f':'La muerte del capitán',
 '6d67d42c':'La ciudad en la tormenta',
 'dca74960':'Invernia · La explosión del generador',
 'c944cc5e':'Invernia · La caída de la ciudad',
 'c8661815':'Invernia · Los supervivientes',
 '5d49c31d':'Al límite · Ciudad muerta',
 'bab923c7':'Al límite · Fracaso',
 'db05c86d':'Al límite · Victoria',
 ee29e397:'Zona de caza de alces', '2bf976a6':'Zona de caza de alces · Sin exploradores',
 '670ea8c3':'Estación de tren','1df72411':'Estación de tren · Sin exploradores',
 '9e7fb09c':'Cabaña del trampero','49ff3198':'Cabaña del trampero · Sin exploradores',
 '5291a352':'Accidente de tren','97e26b6c':'Accidente de tren · Sin exploradores',
 '79a3d6ff':'Cabaña de cazadores','b59dbe66':'Hangar de cazadores',
 e92ba1bf:'Partida del barco · Generador terminado',d550c02e:'Partida del barco · Generador sin terminar'
};
function describeScene(s,o){
  const title=sceneNames[s.id]||o.title.replace(/^Sfx /i,'').replace(/ workfile$/i,'').replace(/no scouts/i,'Sin exploradores');
  s.name=o.r.name;
  s.layers.forEach((l,i)=>{
   const rect=atlasRect(s,i);
   if(rect)l.viewRect=rect;
  });
  s.title=title[0].toUpperCase()+title.slice(1);
  s.category=o.r.name.includes('sfx_frostland')?'Expediciones':o.r.name.includes('buildinginteriors')?'Interiores':
   o.r.name.includes('hard_decision')?'Eventos y decisiones':'Efectos';
}
function pixels(l,image,frameIndex=0){
 if(l.grid){
  const [cols,rows]=l.grid,W=image.naturalWidth/cols,H=image.naturalHeight/rows;
  return [Math.round(frameIndex%cols*W),Math.round(Math.floor(frameIndex/cols)*H),Math.round(W),Math.round(H)];
 }
 const w=image.naturalWidth,h=image.naturalHeight;
 const [x,y,a,b]=(l.viewRect||l.rect).map(n=>{
  const snapped=Math.round(n*256/0.999755859375)/256;
  return Math.abs(n-snapped*.999755859375)<.000001?snapped:n;
 });
 const left=Math.round(w*x),top=Math.round(h*y);
 return [left,top,Math.max(1,Math.min(w,Math.round((x+a)*w))-left),Math.max(1,Math.min(h,Math.round((y+b)*h))-top)];
}
// Encuadres estáticos normalizados para los planos de profundidad de estas escenas.
const framing={
 hunt:[[0,0,1,1],[0,0,1,1],[0,0,1,1],[0,.51,1,.49],[.09,.55,.215,.46],[.55,.47,.084,.29],[.46,.415,.066,.235]],
 train:[[0,0,1,1],[0,.45,1,.55],[.463,.44,.038,.113],[.37,.48,.055,.23],[.25,.51,.107,.45]],
 cabin:[[0,0,1,1],[0,0,1,1],[0,0,1,1],[0,.48,1,.52],[.45,.43,.045,.19],[.32,.48,.087,.29],[.075,.38,.175,.65]]
};
// Un giro de 180° en Z y dos de 180° en X e Y dan la misma base XY.
// Proyectamos los dos ejes locales en pantalla antes de aplicar la escala
// con signo. La cámara mira hacia -Z y en el lienzo Y crece hacia abajo.
function orientation(l){
 const [,,,,,rx,ry,rz]=l.pose;
 const turn=degrees=>Math.cos(degrees*Math.PI/180)>1e-6;
 return [turn(ry)?-1:1,turn(rx)?-1:1,rz];
}
function gradientTurn(l){
 // La textura pasa de transparente (arriba) a negro (abajo).
 const [,sy,angle]=orientation(l);
 return ((Math.round(angle/90)+(sy<0?2:0))%4+4)%4;
}
function transform(s,i){
 const l=s.layers[i],[,,,w,h]=l.pose;
 const sx=Math.sign(w||1),sy=Math.sign(h||1);
 if(s.layers.length===1)return [1,1,0];
 if(l.id==='8b990252')return [1,1,-Math.PI/2];
 if(l.id==='49694229')return [1,1,gradientTurn(l)*Math.PI/2];
 if(l.id==='3a797445')return [1,1,Math.round(l.pose[7]/90)%2*Math.PI/2];
 if(s.category==='Efectos')return [sx,sy,-l.pose[7]*Math.PI/180];
 if(s.category==='Interiores')return [sx,sy,interiorAngle(s,i)*Math.PI/180];
 if(['e92ba1bf','d550c02e'].includes(s.id)||l.id==='6f8a2c93')return [sx,sy,0];
 const [u,v,angle]=orientation(l);
 // Representación canónica, sin una doble reflexión para los fondos derechos.
 const roll=((angle+(v<0?180:0))%360+540)%360-180;
 return [sx*u*v,sy,roll*Math.PI/180];
}
function drawOrder(s){
 // Conservar los índices del proyecto y la secuencia de la plantilla para
 // los pares de ilustración y luz. Los fundidos no tapan el cuadro estático.
 const rank=l=>l.id==='d6e15b89'?-1:['49694229','3a797445','6968c2e2'].includes(l.id)?1:0;
 return s.layers.map((_,i)=>i).sort((a,b)=>rank(s.layers[a])-rank(s.layers[b])||a-b);
}
function borderFrame(s,i){
 const l=s.layers[i];
 if(l.id==='49694229'){
  // Al girar un cuarto de vuelta, media anchura del lienzo cubre toda
  // su altura. El extremo opaco del degradado queda fuera del encuadre.
  return [[-.02,.76,1.04,.38],[-.275,.24,.52,.52],[-.02,-.14,1.04,.38],[.755,.24,.52,.52]][gradientTurn(l)];
 }
 if(l.id==='3a797445'||l.id==='6968c2e2'){
  const [x,y,z]=l.pose;
  if(Math.round(l.pose[7]/90)%2)return [.35,y>1.79-.43*z?-1.14:.04,.30,2.1];
  const center=s.category==='Expediciones'?1.68-.89*z:0;
  return [x<center?.84:-.24,-.12,.4,1.24];
 }
 if(l.id==='a014e0f5')return [-.26,-.27,.53,1.54];
 if(l.id==='be8af7b1'||l.id==='dfb5ea8b')return [-.09,-.09,1.18,1.18];
}
// El puerto de El último otoño usa el mismo atlas en el mapa y las tres ilustraciones.
function portFrame(s,i){
 const l=s.layers[i];
 if(l.id==='6c71c0aa')return [0,0,1,1];
 if(l.id==='2ce9a4c2')return [-.01,.17,1.02,.85];
 if(l.id==='4b942e0d'){
  if(l.pose[3]>l.pose[4])return [-.47,.84,1.94,.39];
  return [l.pose[0]>0?-.152:.848,-.47,.304,1.94];
 }
 if(l.id==='7542d924'||l.id==='216d80ea')return {
  gen:[.568,.321,.159,.315],becon:[.343,.09,.19,.54],
  rock1:s.id==='946f8c7a'&&i===7?[-.194,.45,.353,.585]:[-.015,.288,.376,.75],rock2:[.463,.525,.55,.49],rock3:[-.035,.605,.489,.432],
  trees1:[.66,.47,.21,.56],trees2:[.386,.652,.189,.384],trees3:[-.01,-.01,.275,1.04]
 }[l.name.split('_')[0]];
}
function dlcFrame(s,i){
 const l=s.layers[i], full=[0,0,1,1];
 switch(s.id){
 case '07b191f3':if(i===6||i===7)return [.368,.487,.352,.398];break;
 case '5ff2a09a':if(i===2)return [.491,.447,.073,.226];break;
 case '09cae487':if(i===7)return [.397,.005,.486,1.015];break;
 case 'd93f1714':if(i===7)return full;break;
 case '3ee80d64':
  return [full,full,full,[-.469,-.2,1.67,1.3],[-.11,.005,1.04,1.04]][i];
 case 'ac706a50':case 'a3c1a4e1':
  if(l.name==='Vignette-1')return [.825,-.35,.2,.79];
  if(l.name==='Pipes')return [-.084,.618,.31,.62];
  if(l.name.startsWith('Character'))return [.415,.341,.167,.67];
  return [full,full,full,full,[-.015,.15,.365,.735],[-.006,-.08,.184,1.135],
    [-.022,-.072,1.044,1.143],[.864,-.05,.145,1.123]][i];
 case '13299499':case '12c4e9fa':
  if(l.id==='83f37766')return full;
  return {Explorer:[.355,.285,.31,.606],'Ribcage-right':[.636,.605,.399,.463],
          Antler:[.136,.336,.238,.49],Bear:[-.02,.13,.462,.94]}[l.name];
 case 'a523b727':case '4634ac0e':
  if(l.id==='59d615b5'||l.name.startsWith('Explorers'))return [-.012,.26,1.03,.76];
  return {Bg:[0,0,1,.45],Tents:full,wall:[.855,-.012,.164,.626],
          'wall-1':[.855,-.012,.164,.626],Rock:[-.03,.624,.247,.473]}[l.name];
 case 'aaec7399':case '7472c4e4':
  if(i<8)return full;
  if(i===8)return [.58,.026,.236,.946];
  if(i===9)return [-.116,-.116,.18,1.061];
  break;
 case '52093bc5':case '95a4cd4b':
  if(l.id!=='57cd5fbb')break;
  return [full,full,[.374,.204,.405,.427],[-.015,.368,1.136,.66],[-.015,.368,1.136,.66],
          [.057,.177,.309,.467],[.368,.539,.186,.489],[.368,.539,.186,.489]][i];
 case '2b9770ce':case 'c4cb415d':
  return {'Background-2':full,'Background-3':full,'Mountains-1':[.942,.011,.088,.51],
          Mountains:[-.065,.011,1.112,.51],'Stone-1':[-.002,.406,1.048,.615],
          Scout:[.602,.539,.057,.301],'Stone-2':[.414,.592,.116,.48]}[l.name];
 }
}

// Algunos atlas cambiaron de distribución. Los UV guardados en la
// plantilla apuntan a otra celda o rebasan el atlas. Mantener el rectángulo
// original como referencia y usar el recorte identificado en el visor.
function atlasRect(s,i){
 const l=s.layers[i];
 if(s.id==='3ee80d64'&&l.id==='afcba26b'){
  return [,[0,.69,.4998779,.3099243],[0,.313,.4998779,.3099243],[0,0,.4998779,.3099243]][i];
 }
 if(s.id==='8eb9d023'&&l.id==='c6a4e469'){
  if(i<3)return [.175,0,.73,.265];
  if(i===5||i===6)return [0,.737,.70,.263];
  if(i===3||i===4)return [.835,.81,.165,.15];
  if(i===8)return [0,.40,1,.269];
 }
 if(s.id==='b743c78f'&&l.id==='5b2d0f2f'){
  return [[0,0,.5,.5],[.55,.5,.12,.32],[0,.66,.5,.34],[.17,.54,.15,.106],
   [.685,.56,.315,.40],[.796,.04,.17,.32],,,[.5,0,.29,.5]][i];
 }
}
function eventDetail(s,i){
 const l=s.layers[i],full=[0,0,1,1];
 switch(s.id){
 case '0f0bc711':return i===0?[0,-.055,1,1.48]:[.052,.016,.899,1.091];
 case 'fdf2291a':return i===0?[0,-.055,1,1.48]:[.179,.019,.61,1.144];
 case 'a7411c10':if(i<2)return [-.075,-.04,1.15,1.1];break;
 case '37cbf75b':if(i===2)return [.25,.17,.52,1.49];break;
 case 'f904d36a':if(i===1)return [.421,.02,.322,.643];break;
 case '6f57ad26':return [
  [-.03,-.05,1.05,1.10],[.67,.08,.381,1.34],[.17,.085,.362,1.196],[-.093,.06,.353,1.166],
  [.382,.023,.264,1.13],[.396,.226,.748,1.374],[.046,.303,.682,1.38]
 ][i];
 case 'c241cba3':if(i===0)return [0,-.04,1,1.414];break;
 case 'ec9d0cdf':if(i===0)return [0,-.073,1,1.473];break;
 case 'bba18cb3':return [[0,-.1,1,1.52],[.065,.017,.278,1.386],[.255,-.023,.278,1.38],
  [.416,-.056,.271,1.346],[.556,-.067,.29,1.42]][i];
 case '8eb9d023':return [
  [-.05,-.10,1.1,1.66],[-.05,-.10,1.1,1.66],[-.05,-.10,1.1,1.66],
  [.75,.242,.31,.89],[.75,.242,.31,.89],[.08,.24,.87,.71],[.08,.24,.87,.71],
  [-.05,.42,.71,.46],[-.03,.22,1.06,.806]
 ][i];
 case 'b743c78f':return [
  [0,-.05,1,1.1],[.417,.014,.161,.611],[-.05,.274,1.1,.756],[.282,.37,.449,.231],
  [-.02,.13,1.04,.69],[.774,.078,.31,.71],[.233,.36,.33,.32],[.446,.312,.35,.36],[.201,.267,.30,.774]
 ][i];
 case '0cd087d5':return [full,[0,.49,1,.51],[.72,.13,.24,.53],[.345,.14,.27,.54],
  [.06,.12,.94,.61],[.06,.5,.25,.3],[-.03,.22,1.06,.83]][i];
 case '71be8a21':return i===5?[.186,.02,.459,1.08]:[-.33,-.102,1.46,1.21];
 case '1271a35f':return [full,[.483,.148,.07,.52],[.474,.167,.074,.545],
  [.39,.332,.26,.074],[.291,.29,.18,.52],[.539,.229,.237,.62],[-.06,.641,1.12,.433]][i];
 case '0bfe3cc6':return full;
 case '5bb68cca':return [full,[.08,.13,.84,.591],[.02,.13,1.08,.79],[-.065,.234,1.136,.92]][Math.floor(i/2)];
 case '646c90f1':return [full,[-.04,.24,1.06,.58],[-.04,.47,1.12,.59],[.309,.212,.48,.630]][Math.floor(i/2)];
 case '55b228e8':return [full,[.277,.115,.462,.744],[-.05,-.02,1.1,1.06]][Math.floor(i/2)];
 case 'd56febba':if(i===2||i===3)return [.30,.11,.41,.615];break;
 case 'd2700c16':if(i>=4)return i<=5?[.198,.25,.447,.586]:[.466,.26,.449,.572];break;
 case '91b571ad':if(i===2||i===3)return [.224,.05,.80,1.05];break;
 case '4d222dd3':if(i===1||i===2)return [.35,.015,.31,1.06];break;
 case 'c147329f':if(i===7)return [-.06,.121,.313,.897];if(i===4)return [.138,.015,.875,1.044];break;
 case 'f77f1ac1':if(i===10)return [.76,-.012,.256,1.051];break;
 case 'fc12c3a2':if(i===5)return [.742,-.04,.32,1.11];break;
 case '8f4b703d':if(i===3||i===4)return [.28,.126,.52,.755];break;
 case '9f9e919f':return i<2?full:[-.11,-.063,1.22,1.19];
 case '81cb6bf9':if(i===1)return [0,.07,1,.94];break;
 }
 // Evitar los márgenes blancos y los cortes diagonales del lienzo fuente.
 if(l.id==='b95c5af7')return [-.024,-.032,1.094,1.35];
 if(l.id==='4c42c9e5')return [0,0,1,1.18];
 if(l.id==='e533dcc1')return [-.025,-.04,1.05,2.45];
 if(l.id==='ee9c95d2'&&l.pose[3]>l.pose[4])return [-.16,.65,1.32,.68];
}
function expeditionFrame(s,i){
 const calibrated=dlcFrame(s,i);
 if(calibrated)return calibrated;
 const l=s.layers[i];
 // Las variantes con y sin exploradores usan los mismos recortes de paisaje.
 switch(l.id){
 case '56e6d618':if(l.name==='Woman')return [.777,.505,.071,.38];break;
 case '1176771c':case '99bfa22b':
  if(l.name.startsWith('middleground'))return [-.012,.389,1.024,.615];
  if(l.name.startsWith('Scout'))return [.318,.389,.24,.644];
  if(l.name.startsWith('Trailer'))return [.496,.29,.518,.672];
  break;
 case '46b4381d':case '68eccf69':
  if(l.name.startsWith('sky'))return [-.012,0,1.024,.65];
  break;
 case '31273cc2':if(l.name==='Rock-1')return [.46,.69,.56,.34];break;
 case 'fd76d952':return [0,0,1,1];
 case '5730dcda':if(l.name==='Fish')return [-.085,.325,1.13,.41];break;
 case 'c78f27c7':return [-.085,-.082,1.15,1.16];
 case 'c085931d':case '2d34e16b':return [-.02,-.058,1.04,1.058];
 case 'f74d21e2':return [
  [0,0,1,1],[.285,.004,.46,.74],[0,0,1,1],[-.01,.36,1.02,.65],
  [-.028,-.02,.207,1.19],[.535,.47,.049,.18],[.674,.235,.13,.43]
 ][i];
 case '6f8a2c93':return [0,.66,1,.34];
 case '0c005ffb':return [-.02,.64,.405,.366];
 case '8e47be41':return [.264,.025,.246,1.015];
 case 'e51cd845':return [
  [0,0,1,1],[0,0,1,1],[0,0,1,1],[.18,.075,.705,.79],[-.024,.025,.34,1.01],
  [.325,.34,.194,.515],[.325,.34,.194,.515],[.597,.267,.218,.76],[.597,.267,.218,.76]
 ][i];
 }
}
// Los interiores usan lienzos completos o fragmentos del mismo encuadre.
// Los bordes opacos de un fragmento deben quedar contra el borde del plano.
function interiorFrame(s,i){
 const l=s.layers[i],id=l.id;
 const full=[0,0,1,1];
 if(id==='3a797445')return null;
 if(id==='5a928361'||id==='749bff80')return [0,-.015,1,1.015];
 if(id==='e300e05c'&&i>=4)return [.61,-.04,.4,1.08];
 // Los pilares y la lona del depósito se intercalan entre el cielo y los estantes.
 if(id==='a0534bf2')return i===2?[.26,-.024,.62,.31]:[.18,.266,.58,.27];
 if(id==='1cdc697e')return full;
 // Silueta de acero en el margen derecho del puesto de guardia.
 if(id==='2a7246e2')return [.575,-.22,.74,1.48];
 if(id==='7e4db870')return i===0?full:[0,.30,1,.70];
 if(id==='048d71e6')return i===2?[.405,.632,.058,.237]:[.625,.659,.26,.432];
 if(id==='d83902a6')return i===2?[0,.08,.696,.92]:i>=3?[.742,.155,.258,.85]:full;
 if(id==='c93ccfd6')return i===4?[.78,-.03,.47,1.06]:full;
 if(id==='22859435')return i===8?[-.03,0,.53,1]:i>=6?[.5,0,.5,1]:full;
 if(id==='835f8385')return [full,[.41,-.02,.59,1.04],[0,-.02,.59,1.04],[-.02,0,.43,1]][Math.floor(i/2)];
 if(id==='cbc4be2e'){
  if(i===2||i===3||i===9||i===10)return [0,-.012,.46,1.012];
  if(i===5||i===6)return [.54,.14,.46,1.07];
  if(i>=11)return [.4,-.014,.44,1.014];
  return full;
 }
 if(id==='f5237e70')return [
  full,full,[.435,0,.59,1],[.69,0,.31,1],[-.03,0,.7,1],[-.03,0,.7,1],
  full,full,[.658,-.01,.25,1.01],[.658,-.01,.25,1.01]
 ][i];
 if(id==='f5436dac'&&i===15)return [0,0,.27,1];
 if(id==='fa5e1663'&&i===4)return [.41,0,.6,1];
 // Evita costuras entre las versiones de luz y color de un mismo fondo.
 if(!l.grid&&l.rect[2]>.9&&l.rect[3]>.9)return full;
 const [,,z,w,h]=l.pose,[,,bz,bw,bh]=s.layers[0].pose;
 if(z===bz&&Math.abs(w)>=.87*Math.abs(bw)&&Math.abs(h)>=.84*Math.abs(bh))return full;
 return null;
}
function interiorAngle(s,i){
 const l=s.layers[i];
 if((l.id==='a0534bf2'&&i===3)||l.id==='2a7246e2')return l.pose[7];
 return 0;
}

// Proyección estática de los distintos grupos de cámaras de eventos.
// La escala cambia con la distancia de cada plano a la cámara. No se
// puede usar la misma fracción del fondo para todas las profundidades.
function eventFrame(s,i){
 const l=s.layers[i],[x,y,z,w,h]=l.pose;
 const [,,bz,bw,bh]=s.layers[0].pose;
 const name=s.name;
 const full=[0,0,1,1];
 if(s.id==='8295aa83')return i===12?[.125,.36,.485,.31]:full;
 if(['d90a659c','4085f1b9'].includes(s.id)&&i<8)return [
  full,full,full,full,[.15,.18,.18,.63],[.713,.34,.081,.29],full,full
 ][i];
 if(s.id==='d12a19f9')return full;
 if(s.id==='438ddbeb')return i<=1?full:[.32,-.02,.86,1.08];
 if(s.id==='48c2c5ed'&&i<2)return full;
 const wide=/_builders_cta_|_cta_builders_|_dlc3_cta_|_season_pass_cta_/.test(name);
 const small=!wide&&(/_builders_/.test(name)||bw>=2&&bw<=3.75&&bh>=1.48&&bz>.6);
 if(!wide&&!small)return;
 const depth=Math.max(.56,3.83-z);
 const W=depth*(wide?2.16:1.09),H=depth*(wide?1.08:.87);
 const cx=wide?-.4-.052*depth:-.075-.483*depth;
 const cy=wide?.85:.79+.122*depth;
 const a=Math.abs(w)/W,b=Math.abs(h)/H;
 if(i===0&&s.id!=='48a67547'||a>.9&&b>.88&&Math.abs(x-cx)<W*.25&&Math.abs(y-cy)<H*.26)return full;
 return [.5+(cx-x)/W-a/2,.5+(cy-y)/H-b/2,a,b];
}

function frame(s,i){
 if(s.layers.length===1)return [0,0,1,1];
 if(s.id==='02a74758'&&i===3)return [-.02,-.04,.81,1.10];
 const fixed=borderFrame(s,i)||portFrame(s,i)||(s.category==='Eventos y decisiones'&&eventDetail(s,i))||
             (s.category==='Interiores'&&interiorFrame(s,i))||(s.category==='Expediciones'&&expeditionFrame(s,i));
 if(fixed)return fixed;
 let [x,y,w,h]=projection(s,i);
 const zoom={'27762478':[1.20,-.009,-.092],'5d49c31d':[1.20,-.009,-.092],
              '6d67d42c':[1.14,-.095,-.07],'82c8e86f':[1.23,-.09,-.01],'c8661815':[1.15,-.08,-.058]}[s.id];
 if(zoom) {
  const [z,dx,dy]=zoom;
  x=x*z+dx;y=y*z+dy;w*=z;h*=z;
 }
 if(s.category==='Expediciones'){
  // Los planos panorámicos dejan un margen para el paralaje. Anclar sus
  // bordes evita que se vea el final del recorte en la cámara estática.
  if(w>=.8){
   w=Math.max(w,1);x=Math.max(1-w,Math.min(x,0));
   if(h>=.82){h=Math.max(h,1);y=Math.max(1-h,Math.min(y,0))}
   else if(y+h>.78)h=Math.max(h,1-y);
   else if(y<.15)y=Math.min(0,y);
  }
  const l=s.layers[i];
  if(h>.77&&y>0&&y<.165){h+=y;y=0}
  if(h>.29&&y+h>.84&&y+h<1)h=1-y;
  if(w>.2&&x>0&&x<.09){w+=x;x=0}
  if(w>.2&&x+w>.90&&x+w<1)w=1-x;
  if(l.id==='9eaf1454'&&l.name.startsWith('Upper-level'))return [.48,-.018,.54,.55];
  if(l.id==='433f8b23'&&i>=5)return i===5?[-.03,.43,.327,.62]:[.40,.489,.418,.561];
  if(l.id==='d81a734d'&&l.name.startsWith('Rock Left'))return [-.024,-.2,.26,.83];
  if(l.name.startsWith('Foreground Snow')&&l.pose[7]===20)return [-.42,.51,1.85,1.07];
 }
 if(s.category==='Eventos y decisiones'&&!zoom){
  if(w>=.78){
   w=Math.max(w,1);x=Math.max(1-w,Math.min(x,0));
   if(y+h>.67&&y>.1)h=Math.max(h,1-y);
  }
  if(h>=.82){
   h=Math.max(h,1);y=Math.max(1-h,Math.min(y,0));
  }
 }
 // Una cámara estática debe cubrir las esquinas aun cuando rote el fondo.
 if(w>=1&&h>=1&&s.category!=='Efectos'){
  const angle=transform(s,i)[2],c=Math.abs(Math.cos(angle)),t=Math.abs(Math.sin(angle));
  if(t>0&&t<.35){
   const extraX=(c+.5*t-1)/2,extraY=(c+2*t-1)/2;
   x-=extraX;y-=extraY;w+=2*extraX;h+=2*extraY;
  }
 }
 // Mantener visibles las piezas que entran desde fuera del encuadre durante la animación.
 const insetX=Math.min(w/2,.12),insetY=Math.min(h/2,.12);
 return [Math.max(insetX-w,Math.min(x,1-insetX)),Math.max(insetY-h,Math.min(y,1-insetY)),w,h];
}
function projection(s,i){
 const l=s.layers[i];

 // Encuadres de Finales. Mantener el fondo cubierto y los cortes de los
 // personajes, la nieve y las piezas de primer plano fuera del campo de visión.
 if (s.id==='54bb3b7f' && l.id!=='3a797445') return [
  [0,0,1,1],[-.03,-.05,1.06,1.11],[-.03,.035,1.06,1.005],[.635,.396,.402,.733],
  [-.05,-.075,.26,1.14],[.24,.551,.185,.063],[.577,.532,.155,.069]
 ][Math.floor(i/2)];
 if (s.id==='c944cc5e') return [
  [-.33,-.105,1.39,1.22],[-.21,.095,1.26,.615],[-.15,-.025,1.20,1.20],
  [-.16,-.05,1.24,1.24],[-.085,.50,1.17,.585],[-.305,.03,.53,1.06],[.55,-.10,.66,1.32]
 ][i];
 if (s.id==='bab923c7' && i>=2 && i<16) return [
  [.274,.138,.179,.897],[.504,.166,.162,.91],[.793,.204,.128,.86],[.048,.159,.165,.92],
  [.379,.343,.193,.718],[.561,.153,.212,.891],[.175,.099,.251,.951]
 ][Math.floor((i-2)/2)];
 if (s.id==='db05c86d' && i>=3 && i<14) return [
  [.019,.052,.931,1.185],[.292,.078,.189,1.032],[.311,.36,.19,.378],[.461,.074,.204,.962],
  [.048,.093,.265,.919],[.657,.117,.218,.916]
 ][i<9?Math.floor((i-3)/2):Math.floor(i/2)-1];

 if(s.id==='ee29e397')return framing.hunt[i];
 if(s.id==='2bf976a6')return framing.hunt[Math.max(0,i-1)];
 if(['670ea8c3','1df72411'].includes(s.id))return framing.train[i];
 if(['9e7fb09c','49ff3198'].includes(s.id))return framing.cabin[i];
 // El muelle termina en el borde derecho del atlas. La estela debe cubrir
 // el corte del casco y coincidir con los témpanos que ya aparecen en el fondo.
 if(['e92ba1bf','d550c02e'].includes(s.id))return [[-.052,-.07,1.10,1.18],[.682,.294,.335,.325],[.027,-.21,.813,1.25],[-.44,.165,1.896,.953]][i];
 const [x,y,z,w,h]=l.pose;
 const [bx,by,bz,bw,bh]=s.layers[0].pose;
 if(s.layers.length===1||!bw||!bh)return [0,0,1,1];
 if(s.category==='Interiores'&&l.rect[2]===1&&l.rect[3]===1)return [0,0,1,1];
 if(s.category==='Expediciones'){
  // La cámara contempla los planos desde el eje Z positivo. X crece hacia la izquierda.
  const centered=Math.abs(bw/bh)>1.55 && Math.abs(bw/bh)<2.65 && Math.abs(bw)>1.9;
  const depth=1.1-z;
  const W=Math.max(1.05,2.65+.74*depth),H=W/2;
  const a=Math.abs(w)/W,b=Math.abs(h)/H;
  const cx=.5+(.7+.89*depth-x)/W,cy=.5+(1.32+.43*depth-y)/H;
  if(centered&&i===0)return [0,0,1,1];
  if(centered&&z===bz&&Math.abs(w)>=.98*Math.abs(bw)&&Math.abs(h)>=.98*Math.abs(bh)&&x===bx&&y===by)return [0,0,1,1];
  const [u,v,du,dv]=l.rect;
  return [cx-a/2,cy-b/2,a*Math.min(1,(1-u)/du),b*Math.min(1,(1-v)/dv)];
 }
 if(s.category==='Eventos y decisiones'){
  const event=eventFrame(s,i);
  if(event)return event;
 }
 // Proyección aproximada del plano base. No se simulan las partículas ni la cámara animada.
 if(s.category==='Eventos y decisiones'&&Math.abs(bw/bh-1)<.1&&bz<=-2){
  if(bz===z)return [0,0,1,1];
  const size=Math.max(2.5,Math.abs(bw)-(z-bz));
  const a=Math.abs(w)/size,b=Math.abs(h)/size;
  return [.5+(.12*(z-bz)+bx*.22-x)/size-a/2,.5+(by-y)/size-b/2,a,b];
 }
 const factor=Math.max(.54,1-.066*(z-bz));
 const W=Math.abs(bw)*factor,H=Math.abs(bh)*factor;
 const cx=.5+(bx-x)/W;
 const cy=.5+(by-y)/H;
 const a=Math.abs(w)/W,b=Math.abs(h)/H;
 return [cx-a/2,cy-b/2,a,b];
}
