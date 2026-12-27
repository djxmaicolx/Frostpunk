// The only ship format supported here is the static, self-contained export of our Blender assembly.
// Read the numeric streams directly. No external files or extensions are resolved.
export function readShip(T, buffer) {
  const dv = new DataView(buffer);
  const bytes = dv.getUint32(12, true),
    start = 28 + bytes;
  if (
    buffer.byteLength > 32 * 1024 * 1024 ||
    dv.getUint32(0, true) !== 0x46546c67 ||
    dv.getUint32(4, true) !== 2 ||
    dv.getUint32(8, true) !== buffer.byteLength ||
    bytes > 256000 ||
    start > buffer.byteLength ||
    dv.getUint32(16, true) !== 0x4e4f534a ||
    dv.getUint32(start - 4, true) !== 0x004e4942
  )
    throw Error('Invalid ship');
  const doc = JSON.parse(new TextDecoder().decode(new Uint8Array(buffer, 20, bytes)));
  const primitives = doc.meshes[0].primitives;
  if (
    doc.nodes.length !== 1 ||
    doc.meshes.length !== 1 ||
    !primitives.length ||
    primitives.length > 24 ||
    doc.images
  )
    throw Error('Unsupported ship');
  const group = new T.Group();
  let total = 0;
  function view(n, vec) {
    const a = doc.accessors[n],
      b = doc.bufferViews[a.bufferView];
    const type = a.componentType;
    if (vec ? type !== 5126 || a.type !== 'VEC3' : ![5123, 5125].includes(type) || a.type !== 'SCALAR')
      throw Error('Invalid type');
    const C = vec ? Float32Array : type === 5123 ? Uint16Array : Uint32Array;
    const length = a.count * (vec ? 3 : 1);
    if (
      !Number.isSafeInteger(a.count) ||
      a.count <= 0 ||
      !Number.isSafeInteger(b.byteOffset) ||
      b.byteOffset < 0 ||
      length * C.BYTES_PER_ELEMENT !== b.byteLength ||
      (total += b.byteLength) > 33554432
    )
      throw Error('Invalid buffer');
    return new T.BufferAttribute(new C(buffer, start + b.byteOffset, length), vec ? 3 : 1);
  }
  for (const p of primitives) {
    const geo = new T.BufferGeometry();
    geo.setAttribute('position', view(p.attributes.POSITION, true));
    geo.setAttribute('normal', view(p.attributes.NORMAL, true));
    geo.setIndex(view(p.indices, false));
    geo.computeBoundingBox();
    if (!Number.isFinite(geo.boundingBox.max.x) || geo.boundingBox.getSize(new T.Vector3()).length() > 36)
      throw Error('Invalid dimensions');
    const data = doc.materials[p.material],
      m = data.pbrMetallicRoughness;
    const mat = new T.MeshStandardMaterial({
      color: new T.Color().fromArray(m.baseColorFactor),
      emissive: new T.Color().fromArray(data.emissiveFactor),
      roughness: m.roughnessFactor,
      metalness: m.metallicFactor,
    });
    const mesh = new T.Mesh(geo, mat);
    mesh.castShadow = mesh.receiveShadow = true;
    group.add(mesh);
  }
  const size = new T.Box3().setFromObject(group).getSize(new T.Vector3());
  if (!(Math.abs(size.x - 27) < 0.2 && size.y > 4 && size.y < 7 && size.z < 8)) throw Error('Wrong model');
  return group;
}

const stone = [
  [0.058, 0.078, 0.097],
  [0.102, 0.129, 0.151],
  [0.205, 0.252, 0.29],
  [0.156, 0.342, 0.431],
  [0.339, 0.527, 0.626],
  [0.521, 0.655, 0.724],
  [0.704, 0.798, 0.845],
];
const wood = [
  [0.13, 0.099, 0.075],
  [0.17, 0.129, 0.099],
  [0.22, 0.167, 0.128],
  [0.066, 0.042, 0.032],
  [1, 0.42, 0.055],
  [0.48, 0.68, 0.8],
  [0.112, 0.135, 0.15],
  [0.19, 0.7, 1],
];
// Each batch has two 32-bit counts, signed 16-bit XYZ, 16-bit triangle indices and one palette index per face.
export function batch(T, bytes, offset = 0, base = null) {
  const d = new DataView(bytes, offset);
  const vertices = d.getUint32(0, true),
    faces = d.getUint32(4, true);
  const scale = base ? 48 : 512,
    palette = base ? stone : wood;
  const xyz = new Float32Array(vertices * 3);
  const idx = 8 + xyz.length * 2;
  for (let i = 0; i < xyz.length; i++) xyz[i] = d.getInt16(8 + i * 2, true) / scale;
  const indices = new Uint16Array(faces * 3);
  for (let i = 0; i < indices.length; i++) indices[i] = d.getUint16(idx + i * 2, true);
  if (base) {
    // Re-seat each separate ice or rock formation on the display elevation.
    const last = new Uint16Array(vertices);
    for (let i = 0; i < indices.length; i += 3) {
      const a = indices[i],
        b = indices[i + 1],
        c = indices[i + 2],
        lo = Math.min(a, b, c);
      last[lo] = Math.max(last[lo], a, b, c);
    }
    for (let first = 0; first < vertices; ) {
      let end = first,
        top = -Infinity;
      for (let j = first; j <= end; j++) {
        end = Math.max(end, last[j]);
        top = Math.max(top, xyz[j * 3 + 1]);
      }
      const count = end - first + 1;
      const bottom = count % 3 === 1 && count > 20 ? (count - 1) / 3 : Math.floor((count - 1) / 2);
      let bottomMax = -Infinity;
      for (let j = first; j < first + bottom; j++) bottomMax = Math.max(bottomMax, xyz[j * 3 + 1]);
      const cx = xyz[end * 3] + base.x,
        cz = xyz[end * 3 + 2] + base.z;
      const y = base.height(cx, cz);
      const delta = y - (bottomMax + Math.max(0.16, (top - bottomMax) * 0.33)) - 0.06;
      for (let j = first; j <= end; j++) {
        const i = j * 3;
        const surface = base.height(xyz[i] + base.x, xyz[i + 2] + base.z);
        xyz[i + 1] = j < first + bottom ? Math.min(surface - 0.22, xyz[i + 1] + delta) : xyz[i + 1] + delta;
      }
      first = end + 1;
    }
  }
  const geo = new T.BufferGeometry();
  const positions = new Float32Array(faces * 9),
    colors = new Uint8Array(faces * 9);
  for (let j = 0; j < indices.length; j++) {
    const source = indices[j] * 3;
    const rgb = palette[d.getUint8(idx + faces * 6 + Math.floor(j / 3))];
    for (let k = 0; k < 3; k++) {
      positions[j * 3 + k] = xyz[source + k];
      colors[j * 3 + k] = Math.round(rgb[k] * 255);
    }
  }
  geo.setAttribute('position', new T.BufferAttribute(positions, 3));
  geo.setAttribute('color', new T.BufferAttribute(colors, 3, true));
  geo.computeVertexNormals();
  const material = new T.MeshLambertMaterial({ vertexColors: true, side: T.DoubleSide });
  const obj = new T.Mesh(geo, material);
  obj.castShadow = !base;
  obj.receiveShadow = true;
  if (base) obj.position.set(base.x, 0, base.z);
  return obj;
}
export function dispose(group) {
  const mats = new Set();
  group.traverse((o) => {
    if (o.geometry) o.geometry.dispose();
    if (o.material) mats.add(o.material);
  });
  mats.forEach((m) => m.dispose());
}
