"""Pincel en coordenadas XZ y salida FTER01, sobre una copia de etapa inicial."""

from itertools import accumulate
import math
from operator import add, sub
import struct

import frostterrain
from integration import require, sha


# Perfil 1.6.1 Mac. Generado a partir de SNOW_TERRAIN con spatial.hierarchy
# y Height displacement de la plantilla. test_project.py repite el cruce en F4.
# Escala XZ, amplitud Y, origen X y Z. No se guarda la textura en el proyecto.
FRAMES = {
    '0d8ed6c5': (7.916916847229004, 44.93983840942383, 10.681413650512695, 13.033565521240234),
    'ad2e7259': (13.231316566467285, 99.5025110244751, 32.56551742553711, 65.49678802490234),
    'e4fef29c': (15.251410484313965, 22.49999761581421, 20.861412048339844, 127.9489517211914),
    'd6a6e392': (9.300000190734863, 31.5, 8.039999961853027, 8.470000267028809),
    '28f0e4a8': (6.381686687469482, 30.31301176548004, 65.16258239746094, 54.250003814697266),
    '582e287e': (7.489999771118164, 29.959999084472656, 45.103782653808594, 66.62383270263672),
    '17f844ff': (4.999996662139893, 29.9999942779541, 52.54549026489258, 54.28127670288086),
    'fb7bd11e': (8.780104637145996, 26.18993854522705, 56.59331130981445, 60.2740592956543),
    '54321472': (4.5, 27.0, 52.54561233520508, 54.28139877319336),
    '13c36b98': (4.5, 27.0, 52.54561233520508, 54.28139877319336),
    '5c086a66': (6.999996185302734, 27.0, -31.32771110534668, 137.56492614746094),
    '814a3248': (6.381686687469482, 30.31301176548004, 65.16258239746094, 54.250003814697266),
    '06a7bdeb': (7.489999771118164, 29.959999084472656, 45.103782653808594, 66.62383270263672),
    'f3b88360': (4.999996662139893, 29.9999942779541, 52.54549026489258, 54.28127670288086),
}

SIDE = 4096
HALF = struct.Struct('<e')


def header(scene, digest):
    return frostterrain.MAGIC + (scene + digest).encode('ascii')


def _sweep(path, radius):
    """Distancia a la polilínea, independiente de la frecuencia del ratón.

    Un texel más cercano al interior de un segmento cae en su franja
    perpendicular. Solo hace falta probar la distancia a un vértice fuera
    de las franjas contiguas. Así evitamos repintar discos enteros al
    recibir centenares de puntos durante un mismo gesto.
    """
    rows = {}

    def add_span(row, lo, hi, segment):
        # Tolerancia solo para decidir los extremos enteros de una franja.
        # La distancia exacta decide qué muestras se pintan.
        left = max(0, math.ceil(lo - .5 - 1e-8))
        right = min(SIDE, math.floor(hi - .5 + 1e-8) + 1)
        if left < right:
            rows.setdefault(row, []).append((left, right, segment))

    for i, (x, y) in enumerate(path):
        near = [(u-x, v-y) for u, v in path[max(0, i-1):i] + path[i+1:i+2]]
        vertex = (x, y, 0., 0., 0.)
        for row in range(max(0, math.floor(y-radius)), min(SIDE, math.ceil(y+radius))):
            v = row + .5 - y
            if abs(v) >= radius:
                continue
            width = math.sqrt(radius*radius - v*v)
            lo, hi = x-width, x+width
            for dx, dy in near:
                # Producto escalar con el vector al vecino <= 0.
                if dx > 0:
                    hi = min(hi, x-v*dy/dx)
                elif dx < 0:
                    lo = max(lo, x-v*dy/dx)
                elif v*dy > 0:
                    break
            else:
                add_span(row, lo, hi, vertex)

    seen = set()
    for a, b in zip(path, path[1:]):
        if a > b:
            a, b = b, a
        if (a, b) in seen or a == b:
            continue
        seen.add((a, b))
        x, y = a
        dx, dy = b[0] - x, b[1] - y
        length = math.hypot(dx, dy)
        segment = (x, y, dx, dy, length)
        start = max(0, math.floor(min(y, b[1])-radius))
        stop = min(SIDE, math.ceil(max(y, b[1])+radius))
        for row in range(start, stop):
            v = row + .5 - y
            # Proyección longitudinal dentro del tramo y distancia transversal <= radio.
            if dx:
                lo = x-v*dy/dx
                hi = b[0] + (dy-v)*dy/dx
            elif 0 <= v <= dy:
                lo, hi = x-radius, x+radius
            else:
                continue
            if dy:
                middle = x+v*dx/dy
                width = radius*length/abs(dy)
                lo, hi = max(lo, middle-width), min(hi, middle+width)
            elif abs(v) >= radius:
                continue
            add_span(row, lo, hi, segment)
    return rows


def _distances(row, left, right, spans, radius):
    best = [radius] * (right - left)
    for start, end, (x, y, dx, dy, length) in spans:
        v = row + .5 - y
        for i in range(start, end):
            u = i + .5 - x
            distance = abs(u*dy - v*dx) / length if length else math.hypot(u, v)
            if distance < best[i-left]:
                best[i-left] = distance
    return best


def _averages(data, rows, margin):
    """Suma vertical deslizante y prefijos horizontales de la capa sin editar."""
    lo = max(0, min(s[0] for spans in rows.values() for s in spans) - margin)
    hi = min(SIDE, max(s[1] for spans in rows.values() for s in spans) + margin)
    samples = struct.Struct(f'<{hi-lo}e')
    columns = [0.] * (hi-lo)
    first = after = max(0, min(rows)-margin)
    for row in sorted(rows):
        while after < min(SIDE, row + margin + 1):
            values = samples.unpack_from(data, 144 + 2*(after*SIDE+lo))
            columns = list(map(add, columns, values))
            after += 1
        while first < row - margin:
            values = samples.unpack_from(data, 144 + 2*(first*SIDE+lo))
            columns = list(map(sub, columns, values))
            first += 1
        yield list(accumulate(columns, initial=0.)), lo, after - first, margin


