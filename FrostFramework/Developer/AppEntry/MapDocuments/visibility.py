"""Visibilidad de las ayudas de Builders_14 en la copia privada del editor."""
import hashlib





_VISIBLE = {
    12: 2773,
    66: 2407,
    92: 2482,
    93: 2562,
    94: 2631,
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
