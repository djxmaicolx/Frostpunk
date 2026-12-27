import { heightFields, makeGround } from './terrain.js';
import { makeDetail } from './detail.js?v=start-1';

export const WIDTH = 4608,
  HEIGHT = 3200;
export const clamp = (x, min, max) => Math.min(max, Math.max(min, x));
const TAU = 2 * Math.PI;
const canvas = (id) => document.getElementById(id);
export function createMap(paint, tap, status) {
  const map = canvas('map'),
    flat = canvas('flat'),
    relief = canvas('relief');
  const ctx = flat.getContext('2d'),
    lines = canvas('lines').getContext('2d');
  const locator = canvas('locator'),
    inset = locator.getContext('2d');
  const state = {
    x: 2570,
    y: 1580,
    angle: 0,
    tilt: 0.65,
    zoom: 1,
    night: false,
    realistic: true,
    selected: null,
    mode: false,
    climate: 'terrain',
  };
  let w,
    h,
    dpr,
    frame,
    tween,
    redrawInset = true,
    elevation,
    image,
    engine,
    request = 0;
  let ca, sa, ct, st, center;
  const pointers = new Map();
  let dragged, pressed, started, motionTimer;
  function moving() {
    clearTimeout(motionTimer);
    motionTimer = setTimeout(() => {
      motionTimer = null;
      update();
    }, 145);
  }
  function size() {
    w = map.clientWidth;
    h = map.clientHeight;
    dpr = Math.min(window.devicePixelRatio || 1, 2, Math.sqrt(3200000 / (w * h)));
    for (const c of [flat, lines.canvas]) {
      c.width = Math.round(w * dpr);
      c.height = Math.round(h * dpr);
    }
    locator.width = 304;
    locator.height = 210;
    engine?.size();
    redrawInset = true;
    update();
  }
  function homeZoom() {
    return Math.max(0.31, Math.min(1.7, w / (w < 700 ? 920 : 1390), h / 785));
  }
  function height(x, y) {
    return elevation ? elevation.height(x, y) : 0;
  }
  function basis() {
    const tilt = state.mode ? state.tilt : 0;
    ca = Math.cos(state.angle);
    sa = Math.sin(state.angle);
    ct = Math.cos(tilt);
    st = Math.sin(tilt);
    const p = state.selected;
    const anchored = p && state.mode && state.zoom >= 2.6 && Math.hypot(p.x - state.x, p.y - state.y) < 100;
    center = anchored
      ? elevation.platform(p.x, p.y) + (p.id === 'old-dreadnought' ? 2.1 : 1.2)
      : height(state.x, state.y);
  }
  function project(x, y) {
    const dx = x - state.x,
      dy = y - state.y;
    return [
      w / 2 + (ca * dx - sa * dy) * state.zoom,
      h / 2 + ((sa * dx + ca * dy) * ct - (height(x, y) - center) * st) * state.zoom,
    ];
  }
  function point(px, py) {
    const a = (px - w / 2) / state.zoom,
      b = (py - h / 2) / state.zoom;
    let x,
      y,
      z = center;
    for (let i = 0; i < (state.mode ? 7 : 1); i++) {
      const row = (b + (z - center) * st) / ct;
      x = state.x + ca * a + sa * row;
      y = state.y - sa * a + ca * row;
      const next = height(x, y);
      if (Math.abs(next - z) < 0.001) break;
      z = next;
    }
    return { x, y };
  }
  function constrain() {
    state.x = clamp(state.x, 0, WIDTH);
    state.y = clamp(state.y, 0, HEIGHT);
    state.angle %= TAU;
    state.tilt = clamp(state.tilt, 0.2, 1.14);
    state.zoom = clamp(state.zoom, Math.min(w / WIDTH, h / HEIGHT) * 0.92, 88);
    basis();
  }
  function update() {
    if (!frame) frame = requestAnimationFrame(draw);
  }
  function draw(time) {
    frame = null;
    if (tween) {
      const t = clamp((time - tween.start) / tween.duration, 0, 1),
        f = t * t * (3 - 2 * t);
      for (const [key, val] of Object.entries(tween.to)) {
        const a = tween.from[key];
        state[key] = key === 'zoom' ? a * (val / a) ** f : a + (val - a) * f;
      }
      if (t < 1) update();
      else tween = null;
    }
    constrain();
    if (!image) return;
    flat.hidden = state.mode;
    relief.hidden = !state.mode;
    if (!state.mode && engine?.active) {
      engine.detail.release();
      engine.active = false;
    }
    if (state.mode) engine.draw();
    else {
      ctx.setTransform(1, 0, 0, 1, 0, 0);
      ctx.clearRect(0, 0, flat.width, flat.height);
      const k = dpr * state.zoom;
      ctx.setTransform(ca * k, sa * k, -sa * k, ca * k, (w * dpr) / 2, (h * dpr) / 2);
      ctx.drawImage(image, -state.x, -state.y, WIDTH, HEIGHT);
      if (state.night) {
        ctx.fillStyle = '#06193699';
        ctx.fillRect(-state.x, -state.y, WIDTH, HEIGHT);
      }
    }
    lines.setTransform(dpr, 0, 0, dpr, 0, 0);
    lines.clearRect(0, 0, w, h);
    paint({ w, h, lines, project, state });
    if (locator.offsetWidth) {
      if (redrawInset) {
        thumbnail.getContext('2d').drawImage(image, 0, 0, 304, 210);
        redrawInset = false;
      }
      inset.drawImage(thumbnail, 0, 0);
      inset.beginPath();
      for (const [a, b] of [
        [0, 0],
        [w, 0],
        [w, h],
        [0, h],
      ]) {
        const { x, y } = point(a, b);
        inset.lineTo((x * 304) / WIDTH, (y * 210) / HEIGHT);
      }
      inset.closePath();
      inset.strokeStyle = '#ffce80';
      inset.lineWidth = 4;
      inset.stroke();
      inset.rect(0, 0, 304, 210);
      inset.fillStyle = '#061d3477';
      inset.fill('evenodd');
    }
  }
  const thumbnail = document.createElement('canvas');
  thumbnail.width = 304;
  thumbnail.height = 210;
  async function climate(key) {
    const id = ++request;
    const next = new Image();
    next.src = './data/' + key + '.webp';
    await next.decode();
    if (id !== request) return;
    image = next;
    state.climate = key;
    engine?.texture();
    redrawInset = true;
    update();
  }
  async function enable3D(places, lost) {
    const [THREE, response, ridges] = await Promise.all([
      import('./vendor/three.module.min.js'),
      fetch('./data/height.bin'),
      fetch('./data/ridges.bin'),
    ]);
    if (!response.ok || !ridges.ok) throw Error('Elevation unavailable');
    const base = new Uint16Array(await response.arrayBuffer()),
      near = new Uint16Array(await ridges.arrayBuffer());
    if (base.length !== 769 * 535 || near.length !== 7 * 129 * 129) throw Error('Invalid terrain size');
    elevation = heightFields(places, base, near);
    const renderer = new THREE.WebGLRenderer({
      canvas: relief,
      alpha: true,
      antialias: true,
      powerPreference: 'low-power',
    });
    const scene = new THREE.Scene();
    const camera = new THREE.OrthographicCamera(-1, 1, 1, -1, 0.1, 18000);
    const sun = new THREE.DirectionalLight(),
      sky = new THREE.HemisphereLight();
    sun.position.set(-5, 9, -4);
    const coarse = w < 820 || navigator.hardwareConcurrency <= 4;
    state.realistic = !coarse;
    renderer.shadowMap.enabled = true;
    renderer.shadowMap.type = THREE.PCFShadowMap;
    renderer.shadowMap.autoUpdate = false;
    sun.shadow.mapSize.setScalar(coarse ? 768 : 1536);
    Object.assign(sun.shadow.camera, { left: -43, right: 43, top: 43, bottom: -43, near: 1, far: 240 });
    sun.shadow.camera.updateProjectionMatrix();
    sun.shadow.normalBias = 0.026;
    sun.shadow.bias = -0.00015;
    scene.add(sky, sun, sun.target);
    const snow = new THREE.MeshLambertMaterial();
    // A tile of wind-scoured snow adds close-up detail without loading a second large map.
    const tile = new Uint8Array(256 * 256);
    let seed = 381;
    for (let i = 0; i < tile.length; i++) {
      seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
      tile[i] = seed >>> 24;
    }
    const grain = new THREE.DataTexture(tile, 256, 256, THREE.RedFormat);
    grain.wrapS = grain.wrapT = THREE.RepeatWrapping;
    grain.magFilter = THREE.LinearFilter;
    grain.minFilter = THREE.LinearMipMapLinearFilter;
    grain.generateMipmaps = true;
    grain.needsUpdate = true;
    const strength = { value: 0 };
    snow.onBeforeCompile = (shader) => {
      shader.uniforms.grainMap = { value: grain };
      shader.uniforms.textureStrength = strength;
      shader.fragmentShader =
        'uniform sampler2D grainMap; uniform float textureStrength;\n' +
        shader.fragmentShader.replace(
          '#include <map_fragment>',
          `
          #include <map_fragment>
          vec2 pos = vMapUv * vec2(4608.,3200.);
          vec2 uv = vec2(pos.x - pos.y*.41, pos.y + pos.x*.31);
          float drift = texture2D(grainMap,uv * vec2(.003,.007)).r-.5;
          float ridge = texture2D(grainMap,uv * vec2(.006,.026)+drift*.019).r-.5;
          float flake = texture2D(grainMap,uv*.051).r-.5;
          diffuseColor.rgb *= 1.0 + textureStrength*(drift*.24 + ridge*.26 + flake*.34);
        `
        );
    };
    const tex = new THREE.Texture();
    tex.colorSpace = THREE.SRGBColorSpace;
    tex.anisotropy = Math.min(4, renderer.capabilities.getMaxAnisotropy());
    snow.map = tex;
    const ground = makeGround(THREE, elevation, snow, coarse);
    scene.add(ground.root);
    const detail = makeDetail(
      THREE,
      scene,
      ground,
      places,
      elevation,
      update,
      status,
      coarse,
      tex,
      grain,
      strength
    );
    let previousShadows = false;
    engine = {
      detail,
      active: false,
      texture() {
        tex.image = image;
        tex.needsUpdate = true;
      },
      size() {
        renderer.setPixelRatio(Math.min(1.65, dpr));
        renderer.setSize(w, h, false);
      },
      draw() {
        const { x, y, zoom, night } = state;
        camera.left = -w / 2 / zoom;
        camera.right = -camera.left;
        camera.top = h / 2 / zoom;
        camera.bottom = -camera.top;
        camera.position.set(x + sa * st * 8500, center + ct * 8500, y + ca * st * 8500);
        camera.lookAt(x, center, y);
        camera.updateProjectionMatrix();
        sun.color.set(night ? 0x9ec8ff : 0xfff3dd);
        sun.intensity = night ? 0.64 : 1.88;
        sky.color.set(night ? 0x778ebd : 0xf5fbff);
        sky.groundColor.set(night ? 0x152846 : 0xa8bdd8);
        sky.intensity = night ? 0.48 : 1.95;
        strength.value = clamp((zoom - 1.6) / 5, 0, 1);
        this.active = true;
        const navigating = !!(motionTimer || tween);
        const ratio = navigating ? Math.min(dpr, 1) : Math.min(dpr, 1.65);
        if (renderer.getPixelRatio() !== ratio) {
          renderer.setPixelRatio(ratio);
          renderer.setSize(w, h, false);
        }
        const { focus, changed } = detail.update(state, state.selected?.id, navigating);
        const shadows = !!(focus && state.realistic && zoom > 3);
        if (shadows && (changed || !previousShadows)) {
          const base = elevation.platform(focus.x, focus.y);
          sun.position.set(focus.x - 66, base + 78, focus.y - 52);
          sun.target.position.set(focus.x, base, focus.y);
          renderer.shadowMap.needsUpdate = true;
        } else if (!shadows && previousShadows) {
          sun.position.set(-5, 9, -4);
          sun.target.position.set(0, 0, 0);
        }
        sun.castShadow = shadows;
        previousShadows = shadows;
        renderer.render(scene, camera);
      },
    };
    engine.size();
    engine.texture();
    relief.addEventListener('webglcontextlost', () => {
      state.mode = false;
      engine = null;
      lost();
      update();
    });
    update();
  }
  function fly(to, animate = true) {
    tween = null;
    if (animate && !matchMedia('(prefers-reduced-motion: reduce)').matches) {
      if (to.angle === 0 && Math.abs(state.angle) > Math.PI) state.angle -= Math.sign(state.angle) * TAU;
      tween = { from: { ...state }, to, start: performance.now(), duration: 490 };
    } else Object.assign(state, to);
    update();
  }
  function focus(p, zoom, angle = state.angle, tilt = state.tilt, animate = true) {
    const compact = matchMedia('(max-width:760px),(max-height:560px)').matches && h > 560;
    const left = compact ? 0 : Math.min(w * 0.17, 175);
    const row = compact ? Math.min(h * 0.105, 96) : -22;
    const z = clamp(zoom, 0.08, 88);
    const a = -left / z,
      b = row / (z * (state.mode ? Math.cos(tilt) : 1));
    fly(
      {
        x: p.x + Math.cos(angle) * a + Math.sin(angle) * b,
        y: p.y - Math.sin(angle) * a + Math.cos(angle) * b,
        zoom: z,
        angle,
        tilt,
      },
      animate
    );
  }
  function reset() {
    fly({ x: 2570, y: 1580, angle: 0, tilt: 0.65, zoom: homeZoom() });
  }
  function move(dx, dy) {
    tween = null;
    state.x += (dx * ca + (dy * sa) / ct) / state.zoom;
    state.y += (-dx * sa + (dy * ca) / ct) / state.zoom;
    constrain();
    update();
  }
  function zoomBy(factor, x = w / 2, y = h / 2) {
    tween = null;
    const a = point(x, y);
    state.zoom *= factor;
    constrain();
    const b = point(x, y);
    state.x += a.x - b.x;
    state.y += a.y - b.y;
    constrain();
    update();
  }
  function pinch() {
    const [a, b] = [...pointers.values()];
    return [(a.x + b.x) / 2, (a.y + b.y) / 2, Math.hypot(a.x - b.x, a.y - b.y)];
  }
  map.addEventListener(
    'wheel',
    (e) => {
      e.preventDefault();
      moving();
      zoomBy(
        Math.exp(clamp(-e.deltaY * (e.ctrlKey ? 0.012 : e.deltaMode ? 0.04 : 0.002), -0.52, 0.52)),
        e.clientX,
        e.clientY
      );
    },
    { passive: false }
  );
  map.addEventListener('contextmenu', (e) => e.preventDefault());
  map.addEventListener('pointerdown', (e) => {
    tween = null;
    if (!pointers.size) {
      pressed = e.target.closest('.mark')?.dataset.id;
      started = { x: e.clientX, y: e.clientY };
      dragged = false;
    } else dragged = true;
    map.setPointerCapture(e.pointerId);
    pointers.set(e.pointerId, { x: e.clientX, y: e.clientY });
  });
  map.addEventListener('pointermove', (e) => {
    const old = pointers.get(e.pointerId);
    if (!old) return;
    const x = e.clientX,
      y = e.clientY;
    if (!dragged && Math.hypot(x - started.x, y - started.y) < 5) return;
    dragged = true;
    moving();
    const before = pointers.size === 2 && pinch();
    pointers.set(e.pointerId, { x, y });
    if (before) {
      const [a, b, d] = pinch();
      move(before[0] - a, before[1] - b);
      if (before[2] > 5 && d > 5) zoomBy(d / before[2], a, b);
    } else if (e.buttons === 2 || e.shiftKey) {
      state.angle += (x - old.x) * 0.006;
      state.tilt += (y - old.y) * 0.005;
      constrain();
      update();
    } else move(old.x - x, old.y - y);
  });
  map.addEventListener('pointerup', (e) => {
    if (pointers.delete(e.pointerId) && !dragged && e.button === 0) tap(pressed, point(e.clientX, e.clientY));
  });
  map.addEventListener('lostpointercapture', (e) => pointers.delete(e.pointerId));
  map.addEventListener('dblclick', (e) => {
    if (!e.target.closest('.mark')) zoomBy(1.8, e.clientX, e.clientY);
  });
  canvas('inset').onclick = (e) => {
    const b = locator.getBoundingClientRect();
    if (!e.detail) reset();
    else fly({ x: ((e.clientX - b.left) / b.width) * WIDTH, y: ((e.clientY - b.top) / b.height) * HEIGHT });
  };
  window.addEventListener('resize', size);
  size();
  state.zoom = homeZoom();
  basis();
  return {
    state,
    get destination() {
      return { ...state, ...tween?.to };
    },
    update,
    fly,
    move,
    zoomBy,
    focus,
    rotateAround(p, radians) {
      // Keep the intended framing when the user turns during a flight.
      const { zoom, angle, tilt } = this.destination;
      focus(p, Math.max(2.85, zoom), angle + radians, tilt);
    },
    reset,
    climate,
    enable3D,
    homeZoom,
    get detail() {
      return engine?.detail;
    },
  };
}
