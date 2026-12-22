import sys, re, struct, collections

from frost import require as check, digest as sha
COSTS={bytes.fromhex(k):v for k,v in [('6605a1a77594c3b80a43e62770eb2342','Wood'),
      ('d3f79d03a4ed94918c4bfae90690ba67','Steel'),('d4d223367a2042b44d465141b7c4472b','SteamCore')]}


from io import BytesIO

def parse(b,src):
    stream=BytesIO(b)
    def take(n):
        v=stream.read(n)
        check(len(v)==n,stream.tell())
        return v
    def i():
        return int.from_bytes(take(4),'little',signed=True)
    def f():
        return struct.unpack('<f',take(4))[0]
    def flag():
        c=take(1)[0]
        check(c<=1,(c,stream.tell()))
        return c
    def ident():
        return take(16).hex()
    def string():
        if not flag():return None
        return take(b.index(0,stream.tell())+1-stream.tell())[:-1].decode()
    def count(maximum=500):
        n=i()
        check(0<=n<=maximum,(stream.tell(),n))
        return range(n)
    def req(depth=0):
        check(depth<10,depth)
        k=string()
        check(take(17)==bytes(17),(k,stream.tell()))
        if k=='FrostpunkCompositeRequirement':
            return dict(kind=k,op=i(),children=[req(depth+1) for _ in count(64)])
        check(k in ('FrostpunkTechnologyRequirement','FrostpunktechnologyRequirement','FrostpunkUnlockRequirement','FrostpunkPolicyRequirement'),(k,stream.tell()))
        return dict(kind=k,id=ident())
    rows=[]
    mark=b'\x01FrostpunkTechnologyEntry\0'
    begin=b.index(mark)-4
    tabs={m[2].hex():m[1].decode() for m in re.finditer(rb'\x01\x01([ -~]{1,90})\0(.{16})\x01',b[:begin],re.S)}
    stream.seek(begin)
    def record():
        start=stream.tell()
        check(take(len(mark))==mark,start)
        r=dict(source=src,at=start,name=string(),id=ident(),state=take(1)[0])
        for key in ('needs','conditions'):r[key]=[req() for _ in count(64)]
        r.update(texts=[string() for _ in range(3)],icon=[i(),i()],cell=[i(),i()],tab=ident())
        r['tab_name']=tabs.get(r['tab'])
        r['cost']=[[COSTS.get(k,k.hex()),i()] for _ in count(16) for k in [take(16)]]
        r.update(hours=f(),mode=i(),global_ids=[ident() for _ in count()])
        for key in ('places','other'):r[key]=[[ident(),ident()] for _ in count()]
        r.update(group=i(),tag=string(),end_fields=[i(),i(),take(1)[0]],end=stream.tell(),scenarios=[])
        check(r['tag'] in ('TECH_ENTRY','GOAL_ENTRY'),r['name'])
        r['sha']=sha(b[start:r['end']])
        return r
    rows=[record() for _ in count()]
    by_id={r['id']:r for r in rows}
    check(len(by_id)==len(rows),'duplicated tech')
    trailer=dict(source=src,header_count=int.from_bytes(b[:4],'little'),tabs=tabs,at=stream.tell(),
                 pairs=[[f(),f()] for _ in count(32)],scenarios=[])
    for _ in count(64):
        check(flag()==1,stream.tell())
        name=string();sid=ident()
        ids=[ident() for _ in count(10000)]
        for k in ids:
            if k in by_id:by_id[k]['scenarios'].append(name)
        trailer['scenarios'].append(dict(name=name,id=sid,count=len(ids),unique=len(set(ids)),unmatched=[k for k in ids if k not in by_id]))
    trailer['textures']=[[string(),i(),i()] for _ in range(2)]
    trailer['table_end']=stream.tell()
    trailer['extra_bytes']=len(b)-stream.tell()
    if trailer['extra_bytes']:
        suffix=b[stream.tell():]
        offset=suffix.index(mark)
        trailer['extra_prefix']=take(offset).hex()
        check(take(len(mark))==mark,src)
        extra=dict(name=string(),id=ident(),at=trailer['table_end']+offset)
        extra['lists']=[s['name'] for s in trailer['scenarios'] if extra['id'] in s['unmatched']]
        stream.seek(extra['at'])
        try:
            record()
        except ValueError as err:
            extra['rejected_at']=stream.tell()
            extra['reason']=str(err)
        else:
            raise ValueError('Revisar registro adicional completo')
        trailer['outside_table']=extra
        trailer['tail_sha']=sha(suffix)
    else:check(stream.tell()==len(b),src)
    return rows,trailer
