"""Serialize authoring evidence levels for the public UI."""
import plistlib

STATUS = {'buildings': 'VERIFIED_IN_GAME',
          'campaign': 'VERIFIED_OFFLINE',
          'events': 'VERIFIED_OFFLINE',
          'land': 'VERIFIED_IN_GAME',
          'laws': 'VERIFIED_OFFLINE',
          'maps': 'VERIFIED_IN_GAME',
          'menu': 'VERIFIED_OFFLINE',
          'people': 'VERIFIED_OFFLINE',
          'production': 'VERIFIED_IN_GAME',
          'research': 'VERIFIED_OFFLINE',
          'rules': 'VERIFIED_OFFLINE',
          'systems': 'VERIFIED_OFFLINE'}


def resources():
    return plistlib.dumps(STATUS)
