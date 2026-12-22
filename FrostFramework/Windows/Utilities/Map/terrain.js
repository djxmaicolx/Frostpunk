'use strict';

// La malla de la vista usa la misma cuadrícula muestreada que el plano.
// Cada celda se divide por la diagonal que une NE y SO, también al seleccionar.
class TerrainView {
  constructor(target, n) {
    const gl = target.getContext('webgl2', {alpha:true, antialias:true});
    if (!gl) throw new Error('El navegador no ofrece WebGL 2. Puedes seguir editando en el plano.');
    this.gl = gl;
    this.n = n;
    this.angle = 0;
    this.pitch = 50;
    this.time = 12;
    const program = gl.createProgram();
    function attach(type, source) {
      const shader = gl.createShader(type);
      gl.shaderSource(shader, source);
      gl.compileShader(shader);
      if (!gl.getShaderParameter(shader, gl.COMPILE_STATUS)) throw Error(gl.getShaderInfoLog(shader));
      gl.attachShader(program, shader);
      gl.deleteShader(shader);
    }
    attach(gl.VERTEX_SHADER, `#version 300 es
      precision highp float;
      uniform highp sampler2D field;
      uniform vec4 axes;
      uniform vec2 scale;
      uniform vec2 origin;
      uniform float widthM;
      out vec3 normal;
      out float height;
      float sampleAt(ivec2 p) {
        return texelFetch(field,clamp(p,ivec2(0),textureSize(field,0)-1),0).r;
      }
      void main(){
        int n=textureSize(field,0).x;
        ivec2 ix=ivec2(gl_VertexID%n,gl_VertexID/n);
        float spacing=widthM/float(n);
        vec2 point=(vec2(ix)+0.5)*spacing+origin;
        height=sampleAt(ix);
        vec2 uv=vec2(dot(point,vec2(axes.x,-axes.y)),dot(point,axes.yx));
        float up=axes.w*height-axes.z*uv.y;
        float depth=-(axes.w*uv.y+axes.z*height)/(widthM*4.0);
        gl_Position=vec4(vec2(uv.x,up)*scale,depth,1.0);
        normal=normalize(vec3(sampleAt(ix-ivec2(1,0))-sampleAt(ix+ivec2(1,0)),
                  2.0*spacing,sampleAt(ix-ivec2(0,1))-sampleAt(ix+ivec2(0,1))));
      }`);
    attach(gl.FRAGMENT_SHADER, `#version 300 es
      precision highp float;
      in vec3 normal;
      in float height;
      uniform vec3 light;
      uniform vec3 tint;
      out vec4 color;
      void main(){
        vec3 n=normalize(normal);
        float diffuse=max(0.0,dot(n,light));
        float snow=smoothstep(0.40,0.87,n.y);
        vec3 base=mix(vec3(.29,.34,.39),vec3(.90,.95,.98),snow);
        base=mix(vec3(.18,.42,.51), base, smoothstep(-1.6,-.6,height));
        vec3 ambient=vec3(.34,.44,.55)*(.56+.44*n.y);
        vec3 rgb=base*(ambient+tint*diffuse);
        float grad=max(.015,fwidth(height));
        float contour=abs(fract(height*.25+.5)-.5)*4.;
        rgb*=.92+.08*smoothstep(0.,grad,contour);
        color=vec4(rgb,1.0);
      }`);
    gl.linkProgram(program);
    if (!gl.getProgramParameter(program,gl.LINK_STATUS)) throw Error(gl.getProgramInfoLog(program));
    gl.useProgram(program);
    this.loc = Object.fromEntries(['axes','scale','origin','widthM','light','tint']
      .map(k=>[k,gl.getUniformLocation(program,k)]));
    const indices = new Uint32Array(6*(n-1)*(n-1));
    let offset = 0;
    for (let z=0;z<n-1;z++) for (let x=0;x<n-1;x++) {
      const i=z*n+x;
      indices[offset++]=i; indices[offset++]=i+1; indices[offset++]=i+n;
      indices[offset++]=i+1; indices[offset++]=i+n+1; indices[offset++]=i+n;
    }
    this.count=offset;
    gl.bindBuffer(gl.ELEMENT_ARRAY_BUFFER,gl.createBuffer());
    gl.bufferData(gl.ELEMENT_ARRAY_BUFFER,indices,gl.STATIC_DRAW);
    gl.bindTexture(gl.TEXTURE_2D,gl.createTexture());
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MAG_FILTER,gl.NEAREST);
    gl.texParameteri(gl.TEXTURE_2D,gl.TEXTURE_MIN_FILTER,gl.NEAREST);
    gl.enable(gl.DEPTH_TEST);
  }

  draw(view, frame, heights, width, height, dpr) {
    if (!width || !height) return;
    const gl=this.gl, target=gl.canvas, n=this.n, loc=this.loc;
    const key=[width,height,dpr,view.x,view.z,view.ratio,this.angle,this.pitch,this.time].join('/');
    if (key===this.last && heights===this.data) return;
    this.last=key;
    if (this.data!==heights) {
      this.data=heights;
      gl.texImage2D(gl.TEXTURE_2D,0,gl.R32F,n,n,0,gl.RED,gl.FLOAT,heights);
    }
    const w=Math.round(width*dpr), h=Math.round(height*dpr);
    if (target.width!==w || target.height!==h) {target.width=w;target.height=h;}
    gl.viewport(0,0,w,h);
    gl.clear(gl.COLOR_BUFFER_BIT|gl.DEPTH_BUFFER_BIT);
    const a=this.angle*Math.PI/180, b=this.pitch*Math.PI/180;
    this.c=Math.cos(a); this.s=Math.sin(a);
    this.t=Math.sin(b); this.u=Math.cos(b);
    this.size=frame[0]*64;
    this.x=frame[2]-this.size/2;
    this.z=frame[3]-this.size/2;
    this.amp=frame[1];
    this.view=view;
    gl.uniform4f(loc.axes,this.c,this.s,this.t,this.u);
    gl.uniform2f(loc.scale,2*view.ratio/width,2*view.ratio/height);
    gl.uniform2f(loc.origin,this.x-view.x,this.z-view.z);
    gl.uniform1f(loc.widthM,this.size);
    const az=(this.time-12)*Math.PI/13, elevation=Math.max(.14,.83*Math.cos(az));
    gl.uniform3f(loc.light,Math.sin(az)*Math.cos(elevation),Math.sin(elevation),-Math.cos(az)*Math.cos(elevation));
    gl.uniform3fv(loc.tint, this.time===23 ? [.19,.32,.49] : this.time===12 ? [.89,.87,.79] : [1,.64,.34]);
    gl.drawElements(gl.TRIANGLES,this.count,gl.UNSIGNED_INT,0);
  }

  sample(x,z) {
    const n=this.n;
    const sx=(x-this.x)*n/this.size-.5, sz=(z-this.z)*n/this.size-.5;
    if (sx<0 || sz<0 || sx>n-1 || sz>n-1) return null;
    const ix=Math.min(Math.floor(sx),n-2), iz=Math.min(Math.floor(sz),n-2);
    const i=iz*n+ix, dx=sx-ix, dz=sz-iz, f=this.data;
    return dx+dz<=1 ? f[i]*(1-dx-dz)+f[i+1]*dx+f[i+n]*dz :
      f[i+n+1]*(dx+dz-1)+f[i+1]*(1-dz)+f[i+n]*(1-dx);
  }

  project(x,z) {
    const dx=x-this.view.x, dz=z-this.view.z;
    return [this.c*dx-this.s*dz,(this.s*dx+this.c*dz)*this.t-(this.sample(x,z) ?? 0)*this.u];
  }

  plane(x,y) {
    const v=y/this.t;
    return [this.c*x+this.s*v,-this.s*x+this.c*v];
  }

  pick(x,y) {
    // Recorrer el rayo desde la cámara para elegir la superficie visible en las laderas.
    const delta=this.size/this.n*.45;
    const far=(y-this.amp*this.u)/this.t;
    const point=v=>[this.view.x+this.c*x+this.s*v,this.view.z-this.s*x+this.c*v];
    let last=null;
    for (let v=(y+this.amp*this.u)/this.t+delta;v>=far-delta;v-=delta) {
      const h=this.sample(...point(v));
      if (h===null) { last=null; continue; }
      if (last!==null && this.t*v-this.u*h<=y) {
        let low=v, high=last;
        for (let i=0;i<14;i++) {
          const mid=(low+high)*.5;
          if (this.t*mid-this.u*this.sample(...point(mid))>y) high=mid;
          else low=mid;
        }
        return point((low+high)/2);
      }
      if (last===null && this.t*v-this.u*h<y) continue;
      last=v;
    }
    return null;
  }
}
