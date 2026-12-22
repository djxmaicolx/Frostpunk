"""Visibilidad de las ayudas de Builders_14 en la copia privada del editor."""
import hashlib


# F4 EntityLayer → Visible in game. En una partida los sistemas de cámara
# y construcción procesan estas mallas durante OnGameStart. En el editor
# conservamos Enabled in game, los polígonos y todas sus referencias.
_VISIBLE = {
    12: 2773,  # CAMERA BOUND
    66: 2407,  # PLACEMENT_MASK
    92: 2482,  # PLACEMENT_OCCLUDERS
    93: 2562,  # PLACEMENT_OCCLUDERS_MASK
    94: 2631,  # Bound_Blocker
}
_HEADER = '264995d073e9f5b1a13ee2d3b13fe01de56454468b3b75b490b6bf2de4c0f4a5'


def hide_bounds(raw, city):
    """Aplicar antes de asignar la ruta y el GUID privados de la escena."""
    end = city.get('count')
    if end != 7784 or city.get('root') != '26b63b7bc24795b61348a0bd285a73e8' or len(raw) < end + 4:
        raise ValueError('EDITOR_BOUNDS_PROFILE')
    header = bytearray(raw[:end])
    for offset in _VISIBLE.values():
        if header[offset] not in (0, 1):
            raise ValueError('EDITOR_BOUNDS_BOOL')
        header[offset] = 1
    if hashlib.sha256(header).hexdigest() != _HEADER:
        raise ValueError('EDITOR_BOUNDS_HEADER')
    for offset in _VISIBLE.values():
        header[offset] = 0
    return bytes(header) + raw[end:]
