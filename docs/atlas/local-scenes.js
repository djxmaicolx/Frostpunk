// A narrow reader for the six static, self-contained scenario exports.
// Files and their embedded images stay in memory. No URL or resource loader.
const profiles = [
  ['new-london', 0.19, 'Un Nuevo Hogar', 'A New Home'],
  ['winterhome', 0.136, 'La Caída de Invernia', 'The Fall of Winterhome'],
  ['the-arks', 0.109, 'Las Arcas', 'The Arks'],
  ['the-refugees', 0.17, 'Los Refugiados', 'The Refugees'],
  ['outpost-11', 0.081, 'Al Límite', 'On the Edge'],
  ['site-113', 0.075, 'El Último Otoño', 'The Last Autumn'],
];
const key = (s) =>
  s
    .normalize('NFD')
    .toLowerCase()
    .replace(/[\u0300-\u036f\s_.-]/g, '');

export function detectScene(file) {
  const name = typeof file === 'string' ? file : file?.name;
  if (typeof name !== 'string' || !/\.glb$/i.test(name)) return null;
  const stem = key(name.slice(0, -4));
  return profiles.find(([id, , es, en]) => [id, es, en].some((s) => key(s) === stem))?.[0] ?? null;
}

function check(condition) {
  if (!condition) throw new Error('Unsupported or damaged local scene.');
}
function item(list, i) {
  check(Number.isInteger(i) && i >= 0 && i < list.length);
  return list[i];
}
function list(value, limit) {
  check(Array.isArray(value) && value.length > 0 && value.length <= limit);
  return value;
}

function unpack(data, id) {
  const header = new DataView(data);
  const u32 = (i) => header.getUint32(i, true);
  check(u32(0) === 0x46546c67 && u32(4) === 2 && u32(8) === data.byteLength);
  const length = u32(12),
    start = 28 + length;
  check(length <= 1048576 && length % 4 === 0 && start <= data.byteLength && u32(16) === 0x4e4f534a);
  check(u32(start - 4) === 0x004e4942 && start + u32(start - 8) === data.byteLength);
  const text = new TextDecoder('utf-8', { fatal: true }).decode(new Uint8Array(data, 20, length));
  const gltf = JSON.parse(text, (k, v) => {
    check(k !== 'uri' && k !== 'extensions' && k !== '__proto__');
    return v;
  });
  check(gltf.asset.version === '2.0' && gltf.scene === 0);
  check(list(gltf.buffers, 1)[0].byteLength === data.byteLength - start);
  const roots = list(list(gltf.scenes, 1)[0].nodes, 8);
  const root = item(list(gltf.nodes, 1600), roots[0]);
  check(typeof root.name === 'string' && detectScene(root.name + '.glb') === id);
  check(root.scale?.[0] === 1 && root.scale[1] === 1 && root.scale[2] === -1);
  const children = list(root.children, 1500);
  check(new Set(children).size === children.length);
  list(gltf.meshes, 100);
  list(gltf.accessors, 400);
  list(gltf.materials, 64);
  list(gltf.textures, 64);
  list(gltf.images, 64);
  let end = 0;
  const views = list(gltf.bufferViews, 450).map((v) => {
    check(v.buffer === 0 && v.byteStride === undefined);
    check(Number.isInteger(v.byteOffset) && v.byteOffset >= end && v.byteOffset % 4 === 0);
    check(Number.isInteger(v.byteLength) && v.byteLength > 0);
    end = v.byteOffset + v.byteLength;
    check(start + end <= data.byteLength);
    return new Uint8Array(data, start + v.byteOffset, v.byteLength);
  });
  return { gltf, views, children };
}

