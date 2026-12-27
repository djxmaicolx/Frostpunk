import { prepareMotion } from './motion.js';
import { batch, dispose, readShip } from './models.js';
import { buildSettlements } from './settlements.js';
import { anchors } from './terrain.js';

async function fetchFile(path) {
  const r = await fetch('./data/' + path);
  if (!r.ok) throw Error('Missing 3D assets');
  return r.arrayBuffer();
}

// Keep the user's files in this tab, outside the URL and all storage.
// Only the closest scene is decoded. Ignore stale completions after navigation.
export function makeDetail(T, scene, ground, places, fields, draw, status, coarse, map, grain, strength) {
  const files = new Map(),
    disabled = new Set(),
    tiles = new Map();
  const towns = buildSettlements(T, fields.regions, fields.height);
  scene.add(towns);
  let ship,
    shipLoading = false,
    plans,
    structures,
    loading = false,
    focus,
    active,
    detail,
    privateScene;
  let revision = 0,
    working = false,
    shadowDirty = true,
    changing = false,
    inhabited = true;
  const redrawLondon = () => {
    if (focus?.id === 'new-london') build(focus);
    invalidate();
  };
  const local = (id) => files.has(id) && !disabled.has(id);
  const height = (p) => fields.platform(p.x, p.y);
  const dock = places.find((p) => p.id === 'old-dreadnought');
  function invalidate() {
    shadowDirty = true;
    draw();
  }
  function release() {
    if (!privateScene) return;
    scene.remove(privateScene.group);
    privateScene.group.traverse((o) => o.customDepthMaterial?.dispose());
    privateScene.motion?.dispose();
    privateScene.dispose();
    privateScene = null;
    shadowDirty = true;
  }
  function reset() {
    revision++;
    release();
    active = null;
    if (detail) {
      scene.remove(detail);
      dispose(detail);
      detail = null;
    }
  }
  function build(level) {
    if (detail) {
      scene.remove(detail);
      dispose(detail);
      detail = null;
    }
    if (!level || !plans?.[level.id] || (!ship && level === dock)) return;
    const london = privateScene?.id === 'new-london';
    detail = buildSettlements(
      T,
      [level],
      london ? privateScene.heightEdge : fields.platform,
      plans,
      london
    );
    const [offset, length] = plans[level.id];
    if (length) {
      const props = batch(T, structures, offset);
      props.position.set(level.x, height(level), level.y);
      detail.add(props);
    }
    scene.add(detail);
    shadowDirty = true;
  }
  async function loadDistricts() {
    if (loading || plans) return;
    loading = true;
    try {
      const [a, b] = await Promise.all([fetchFile('districts.json'), fetchFile('structures.bin')]);
      structures = b;
      plans = JSON.parse(new TextDecoder().decode(a));
      build(focus);
      invalidate();
    } catch {
      status('error');
    }
  }
  async function loadShip() {
    if (shipLoading || ship) return;
    shipLoading = true;
    try {
      const data = await fetchFile('dreadnought.glb');
      ship = readShip(T, data);
      ship.position.set(dock.x, height(dock), dock.y);
      scene.add(ship);
      if (focus === dock) build(dock);
      invalidate();
    } catch {
      status('error', dock);
    }
  }
  async function loadLocal(place) {
    if (working || privateScene || !place || !local(place.id)) return;
    working = true;
    const generation = revision;
    const file = files.get(place.id);
    status('loading', place);
    try {
      let parsed;
      if (place === dock) {
        if (file.size > 32 * 1024 * 1024) throw Error('Ship too large');
        const group = readShip(T, await file.arrayBuffer());
        group.position.set(dock.x, height(dock), dock.y);
        parsed = { group, dispose: () => dispose(group) };
      } else {
        const { readScene } = await import('./local-scenes.js');
        parsed = await readScene(T, file, place, height(place));
      }
      if (revision !== generation) {
        parsed.dispose();
        return;
      }
      // Scope depth materials to this scene. The shared shadow pass must never retain
      // image references after a different set of local textures has been loaded.
      parsed.group.traverse((o) => {
        if (!o.isMesh) return;
        o.receiveShadow = true;
        o.castShadow = o !== parsed.terrain && !o.geometry.userData.iceCap && !o.geometry.userData.water;
        if (o.castShadow && parsed.bounds)
          o.customDepthMaterial = new T.MeshDepthMaterial({ depthPacking: T.RGBADepthPacking });
      });
      if (parsed.bounds) {
        matchSnow(T, parsed, map, grain, strength);
        parsed.motion = prepareMotion(T, parsed);
      }
      scene.add(parsed.group);
      privateScene = parsed;
      if (place.id === 'new-london') build(place);
      status('loaded', place);
    } catch {
      if (revision === generation) {
        disabled.add(place.id);
        status('invalid', place);
      }
    } finally {
      working = false;
      invalidate();
    }
  }
  function toggle(id, on) {
    if (on) disabled.delete(id);
    else disabled.add(id);
    if (focus?.id === id) {
      revision++;
      release();
      if (id === 'new-london') build(focus);
    }
    invalidate();
  }
  function register(entries) {
    for (const [id, file] of entries) {
      if (!anchors.includes(id)) continue;
      if (file) files.set(id, file);
      else files.delete(id);
      toggle(id, true);
    }
  }
  function clear() {
    files.clear();
    disabled.clear();
    release();
    revision++;
    redrawLondon();
  }
  function crags(s) {
    const wanted = new Set();
    if (s.zoom > 1.8) {
      for (let x = 0; x < 4; x++)
        for (let z = 0; z < 3; z++) {
          const key = 'abcd'[x] + (z + 1);
          const base = { x: 1152 * x + 576, z: 1067 * z + 533, height: fields.height };
          if (Math.abs(s.x - base.x) > 576 + 850 / s.zoom || Math.abs(s.y - base.z) > 534 + 870 / s.zoom)
            continue;
          wanted.add(key);
          if (tiles.has(key)) continue;
          const entry = {};
          tiles.set(key, entry);
          fetchFile('crags/' + key + '.bin')
            .then((bytes) => {
              if (tiles.get(key) !== entry) return;
              entry.mesh = batch(T, bytes, 0, base);
              scene.add(entry.mesh);
              invalidate();
            })
            .catch(() => status('error'));
        }
    }
    for (const [key, entry] of tiles) {
      if (!wanted.has(key)) {
        if (entry.mesh) {
          scene.remove(entry.mesh);
          dispose(entry.mesh);
        }
        tiles.delete(key);
      }
    }
  }
  function update(s, request, moving) {
    const distance = (p) => Math.hypot(s.x - p.x, s.y - p.y);
    const nearest = places.reduce((a, b) => (distance(a) <= distance(b) ? a : b));
    const target = places.find((p) => p.id === request);
    const candidate = target && distance(target) < 96 ? target : nearest;
    const close =
      moving && s.zoom > 2.65 ? focus : s.zoom > 2.65 && distance(candidate) < 105 ? candidate : null;
    if (close !== focus) {
      reset();
      focus = close;
      if (close) {
        if (close === dock) loadShip();
        if (!anchors.includes(close.id) || close === dock || close.id === 'new-london') loadDistricts();
        build(close);
      }
      status('focus', focus);
      shadowDirty = true;
    }
    if (focus && local(focus.id) && !privateScene && !working && !moving) loadLocal(focus);
    active = privateScene?.bounds ? privateScene : null;
    ground.refine(focus, active);
    privateScene?.motion?.set(moving);
    const displayed = privateScene ? focus : null;
    if (detail)
      detail.visible = !displayed || displayed === dock || (displayed.id === 'new-london' && inhabited);
    if (ship) ship.visible = focus === dock && !displayed;
    towns.visible = s.zoom > 0.27;
    for (const o of towns.children)
      o.visible = !(
        focus &&
        o.userData.site === focus.id &&
        (detail || displayed || (focus === dock && ship))
      );
    if (!moving) crags(s);
    const changed = changing !== s.night || shadowDirty;
    changing = s.night;
    shadowDirty = false;
    return { focus, changed };
  }
  return {
    update,
    register,
    files,
    local,
    clear,
    toggle,
    populated: () => inhabited,
    toggleCity: () => {
      inhabited = !inhabited;
      invalidate();
    },
    loaded: (id) => focus?.id === id && !!privateScene,
    busy: () => working,
    release: () => {
      reset();
      focus = null;
      crags({ zoom: 0 });
    },
  };
}

