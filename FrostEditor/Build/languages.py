"""Combine both reviewed ES/EN dictionaries without including any game data."""
import json
import plistlib


def resources(source):
    tables = [json.loads((source / 'Build' / name).read_bytes())
              for name in ('English.json', 'CatalogEnglish.json')]
    for table in tables:
        if not isinstance(table, dict) or not table or not all(
                isinstance(k, str) and isinstance(v, str) for k, v in table.items()):
            raise ValueError('Expected a dictionary of labels')
    return plistlib.dumps(tables, fmt=plistlib.FMT_XML, sort_keys=True)
