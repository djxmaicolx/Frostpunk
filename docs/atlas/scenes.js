// Each entry lists the GLB and download sizes, in bytes.
export const scenes = {
  'old-dreadnought': [14919848, 14919848],
  'new-london': [21551436, 9648787],
  winterhome: [31088760, 16307235],
  'outpost-11': [23755788, 12103146],
  'the-arks': [20663024, 9223292],
  'the-refugees': [24502040, 11661744],
  'site-113': [23527708, 11837888],
};

// Load one model at a time. The ship uses typed arrays backed by the GLB.
// A host can either serve the gzip file itself or apply Content-Encoding: gzip.
export async function fetchScene(id, signal, onProgress) {
  if (!Object.hasOwn(scenes, id)) throw Error('Unknown scene');
  const [size, packed] = scenes[id];
  const path = id === 'old-dreadnought' ? 'dreadnought.glb?v=d72d1b14' : 'scenes/' + id + '.glb.gz';
  const response = await fetch('./data/' + path, { signal });
  if (!response.ok || !response.body) throw Error('Scene unavailable');
  const stream = response.body;
  const reader = stream.getReader();
  let first = await reader.read();
  if (first.done) throw Error('Empty download');
  const ready = first.value[0] === 0x67;
  let total = 0,
    last = -1;
  const received = new ReadableStream({
    async pull(controller) {
      const { value, done } = first || (await reader.read());
      first = null;
      if (done) {
        controller.close();
        return;
      }

      total += value.byteLength;
      if (total > size) {
        controller.error(new Error('Invalid size'));
        await reader.cancel();
        return;
      }
      const progress = Math.min(100, Math.floor((total * 100) / (ready ? size : packed)));
      if (last !== progress) {
        last = progress;
        onProgress(progress);
      }
      controller.enqueue(value);
    },
    cancel() {
      return reader.cancel();
    },
  });
  const decoded = ready ? received : received.pipeThrough(new DecompressionStream('gzip'));
  const chunks = decoded.getReader();
  const output = new Uint8Array(size);
  let offset = 0;
  try {
    while (true) {
      const { done, value } = await chunks.read();
      if (done) break;
      if (offset + value.length > size) throw Error('Oversized scene');
      output.set(value, offset);
      offset += value.length;
    }
  } finally {
    await chunks.cancel().catch(() => {});
  }
  if (offset !== size) throw Error('Incomplete scene');
  return { name: id + '.glb', size, arrayBuffer: async () => output.buffer };
}
