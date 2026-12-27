// Global and local height fields use the same axes and vertical scale.
export const anchors = [
  'new-london',
  'winterhome',
  'old-dreadnought',
  'outpost-11',
  'the-arks',
  'the-refugees',
  'site-113',
];
const unit = 110 / 65535;
const clamp = (x, lo, hi) => Math.max(lo, Math.min(x, hi));
function smooth(t) {
  t = clamp(t, 0, 1);
  return t * t * (3 - 2 * t);
}
function sample(values, u, v, width, rows, start = 0) {
  u = clamp(u, 0, width - 1.00001);
  v = clamp(v, 0, rows - 1.00001);
  const x = u | 0,
    y = v | 0,
    a = u - x,
    b = v - y,
    i = start + x + y * width;
  return (
    ((values[i] * (1 - a) + values[i + 1] * a) * (1 - b) +
      (values[i + width] * (1 - a) + values[i + width + 1] * a) * b) *
    unit
  );
}

export function heightFields(places, global, local) {
  const regions = anchors.map((id) => places.find((p) => p.id === id));
  const bases = (x, z) => sample(global, x / 6, (z * 534) / 3200, 769, 535);
  const camps = places
    .filter((p) => !anchors.includes(p.id))
    .map((p) => ({
      x: p.x,
      z: p.y,
      base: bases(p.x, p.y),
      r: ['new-manchester', 'tesla-city'].includes(p.id) ? 17 : 7,
    }));
  function height(x, z) {
    let val = bases(x, z);
    for (let i = 0; i < regions.length; i++) {
      const p = regions[i],
        dx = x - p.x,
        dz = z - p.y,
        r = Math.max(Math.abs(dx), Math.abs(dz));
      if (r >= 96) continue;
      const h = sample(local, 64 + dx / 1.5, 64 + dz / 1.5, 129, 129, i * 129 * 129);
      val += (h - val) * smooth((96 - r) / 19);
    }
    return val;
  }
  // Platforms are evaluated only for tiles within reach of a distant outpost.
  function platform(x, z) {
    let v = height(x, z);
    for (const c of camps) {
      if (Math.abs(x - c.x) > c.r + 9 || Math.abs(z - c.z) > c.r + 9) continue;
      v += (c.base - v) * smooth((c.r + 9 - Math.hypot(x - c.x, z - c.z)) / 9);
    }
    return v;
  }
  return { height, platform, regions, camps };
}