// Check dimensions before involving the browser's raster decoders.
function imageSize(bytes, mime) {
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  if (mime === 'image/png') {
    check(view.getUint32(0) === 0x89504e47 && view.getUint32(4) === 0x0d0a1a0a);
    check(view.getUint32(8) === 13 && view.getUint32(12) === 0x49484452);
    return [view.getUint32(16), view.getUint32(20)];
  }
  check(mime === 'image/jpeg' && view.getUint16(0) === 0xffd8);
  for (let i = 2; i + 9 <= bytes.length; ) {
    check(bytes[i] === 255);
    const marker = bytes[i + 1],
      size = view.getUint16(i + 2);
    check(size >= 2 && i + 2 + size <= bytes.length);
    if (marker === 0xc0 || marker === 0xc2) return [view.getUint16(i + 7), view.getUint16(i + 5)];
    check(marker !== 0xda && marker !== 0xd9);
    i += 2 + size;
  }
  throw new Error('Invalid local scene texture.');
}

async function decodeMaps(THREE, gltf, views, maps) {
  let pixels = 0;
  const images = gltf.images.map(({ bufferView, mimeType }) => {
    const bytes = item(views, bufferView);
    const [w, h] = imageSize(bytes, mimeType);
    pixels += w * h;
    check(w > 0 && h > 0 && w <= 1024 && h <= 1024 && pixels <= 24 * 1024 * 1024);
    return { bytes, mimeType, w, h };
  });
  for (let i = 0; i < images.length; i += 4) {
    const jobs = images.slice(i, i + 4).map(async ({ bytes, mimeType, w, h }, j) => {
      const bitmap = await createImageBitmap(new Blob([bytes], { type: mimeType }), {
        imageOrientation: 'none',
        premultiplyAlpha: 'none',
        colorSpaceConversion: 'none',
      });
      const texture = new THREE.Texture(bitmap);
      maps[i + j] = texture;
      check(bitmap.width === w && bitmap.height === h);
      texture.flipY = false;
      texture.colorSpace = THREE.SRGBColorSpace;
      texture.wrapS = texture.wrapT = THREE.RepeatWrapping;
      texture.anisotropy = 2;
      texture.needsUpdate = true;
    });
    // Finish this whole batch on error so every decoded bitmap can be closed.
    const results = await Promise.allSettled(jobs);
    check(results.every((r) => r.status === 'fulfilled'));
  }
}

function readMaterial(THREE, gltf, maps, material) {
  const pbr = material.pbrMetallicRoughness;
  const options = { side: THREE.DoubleSide };
  if (pbr.baseColorTexture) {
    const texture = item(gltf.textures, pbr.baseColorTexture.index);
    options.map = item(maps, texture.source);
  } else {
    const rgba = list(pbr.baseColorFactor, 4);
    check(rgba.length === 4 && rgba.every((v) => Number.isFinite(v) && v >= 0 && v <= 1));
    options.color = new THREE.Color(...rgba.slice(0, 3));
  }
  if (material.alphaMode === 'MASK') {
    const cutoff = material.alphaCutoff ?? 0.5;
    check(Number.isFinite(cutoff) && cutoff >= 0 && cutoff <= 1);
    options.alphaTest = cutoff;
  }
  return new THREE.MeshLambertMaterial(options);
}

function readArray({ gltf, views }, i, type) {
  const a = item(gltf.accessors, i);
  const source = item(views, a.bufferView);
  check(a.type === type && !a.sparse && !a.byteOffset && !a.normalized);
  check(Number.isInteger(a.count) && a.count > 0);
  const index = type === 'SCALAR';
  const size = index ? 1 : type === 'VEC3' ? 3 : 2;
  check(index ? a.componentType === 5123 || a.componentType === 5125 : a.componentType === 5126);
  const ArrayType = index ? (a.componentType === 5123 ? Uint16Array : Uint32Array) : Float32Array;
  check(source.byteLength === a.count * size * ArrayType.BYTES_PER_ELEMENT);
  return new ArrayType(source.buffer, source.byteOffset, a.count * size);
}

