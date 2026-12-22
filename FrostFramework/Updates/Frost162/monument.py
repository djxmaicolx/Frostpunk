"""Adaptar solo la entidad estática y el mensaje de desbloqueo a los tipos de Mac."""
import messages
from localization import CLAIM
from verify_162 import check

BUILDING = '02727df9cf3b30a9984d1586be10e74c'
CLAIM_ID = 'e98111f052f90f9e494368c27587df9e'


def confirmation(raw, reference):
    # La tabla de botones de Mac reserva su última posición para Game Center.
    # Usar el mensaje modal de ciudad, conservando todos los índices del sistema.
    source = messages.Reader(reference)
    windows = source.get('config')
    source.end()
    claim, = [e for d in windows['directories'] for e in d['entries'] if e['name']=='StatueClaimed']
    check(claim['id']==CLAIM_ID and claim['kind']==messages.CONFIRM and claim['buttons']==0
          and claim['title']=='@'+CLAIM+'Title' and claim['description']=='@'+CLAIM+'Description'
          and claim['enabled'] and not claim['parameters'], 'Perfil de confirmación')
    model = messages.parse(raw)
    group, = [d for d in model['directories'] if d['name']=='CustomScenario']
    check(messages.serialize(model)==raw and CLAIM_ID not in messages.indexes(model)['messages'], 'Messages de Mac')
    modal = {k:v for k,v in claim.items() if k not in ('buttons','yes','no','ok')}
    modal.update(kind=messages.NORMAL, message_type=messages.TYPES.index('Modal'))
    group['entries'].append(modal)
    result = messages.serialize(model)
    check(messages.serialize(messages.parse(result))==result, 'Mensaje local')
    return result


def static_building(body, sets, codec):
    # Incorporar los componentes del conjunto Building a Statue sin cambiar
    # los GUID ni editar el conjunto compartido por los edificios de Mac.
    model = codec.parse(sets,'ComponentSetContainer')
    base, = [s for s in model['Component sets'] if s['GUID']==BUILDING]
    check(base['Name']=='Building' and len(base['Components'])==6 and body['Component sets'][-1]==BUILDING,
          'Herencia de Statue')
    sound, = [c for c in body['Components'] if c['$type']=='FrostpunkSoundSourceComponentTemplate']
    playable = {g['Sound type'] for g in sound['Sound table entries'] if g['Sounds']}
    appearance, = [c for c in base['Components'] if c['$type']=='FrostpunkAppearanceOverlayComponentTemplate']
    removed = []
    def adapt(state):
        keep = []
        for effect in state['Overlays']:
            if (effect['$type']=='FrostpunkAppearanceOverlayAnimationLoop'
                or effect.get('Child name') in ('mesh__Inactive_Hatch','MESH__damaged')
                or 'SoundType' in effect and effect['SoundType'] not in playable):
                removed.append(effect['$type'])
            else:
                keep.append(effect)
        state['Overlays'] = keep
        return bool(keep)

    for group in appearance['Overlay groups']:
        for state in [group['Default state']]+group['Overlay states']:
            if state and state['Overlays']:
                check(adapt(state), 'Estado vacío de Statue')
    additional = appearance['Additional overlay states']
    appearance['Additional overlay states'] = [s for s in additional if adapt(s)]
    check(len(additional)-len(appearance['Additional overlay states'])==2 and len(playable)==2 and
          sorted(removed)==sorted(['FrostpunkAppearanceOverlay'+k for k in
              ['AnimationLoop']*2+['ChildEntity']*4+['SoundSource']*6]), 'Perfil de efectos de Statue')
    body['Components'].extend(base['Components'])
    body['Component sets'][-1:] = base['Component sets']
