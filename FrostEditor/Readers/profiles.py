def hierarchy(raw,cls):
    seen = set()
    while cls and cls not in seen:
        yield cls
        seen.add(cls)
        cls = raw.get(cls,{}).get('base')