function readMesh(THREE, source, mesh, budget) {
  const parts = list(mesh.primitives, 64);
  const { POSITION, TEXCOORD_0 } = parts[0].attributes;
  const positions = readArray(source, POSITION, 'VEC3');
  const count = positions.length / 3;
  budget.vertices += count;
  check(budget.vertices <= 1000000);
  for (let k = 0; k < positions.length; k++) check(Math.abs(positions[k]) < 4096);
  const geometry = new THREE.BufferGeometry();
  geometry.setAttribute('position', new THREE.BufferAttribute(positions, 3));
  if (TEXCOORD_0 !== undefined) {
    const uv = readArray(source, TEXCOORD_0, 'VEC2');
    check(uv.length === 2 * count);
    for (let k = 0; k < uv.length; k++) check(Math.abs(uv[k]) < 4096);
    geometry.setAttribute('uv', new THREE.BufferAttribute(uv, 2));
  }
  let total = 0;
  const arrays = parts.map((p, i) => {
    check((p.mode ?? 4) === 4 && !p.targets);
    check(p.attributes.POSITION === POSITION && p.attributes.TEXCOORD_0 === TEXCOORD_0);
    item(source.gltf.materials, p.material);
    const indices = readArray(source, p.indices, 'SCALAR');
    budget.indices += indices.length;
    check(indices.length % 3 === 0 && budget.indices <= 4800000);
    for (let k = 0; k < indices.length; k++) check(indices[k] < count);
    if (parts.length > 1) geometry.addGroup(total, indices.length, i);
    total += indices.length;
    return indices;
  });
  let index = arrays[0];
  if (parts.length > 1) {
    index = count > 65535 ? new Uint32Array(total) : new Uint16Array(total);
    arrays.forEach((a, i) => index.set(a, geometry.groups[i].start));
  }
  geometry.setIndex(new THREE.BufferAttribute(index, 1));
  geometry.computeVertexNormals();
  geometry.userData.water = mesh.name === 'Mar';
  geometry.userData.iceCap =
    /^(reconquest_snowcap_|B_far|PM3D_|ENV_Snow_|ENV_Refugees_SnowCap_|Snow_Cap_|ENV_Refugees_MainSnow|SnowWall_|[ABC]_LP_FAR_|small_snowcap_)/.test(
      mesh.name
    );
  return { geometry, parts, instances: [[], []] };
}

// The local ground is a regular grid, offset from the settlement origin.
// Interpolate on the same diagonal as its triangles, including at the four edges.
function surface(geometry, x, z, y, scale) {
  const positions = geometry.attributes.position;
  const side = 512,
    last = side - 1;
  check(positions.count === side * side && geometry.index.count === last * last * 6);
  const xs = new Float64Array(side),
    zs = new Float64Array(side);
  for (let i = 0; i <= last; i++) {
    xs[i] = x + scale * positions.getX(i);
    zs[i] = z - scale * positions.getZ(i * side);
    if (i) check(xs[i] > xs[i - 1] && zs[i] < zs[i - 1]);
  }
  const bounds = { minX: xs[0], maxX: xs[last], minZ: zs[last], maxZ: zs[0] };
  const width = xs[last] - xs[0],
    depth = zs[0] - zs[last];
  check(width > 30 && width < 80 && Math.abs(width - depth) < 0.01);
  function heightEdge(px, pz) {
    px = Math.max(xs[0], Math.min(xs[last], px));
    pz = Math.max(zs[last], Math.min(zs[0], pz));
    let i = Math.min(last - 1, Math.floor((last * (px - xs[0])) / width));
    let j = Math.min(last - 1, Math.floor((last * (zs[0] - pz)) / depth));
    // Float32 grid coordinates differ very slightly from perfectly uniform spacing.
    while (px < xs[i]) i--;
    while (px > xs[i + 1]) i++;
    while (pz > zs[j]) j--;
    while (pz < zs[j + 1]) j++;
    const u = (px - xs[i]) / (xs[i + 1] - xs[i]),
      v = (pz - zs[j]) / (zs[j + 1] - zs[j]);
    const n = j * side + i;
    const h =
      positions.getY(n) * (1 - Math.max(u, v)) +
      positions.getY(n + (u > v ? 1 : side)) * Math.abs(u - v) +
      positions.getY(n + side + 1) * Math.min(u, v);
    return y + scale * h;
  }
  return { bounds, width, depth, heightEdge };
}

