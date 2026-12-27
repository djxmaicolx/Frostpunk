// Architectural sketches for the atlas. All dimensions use map coordinates.
// Each town is built once. Geometry is batched by surface, never by building.
export function buildSettlements(THREE, places, heightAt, plans = null, inhabited = false) {
  const group = new THREE.Group();
  group.name = 'Settlements';
  const pi = Math.PI,
    tau = pi * 2,
    sin = Math.sin,
    cos = Math.cos;
  const slate = 0x384956,
    iron = 0x26343e,
    soot = 0x19262f,
    beam = 0x536571;
  const copper = 0xb46135,
    rust = 0x86462b,
    brass = 0xd69555,
    timber = 0x735443;
  const ice = 0x9eb7c5,
    snow = 0xe9f3f5,
    canvas = 0xd1b391,
    glass = 0x49878d;
  const fire = 0xff7623,
    lamp = 0xffb33e,
    hot = 0xffeeaf;
  const paints = new Map();
  const color = (rgb) => {
    if (!paints.has(rgb)) paints.set(rgb, new THREE.Color(rgb).toArray());
    return paints.get(rgb);
  };
  const walls = new THREE.MeshLambertMaterial({ vertexColors: true });
  const lamps = new THREE.MeshBasicMaterial({ vertexColors: true, toneMapped: false });
  const tint = new THREE.MeshBasicMaterial({
    vertexColors: true,
    transparent: true,
    depthWrite: false,
    polygonOffset: true,
    polygonOffsetFactor: -1,
    polygonOffsetUnits: -2,
  });
  const batch = () => ({ xyz: [], rgb: [] });
  let light = batch();
  let stone, shade, terrain, site, seed;
  function random() {
    seed = (Math.imul(seed, 1664525) + 1013904223) >>> 0;
    return seed / 4294967296;
  }
  function finish(buffer, material, name) {
    if (!buffer.xyz.length) return;
    const geo = new THREE.BufferGeometry();
    geo.setAttribute('position', new THREE.Float32BufferAttribute(buffer.xyz, 3));
    geo.setAttribute('color', new THREE.Float32BufferAttribute(buffer.rgb, material === tint ? 4 : 3));
    if (material === walls) geo.computeVertexNormals();
    geo.computeBoundingSphere();
    const mesh = new THREE.Mesh(geo, material);
    mesh.name = name;
    mesh.userData.site = site.id;
    mesh.castShadow = material === walls;
    mesh.receiveShadow = material === walls;
    mesh.updateMatrix();
    mesh.matrixAutoUpdate = false;
    group.add(mesh);
  }
  function tri(rgb, a, b, c) {
    const bfr = rgb === lamp || rgb === fire || rgb === hot ? light : stone;
    const col = color(rgb);
    bfr.xyz.push(...a, ...b, ...c);
    bfr.rgb.push(...col, ...col, ...col);
  }
  function quad(rgb, a, b, c, d) {
    tri(rgb, a, b, c);
    tri(rgb, a, c, d);
  }
  // Coordinates inside a frame are (right, up, forward). Up follows the map normal.
  function frame(x, z, orientation = 0, base = terrain(x, z), scale = 1) {
    const u = cos(orientation) * scale,
      v = sin(orientation) * scale;
    return (a, y, b) => [site.x + x + a * u - b * v, base + y * scale, site.y + z + a * v + b * u];
  }
  function radial(p, r, y, count = 10, offset = 0, stretch = 1) {
    const pts = [];
    for (let i = 0; i < count; i++) {
      const t = offset + (tau * i) / count;
      pts.push(p(r * cos(t), y, r * sin(t) * stretch));
    }
    return pts;
  }
  function cap(c, ring) {
    for (let i = 2; i < ring.length; i++) tri(c, ring[0], ring[i], ring[i - 1]);
  }
  function band(c, lo, hi) {
    for (let i = 0; i < lo.length; i++) {
      const j = (i + 1) % lo.length;
      quad(c, lo[i], hi[i], hi[j], lo[j]);
    }
  }
  function drum(p, c, r, y, h, top = r, n = 10, capped = true) {
    const rim = radial(p, top, y + h, n);
    band(c, radial(p, r, y, n), rim);
    if (capped) cap(c, rim);
  }
  function box(p, c, x, y, z, w, h, d, roof = c, bottom = false) {
    const l = x - w * 0.5,
      r = x + w * 0.5,
      f = z + d * 0.5,
      b = z - d * 0.5;
    const ring = (t) => [p(l, t, b), p(r, t, b), p(r, t, f), p(l, t, f)];
    const lo = ring(y),
      hi = ring(y + h);
    band(c, lo, hi);
    if (roof) cap(roof, hi);
    if (bottom) cap(c, lo.reverse());
  }
  // Capped rectangular beams in arbitrary directions.
  function bar(c, a, b, width, h = width) {
    const x = b[0] - a[0],
      y = b[1] - a[1],
      z = b[2] - a[2];
    const l = Math.hypot(x, y, z),
      k = Math.hypot(x, z);
    if (l < 1e-5) return;
    const u = k ? x / k : 1,
      v = k ? z / k : 0;
    function end(pt) {
      return [
        [-1, -1],
        [1, -1],
        [1, 1],
        [-1, 1],
      ].map(([i, j]) => {
        const w = (i * width) / 2,
          t = (j * h) / (2 * l);
        return [pt[0] + v * w + u * y * t, pt[1] - k * t, pt[2] - u * w + v * y * t];
      });
    }
    const lo = end(a),
      hi = end(b);
    band(c, lo, hi);
    cap(c, hi);
    cap(c, lo.reverse());
  }
  function wash(p, x, z, rx, rz, y = 0.03, alpha = 0.68, rgb = 0x081622) {
    const col = color(rgb),
      mid = p(x, y, z);
    let a = p(x + rx, y, z);
    for (let i = 1; i <= 10; i++) {
      const t = (tau * i) / 10,
        b = p(x + rx * cos(t), y, z + rz * sin(t));
      shade.xyz.push(...mid, ...b, ...a);
      shade.rgb.push(...col, alpha, ...col, 0, ...col, 0);
      a = b;
    }
  }
  function strip(a, b, w, c, y = 0.078) {
    const d = Math.hypot(b[0] - a[0], b[1] - a[1]),
      n = Math.max(1, Math.ceil(d / 3));
    const dx = (b[0] - a[0]) / n,
      dz = (b[1] - a[1]) / n;
    const u = (dz * n * w) / (2 * d),
      v = (-dx * n * w) / (2 * d);
    const at = (x, z) => [site.x + x, terrain(x, z) + y, site.y + z];
    for (let i = 0; i < n; i++) {
      const x = a[0] + i * dx,
        z = a[1] + i * dz;
      quad(c, at(x - u, z - v), at(x + dx - u, z + dz - v), at(x + dx + u, z + dz + v), at(x + u, z + v));
    }
  }
  function ringRoad(r, w, c, offset = 0.06) {
    const n = Math.max(32, Math.ceil((tau * r) / 1.3));
    for (let i = 0; i < n; i++) {
      const point = (k, d) => {
        const x = d * cos((k * tau) / n),
          z = d * sin((k * tau) / n);
        return [site.x + x, terrain(x, z) + offset, site.y + z];
      };
      quad(c, point(i, r - w / 2), point(i + 1, r - w / 2), point(i + 1, r + w / 2), point(i, r + w / 2));
    }
  }
  function road(a, b, w = 0.7) {
    strip(a, b, w, slate);
    strip(a, b, w * 0.44, timber, 0.092);
  }
  function lantern(p, x, z, h = 1.6) {
    box(p, iron, x, -0.18, z, 0.09, h + 0.18, 0.09);
    box(p, lamp, x, h - 0.18, z, 0.22, 0.28, 0.22);
    box(p, rust, x, h + 0.1, z, 0.29, 0.09, 0.29);
    wash(p, x, z, 1.08, 1.08, 0.125, 0.51, fire);
  }
  function cabin(x, z, t, w, d, h, kind = 'house') {
    const p = frame(x, z, t),
      tent = kind === 'tent',
      ruined = kind === 'ruin';
    const color = tent ? canvas : ruined ? soot : random() < 0.39 ? timber : iron;
    const roof = ruined ? slate : tent ? (random() < 0.38 ? canvas : snow) : random() < 0.25 ? ice : snow;
    wash(p, 0.16, 0.22, w * 1.14, d * 1.13, 0.027, 0.88);
    box(p, color, 0, -0.32, 0, w, h + 0.32, d, null);
    const e = w * 0.544,
      r = d * 0.55,
      top = h + (tent ? 0.65 : 0.33) * d;
    const l = p(-e, top, 0),
      m = p(e, top, 0);
    for (const j of [-1, 1]) {
      const a = p(-e, h, r * j),
        b = p(e, h, r * j);
      if (j === 1) quad(roof, a, b, m, l);
      else quad(roof, a, l, m, b);
    }
    tri(color, p(-e, h, -r), p(-e, h, r), l);
    tri(color, p(e, h, r), p(e, h, -r), m);
    if (tent) {
      bar(timber, l, m, 0.079);
      for (const s of [-1, 1]) {
        const x = s * (e + 0.01);
        tri(soot, p(x, h, s * r * 0.81), p(x, h, -s * r * 0.81), p(x, top - 0.25, 0));
        tri(
          lamp,
          p(x + s * 0.015, h, s * r * 0.3),
          p(x + s * 0.015, h, -s * r * 0.3),
          p(x + s * 0.015, top - 0.59, 0)
        );
        for (const j of [-1, 1])
          bar(timber, p(s * e * 0.89, top, 0), p(s * e * 0.89, 0.13, j * r * 1.14), 0.054);
      }
    } else if (!ruined) {
      const emit = random() < 0.35 ? hot : lamp;
      for (const face of [-1, 1]) {
        const pane = (u, v) => p(u * w * face, v * h, d * 0.512 * face);
        for (const mid of [-0.25, 0, 0.25]) {
          quad(
            face < 0 && mid === 0 ? timber : emit,
            pane(mid - 0.079, 0.34),
            pane(mid + 0.079, 0.34),
            pane(mid + 0.079, 0.68),
            pane(mid - 0.079, 0.68)
          );
        }
      }
      if (random() > 0.43) {
        box(p, soot, w * 0.29, h, 0.16 * d, 0.19, d * 0.66, 0.17, rust);
        box(p, copper, w * 0.29, h + d * 0.58, 0.16 * d, 0.25, 0.067, 0.24, iron);
      }
      if (w > 2.42) {
        bar(beam, l, m, 0.124);
        for (const j of [-1, 1])
          for (const i of [-1, 1]) {
            box(p, rust, j * w * 0.47, -0.15, i * d * 0.49, 0.14, h + 0.2, 0.14);
            bar(beam, p(j * e * 0.7, top, 0), p(j * e * 0.7, h, r * i), 0.093);
          }
      }
    }
    if (!tent && random() < 0.31) {
      box(
        p,
        ruined ? slate : rust,
        -w * 0.22,
        h + 0.22 * d,
        0,
        0.14 * w,
        0.16,
        d * 0.57,
        ruined ? iron : brass
      );
    }
  }
  function gantry(x, z, t, w, h, flag = false) {
    const p = frame(x, z, t);
    wash(p, 0, 0.25, w * 1.3, w * 0.68);
    for (const j of [-1, 1]) {
      box(p, soot, j * w * 0.46, -0.35, 0, 0.25, h + 0.35, 0.36);
      box(p, copper, j * w * 0.46, h - 0.47, 0, 0.32, 0.3, 0.42);
      bar(beam, p(j * w * 0.46, h * 0.56, 0), p(j * w * 0.14, h, 0), 0.16);
      box(p, lamp, j * w * 0.46, h + 0.25, 0, 0.18, 0.19, 0.18);
    }
    box(p, iron, 0, h, 0, w * 1.24, 0.27, 0.54, snow, true);
    if (flag) {
      box(p, iron, 0, h, 0, 0.07, 1.6, 0.07);
      quad(rust, p(0, h + 1.52, 0), p(0, h + 0.84, 0), p(1.16, h + 0.51, -0.14), p(1.27, h + 1.2, -0.14));
      quad(copper, p(0, h + 0.84, 0), p(0, h + 1.52, 0), p(1.27, h + 1.2, -0.14), p(1.16, h + 0.51, -0.14));
    }
  }
  function smelter(x, z, scale, broken = false) {
    const p = frame(x, z, 0, terrain(x, z), scale);
    wash(p, 0.5, 0.5, 5.9, 5.9, 0.13, 0.86);
    if (!broken) wash(p, 0, 0, 5.1, 5.1, 0.19, 0.88, fire);
    drum(p, iron, 2.52, -0.35, 0.76, 2.19, 16);
    drum(p, broken ? soot : fire, 2.18, 0.41, 0.31, 2.14, 16);
    drum(p, slate, 2.14, 0.72, 1.54, 1.43, 16);
    drum(p, rust, 1.53, 2.26, 0.36, 1.53, 16);
    drum(p, broken ? timber : lamp, 1.19, 2.62, 2.5, 1.08, 16);
    for (let i = 0; i < 12; i++) {
      const a = (tau * i) / 12;
      const r = (d, h) => p(cos(a) * d, h, sin(a) * d);
      bar(iron, r(1.33, 2.48), r(1.24, 5.36), 0.28);
      if (i % 2 === 0) {
        bar(copper, r(2.84, 0.12), r(1.69, 2.38), 0.3);
        bar(beam, r(1.66, 2.3), r(1.41, 5.65), 0.14);
      }
    }
    drum(p, soot, 1.56, 5.12, 0.42, 1.56, 16);
    drum(p, copper, 1.38, 5.54, 1.55, 1.03, 16);
    drum(p, broken ? iron : hot, 1.16, 7.09, 0.21, 1.16, 16);
    drum(p, iron, 1.19, 7.3, 0.26, 1.13, 16);
    if (!broken) {
      drum(p, slate, 0.99, 7.56, 2.72, 0.8, 16);
      for (const y of [8.04, 9.52, 10.22]) drum(p, copper, 1.06, y, 0.21, 1.06, 16);
      drum(p, soot, 0.77, 10.43, 0.04, 0.77, 16);
      drum(p, lamp, 0.58, 10.47, 0.08, 0.58, 16);
      for (let i = 0; i < 4; i++) {
        const a = (tau * (i + 0.5)) / 4;
        const stack = frame(x + 1.76 * scale * cos(a), z + 1.76 * scale * sin(a), 0, terrain(x, z), scale);
        drum(stack, iron, 0.34, 1.19, 5.6, 0.27, 7);
        drum(stack, brass, 0.34, 6.52, 0.17, 0.34, 7);
      }
    }
  }
  function stacks(x, z, h, s = 0.65) {
    const p = frame(x, z);
    wash(p, 0.42, 0.4, s * 3, s * 3);
    drum(p, iron, s * 1.1, -0.28, h * 0.4 + 0.28, s, 8);
    drum(p, copper, s, h * 0.4, h * 0.58, s * 0.67, 8);
    for (const f of [0.5, 0.79, 0.96])
      drum(p, soot, s * (1.32 - f * 0.42), f * h, h * 0.04, s * (1.32 - f * 0.42), 8);
    drum(p, iron, s * 0.59, h, 0.03, s * 0.59, 8);
  }
  function polar(r, t) {
    return [r * cos(t), r * sin(t)];
  }
  // Faceted, partly buried ice blocks break up the edges of the street grid.
  function drift(x, z, t, size) {
    const p = frame(x, z, t, terrain(x, z), size);
    const bottom = radial(p, 1.3, -0.25, 6, 0, 0.74);
    const rim = radial(p, 0.91, 0.34, 6, 0.24, 0.63);
    const top = radial(p, 0.6, 0.54 + random() * 0.42, 6, 0.32, 0.72);
    band(0x7793a4, bottom, rim);
    band(ice, rim, top);
    cap(snow, top);
    wash(p, 0.28, 0.28, 2.1, 1.6, 0.062, 0.5);
  }
  function outskirts(radius, clusters, angle) {
    for (let i = 0; i < clusters; i++) {
      const t = angle + (tau * (i + 0.22 + random() * 0.56)) / clusters;
      const [x, z] = polar(radius, t);
      const w = 0.76 + random() * 0.64;
      for (let j = -1; j <= 1; j++) {
        const step = j * w * 1.23;
        drift(
          x - sin(t) * step,
          z + cos(t) * step,
          t + pi * 0.5 + random() * 0.62,
          w * (j === 0 ? 1 : 0.53)
        );
      }
    }
  }
  function districts(derelict) {
    const sectors = derelict ? 6 : 8,
      span = tau / sectors;
    const size = derelict ? 17.1 : 23.9,
      pivot = derelict ? 0.28 : pi / 8;
    smelter(0, 0, derelict ? 0.87 : 1.04, derelict);
    for (let i = 0; i < sectors; i++) {
      const t = pivot + span * i;
      road(polar(2, t), polar(size, t), 0.79);
      if (i % 2 === 0) gantry(...polar(size - 0.45, t), t + pi / 2, 2.1, 2.55, i === 0);
      for (let d = 5; d < size; d += 8.2) {
        const [x, z] = polar(d, t);
        lantern(frame(x, z, t), 0, 0.41, 1.67);
      }
    }
    for (let i = 0; i < (derelict ? 5 : 7); i++) {
      const r = 4.23 + 2.88 * i;
      const n = Math.max(1, Math.floor((r * span - 0.9) / 1.69));
      const step = (span - 1.09 / r) / n;
      ringRoad(r + 1.29, 0.62, derelict ? beam : slate, 0.045);
      ringRoad(r + 1.3, 0.25, timber, 0.054);
      for (let j = 0; j < sectors; j++)
        for (let k = 0; k < n; k++) {
          const t = pivot + j * span + 0.545 / r + step * (k + 0.5);
          const [x, z] = polar(r + 0.09 * random(), t);
          if (derelict && random() < 0.27) continue;
          if (i > 1 && k === 1 && (i + j) % 5 === 0) {
            stacks(x, z, 3.8 + random() * 2);
            continue;
          }
          const ruin = derelict && random() < 0.64;
          const h = ruin ? 0.11 + random() * 0.7 : 0.73 + random() * 0.91;
          cabin(
            x,
            z,
            t + pi / 2 + (ruin ? 0.72 * (random() - 0.5) : 0),
            step * r * 0.79,
            1.58 + random() * 0.22,
            h,
            ruin ? 'ruin' : 'house'
          );
          if (ruin) {
            const p = frame(x, z, t);
            bar(rust, p(-0.82, 0.12, 0.43), p(0.78, h + 1, -0.53), 0.14);
            wash(p, 0, 0, 2.6, 2.1, 0.08, 0.91);
          }
        }
    }
    outskirts(size + 0.37, sectors * 2, pivot);
    if (derelict) {
      const p = frame(0, 0, pivot + span);
      bar(soot, p(2.3, 0.1, 0), p(7.5, 2, 0.3), 0.47);
      bar(rust, p(2.7, 0.1, 0), p(6.6, 3, -0.55), 0.26);
      for (const d of [5, 10, 14.4]) gantry(-d * 0.42, -d * 0.89, -0.42, 2.55, 3.3);
    } else {
      // Elevated heating mains cross the four industrial districts.
      for (let i = 0; i < 4; i++) {
        const t = pivot + (i * pi) / 2,
          p = frame(0, 0, t);
        for (const d of [8.44, 14.25, 19.92]) {
          bar(iron, p(d, 0.07, 0.38), p(d, 2.72, 0.38), 0.15);
          bar(iron, p(d, 2.66, -0.13), p(d, 2.66, 0.47), 0.15);
        }
        bar(copper, p(2.11, 2.66, 0), p(20.64, 2.66, 0), 0.2);
        bar(copper, p(20.64, 2.66, 0), p(21.3, 0.19, 0), 0.2);
      }
    }
  }
  function icebreaker() {
    const p = frame(0, 0, -0.36);
    wash(p, 0.52, 0.62, 18, 8, 0.037, 0.89);
    const hull = (y, s) =>
      [
        [-13.6, -2.36],
        [-11.8, -3.35],
        [6.4, -3.47],
        [10.5, -2.84],
        [16.4, 0],
        [10.5, 2.84],
        [6.4, 3.47],
        [-11.8, 3.35],
        [-13.6, 2.36],
      ].map(([x, z]) => p(x * s, y, z * s));
    const layers = [
      [-0.42, 0.79],
      [1.24, 0.94],
      [1.53, 0.96],
      [2.6, 1],
      [2.8, 1],
      [3, 0.984],
    ];
    [iron, rust, slate, brass, soot].forEach((c, i) => band(c, hull(...layers[i]), hull(...layers[i + 1])));
    cap(ice, hull(3, 0.984));
    for (const j of [-1, 1]) {
      for (const x of [-9, -3.4, 2.2, 7.8]) {
        const z = 3.54 * j;
        box(p, soot, x, -0.3, z, 4.92, 2.4, 1.51);
        box(p, rust, x, 0.26, z, 4.44, 1.58, 1.76, beam);
        box(p, iron, x, 1.78, z, 5.1, 0.36, 1.97, snow);
        for (let i = -2; i <= 2; i++) box(p, beam, x + i * 0.92, -0.16, z + j * 0.86, 0.31, 1.95, 0.26);
        box(p, lamp, x, 2.24, z - 0.46 * j, 1.87, 0.18, 0.33);
      }
      bar(iron, p(-11.8, 3.5, 3.03 * j), p(7.6, 3.5, 3.03 * j), 0.11);
      bar(iron, p(7.6, 3.5, 3.03 * j), p(15.7, 3.5, 0.1 * j), 0.11);
      for (let i = -11; i < 9; i += 1.55) box(p, iron, i, 2.93, 3.03 * j, 0.09, 0.62, 0.09);
      box(p, slate, -2.6, 3, j * 2.15, 10.38, 0.77, 0.94, snow);
      for (let i = 0; i < 5; i++) box(p, copper, i * 1.87 - 6.46, 3.03, j * 2.15, 0.22, 0.93, 1.03);
    }
    box(p, iron, -2.39, 3, 0, 13, 1.16, 3.54, snow);
    box(p, rust, 4.77, 3, 0, 3.4, 2.2, 4.42);
    box(p, lamp, 4.8, 5.18, 0, 3.33, 0.52, 4.25);
    box(p, iron, 4.8, 5.68, 0, 3.66, 0.25, 4.61, snow, true);
    box(p, rust, 4.33, 5.92, 0, 1.89, 0.71, 2.25, ice);
    box(p, slate, 4.25, 6.63, 0, 0.14, 1.44, 0.14);
    box(p, lamp, 4.25, 8.07, 0, 0.24, 0.26, 0.24);
    for (let i = -2; i <= 2; i++) box(p, iron, 4.8, 5.1, i * 0.91, 3.44, 0.65, 0.16);
    for (const x of [-6.6, -3.44, -0.28]) {
      const q = (u, y, v) => p(x + u - 0.15 * (y - 4.1), y, v);
      drum(q, iron, 1.24, 4.16, 1.08, 1.16);
      drum(q, copper, 1.06, 5.24, 2.81, 0.86);
      for (const y of [5.82, 7.57]) drum(q, soot, 1.06, y, 0.38, 1.06);
      drum(q, iron, 0.71, 8.05, 0.05);
    }
    for (const [x, h] of [
      [-11, 7.7],
      [9.15, 9.3],
    ]) {
      box(p, soot, x, 3, 0, 0.18, h - 3, 0.18);
      box(p, brass, x, h - 0.77, 0, 0.24, 0.18, 2.91);
      box(p, hot, x, h, 0, 0.21, 0.31, 0.21);
      for (const j of [-1, 1]) {
        bar(beam, p(x, h - 0.63, 0), p(x + 1.2, 3, j * 2.22), 0.056);
        bar(beam, p(x, h - 0.63, 0), p(x - 1.7, 3, j * 2.22), 0.056);
      }
    }
    for (const x of [-12.35, 7.78, 10.52, 12.19]) box(p, slate, x, 3, 0, 1.43, 0.57, 1.46, snow);
    for (const j of [-1, 1]) {
      for (let k = 0; k < 8; k++) {
        const x = k * 3.1 - 10,
          z = (4.8 + random() * 0.65) * j;
        drift(
          x * cos(-0.36) - z * sin(-0.36),
          x * sin(-0.36) + z * cos(-0.36),
          random() - 0.66,
          0.49 + random() * 0.87
        );
      }
      for (let k = 0; k < 12; k++)
        box(p, k % 3 === 0 ? lamp : soot, k * 1.07 - 8, 3.32, 1.79 * j, 0.46, 0.31, 0.14);
      for (const x of [3.65, 4.31, 5.05, 5.84]) box(p, iron, x, 5.2, 2.13 * j, 0.09, 0.55, 0.09);
    }
  }
  function outpost() {
    road([-11.3, 1], [11.3, 1], 1.3);
    road([-2, -10.9], [-2, 11], 0.89);
    for (const j of [-1, 1]) {
      gantry(0, j * 10.54, 0, 4.9, 2.43, j === 1);
      for (let i = -1; i <= 1; i++) {
        const x = i * 3.22 + 1.22;
        cabin(x, 4.33 * j, j < 0 ? 0 : pi, 2.95, 3.08, 1.98);
        if (i !== -1) cabin(x, 8.17 * j, pi, 2.71, 2.29, 1.5);
      }
      stacks(-6.02, 6.2 * j, 4.6, 0.89);
      lantern(frame(0, 0), -3, j * 2.3, 2.2);
    }
    for (const x of [-10.73, 9.22]) gantry(x, 1, pi / 2, 3.83, 4.26);
    const p = frame(0, 0);
    for (const j of [-1, 1]) bar(soot, p(-10.73, 4.46, 1 + j), p(9.22, 4.46, 1 + j), 0.067);
    box(p, rust, 3.27, 2.67, 1, 2.09, 1.76, 1.31, snow, true);
    box(p, lamp, 3.27, 3.46, 1, 1.81, 0.46, 1.41);
    const q = frame(8.13, -4);
    wash(q, 1, 1, 4, 4);
    drum(q, slate, 1.64, -0.25, 1.18, 1.52);
    for (const j of [-1, 1])
      for (const i of [-1, 1]) bar(timber, q(j, 0.9, i), q(0.69 * j, 6, 0.69 * i), 0.086);
    drum(q, iron, 0.94, 5.29, 0.74, 1.02);
    drum(q, lamp, 0.57, 6.03, 0.58);
    drum(q, copper, 0.84, 6.61, 1.32, 2.09, 12);
    drum(q, canvas, 2.09, 7.93, 1.43, 2.16, 12);
    drum(q, rust, 2.16, 9.36, 0.41, 1.97, 12);
    drum(q, canvas, 1.97, 9.77, 1.13, 0.77, 12);
    outskirts(12.65, 8, 0);
  }
  function conservatory(x, z) {
    const p = frame(x, z);
    wash(p, 0.58, 0.48, 6.1, 5.7, 0.05, 0.88);
    drum(p, iron, 3.54, -0.22, 0.91, 3.47, 12);
    drum(p, brass, 3.47, 0.69, 0.36, 3.45, 12);
    const profile = [
      [3.24, 1.05],
      [3.22, 2.4],
      [2.86, 3.59],
      [1.84, 4.52],
      [0.77, 4.88],
    ];
    for (let i = 1; i < profile.length; i++) {
      const [r, a] = profile[i - 1],
        [s, b] = profile[i];
      drum(p, i === 4 ? ice : glass, r, a, b - a, s, 12, false);
      drum(p, beam, s + 0.06, b, 0.12, s + 0.08, 12, false);
      for (let j = 0; j < 12; j++) {
        const c = cos((j * tau) / 12),
          d = sin((j * tau) / 12);
        bar(iron, p(r * c, a, r * d), p(s * c, b, s * d), 0.14);
      }
    }
    drum(p, iron, 0.89, 4.93, 0.44, 0.74);
    drum(p, lamp, 0.5, 5.37, 0.4);
    drum(p, brass, 0.58, 5.77, 0.27, 0.12);
    for (let i = 0; i < 12; i++) {
      const t = (tau * i) / 12;
      bar(lamp, p(3.21 * cos(t), 1.2, 3.21 * sin(t)), p(3.21 * cos(t), 1.36, 3.21 * sin(t)), 0.15);
    }
  }
  function arks() {
    smelter(0, 0, 0.68);
    for (let i = 0; i < 4; i++) {
      const t = (i * pi) / 2;
      road([0, 0], polar(15.88, t), 1.18);
      road([0, 0], polar(9.4, t + pi / 4));
      conservatory(...polar(9.4, t + pi / 4));
      gantry(...polar(15, t), t + pi / 2, 2.46, 2.74, i === 2);
      for (const j of [-1, 1]) {
        cabin(...polar(12.92, t + j * 0.25), t + pi / 2, 2.51, 2.73, 1.86);
        stacks(...polar(6.7, t + j * 0.33), 3, 0.86);
        lantern(frame(...polar(4.36, t), t), 0, j * 0.83);
      }
    }
    outskirts(15.85, 8, 0);
  }
  function camp() {
    const p = frame(0, 0);
    wash(p, 0, 0, 7, 7, 0.16, 0.68, fire);
    drum(p, iron, 3.12, -0.1, 0.94, 2.87, 14);
    drum(p, lamp, 2.71, 0.84, 0.83, 2.7, 14);
    drum(p, rust, 3.34, 1.67, 0.61, 2.92, 14);
    drum(p, canvas, 2.92, 2.28, 1.99, 0.49, 14);
    drum(p, iron, 0.38, 4.27, 1.89, 0.12, 8);
    drum(p, lamp, 0.19, 6.16, 0.41, 0.13, 8);
    for (let i = 0; i < 14; i++) {
      const t = (i * tau) / 14;
      bar(timber, p(3.09 * cos(t), 0.27, 3.09 * sin(t)), p(0.4 * cos(t), 4.34, 0.4 * sin(t)), 0.13);
    }
    for (const z of [-11.4, -8.59, -5.64, -2.61, 2.61, 5.64, 8.59, 11.4]) {
      const width = Math.floor(Math.sqrt(15.5 ** 2 - z ** 2) / 2.21);
      for (let i = 1; i <= width; i++)
        for (const j of [-1, 1]) {
          const x = 2.21 * i * j;
          if (Math.hypot(x, z) < 4.5) continue;
          cabin(
            x,
            z + 0.22 * random(),
            (z < 0 ? 0 : pi) + 0.17 * random(),
            1.77,
            1.92,
            0.52,
            random() < 0.86 ? 'tent' : 'house'
          );
        }
    }
    for (const j of [-1, 1]) {
      road([0, 0], [0, j * 15.65], 1.53);
      road([0, 0], [j * 15.65, 0], 1.28);
      gantry(0, j * 14.64, 0, 4.37, 3.82, true);
      gantry(j * 14.87, 0, pi / 2, 2.43, 2.35);
      for (let i = 4; i < 14; i += 3) {
        lantern(p, j * 0.93, i * j);
        lantern(p, i * j, j * 0.79);
      }
    }
    outskirts(15.8, 8, 0);
  }
  function shipyard() {
    const p = frame(0, 0);
    road([-14.7, 0], [14.7, 0], 1.4);
    road([1.23, -14.5], [1.23, 14.5], 1.2);
    for (const i of [-1, 1]) {
      // The service pier runs east.
      const z = 4.66 * i;
      for (let j = 0; j < 15; j++)
        box(p, timber, 7.4 + j * 0.65, 0.22, z, 0.61, 0.29, 4.36, j % 3 === 0 ? ice : beam);
      for (let j = 0; j < 4; j++)
        for (const k of [-1, 1]) box(p, iron, 7.9 + 2.67 * j, -1.89, z + 2.06 * k, 0.26, 2.89, 0.27);
      for (let j = 0; j < 3; j++) cabin(-3.18 - j * 3.43, 4.5 * i, i > 0 ? pi : 0, 3.05, 4.76, 2.34);
      cabin(-4.89, 10.36 * i, i > 0 ? pi : 0, 6.66, 3.66, 1.96);
      stacks(-10.16, 8.38 * i, 5.91, 0.91);
      const crane = frame(8.81, z, 0.36 * i);
      wash(crane, 0.4, 0.5, 4, 4);
      drum(crane, iron, 1.67, 0.5, 0.75, 1.48);
      for (const k of [-1, 1]) {
        bar(rust, crane(k * 1.1, 1.17, 0), crane(k * 0.57, 6, 0), 0.33);
        bar(iron, crane(k * 1.1, 1.17, 0), crane(-k * 0.57, 5, 0), 0.18);
      }
      box(crane, slate, 0, 5.84, 0, 2.31, 1.29, 1.67, snow, true);
      box(crane, hot, 0.6, 6.3, 0, 0.81, 0.41, 1.74);
      bar(copper, crane(-3, 6.23, 0), crane(6.58, 8.25, 0), 0.51, 0.44);
      bar(iron, crane(-3, 6.23, 0), crane(0, 9.3, 0), 0.13);
      bar(iron, crane(0, 9.3, 0), crane(6.58, 8.25, 0), 0.11);
      bar(iron, crane(0, 9.3, 0), crane(0, 6.24, 0), 0.18);
      box(crane, iron, -2.53, 5.13, 0, 1.28, 1.32, 1.21, soot, true);
      bar(soot, crane(6.45, 8.23, 0), crane(6.45, 3.2, 0), 0.09);
      box(crane, brass, 6.45, 2.85, 0, 0.35, 0.41, 0.41, iron, true);
      for (let j = 0; j < 4; j++)
        box(p, rust, 3.75 + (j % 2) * 1.92, 0.13, z + Math.floor(j / 2) * 1.76, 1.84, 1.32, 1.57, ice);
      lantern(p, 5.37, 1.02 * i);
      gantry(1.23, 13.3 * i, 0, 2.34, 2.56);
    }
    gantry(-13.09, 0, pi / 2, 3.44, 3.16, true);
  }
  // Cabin footprints, lamps and pedestrian positions follow the authored Blender layout.
  // Placeholders for library buildings are constructed entirely from the primitives above.
  function populate(sites) {
    const london = site.id === 'new-london';
    if (london) {
      if (!inhabited) smelter(0, 0, 0.79);
      for (const r of [3.39, 6.1, 8.86, 11.81, 14.97, 18.24]) ringRoad(r, 0.44, timber, 0.043);
      for (let j = 0; j < 8; j++) {
        const a = (tau * j) / 8;
        road(polar(1.8, a), polar(21, a), 0.5);
      }
    }
    for (const [kind, x, z, a, size] of sites) {
      const p = frame(x, z, a),
        w = size * 0.86;
      if (['minero', 'obrero', 'ciudadana'].includes(kind)) {
        const c = kind === 'minero' ? rust : kind === 'obrero' ? slate : timber;
        box(p, iron, -0.033, 0, 0, 0.05, 0.15, 0.06);
        box(p, iron, 0.033, 0, 0, 0.05, 0.15, 0.06);
        drum(p, c, 0.082, 0.14, 0.16, 0.069, 6);
        drum(p, soot, 0.054, 0.3, 0.087, 0.048, 6);
        box(p, brass, 0, 0.31, 0.05, 0.06, 0.02, 0.02);
      } else if (kind === 'generador') smelter(x, z, 0.62);
      else if (kind === 'torre' || kind === 'baliza') {
        gantry(x, z, a, w, 3.8, true);
        drum(p, copper, 0.38, 3.4, 0.51);
        drum(p, hot, 0.3, 3.94, 0.37);
      } else if (['madera', 'carbon'].includes(kind)) {
        for (let j = 0; j < 4; j++)
          box(p, kind === 'carbon' ? soot : timber, 0.06 * j, 0.19 * j, 0, w, 0.19, w * 0.66, snow);
      } else if (kind === 'deposito' || kind === 'invernadero') {
        drum(p, iron, w * 0.52, -0.2, 0.53);
        drum(p, kind === 'deposito' ? copper : glass, w * 0.49, 0.33, w * 0.52, w * 0.44, 12);
        drum(p, snow, w * 0.45, 0.33 + w * 0.52, w * 0.18, 0.12, 12);
        for (let j = 0; j < 10; j++)
          bar(
            beam,
            p(Math.cos((tau * j) / 10) * w * 0.48, 0.18, Math.sin((tau * j) / 10) * w * 0.48),
            p(0, 0.35 + w * 0.7, 0),
            0.062
          );
        drum(p, brass, 0.2, 0.33 + w * 0.7, 0.19);
      } else {
        const tent = kind === 'tienda',
          ruin = kind.startsWith('ruina');
        const h = tent
          ? 0.23
          : ruin
            ? 0.35 + random() * 0.66
            : kind === 'casa2'
              ? 1.56
              : kind === 'barracon'
                ? 0.96
                : 1.13;
        cabin(x, z, a, w * 0.93, w * 0.78, h, tent ? 'tent' : ruin ? 'ruin' : 'house');
        if (!tent && !ruin) {
          box(p, soot, w * 0.31, h * 0.56, -w * 0.22, 0.19, h * 0.62 + 0.69, 0.21, slate);
          box(p, rust, w * 0.31, h * 1.18 + 0.64, -w * 0.22, 0.23, 0.09, 0.26, soot);
          if (['fabrica', 'taller', 'mina', 'fundicion'].includes(kind)) {
            stacks(x + w * 0.33, z - w * 0.17, 2.7 + random() * 1.7, 0.34);
            for (const sign of [-1, 1])
              box(p, iron, sign * w * 0.45, -0.04, 0, 0.12, h + 0.25, w * 0.87, beam);
          }
        }
      }
    }
  }
  const builders = new Map([
    ['new-london', () => districts(false)],
    ['winterhome', () => districts(true)],
    ['old-dreadnought', icebreaker],
    ['outpost-11', outpost],
    ['the-arks', arks],
    ['the-refugees', camp],
    ['site-113', shipyard],
  ]);
  for (const place of places) {
    const layout = plans?.[place.id]?.[2];
    const build = layout ? () => populate(layout) : builders.get(place.id);
    if (!build) continue;
    site = place;
    terrain = (x, z) => heightAt(site.x + x, site.y + z);
    light = batch();
    stone = batch();
    shade = batch();
    seed = 472;
    for (const ch of place.id) seed = Math.imul(seed, 31) + ch.charCodeAt(0);
    build();
    finish(stone, walls, place.id);
    finish(shade, tint, place.id + '-shade');
    finish(light, lamps, place.id + '-lights');
  }
  return group;
}