// Match the snow on the local ground and outer ice shelves to the same regional
// coordinates and grain as the surrounding terrain, with a thaw line at the port.
function matchSnow(T, local, map, grain, strength) {
  const area = local.bounds;
  const box = new T.Vector4(area.minX, area.minZ, area.maxX, area.maxZ);
  const shore = local.id === 'site-113';
  const seen = new Set();
  for (const obj of local.group.children) {
    const floor = obj === local.terrain;
    const water = obj.geometry.userData.water;
    if (!floor && !obj.geometry.userData.iceCap && !water) continue;
    for (const material of [obj.material].flat()) {
      if (seen.has(material)) continue;
      seen.add(material);
      material.customProgramCacheKey = () => 'ice' + floor + shore + water;
      material.onBeforeCompile = (shader) => {
        shader.uniforms.regionMap = { value: map };
        shader.uniforms.snowField = { value: grain };
        shader.uniforms.edgeBox = { value: box };
        shader.uniforms.textureStrength = strength;
        shader.uniforms.harbor = { value: local.group.position };
        shader.vertexShader =
          'varying vec3 worldCoord;\n' +
          shader.vertexShader.replace(
            '#include <begin_vertex>',
            `
          #include <begin_vertex>
          vec4 coords=vec4(transformed,1.);
          #ifdef USE_INSTANCING
            coords=instanceMatrix*coords;
          #endif
          worldCoord=(modelMatrix*coords).xyz;
        `
          );
        shader.fragmentShader =
          'varying vec3 worldCoord; uniform sampler2D regionMap,snowField; uniform vec4 edgeBox; uniform vec3 harbor; uniform float textureStrength;\n' +
          shader.fragmentShader.replace(
            '#include <map_fragment>',
            `
          #include <map_fragment>
          vec2 coords = worldCoord.xz;
          vec3 current = texture2D(regionMap,vec2(coords.x/4608.,1.-coords.y/3200.)).rgb;
          vec2 margin = min(coords-edgeBox.xy,edgeBox.zw-coords);
          float dissolve = 1.0-smoothstep(0.,8.,min(margin.x,margin.y));
          vec2 pos=vec2(coords.x,3200.-coords.y);
          vec2 wind=vec2(pos.x-pos.y*.41,pos.y+pos.x*.31);
          float n = texture2D(snowField,wind*vec2(.003,.007)).r-.5;
          float grit = texture2D(snowField,wind*.051).r-.5;
          float ridge = texture2D(snowField,wind*vec2(.006,.026)+n*.019).r-.5;
          vec3 surface = current*(1.0+textureStrength*(.24*n+.26*ridge+.34*grit));
          float lightness = dot(diffuseColor.rgb,vec3(.3,.55,.15));
          vec3 tint = mix(diffuseColor.rgb,vec3(.62,.74,.83)*(.75+.33*lightness),${floor ? '0.30' : '0.83'});
          ${shore ? 'tint=mix(diffuseColor.rgb*vec3(.39,.45,.32),tint,smoothstep(.35,2.1,worldCoord.y+n*.46));' : ''}
          float amount=${floor ? 'mix(0.06,1.0,dissolve)' : '0.66'};
          diffuseColor.rgb=mix(tint*(1.+.22*n+.3*grit),surface,amount);
          ${
            water
              ? `vec3 sea = mix(vec3(.006,.078,.115),vec3(.11,.29,.34),clamp(.24+n*.25+grit*.12,0.,1.));
          float radius = length(coords-harbor.xz);
          float edge = smoothstep(13.,26.5,radius);
          diffuseColor.rgb = mix(sea,surface,clamp(edge + edge*(1.-edge)*(n+ridge+.3*grit),0.,1.));`
              : ''
          }
        `
          );
      };
    }
  }
}
