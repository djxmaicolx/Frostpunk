// While the camera moves, reuse the full-resolution buffers and replace only
// the triangle list. Keep the exact perimeter, UVs and stitched shading normals.
const side = 512,
  last = side - 1;

function movingGround(position, scale) {
  const values = position.array;
  const tolerance = 0.02 / scale;
  const marks = new Uint8Array(side * side);
  // Check all the heights inside each candidate patch against the same
  // two planes as the fine grid. Steep slopes and sharp ridges stay detailed.
  function flat(i, size) {
    const a = values[3 * i + 1],
      b = values[3 * (i + size) + 1];
    const c = values[3 * (i + size * side) + 1],
      d = values[3 * (i + size * side + size) + 1];
    const right = (b - a) / size,
      down = (c - a) / size,
      bend = (d - b - c + a) / size;
    for (let y = 0; y <= size; y++) {
      const row = 3 * (i + y * side) + 1;
      for (let x = 0; x <= size; x++) {
        const height = a + right * x + down * y + bend * Math.min(x, y);
        if (Math.abs(height - values[row + 3 * x]) > tolerance) return false;
      }
    }
    return true;
  }
  function tile(x, y, size) {
    if (x >= last || y >= last) return;
    const i = y * side + x;
    if (size > 1 && (!x || !y || x + size >= last || y + size >= last || !flat(i, size))) {
      const half = size / 2;
      tile(x, y, half);
      tile(x + half, y, half);
      tile(x, y + half, half);
      tile(x + half, y + half, half);
      return;
    }
    // A nonzero mark means a retained vertex. The low bits give the
    // side length of any leaf starting here.
    marks[i] = size;
    marks[i + size] |= 16;
    marks[i + size * side] |= 16;
    marks[i + size * (side + 1)] |= 16;
  }
  for (let y = 0; y < side; y += 8) for (let x = 0; x < side; x += 8) tile(x, y, 8);

  let vertices = 0;
  for (let i = 0; i < marks.length; i++) {
    if (!marks[i]) continue;
    vertices++;
    const size = marks[i] & 15;
    if (size <= 1) continue;
    const h = size / 2;
    if (marks[i + h] || marks[i + h * side] || marks[i + size + h * side] || marks[i + size * side + h]) {
      marks[i] |= 32;
      vertices++;
    }
  }

  // A triangulated disk with V vertices and B boundary edges has 2V-B-2 faces.
  const indices = new Uint32Array(3 * (2 * vertices - 4 * last - 2));
  let used = 0;
  function face(a, b, c) {
    indices[used++] = a;
    indices[used++] = b;
    indices[used++] = c;
  }
  function edge(start, step, size, center) {
    let previous = start;
    for (let k = 1; k <= size; k++) {
      const n = start + step * k;
      if (!marks[n]) continue;
      face(previous, n, center);
      previous = n;
    }
  }
  for (let i = 0; i < marks.length; i++) {
    const size = marks[i] & 15;
    if (!size) continue;
    const b = i + size,
      c = i + size * side,
      d = c + size;
    if (marks[i] & 32) {
      // Join all subdivisions on the four sides, without T-junctions.
      const center = (i + d) / 2;
      edge(i, side, size, center);
      edge(c, 1, size, center);
      edge(d, -side, size, center);
      edge(b, -1, size, center);
    } else {
      face(i, c, d);
      face(i, d, b);
    }
  }
  return used === indices.length ? indices : null;
}

export function prepareMotion(THREE, parsed) {
  const terrain = parsed.terrain;
  const full = terrain?.geometry;
  let preview,
    moving = false,
    triangles = parsed.triangles;
  if (full?.attributes.position.count === side * side && full.index.count === 6 * last * last) {
    const indices = movingGround(full.attributes.position, parsed.scale);
    if (indices && indices.length < full.index.count) {
      preview = new THREE.BufferGeometry();
      for (const [name, attribute] of Object.entries(full.attributes))
        preview.setAttribute(name, attribute);
      preview.setIndex(new THREE.BufferAttribute(indices, 1));
      if (!full.boundingSphere) full.computeBoundingSphere();
      preview.boundingSphere = full.boundingSphere;
      triangles -= (full.index.count - indices.length) / 3;
    }
  }
  function set(active) {
    if (!preview || moving === active) return;
    moving = active;
    terrain.geometry = active ? preview : full;
  }
  function dispose() {
    set(false);
    preview?.dispose();
    preview = null;
  }
  return { set, dispose, triangles };
}