class HeightField:
    def __init__(self, raw, scene, digest, profile, patch):
        record = profile[scene]
        require(record['scene'] == digest and sha(raw) == record['entries']['H'][1]
                and len(raw) == 144 + 2 * SIDE**2, 'EDITOR_HEIGHT_BASE')
        self.frame = FRAMES[scene]
        self.head = header(scene, digest)
        self.original = sha(memoryview(raw)[144:])
        self.data = bytearray(raw)
        self.patch = patch
        self.layers = b''
        self.rows = {}
        self.strokes = 0
        if patch:
            require(patch.startswith(self.head), 'EDITOR_TERRAIN_ID')
            end = 78
            if patch[78:79] == b'H':
                end, _ = frostterrain.apply_runs(self.data, patch, 79, 'H', 0)
                # Reutilizar también los intervalos de altura originales al repintar.
                at = 211
                while at < end:
                    start, length = frostterrain.RUN.unpack_from(patch, at)
                    self._touch(start, start + length)
                    at += 8 + 2 * length
            self.layers = patch[end:]

    def _touch(self, start, end):
        # Un intervalo por fila. Nunca copiar el mapa completo en el historial.
        while start < end:
            row = start // SIDE
            stop = min(end, (row + 1) * SIDE)
            lo, hi = self.rows.get(row, (start, stop))
            self.rows[row] = min(lo, start), max(hi, stop)
            start = stop

    def brush(self, tool, x, z, radius, strength):
        return self.stroke(tool, [[x, z]], radius, strength)

    def stroke(self, tool, points, radius, strength):
        """Un desplazamiento por muestra, incluso en los cruces y al volver atrás."""
        require(tool in ('raise', 'lower', 'level', 'smooth') and
                all(type(n) in (float, int) and 0 < n <= 64 for n in (radius, strength)),
                'EDITOR_BRUSH')
        require(type(points) is list and 1 <= len(points) <= 256, 'EDITOR_STROKE_POINTS')
        scale, amplitude, origin_x, origin_z = self.frame
        factor = SIDE / (64 * scale)
        path = []
        for x, z in points:
            u = (x - origin_x) * factor + SIDE / 2
            v = (z - origin_z) * factor + SIDE / 2
            require(0 <= u < SIDE and 0 <= v < SIDE, 'EDITOR_BRUSH_OUTSIDE')
            if not path or path[-1] != (u, v):
                path.append((u, v))
        u, v = path[0]
        target, = HALF.unpack_from(self.data, 144 + 2 * (int(v) * SIDE + int(u)))
        delta = strength / amplitude * (-1 if tool == 'lower' else 1)
        r = radius * factor
        rows = _sweep(path, r)
        require(rows, 'EDITOR_BRUSH_NO_CHANGE')
        smooth = tool == 'smooth'
        if smooth:
            # Promedio local en un radio de 1/4 del pincel. Los vecinos siguen
            # intactos durante todo el cálculo, incluido el borde del terreno.
            averages = _averages(self.data, rows, max(1, round(r / 4)))
        before, updates = [], []
        for row, spans in sorted(rows.items()):
            left = min(s[0] for s in spans)
            right = max(s[1] for s in spans)
            distances = _distances(row, left, right, spans, r)
            if smooth:
                sums, origin, height, margin = next(averages)
            start, end = row * SIDE + left, row * SIDE + right
            at, stop = 144 + 2 * start, 144 + 2 * end
            old = self.data[at:stop]
            new = old.copy()
            for i, d in enumerate(distances):
                if d >= r:
                    continue
                value, = HALF.unpack_from(old, 2 * i)
                t = max(0., (d / r - .20) / .80)
                weight = (1.-t)*(1.-t)*(1.+2.*t)
                if tool == 'level':
                    change = target - value
                elif smooth:
                    x = left + i - origin
                    a, b = max(0, x - margin), min(len(sums)-1, x + margin + 1)
                    average = (sums[b] - sums[a]) / ((b-a) * height)
                    change = max(-delta, min(delta, average - value))
                else:
                    change = delta
                HALF.pack_into(new, 2 * i, min(1., max(-1., value + weight * change)))
            if old != new:
                before.append((row, self.rows.get(row), at, old))
                updates.append((start, end, new))
        require(before, 'EDITOR_BRUSH_NO_CHANGE')
        for start, end, data in updates:
            self.data[144+2*start:144+2*end] = data
            self._touch(start, end)
        self.strokes += 1

        def undo():
            for row, span, at, old in before:
                self.data[at:at + len(old)] = old
                if span is None:
                    del self.rows[row]
                else:
                    self.rows[row] = span
            self.strokes -= 1
        return undo

    def encode(self):
        if not self.strokes:
            return self.patch
        body = memoryview(self.data)[144:]
        edited = sha(body)
        if edited == self.original:
            return self.head + self.layers if self.layers else None
        result = bytearray(self.head + b'H' + (self.original + edited).encode('ascii'))
        result.extend(struct.pack('<I', len(self.rows)))
        for _, (start, end) in sorted(self.rows.items()):
            result.extend(frostterrain.RUN.pack(start, end - start))
            result.extend(body[start*2:end*2])
        result.extend(self.layers)
        require(len(result) <= frostterrain.LIMIT, 'EDITOR_TERRAIN_SIZE')
        return bytes(result)
