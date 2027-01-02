'use strict';
// Malla R16F del escenario. La proyección de las fichas y la inversa del ratón
// usan la misma transformada ortográfica que el relieve.
class ExpeditionTerrain {
 constructor(canvas) {
  this.canvas=canvas;
  const gl=this.gl=canvas.getContext('webgl2',{alpha:true,antialias:true,preserveDrawingBuffer:true});
  if(!gl)return;
  const program=this.program=gl.createProgram();
  const shader=(type,source)=>{
   const s=gl.createShader(type);gl.shaderSource(s,source);gl.compileShader(s);
   if(!gl.getShaderParameter(s,gl.COMPILE_STATUS))throw Error(gl.getShaderInfoLog(s));
   gl.attachShader(program,s);gl.deleteShader(s)
  };
  shader(gl.VERTEX_SHADER,`#version 300 es
   precision highp float;
   uniform highp sampler2D samples;
   uniform vec2 origin,U,V,alt,viewport;
   uniform vec3 camera;
   uniform float tilt;
   out vec3 snow;
   float heightAt(ivec2 i){return alt.x+alt.y*texelFetch(samples,clamp(i,ivec2(0),ivec2(511)),0).r;}
   void main(){
    ivec2 i=ivec2(gl_VertexID%512,gl_VertexID/512);
    vec2 uv=(vec2(i)+.5)/512.;
    vec2 p=origin+uv.x*U+uv.y*V-camera.xy;
    float h=heightAt(i);
    vec2 d=vec2(heightAt(i+ivec2(1,0))-heightAt(i-ivec2(1,0)),heightAt(i+ivec2(0,1))-heightAt(i-ivec2(0,1)));
    vec2 slope=(normalize(U)*d.x/length(U)+normalize(V)*d.y/length(V))*256.;
    float light=dot(normalize(vec3(-slope*3.1,1.)),normalize(vec3(-.6,-.72,.52)));
    float grain=fract(sin(dot(vec2(i),vec2(23.17,91.37)))*15431.42);
    float ice=clamp(.24+light*.57+min(h/2400.,.20)+(grain-.5)*.043,.0,1.);
    snow=mix(vec3(.085,.17,.22),vec3(.84,.91,.94),ice);
    if(h<0.)snow=mix(snow,vec3(.075,.24,.31),min(.75,-h/45.));
    float z=p.y*cos(tilt)-h*sin(tilt);
    gl_Position=vec4((vec2(p.x,-z)*2.*camera.z)/viewport,-(p.y*sin(tilt)+h*cos(tilt))/250000.,1.);
   }`);
  shader(gl.FRAGMENT_SHADER,`#version 300 es
   precision highp float;
   in vec3 snow;out vec4 color;
   void main(){color=vec4(snow,1.);}`);
  gl.linkProgram(program);
  if(!gl.getProgramParameter(program,gl.LINK_STATUS))throw Error(gl.getProgramInfoLog(program));
  gl.useProgram(program);
  this.at=name=>gl.getUniformLocation(program,name);
  const indices=new Uint32Array(511*511*6);
  let k=0;
  for(let j=0;j<511;j++)for(let i=0;i<511;i++){
   const a=j*512+i;
   indices[k++]=a;indices[k++]=a+1;indices[k++]=a+512;
   indices[k++]=a+1;indices[k++]=a+513;indices[k++]=a+512
  }
  gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER,gl.createBuffer());
  gl.bufferData(gl.ELEMENT_ARRAY_BUFFER,indices,gl.STATIC_DRAW);
  gl.bindTexture(gl.TEXTURE_2D,gl.createTexture());
  for(const param of [gl.TEXTURE_MIN_FILTER,gl.TEXTURE_MAG_FILTER])gl.texParameteri(gl.TEXTURE_2D,param,gl.NEAREST);
  gl.enable(gl.DEPTH_TEST)
 }
 load(matrix,values) {
  this.m=matrix;this.samples=values;
  const gl=this.gl;
  if(!gl)return;
  gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT);
  if(!values)return;
  for(const [i,name] of ['origin','U','V','alt'].entries())gl.uniform2f(this.at(name),matrix[2*i],matrix[2*i+1]);
  gl.texImage2D(gl.TEXTURE_2D,0,gl.R32F,512,512,0,gl.RED,gl.FLOAT,values)
 }
 height(x,z) {
  if(!this.samples)return 0;
  const [a,b,u,v,r,t,h,f]=this.m,det=u*t-r*v;
  const i=((x-a)*t-(z-b)*r)/det*512-.5,j=((z-b)*u-(x-a)*v)/det*512-.5;
  if(i<0||j<0||i>511||j>511)return 0;
  const l=Math.min(510,Math.floor(i)),k=Math.min(510,Math.floor(j)),n=k*512+l;
  const at=d=>this.samples[n+d]*(1-i+l)+this.samples[n+d+1]*(i-l);
  return h+f*((1-j+k)*at(0)+(j-k)*at(512))
 }
 draw(camera,w,h,tilt){
  const gl=this.gl;
  if(!this.samples||!gl||!w||!h)return;
  const ratio=Math.min(2,devicePixelRatio);
  if(this.canvas.width!==Math.round(w*ratio)||this.canvas.height!==Math.round(h*ratio)){
   this.canvas.width=Math.round(w*ratio);this.canvas.height=Math.round(h*ratio)
  }
  gl.viewport(0,0,this.canvas.width,this.canvas.height);
  gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT);
  gl.uniform2f(this.at('viewport'),w,h);
  gl.uniform3f(this.at('camera'),camera.x,camera.z,camera.s);
  gl.uniform1f(this.at('tilt'),tilt);
  gl.drawElements(gl.TRIANGLES,511*511*6,gl.UNSIGNED_INT,0)
 }
}
