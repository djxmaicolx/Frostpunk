function renderer(canvas){
  const gl=canvas.getContext('webgl2',{alpha:false,antialias:true,preserveDrawingBuffer:true});
  if(!gl)throw Error('WebGL 2 no está disponible. Puedes abrir las referencias y guardar el modelo GLB.');
  const vertex=`#version 300 es
  layout(location=0) in vec3 position;
  layout(location=1) in vec2 coord;
  layout(location=2) in mat4 model;
  layout(location=6) in vec3 localNormal;
  layout(location=7) in vec4 motion;
  uniform vec3 snowSpan,gravity;
  uniform vec4 sizes,alphas;
  uniform vec2 knots;
  uniform float spin,windFactor;
  out float phase,rotation;
  // Los nodos de Liquid se interpolan por edad normalizada de cada partícula.
  float curve(vec4 values,float t){
    if(t<knots.x)return mix(values.x,values.y,t/knots.x);
    if(t<knots.y)return mix(values.y,values.z,(t-knots.x)/(knots.y-knots.x));
    return mix(values.z,values.w,(t-knots.y)/(1.-knots.y));
  }
  out vec3 smoothNormal;
  uniform int firstInstance;
  flat out int instanceID;
  out vec2 texcoord;
  uniform vec2 sunDir;
  uniform float halfWidth,seconds;
  uniform vec4 view;
  uniform vec4 center;
  uniform bool shadowPass,particles;
  out vec3 world,light;
  out float depth,opacity;
  void main(){
    instanceID=firstInstance+gl_InstanceID;texcoord=coord;opacity=1.;
    if(particles){
      world=position;
      float seed=coord.y;
      float age=fract(seconds/motion.w+seed),t=age*motion.w;
      phase=age;
      rotation=seed*6.283185+radians(spin)*t;
      if(coord.x<1.5){
        bool stack=coord.x<.5;
        world+=motion.xyz*t*(1.-age*.4)+gravity*t*t*.08;
        world+=windFactor*vec3(age*age*10.+sin(age*8.+seed*20.)*age,0.,age*(2.+cos(seed*20.)))*(stack?1.:.48);
        opacity=curve(alphas,age)*(stack?.27:.65)*smoothstep(0.,.1,age);
        gl_PointSize=curve(sizes,age)*(stack?28.:6.);
      }else if(coord.x<3.5){
        gl_PointSize=coord.x<2.5?6.2:3.3;
        opacity=.71+.11*sin(seconds*3.+seed*80.)+.06*sin(seconds*9.+seed*46.);
      }else if(coord.x>4.5){
        world+=motion.xyz*t+.5*gravity*t*t;
        opacity=curve(alphas,age)*.88;
        gl_PointSize=curve(sizes,age)*(coord.x>5.5?4.5:9.);
      }else{
        // Partículas en volumen. El ciclo se cierra fuera del centro de la cámara.
        vec3 span=snowSpan;
        vec3 origin=vec3(center.x,14.,center.y);
        world=origin+mod(position-origin+motion.xyz*seconds,span)-span*.5;
        world.x+=sin(seed*900.+seconds)*.38;
        opacity=curve(alphas,age)*1.25*smoothstep(-3.,2.,world.y)*(1.-smoothstep(20.,29.,world.y));
        gl_PointSize=curve(sizes,age)*(1.3+seed);
      }
    }else{
      world=(model*vec4(position,1.)).xyz;
      mat3 basis=mat3(model);
      vec3 scale2=vec3(dot(basis[0],basis[0]),dot(basis[1],basis[1]),dot(basis[2],basis[2]));
      smoothNormal=basis*(localNormal/max(scale2,vec3(.000001)));
    }
    light=vec3((world.x+sunDir.x*world.y)/270.,(world.z+sunDir.y*world.y)/270.,-world.y/220.);
    if(shadowPass){gl_Position=vec4(light,1.);return;}
    vec3 p=world-vec3(center.x,0.,center.y);
    float d=p.x*view.y-p.z*view.x;
    float h=p.x*view.x+p.z*view.y;
    float e=view.z,c=sqrt(1.-e*e);
    float w=914./view.w-c*d-e*p.y;
    depth=w;
    if(particles)gl_PointSize=clamp(gl_PointSize*914./max(w,1.),1.,170.);
    gl_Position=vec4(h*914./halfWidth,((center.z-center.w)*w-914.*(e*d-c*p.y))/center.z,w*1.0006-.61,w);
  }`;
  const fragment=`#version 300 es
  precision highp float;
  in vec3 world,light,smoothNormal;
  flat in int instanceID;
  uniform bool picking;
  uniform sampler2D normalTex,snowTex;
  uniform bool hasNormal,hasSnow;
  in float depth,opacity,phase,rotation;
  uniform sampler2D sheet;
  uniform vec2 frames;
  float sprite(vec2 p){
    float c=cos(rotation),s=sin(rotation);
    vec2 uv=mat2(c,s,-s,c)*p*.49+.5;
    float frame=floor(phase*frames.x*frames.y);
    vec2 cell=vec2(mod(frame,frames.x),floor(frame/frames.x));
    return texture(sheet,(cell+uv)/frames).r;
  }
  in vec2 texcoord;
  uniform sampler2D slopes,field,noiseTex,mudTex,localLight;
  uniform sampler2D seaNormal,foamTex,coast;
  uniform bool relief;
  uniform vec3 tint,sky,sunColor,bounce,haze,eye,glowTint;
  uniform vec4 grade,heightFog;
  uniform float fogDensity;
  uniform vec2 sunDir,fog;
  uniform float exposure,seconds,shadowStrength,seaTime;
  uniform vec2 resolution;
  uniform vec4 landRect,seaBounds,seaDrift,seaTiling,wind;
  uniform sampler2D diffuseMap;
  uniform int surface;
  uniform bool hasMap,night,summer,particles,ledge,heater,tower;
  uniform highp sampler2DShadow shadows;
  uniform bool shadowPass;
  out vec4 color;
  void main(){
    if(particles){
      vec2 p=gl_PointCoord*2.-1.;
      float r=dot(p,p);
      if(r>1.)discard;
      if(texcoord.x<1.5){
        vec3 smoke=texcoord.x<.5?vec3(.31,.34,.39):vec3(.81,.87,.94);
        color=vec4(smoke*(night?.58:1.),opacity*sprite(p)*(1.-r));
      }else if(texcoord.x>4.5){
        vec3 lit=texcoord.x>5.5?vec3(1.,.61,.17):vec3(.72,.88,.95);
        color=vec4(lit,opacity*sprite(p)*(1.-r));
      }else if(texcoord.x<3.5){
        float halo=pow(1.-r,4.);
        color=vec4(mix(vec3(1.,.35,.09),vec3(1.,.92,.68),exp(-r*85.)),
                   opacity*(.32*halo+exp(-r*300.))*(night||summer||texcoord.x<2.5?1.:.42));
      }else color=vec4(.91,.97,1.,opacity*(1.-r));
      return;
    }
    vec4 pigment=hasMap?texture(diffuseMap,texcoord):vec4(tint,1.);
    if(pigment.a<.36)discard;
    if(picking){
      color=vec4(float(instanceID&255),float((instanceID>>8)&255),0.,255.)/255.;
      return;
    }
    if(shadowPass){color=vec4(1.);return;}
    vec3 n=-normalize(cross(dFdx(world),dFdy(world)));
    if(dot(smoothNormal,smoothNormal)>.000001){
      vec3 smoothN=normalize(smoothNormal);
      n=normalize(mix(n,faceforward(smoothN,-n,smoothN),.88));
    }
    float roughness=.67;
    if(hasNormal){
      // La paleta convierte A/G/R de Liquid en normal X/Y y rugosidad.
      vec3 material=texture(normalTex,texcoord).rgb;
      vec2 xy=material.rg*2.-1.;
      roughness=clamp(material.b,.16,.96);
      vec3 a=cross(dFdy(world),n),b=cross(n,dFdx(world));
      vec2 u=dFdx(texcoord),v=dFdy(texcoord);
      vec3 tangent=a*u.x+b*v.x,bitangent=a*u.y+b*v.y;
      float scale=inversesqrt(max(.00000000001,max(dot(tangent,tangent),dot(bitangent,bitangent))));
      float nz=sqrt(max(.05,1.-dot(xy,xy)));
      n=normalize(n*nz+(tangent*xy.x-bitangent*xy.y)*scale*.9);
    }
    vec2 st=(world.xz-landRect.xy)/landRect.zw;
    vec4 ground=texture(field,st);
    float melt=ground.r;
    vec3 alb=pigment.rgb;
    if(surface==1){
      // El grano del terreno es fijo. El viento solo desplaza la nieve superficial.
      vec2 drift=world.xz*.043;
      vec3 detail=texture(noiseTex,drift).rgb-.49;
      if(relief){
        vec2 grad=(texture(slopes,st).rg-vec2(.502))*1.417;
        vec3 normal=normalize(vec3(grad.x,1.,grad.y));
        n=normalize(mix(n,normal,.76*smoothstep(.35,.8,n.y)*(1.-melt)));
      }
      vec2 fine=vec2(detail.r,texture(noiseTex,drift.yx+.34).r-.49);
      if(hasSnow&&!summer)fine+=(texture(snowTex,st*vec2(20.,50.)).rg-.5)*1.1;
      n=normalize(n+vec3(fine.x,0.,fine.y)*(summer?.57:.27));
      vec3 mud=texture(mudTex,st*60.).rgb;
      float patches=texture(noiseTex,st*4.).r;
      if(summer)alb=mix(alb,mud,smoothstep(.47,.67,patches)*.54)*vec3(.82,.92,.89);
      else {
        alb=mix(tint,alb,.36)+.065*detail;
        float square=1.-smoothstep(11.7,14.1,length(world.xz));
        melt=max(melt,square);
        alb=mix(alb,mud*.68,smoothstep(.12,1.,melt));
      }
      float material=floor(ground.b*255.+.5);
      if(material>.5)alb=mix(alb,.52+.28*cos(material*2.4+vec3(0.,2.,4.)),.68);
    }
    if(surface==2&&!summer){
      float cap=smoothstep(.18,.93,n.y+.31*(texture(noiseTex,world.xz*.08).r-.5));
      alb=mix(alb*vec3(.63,.78,.88),vec3(.74,.83,.91),cap*.64);
    }
    if(surface==3)alb=mix(alb,tint,.27);
    if(surface==2&&ledge)alb*=vec3(.51,.61,.72);
    if(surface==4){
      float t=seconds*seaTime;
      vec2 uv=world.xz*seaTiling.xy+seaDrift.xy*t;
      vec2 swell=texture(seaNormal,uv).rg+texture(seaNormal,uv.yx*2.7-wind.xy*t*.012).gr-1.;
      vec2 shore=(world.xz-seaBounds.xy)/(seaBounds.zw-seaBounds.xy);
      float edge=texture(coast,clamp(shore,0.,1.)).r*step(0.,shore.x);
      float foam=texture(foamTex,world.xz*seaTiling.zw+seaDrift.zw*t+swell*wind.z).r;
      n=normalize(vec3(swell.x,1.,swell.y));
      alb=mix(vec3(.12,.34,.40)+.16*swell.x,vec3(.76,.88,.87),clamp(edge*(.4+foam*2.),0.,1.));
    }
    vec3 uv=light*.5+.5;
    vec3 direct=normalize(vec3(-sunDir.x,1.,-sunDir.y));
    vec3 observer=normalize(eye-world);
    float diffuse=max(0.,dot(n,direct));
    float shade=0.;
    if(max(abs(light.x),abs(light.y))<.998){
      vec2 texel=1./vec2(textureSize(shadows,0));
      float bias=.00018+.00042*(1.-diffuse);
      for(int i=-1;i<=1;i++)for(int j=-1;j<=1;j++)
        shade+=1.-texture(shadows,vec3(uv.xy+vec2(i,j)*texel*1.25,uv.z-bias));
    }
    shade*=shadowStrength/9.;
    vec3 ambient=mix(bounce,sky,clamp(.65+.35*n.y,0.,1.));
    vec3 sun=sunColor*(.09+diffuse)*(1.-.91*shade);
    // Destellos dependientes del ángulo y del tipo de superficie.
    float gloss=max(0.,dot(n,normalize(observer+direct)));
    float fresnel=pow(1.-clamp(dot(n,observer),0.,1.),4.);
    float wet=surface==4?1.:surface==6?.45:surface==1?melt*.45:0.;
    float spec=surface==5?.32:surface==0?.17:surface==2?.09:surface==3?.035:.055;
    vec3 base=alb*(ambient+sun);
    float power=mix(24.,94.,wet);
    if(hasNormal && (surface==5||surface==0||surface==6)){
      // Las chapas lisas concentran el reflejo. La madera y la piedra lo dispersan.
      float polish=1.-roughness;
      power=mix(8.,128.,polish*polish);
      spec*=mix(.26,1.52,polish);
      base+=sky*(.035+.16*fresnel)*polish*(.5+.5*n.y);
    }
    base+=sunColor*pow(gloss,power)*(spec+.78*wet)*(1.-shade)*diffuse;
    base=mix(base,sky*1.35,wet*fresnel*.65);
    if(surface==1){
      base*=mix(1.-grade.z*1.65,1.,ground.g);
      if(!summer){
        vec2 trail=world.xz*vec2(.015,.074)-vec2(.045,.004)*seconds;
        float powder=smoothstep(.57,.74,texture(noiseTex,trail).r);
        base+=vec3(.035,.044,.05)*powder*(1.-melt)*max(0.,n.y);
      }
      base+=.045*(1.-melt)*max(0.,n.y)*vec3(.9,.95,1.);
      if(!summer)base*=.98+.26*dot(n.xz,normalize(-sunDir));
    }
    if(surface==6){
      float frost=summer?0.:.28*smoothstep(.32,.68,texture(noiseTex,world.xz*.24).r);
      base=mix(base*vec3(.69,.78,.85),sky,frost);
    }
    if(surface==5){
      base*=vec3(.79,.84,.91);
      if(!summer){
        float dust=smoothstep(.5,.94,n.y+.22*(texture(noiseTex,world.xz*.25).r-.5));
        base=mix(base,vec3(.70,.80,.89)*(ambient+sun),dust*(night?.15:.31));
      }
    }
    if(surface==0&&!summer)base=mix(base*vec3(.60,.71,.83),vec3(.73,.83,.88)*ambient,.24*smoothstep(.35,1.,n.y));
    if(tower){
      float core=1.-smoothstep(3.,7.,length(world.xz));
      float vents=smoothstep(12.,16.,world.y)*(1.-smoothstep(22.,25.,world.y));
      if(heater){
        float pulse=.91+.06*sin(3.2*seconds)+.03*sin(8.*seconds+world.y);
        base+=vec3(.69,.24,.055)*core*vents*pulse*smoothstep(.04,.31,alb.r-alb.b);
      }else base*=1.-core*.18;
    }
    if(night)base=base*vec3(.47,.53,.58)+vec3(.024,.045,.066);
    if(summer)base=base*vec3(.36,.45,.61)+vec3(.018,.049,.083);
    base*=exposure;
    if(night&&surface==5)base+=vec3(.57,.24,.12)*smoothstep(.055,.34,alb.r-alb.b)*(.94+.06*sin(seconds*2.7+world.x));
    vec3 lights=texture(localLight,st).rgb;
    float flicker=.95+.05*sin(seconds*3.1+world.x*.25)*cos(seconds*5.2+world.z*.25);
    base+=lights*(.40+.48*alb)*(night?.92:summer?.18:.21)*exp(-.037*abs(world.y))*flicker;
    base+=glowTint*grade.w*max(lights.r-.32,0.)*(night?.28:.045)*flicker;
    float lowFog=1.-smoothstep(heightFog.x,heightFog.y,world.y);
    float aerial=1.-exp(-fogDensity*max(depth-fog.x,0.));
    float mist=.5*smoothstep(119.,340.,length(world.xz))+
      fog.y*.29*aerial+lowFog*heightFog.z*heightFog.w*(ledge?1.03:.31);
    base=mix(base,haze,clamp(mist,0.,.78));
    base*=vec3(.99,.971,.97);
    base+=max(base-.47,vec3(0.))*vec3(.16,.10,.01);
    if(!summer&&!night){
      // Dispersión en la nieve alta del borde y bruma fría en las zonas hundidas.
      float rim=smoothstep(22.,88.,world.y)*smoothstep(122.,255.,depth);
      base=mix(base,vec3(.95,.97,.99),rim*(.12+.53*max(0.,n.y)));
      base+=.08*smoothstep(170.,250.,depth)*vec3(.94,1.,1.);
    }
    if(summer){
      float pit=1.-smoothstep(-30.,-2.,world.y);
      float vapour=texture(noiseTex,world.xz*.04+vec2(.01,-.013)*seconds).r;
      base=mix(base,vec3(.13,.27,.29)*(.64+.68*vapour),pit*(1.-smoothstep(10.,17.,length(world.xz))));
      base=vec3(.076,.161,.191)+(base-vec3(.073,.135,.145))*1.32;
      base+=.017*lights;
    }
    vec2 screen=gl_FragCoord.xy/resolution-.5;
    if(!night&&!summer){
      // La niebla aclara el perímetro y suaviza las sombras lejanas.
      float scatter=smoothstep(.19,.62,length(screen))*smoothstep(80.,225.,depth);
      base=mix(base,haze,scatter*.22);
    }
    float luminance=dot(base,vec3(.2126,.7152,.0722));
    base=mix(vec3(luminance),base,mix(1.,grade.y,night?.28:summer?.15:.55));
    float pivot=night||summer?.20:.55;
    base=(base-pivot)*(1.+.12*(grade.x-1.))+pivot;
    if(ledge&&!night)base=mix(base,vec3(.38,.51,.61),.28);
    if(!summer&&!night&&!ledge){
      float sunlit=1.-shade;
      base*=mix(vec3(.88,.96,1.035),vec3(1.055,1.,.945),sunlit);
      base=mix(base,haze*.78,.13*smoothstep(120.,210.,depth));
      if(surface==1)base*=clamp(1.+.27*dot(n.xz,normalize(-sunDir)),.80,1.20);
      // Dispersión de la luz sobre la cresta del cráter, visible desde lejos.
      float crest=smoothstep(24.,69.,world.y)*smoothstep(145.,225.,depth+.55*world.y);
      base=mix(base,vec3(.94,.97,.99),crest*.43);
      base+=.052*smoothstep(190.,275.,depth)*vec3(1.,.85,.56);
    }
    if(!summer&&!night){
      // Comprimir los blancos sin perder las estrías de la nieve iluminada.
      vec3 high=max(base-.79,vec3(0.));
      base-=high-high/(1.+3.6*high);
    }
    base*=1.-.49*smoothstep(.31,.71,length(screen));
    color=vec4(base,1.);
  }`;
  const program=gl.createProgram();
  for(const [type,src] of [[gl.VERTEX_SHADER,vertex],[gl.FRAGMENT_SHADER,fragment]]){
    const sh=gl.createShader(type);gl.shaderSource(sh,src);gl.compileShader(sh);
    if(!gl.getShaderParameter(sh,gl.COMPILE_STATUS))throw Error(gl.getShaderInfoLog(sh));
    gl.attachShader(program,sh);
  }
  gl.linkProgram(program);
  if(!gl.getProgramParameter(program,gl.LINK_STATUS))throw Error(gl.getProgramInfoLog(program));
  gl.useProgram(program);gl.enable(gl.DEPTH_TEST);
  const locations=new Map();
  function uniform(name){
    if(!locations.has(name))locations.set(name,gl.getUniformLocation(program,name));
    return locations.get(name);
  }
  const tint=uniform('tint');
  const gpu=new Map(),tex=gl.createTexture(),fb=gl.createFramebuffer();
  gl.bindTexture(gl.TEXTURE_2D,tex);
  const shadowSize=min(4096,gl.getParameter(gl.MAX_TEXTURE_SIZE));
  gl.texStorage2D(gl.TEXTURE_2D,1,gl.DEPTH_COMPONENT24,shadowSize,shadowSize);
  for(const p of [gl.TEXTURE_MIN_FILTER,gl.TEXTURE_MAG_FILTER])gl.texParameteri(gl.TEXTURE_2D,p,gl.LINEAR);
  gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_COMPARE_MODE,gl.COMPARE_REF_TO_TEXTURE);
  gl.bindFramebuffer(gl.FRAMEBUFFER,fb);gl.framebufferTexture2D(gl.FRAMEBUFFER,gl.DEPTH_ATTACHMENT,gl.TEXTURE_2D,tex,0);
  gl.drawBuffers([gl.NONE]);gl.readBuffer(gl.NONE);
  if(gl.checkFramebufferStatus(gl.FRAMEBUFFER)!==gl.FRAMEBUFFER_COMPLETE)throw Error('Error al crear el mapa de sombras.');
  const cache=new Map(),needed=new Set(),pending=new Map(),plain=gl.createTexture();
  gl.activeTexture(gl.TEXTURE1);gl.bindTexture(gl.TEXTURE_2D,plain);
  gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA,1,1,0,gl.RGBA,gl.UNSIGNED_BYTE,new Uint8Array([255,255,255,255]));
  gl.uniform1i(uniform('diffuseMap'),1);
  // El filtrado de vistas oblicuas conserva las fachadas y el empedrado al alejarse.
  const anisotropy=gl.getExtension('EXT_texture_filter_anisotropic');
  const samples=anisotropy?min(8,gl.getParameter(anisotropy.MAX_TEXTURE_MAX_ANISOTROPY_EXT)):1;
  function texture(key,source=atlas.textures[key]){
    if(!key)return;
    needed.add(key);
    if(cache.has(key))return;
    const im=new Image();
    cache.set(key,null);pending.set(key,im);
    im.onload=()=>{
      if(pending.get(key)!==im)return;
      pending.delete(key);
      const tex=gl.createTexture();
      gl.activeTexture(gl.TEXTURE1);gl.bindTexture(gl.TEXTURE_2D,tex);
      gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA,gl.RGBA,gl.UNSIGNED_BYTE,im);
      gl.generateMipmap(gl.TEXTURE_2D);
      gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.LINEAR_MIPMAP_LINEAR);
      if(anisotropy)gl.texParameterf(gl.TEXTURE_2D,anisotropy.TEXTURE_MAX_ANISOTROPY_EXT,samples);
      cache.set(key,tex);if(source.startsWith("iVBOR"))dirty=true;redraw();
    };
    im.onerror=()=>{if(pending.get(key)===im){pending.delete(key);warn('No se pudo leer la textura '+key)}};
    im.src=(source.startsWith('iVBOR')?'data:image/png;base64,':'data:image/jpeg;base64,')+source;
  }
  const hasMap=uniform('hasMap'),surface=uniform('surface');
  let entries,dirty,owners;
  const handles=new Map();
  // Un píxel sin multisampling evita mezclar identificadores en los contornos.
  const selection=gl.createFramebuffer();
  gl.bindFramebuffer(gl.FRAMEBUFFER,selection);
  for(const [format,point] of [[gl.RGBA8,gl.COLOR_ATTACHMENT0],[gl.DEPTH_COMPONENT24,gl.DEPTH_ATTACHMENT]]){
    const target=gl.createRenderbuffer();
    gl.bindRenderbuffer(gl.RENDERBUFFER,target);
    gl.renderbufferStorage(gl.RENDERBUFFER,format,1,1);
    gl.framebufferRenderbuffer(gl.FRAMEBUFFER,point,gl.RENDERBUFFER,target);
  }
  if(gl.checkFramebufferStatus(gl.FRAMEBUFFER)!==gl.FRAMEBUFFER_COMPLETE)throw Error('Selección 3D no disponible');
  // Preparar al cambiar de escena. El coste de las luces no se multiplica por los vértices.
  const field=gl.createTexture(),lightMap=gl.createTexture(),fx=gl.createVertexArray(),dots=gl.createBuffer();
  let pointCount=0,period,heater=false,hasGenerator=false;
  const batchesFX=new Map();
  function upload(tex,unit,n,data){
    gl.activeTexture(gl.TEXTURE0+unit);gl.bindTexture(gl.TEXTURE_2D,tex);
    gl.texImage2D(gl.TEXTURE_2D,0,gl.RGBA,n,n,0,gl.RGBA,gl.UNSIGNED_BYTE,data);
    for(const p of [gl.TEXTURE_WRAP_S,gl.TEXTURE_WRAP_T])gl.texParameteri(gl.TEXTURE_2D,p,gl.CLAMP_TO_EDGE);
    gl.generateMipmap(gl.TEXTURE_2D);
  }
  function atmosphere(scene,hot){
    hasGenerator=scene.generator.size>0;heater=hot&&hasGenerator;
    const {x,z,width,depth,side:n}=map.land,v=scene.meshes.get('land').v;
    gl.uniform4f(uniform('landRect'),x,z,width,depth);
    const data=new Uint8Array(4*n*n);
    for(let i=0;i<n*n;i++){
      const y=v[3*i+1];
      let occ=0;
      if(i%n>5&&i%n<n-6&&i>6*n&&i<n*(n-6)){
        for(const d of [2,2*n,5,5*n]){
          const rise=v[3*(i+d)+1]+v[3*(i-d)+1]-2*y;
          occ+=min(1,max(0,rise*.55));
        }
      }
      data[4*i]=Math.round(255*(scene.mask?.[i]||0));data[4*i+1]=255-55*occ;data[4*i+2]=scene.paint?.[i]||0;
    }
    upload(field,3,n,data);
    const pixels=new Uint8ClampedArray(n*n*4),points=[];
    let seed=414;
    const random=()=>((seed=Math.imul(seed,1664525)+1013904223>>>0)/4294967296);
    function light([px,py,pz],rgb,r,power){
      const u=(px-x)*n/width,w=(pz-z)*n/depth,rx=n*r/width,rz=n*r/depth;
      for(let j=max(0,Math.floor(w-rz));j<min(n,w+rz);j++)for(let i=max(0,Math.floor(u-rx));i<min(n,u+rx);i++){
        const d=((i+.5-u)/rx)**2+((j+.5-w)/rz)**2;
        if(d>1)continue;
        const k=4*(j*n+i),intensity=power*(1-d)**2;
        for(let l=0;l<3;l++)pixels[k+l]+=intensity*rgb[l]**2/255;
      }
    }
    // Resplandor de los escombros incandescentes de Invernia. Se desplaza con su recurso.
    if(map.id==='f3b88360')for(const [key,kind,m] of scene.nodes){
      if(kind!=='ruin'||/noglow/i.test(atlas.meshes[key].name))continue;
      const p=[m[9],m[10]+2,m[11]];
      light(p,[255,161,96],7,.33);
    }
    for(const l of map.lights){
      const strength=l.physical?min(.38,.15*l.power/3144444):min(.46,.51*l.power);
      light(l.p,l.rgb,l.radius,strength*max(.04,1-(l.p[1]/l.radius)**2));
    }
    batchesFX.clear();
    function dot(p,type,profile){
      const id=profile?.id||'glow';
      if(!batchesFX.has(id)){
        if(profile?.sheet)texture(profile.sheet);
        batchesFX.set(id,{profile,data:[]});
      }
      const batch=batchesFX.get(id);
      const velocity=profile?profile.velocity.map((v,i)=>v+(random()*2-1)*profile.variation[i]):[0,0,0];
      batch.data.push(...p,type,random(),...velocity,profile?.life||1);
    }
    for(const effect of scene.effects){
      if(!heater&&scene.generator.has(effect))continue;
      const [type,p,color,r,power]=effect;
      if(type==='lamp'){
        light(p,color,min(17,r*1.36),min(.65,.24*Math.sqrt(power))*max(.08,1-Math.abs(p[1])/max(8,r*1.5)));
        if(color[0]>color[2])dot(p,3);
      }else if(type==='fire'){
        light(p,[255,159,86],6,.52);dot(p,2);
        const embers=atlas.environment.sparks;
        for(let i=0;i<min(10,embers.life*embers.rate);i++)dot(p,6,embers);
      }else{
        const stack=type==='stack';
        for(let i=0;i<min(stack?22:9,color.life*color.rate);i++)dot(p,stack?0:1,color);
        if(stack)dot(p,2);
      }
    }
    if(map.weather){
      const p=map.weather;
      gl.uniform3fv(uniform('snowSpan'),p.size);
      for(let i=0;i<p.life*p.rate;i++)dot(p.size.map(v=>random()*v),4,p);
    }else if(map.water){
      const {splash,sources}=map.water;
      for(const source of sources)for(let i=0;i<splash.life*splash.rate;i++)dot(source,5,splash);
    }
    for(const batch of batchesFX.values()){
      batch.start=points.length/9;batch.count=batch.data.length/9;
      points.push(...batch.data);delete batch.data;
    }
    pointCount=points.length/9;
    gl.bindVertexArray(fx);gl.bindBuffer(gl.ARRAY_BUFFER,dots);
    gl.bufferData(gl.ARRAY_BUFFER,new Float32Array(points),gl.STATIC_DRAW);
    gl.enableVertexAttribArray(0);gl.vertexAttribPointer(0,3,gl.FLOAT,false,36,0);
    gl.enableVertexAttribArray(1);gl.vertexAttribPointer(1,2,gl.FLOAT,false,36,12);
    gl.enableVertexAttribArray(7);gl.vertexAttribPointer(7,4,gl.FLOAT,false,36,20);
    upload(lightMap,6,n,new Uint8Array(pixels.buffer));
    const a=atlas.environment;
    texture(a.noise);texture(a.snowNormal);texture(a.mud);
    if(map.water){
      const w=map.water;
      texture(w.normal);texture(w.foam);texture(w.mask);
      gl.uniform4fv(uniform('seaBounds'),w.bounds);
      gl.uniform4f(uniform('seaDrift'),...w.flow,w.drift[0],w.drift[1]);
      gl.uniform4f(uniform('seaTiling'),...w.tiling,...w.foamScale);
      gl.uniform4f(uniform('wind'),...w.wind,w.amplitude,0);
      gl.uniform1f(uniform('seaTime'),w.time);
    }
  }
  function lighting(hour){
    const p=map.lighting.presets[hour],night=hour==='00'||hour==='04';
    const star=night?p.moon:p.sun;
    // Calibración del azimut de referencia. Los otros perfiles giran respecto a esa base.
    const [dx,dz,exp]=({'13c36b98':[-.47,-2.07,.98],'06a7bdeb':[-.50,-1.84,1.12],
      '814a3248':[-.61,-1.91,1.06],'5c086a66':[.8,1.65,.66],'f3b88360':[1.45,-1,1.02],
      '0d8ed6c5':[1.5,-1.32,.74]})[map.id]??[-.47,-2.07,.98];
    const [progress,yaw,tilt]=star.orbit;
    const base=map.lighting.presets[map.lighting.initial];
    const [start,rotation]=(map.lighting.initial==='00'?base.moon:base.sun).orbit;
    const angle=Math.atan2(dz,dx)+(progress-start+yaw-rotation+(map.sun??276)-276)*PI/180;
    const len=1/max(.29,Math.abs(sin(progress*PI/180)*sin(tilt*PI/180)));
    const ref=hour===map.lighting.initial&&(map.sun??276)===276;
    gl.uniform2f(uniform('sunDir'),ref?dx:len*cos(angle),ref?dz:len*sin(angle));
    gl.uniform1i(uniform('night'),night);
    gl.uniform1f(uniform('exposure'),exp*2**((11.55-p.ev)*.16));
    gl.uniform1f(uniform('shadowStrength'),p.shadow);
    gl.uniform4f(uniform('grade'),p.contrast,p.saturation,p.occlusion,p.glowGain);
    gl.uniform4f(uniform('heightFog'),...p.heightFog,p.fogGain);
    gl.uniform1f(uniform('fogDensity'),p.density+.012*(map.fog||0));
    gl.uniform3fv(uniform('glowTint'),p.glow.map(c=>c/255));
    const set=(name,values)=>gl.uniform3fv(uniform(name),values);
    set('sky',p.sky.map((c,i)=>(.24+c/730)*(.66+.34*p.skyLux/2800)+[.005,.006,.062][i]));
    set('bounce',p.ground.map(c=>.18+c/1400*min(1.3,p.groundLux/1000)));
    set('sunColor',star.rgb.map(c=>Math.sqrt(c/255)*.86*min(1.1,Math.sqrt(star.lux/17000))));
    set('haze',p.fog.map(c=>c/255*(night?.31:map.water?.54:.86)));
    gl.uniform2f(uniform('fog'),p.fogStart,p.fogMax);
  }
  for(const [i,name] of ['shadows','diffuseMap','slopes','field','noiseTex','mudTex','localLight','seaNormal','foamTex','coast','normalTex','snowTex','sheet'].entries())
    gl.uniform1i(uniform(name),i);
  function load(scene,hot=map.id==='06a7bdeb'||map.id==='f3b88360'){
    needed.clear();
    if(map.land.slopes)texture('s'+map.id,map.land.slopes);
    atmosphere(scene,hot);
    period=undefined;
    for(const e of entries||[])gl.deleteBuffer(e.instances);
    for(const {vao,buf,idx,coords,norm} of gpu.values()){if(norm)gl.deleteBuffer(norm);if(coords)gl.deleteBuffer(coords);gl.deleteVertexArray(vao);gl.deleteBuffer(buf);gl.deleteBuffer(idx)}
    gpu.clear();
    for(const [id,{v,f,uv,parts,normals}] of scene.meshes){
      const vao=gl.createVertexArray(),buf=gl.createBuffer(),idx=gl.createBuffer();
      gl.bindVertexArray(vao);gl.bindBuffer(gl.ARRAY_BUFFER,buf);gl.bufferData(gl.ARRAY_BUFFER,v,gl.STATIC_DRAW);
      gl.enableVertexAttribArray(0);gl.vertexAttribPointer(0,3,gl.FLOAT,false,0,0);
      gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER,idx);gl.bufferData(gl.ELEMENT_ARRAY_BUFFER,f,gl.STATIC_DRAW);
      let coords;
      if(uv){
        coords=gl.createBuffer();gl.bindBuffer(gl.ARRAY_BUFFER,coords);gl.bufferData(gl.ARRAY_BUFFER,uv,gl.STATIC_DRAW);
        gl.enableVertexAttribArray(1);gl.vertexAttribPointer(1,2,gl.FLOAT,false,0,0);
      }
      let norm;
      if(normals){
        norm=gl.createBuffer();gl.bindBuffer(gl.ARRAY_BUFFER,norm);gl.bufferData(gl.ARRAY_BUFFER,normals,gl.STATIC_DRAW);
        gl.enableVertexAttribArray(6);gl.vertexAttribPointer(6,3,gl.BYTE,true,0,0);
      }
      for(const [,,key,relief] of parts||[]){texture(key);texture(relief||atlas.normals[key])}
      gpu.set(id,{vao,buf,idx,coords,norm,parts,count:f.length,type:f.BYTES_PER_ELEMENT===4?gl.UNSIGNED_INT:gl.UNSIGNED_SHORT});
    }
    for(const [key,tex] of cache)if(!needed.has(key)){
      if(tex)gl.deleteTexture(tex);
      cache.delete(key);pending.delete(key);
    }
    const batches=new Map();
    for(const [key,kind,m,,owner] of scene.nodes){
      const id=key+':'+kind;
      if(!batches.has(id))batches.set(id,{key,kind,matrices:[],ids:[]});
      const batch=batches.get(id);
      batch.matrices.push(...matrix(m));batch.ids.push(owner);
    }
    handles.clear();owners=[null];
    entries=Array.from(batches.values(),({key,kind,matrices,ids})=>{
      const instances=gl.createBuffer();
      gl.bindBuffer(gl.ARRAY_BUFFER,instances);
      gl.bufferData(gl.ARRAY_BUFFER,new Float32Array(matrices),gl.STATIC_DRAW);
      const first=owners.length;
      ids.forEach((id,i)=>{
        owners.push(id);
        if(!id)return;
        if(!handles.has(id))handles.set(id,[]);
        handles.get(id).push({instances,offset:64*i+48,origin:matrices.slice(i*16+12,i*16+15)});
      });
      return {...gpu.get(key),instances,kind,first,total:ids.length};
    });
    dirty=true;
  }
  function preview(id,dx,dz){
    for(const {instances,offset,origin:[x,y,z]} of handles.get(id)||[]){
      gl.bindBuffer(gl.ARRAY_BUFFER,instances);
      gl.bufferSubData(gl.ARRAY_BUFFER,offset,new Float32Array([x+dx,y,z+dz]));
      dirty=true;
    }
  }
  function camera(cam){
    const [a,s,e,,,x,z,mid]=cam;
    const distance=cam[4]/s,l=distance*sqrt(1-e*e);
    gl.uniform3f(uniform('eye'),x+l*sin(a*PI/180),distance*e,z-l*cos(a*PI/180));
    gl.uniform1f(uniform('halfWidth'),canvas.width*.5);
    gl.uniform4f(uniform('view'),cos(a*PI/180),sin(a*PI/180),e,s);
    gl.uniform4f(uniform('center'),x,z,canvas.height/2,mid);
  }
  function pick(cam,x,y){
    camera(cam);
    pass(false,[-Math.floor(x),Math.floor(y)+1-canvas.height]);
    const pixel=new Uint8Array(4);
    gl.readPixels(0,0,1,1,gl.RGBA,gl.UNSIGNED_BYTE,pixel);
    gl.bindFramebuffer(gl.FRAMEBUFFER,null);
    gl.viewport(0,0,canvas.width,canvas.height);
    return owners[pixel[0]+256*pixel[1]];
  }
  function pass(shadow,pixel){
    const slopes=map.land.slopes&&cache.get('s'+map.id),a=atlas.environment,w=map.water;
    gl.uniform1i(uniform('relief'),!!slopes);
    gl.uniform1i(uniform('hasSnow'),!!cache.get(a.snowNormal));
    for(const [unit,image] of [[2,slopes],[4,cache.get(a.noise)],[5,cache.get(a.mud)],
          [11,cache.get(a.snowNormal)],[7,cache.get(w?.normal)],[8,cache.get(w?.foam)],[9,cache.get(w?.mask)]]){
      gl.activeTexture(gl.TEXTURE0+unit);gl.bindTexture(gl.TEXTURE_2D,image||plain);
    }
    gl.activeTexture(gl.TEXTURE0);
    gl.bindTexture(gl.TEXTURE_2D,shadow?null:tex);
    gl.bindFramebuffer(gl.FRAMEBUFFER,pixel?selection:shadow?fb:null);
    gl.uniform1i(uniform('picking'),!!pixel);
    gl.viewport(pixel?.[0]||0,pixel?.[1]||0,shadow?shadowSize:canvas.width,shadow?shadowSize:canvas.height);
    if(pixel)gl.clearColor(0,0,0,0);else gl.clearColor(.09,.15,.21,1);gl.clear(gl.DEPTH_BUFFER_BIT|(shadow?0:gl.COLOR_BUFFER_BIT));
    gl.uniform1i(uniform('shadowPass'),shadow?1:0);
    gl.activeTexture(gl.TEXTURE1);gl.bindTexture(gl.TEXTURE_2D,plain);
    gl.uniform1i(uniform('heater'),heater);
    gl.uniform1i(uniform('ledge'),map.id==='5c086a66');
    gl.uniform1i(uniform('summer'),map.id==='0d8ed6c5');
    gl.uniform2f(uniform('resolution'),canvas.width,canvas.height);
    for(const {vao,count,type,parts,kind,instances,total,first} of entries){
      if(!visible(kind))continue;
      if(pixel)gl.uniform1i(uniform('firstInstance'),first);
      gl.bindVertexArray(vao);gl.uniform3fv(tint,colors[kind]);
      gl.uniform1i(uniform('tower'),kind==='tower'&&hasGenerator);
      gl.bindBuffer(gl.ARRAY_BUFFER,instances);
      for(let j=2;j<6;j++){
        gl.enableVertexAttribArray(j);gl.vertexAttribPointer(j,4,gl.FLOAT,false,64,(j-2)*16);gl.vertexAttribDivisor(j,1);
      }
      if(shadow&&kind!=='pine'){gl.uniform1i(hasMap,0);gl.drawElementsInstanced(gl.TRIANGLES,count,type,0,total);continue}
      gl.uniform1i(surface,({land:1,grass:1,rock:2,forest:3,pine:3,water:4,city:5,tower:5,ruin:5,road:6})[kind]||0);
      for(const [start,n,key,relief] of parts||[[0,count]]){
        const tex=cache.get(key),normal=cache.get(relief||atlas.normals[key]);
        gl.uniform1i(uniform('hasNormal'),!!normal);
        gl.activeTexture(gl.TEXTURE10);gl.bindTexture(gl.TEXTURE_2D,normal||plain);
        gl.activeTexture(gl.TEXTURE1);
        gl.bindTexture(gl.TEXTURE_2D,tex||plain);gl.uniform1i(hasMap,!!tex);
        gl.drawElementsInstanced(gl.TRIANGLES,n,type,start*(type===gl.UNSIGNED_INT?4:2),total);
      }
    }
  }
  return {load,preview,pick,atmosphere,draw(cam,refresh,time=0,hour=map.lighting.initial){
    const key=[hour,map.sun,map.fog].join('/');
    if(period!==key){lighting(hour);period=key;dirty=true}
    gl.uniform1f(uniform('seconds'),time);
    camera(cam);
    if(dirty||refresh){pass(true);dirty=false}pass(false);
    if(visible('city')&&pointCount){
      gl.uniform1i(uniform('particles'),1);
      gl.bindVertexArray(fx);gl.enable(gl.BLEND);gl.depthMask(false);
      gl.blendFunc(gl.SRC_ALPHA,gl.ONE_MINUS_SRC_ALPHA);
      gl.activeTexture(gl.TEXTURE12);
      for(const {profile:p,start,count} of batchesFX.values()){
        gl.bindTexture(gl.TEXTURE_2D,cache.get(p?.sheet)||plain);
        if(p){
          gl.uniform3fv(uniform('gravity'),p.gravity);
          gl.uniform2fv(uniform('frames'),p.frames);
          gl.uniform2fv(uniform('knots'),p.times);
          gl.uniform4fv(uniform('sizes'),p.sizes);
          gl.uniform4fv(uniform('alphas'),p.opacity);
          gl.uniform1f(uniform('spin'),p.rotation);
          gl.uniform1f(uniform('windFactor'),p.wind);
        }
        gl.drawArrays(gl.POINTS,start,count);
      }
      gl.disable(gl.BLEND);gl.depthMask(true);gl.uniform1i(uniform('particles'),0);
    }
  },error:()=>gl.getError(),ready:()=>Array.from(cache.values()).every(Boolean)};
}
function project([x,y,z]){
  const [a,s,e,,f,cx,cz,mid]=cam,c=cos(a*PI/180),r=sin(a*PI/180),l=sqrt(1-e*e);
  x-=cx;z-=cz;
  const d=x*r-z*c,w=1-s*(l*d+e*y)/f;
  return w<=.01?null:[756+s*(x*c+z*r)/w,mid+s*(e*d-l*y)/w];
}
// Niveles de la cámara urbana de 1.6.1. El encuadre inicial se calibra por foto.
let zoomFrame=0,zoomGoal=null;
function stopZoom(){cancelAnimationFrame(zoomFrame);zoomGoal=null}
function zoomBy(factor,detail=0){
  const stops=atlas.camera.stops,from=cam.slice(),f=cam[4];
  const scale=min(max(detail,f/stops[0][0]),max(1.35,(zoomGoal||from[1])*factor));
  stopZoom();zoomGoal=scale;
  const distance=f/scale,i=stops.findIndex(s=>s[0]>=distance);
  const a=stops[i<0?stops.length-1:max(0,i-1)],b=stops[i<0?stops.length-1:i];
  const t=a===b?0:(distance-a[0])/(b[0]-a[0]);
  const pitch=(a[1]+(b[1]-a[1])*t)*PI/180,offset=a[2]+(b[2]-a[2])*t;
  const start=performance.now(),mid=canvas.height===982?507.5:474.5;
  function tick(now){
    const u=min(1,max(0,(now-start)/atlas.camera.duration)),k=u*u*(3-2*u);
    cam[1]=from[1]+(scale-from[1])*k;
    cam[2]=from[2]+(sin(pitch)-from[2])*k;
    cam[7]=from[7]+(mid+offset*scale*cos(pitch)-from[7])*k;
    redraw();
    if(u<1)zoomFrame=requestAnimationFrame(tick);else zoomGoal=null;
  }
  zoomFrame=requestAnimationFrame(tick);
}