// Split the world so a close view only sends a few tiles to the GPU.
// A single, higher-resolution inset replaces part of the regional grid.
export function makeGround(THREE, fields, snow, coarse) {
  const root = new THREE.Group(),
    group = new THREE.Group();
  root.add(group);
  const step = coarse ? 2 : 1;
  const cut = { value: new THREE.Vector4(-2, -2, -1, -1) };
  function grid(x, z, dx, dz, n, m, fn, mat) {
    const geo = new THREE.PlaneGeometry(dx, dz, n, m);
    const pos = geo.attributes.position,
      uv = geo.attributes.uv;
    for (let j = 0, k = 0; j <= m; j++)
      for (let i = 0; i <= n; i++, k++) {
        const u = x + (i * dx) / n,
          v = z + (j * dz) / m;
        pos.setXYZ(k, u, fn(u, v), v);
        uv.setXY(k, u / 4608, 1 - v / 3200);
      }
    geo.computeVertexNormals();
    const mesh = new THREE.Mesh(geo, mat);
    mesh.receiveShadow = true;
    geo.computeBoundingSphere();
    return mesh;
  }
  for (let i = 0; i < 12; i++)
    for (let j = 0; j < 9; j++) {
      const start = j * 60,
        rows = Math.min(60, 534 - start);
      group.add(
        grid(
          i * 384,
          (3200 * start) / 534,
          384,
          (3200 * rows) / 534,
          64 / step,
          rows / step,
          fields.height,
          snow
        )
      );
    }
  let detail, lastPlace, lastScene;
  const patch = snow.clone();
  patch.onBeforeCompile = snow.onBeforeCompile;
  patch.customProgramCacheKey = () => 'near-ground';
  const baseCompile = snow.onBeforeCompile;
  snow.onBeforeCompile = (shader) => {
    baseCompile(shader);
    shader.uniforms.windowBox = cut;
    shader.fragmentShader =
      'uniform vec4 windowBox;\n' +
      shader.fragmentShader.replace(
        '#include <map_fragment>',
        `
      vec2 worldPoint=vec2(vMapUv.x*4608.0,(1.0-vMapUv.y)*3200.0);
      if(all(greaterThan(worldPoint,windowBox.xy)) && all(lessThan(worldPoint,windowBox.zw))) discard;
      #include <map_fragment>
    `
      );
  };
  function refine(place, local) {
    if (lastPlace === place && lastScene === local) return;
    lastPlace = place;
    lastScene = local;
    if (detail) {
      root.remove(detail);
      detail.geometry.dispose();
      detail = null;
    }
    cut.value.set(-2, -2, -1, -1);
    if (!place) return;
    const px = place.x,
      pz = place.y;
    const dx = 6 * step,
      dz = (3200 / 534) * step;
    const x0 = Math.floor((px - 99) / dx) * dx,
      z0 = Math.floor((pz - 99) / dz) * dz;
    const x1 = Math.ceil((px + 99) / dx) * dx,
      z1 = Math.ceil((pz + 99) / dz) * dz;
    cut.value.set(x0 + 0.001, z0 + 0.001, x1 - 0.001, z1 - 0.001);
    function axis(a, b, d, left, right) {
      const samples = [a];
      const count = Math.round((b - a) / d);
      for (let i = 1; i <= count; i++) samples.push(a + i * d);
      if (left != null) {
        for (const v of [left, right]) {
          for (let i = samples.length - 2; i > 0; i--)
            if (Math.abs(samples[i] - v) < 0.28) samples.splice(i, 1);
          samples.push(v);
        }
      }
      return samples.sort((u, v) => u - v);
    }
    const bounds = local?.bounds;
    const xs = axis(x0, x1, dx / (4 * step), bounds?.minX, bounds?.maxX);
    const zs = axis(z0, z1, dz / (4 * step), bounds?.minZ, bounds?.maxZ);
    const source = local?.terrain;
    const side = source ? Math.sqrt(source.geometry.attributes.position.count) : 0;
    const rim = new Map();
    let count = 0;
    const gridSize = xs.length * zs.length;
    const corners = source ? new Uint32Array(gridSize) : null;
    const capacity = gridSize + 4 * side;
    const vertex = new Float32Array(capacity * 3),
      uv = new Float32Array(capacity * 2),
      idx = [];
    const point = new THREE.Vector3();
    // Snap only the inner perimeter. All other rows retain their coarse spacing.
    function boundary(k, n) {
      rim.set(k, n);
      point.fromBufferAttribute(source.geometry.attributes.position, n).applyMatrix4(source.matrixWorld);
      point.toArray(vertex, k * 3);
      uv[k * 2] = point.x / 4608;
      uv[k * 2 + 1] = 1 - point.z / 3200;
    }
    // Split each bordering face into a fan along the complete local edge.
    // The local rows run south to north because the scene root reflects Z.
    function fan(a, b, pivot) {
      const start = rim.get(a),
        end = rim.get(b);
      const delta = end - start;
      const stride = Math.sign(delta) * (Math.abs(delta) >= side ? side : 1);
      let prev = a;
      for (let i = 1; i < delta / stride; i++) {
        boundary(count, start + i * stride);
        idx.push(prev, count, pivot);
        prev = count++;
      }
      idx.push(prev, b, pivot);
    }
    function triangle(a, b, c) {
      if (rim.has(a) && rim.has(b)) fan(a, b, c);
      else if (rim.has(b) && rim.has(c)) fan(b, c, a);
      else if (rim.has(c) && rim.has(a)) fan(c, a, b);
      else idx.push(a, b, c);
    }
    const edge = (x, z) => {
      const xg = Math.floor(x / dx) * dx,
        zg = Math.floor(z / dz) * dz;
      const a = (x - xg) / dx,
        b = (z - zg) / dz,
        h = fields.height;
      return (
        (h(xg, zg) * (1 - a) + h(xg + dx, zg) * a) * (1 - b) +
        (h(xg, zg + dz) * (1 - a) + h(xg + dx, zg + dz) * a) * b
      );
    };
    for (let j = 0, k = 0; j < zs.length; j++)
      for (let i = 0; i < xs.length; i++, k++) {
        const x = xs[i],
          z = zs[j];
        let outside = Infinity;
        if (bounds) {
          const { minX, maxX, minZ, maxZ } = bounds;
          outside = Math.max(x - maxX, minX - x, z - maxZ, minZ - z);
          if (outside < 0) continue;
          corners[k] = count;
          if (outside === 0) {
            const col = Math.round(((side - 1) * (x - minX)) / (maxX - minX));
            const row = Math.round(((side - 1) * (maxZ - z)) / (maxZ - minZ));
            boundary(count++, row * side + col);
            continue;
          }
        }
        let y = fields.platform(x, z);
        const border = Math.min(x - x0, x1 - x, z - z0, z1 - z);
        if (border < 10) y += (edge(x, z) - y) * smooth((10 - border) / 10);
        if (outside < 14) y += (local.heightEdge(x, z) - y) * smooth(1 - outside / 14);
        vertex.set([x, y, z], count * 3);
        uv.set([x / 4608, 1 - z / 3200], count * 2);
        count++;
      }
    for (let j = 0; j + 1 < zs.length; j++)
      for (let i = 0; i + 1 < xs.length; i++) {
        if (
          bounds &&
          xs[i] >= bounds.minX &&
          zs[j] >= bounds.minZ &&
          xs[i] < bounds.maxX &&
          zs[j] < bounds.maxZ
        )
          continue;
        const k = j * xs.length + i,
          next = k + xs.length;
        if (!source) idx.push(k, next, k + 1, k + 1, next, next + 1);
        else {
          triangle(corners[k], corners[next], corners[k + 1]);
          triangle(corners[k + 1], corners[next], corners[next + 1]);
        }
      }
    const geo = new THREE.BufferGeometry();
    geo.setIndex(idx);
    geo.setAttribute('position', new THREE.BufferAttribute(vertex.subarray(0, count * 3), 3));
    geo.setAttribute('uv', new THREE.BufferAttribute(uv.subarray(0, count * 2), 2));
    geo.computeVertexNormals();
    if (source) {
      // Share a unit shading normal across the seam, allowing for the reflection.
      const inner = source.geometry.attributes.normal,
        outer = geo.attributes.normal;
      const world = new THREE.Matrix3().getNormalMatrix(source.matrixWorld);
      const inverse = world.clone().invert();
      const average = new THREE.Vector3();
      for (const [k, n] of rim) {
        point.fromBufferAttribute(inner, n).applyNormalMatrix(world);
        average.fromBufferAttribute(outer, k).add(point);
        if (average.lengthSq() < 1e-10) average.copy(point);
        average.normalize();
        outer.setXYZ(k, average.x, average.y, average.z);
        average.applyNormalMatrix(inverse);
        inner.setXYZ(n, average.x, average.y, average.z);
      }
      inner.needsUpdate = true;
    }
    detail = new THREE.Mesh(geo, patch);
    detail.receiveShadow = true;
    root.add(detail);
  }
  return { root, refine };
}
