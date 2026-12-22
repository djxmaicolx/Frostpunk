"""Resolve the compound house from the player's Steam templates."""
import json

from integration import require
from steam_assets import run
from structures import HOUSE


def bind(framework, profile, index):
    roles = profile['roles']
    main = roles['meshes'][HOUSE]
    hashes = {key: member[1] for key, member in profile['members'].items() if member[0] == 'templates'}
    variants = json.loads(run(framework, index, "house", {
        "houses": [roles['house'], roles['autumnHouse']], "hashes": hashes,
    }))
    for shapes in variants:
        shapes.sort(key=lambda pair: pair[0] != main)
        require(len(shapes) == 5 and shapes[0][0] == main and
                roles['visuals'].get(HOUSE, shapes) == shapes, 'EDITOR_HOUSE_PARTS')
        roles['visuals'][HOUSE] = shapes