export async function readScene(THREE, file, place, ground) {
  const id = detectScene(file);
  check(id && place.id === id && [place.x, place.y, ground].every(Number.isFinite));
  check(file.size >= 28 && file.size <= 40 * 1024 * 1024);
  const data = await file.arrayBuffer();
  check(data.byteLength === file.size);
  const source = unpack(data, id);
  const { gltf, children } = source;
  const scale = profiles.find(([name]) => name === id)[1];
  const group = new THREE.Group();
  group.position.set(place.x, ground, place.y);
  group.scale.set(scale, scale, -scale);
  const maps = [],
    materials = [],
    meshes = [];
  function dispose() {
    group.removeFromParent();
    group.children.forEach((object) => object.dispose?.());
    group.clear();
    meshes.forEach(({ geometry }) => geometry.dispose());
    materials.forEach((m) => m.dispose());
    maps.forEach((map) => {
      map.dispose();
      map.image.close();
    });
    meshes.length = materials.length = maps.length = 0;
  }

  try {
    const budget = { vertices: 0, indices: 0 };
    for (const mesh of gltf.meshes) meshes.push(readMesh(THREE, source, mesh, budget));
    let triangles = 0,
      draws = 0;
    for (const i of children) {
      const node = item(gltf.nodes, i);
      const m = list(node.matrix, 16);
      check(m.length === 16 && m.every((v) => Number.isFinite(v) && Math.abs(v) < 2048));
      check(m[3] === 0 && m[7] === 0 && m[11] === 0 && m[15] === 1 && !node.children);
      const matrix = new THREE.Matrix4().fromArray(m);
      const det = matrix.determinant();
      check(Math.abs(det) > 1e-8);
      const mesh = item(meshes, node.mesh);
      mesh.instances[det < 0 ? 1 : 0].push(matrix);
      triangles += mesh.geometry.index.count / 3;
      check(triangles <= 3000000);
    }
    const [base, flipped] = meshes[0].instances;
    check(base.length === 1 && !flipped.length && base[0].equals(new THREE.Matrix4()));
    const terrainInfo = surface(meshes[0].geometry, place.x, place.y, ground, scale);
    await decodeMaps(THREE, gltf, source.views, maps);
    for (const m of gltf.materials) materials.push(readMaterial(THREE, gltf, maps, m));

    // Keep affine transforms intact. Three requires positive instance determinants,
    // so factor a common reflection out of each mirrored batch.
    const mirror = new THREE.Matrix4().makeScale(-1, 1, 1);
    for (const { geometry, parts, instances } of meshes) {
      const slots = parts.map((p) => materials[p.material]);
      const material = slots.length === 1 ? slots[0] : slots;
      instances.forEach((batch, mirrored) => {
        if (!batch.length) return;
        let object;
        if (batch.length === 1) {
          object = new THREE.Mesh(geometry, material);
          object.matrixAutoUpdate = false;
          object.matrix.copy(batch[0]);
        } else {
          object = new THREE.InstancedMesh(geometry, material, batch.length);
          if (mirrored) object.scale.x = -1;
          batch.forEach((m, i) => object.setMatrixAt(i, mirrored ? m.premultiply(mirror) : m));
          object.instanceMatrix.needsUpdate = true;
          object.computeBoundingSphere();
        }
        group.add(object);
        draws += slots.length;
      });
    }
    group.updateMatrixWorld(true);
    return {
      id,
      group,
      terrain: group.children[0],
      scale,
      nodes: children.length,
      triangles,
      draws,
      ...terrainInfo,
      dispose,
    };
  } catch (error) {
    dispose();
    throw error;
  }
}
