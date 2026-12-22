"""Invernia de autor. Restaurar los descriptores de Liquid exclusivamente en la caché local."""
import copy
import hashlib
import json
import struct
import zipfile

import frost
import graphics
import scenes
from frost import require

def guid(name):
    return hashlib.sha256(('invernia04/'+name).encode()).hexdigest()[:32]

def material():
    base=bytearray(frost.ARCHIVE.unpack('templates','5dd5174d'))
    metal=frost.ARCHIVE.unpack('templates','746fcfb5')
    require(struct.unpack_from('<II',base,445)==(34609,36) and len(metal)>702880,'Material de Invernia incompatible.')
    base[1441084+16]=metal[702591+16]
    base[1441084+249:1441084+289]=metal[702591+249:702591+289]
    base[1440104:1441084]=metal[701552:702591]
    return base

def shape(base,name,raw):
    count,n=struct.unpack_from('<II',raw,64)
    require(0<count<=65535 and 0<n and len(raw)==72+count*36+n*6,'Geometría de autor incompatible.')
    head=base[:473]
    head[:16]=bytes.fromhex(guid(name))
    head[56:88]=head[114:146]=head[146:178]=raw[:32]
    head[293:325]=raw[32:64]
    struct.pack_into('<I',head,445,count)
    struct.pack_into('<Q',head,465,count*36)
    tail=base[473+36*34609+20+193664:].replace(b'Resources/Picable/RES_Metal_002_',b'Resources/Picable/FF_Invernia04_')
    at=tail.index(b'NORMAL_MAPPING\0')+len(b'NORMAL_MAPPING\0')
    require(struct.unpack_from('<IIHH',tail,at+17)==(0,32277,0,34608),'Grupo de dibujo incompatible.')
    struct.pack_into('<IIHH',tail,at+17,0,n,0,count-1)
    tail[at+149:at+185]=struct.pack('<III',0,n,0)*3
    end=72+count*36
    indices=raw[end:]+bytes(-n*6%4)
    return b''.join((head,raw[72:end],struct.pack('<5I',n,0,0,0,len(indices)),indices,tail))

def atlas(width,body):
    rows=[]
    for level in range(width.bit_length()):
        w=width>>level
        rows.append(struct.pack('<HHI',w,w,((w+3)//4)**2*16))
    return struct.pack('<II4sI',width,width,b'DXT5',len(rows))+b''.join(reversed(rows)).ljust(128,b'\0')+body

def create(folder):
    tracks=json.loads((folder/'Invernia.tracks').read_bytes())
    original=frost.ARCHIVE.unpack('templates','cfad5aec')
    codec=scenes.entities.Codec(scenes.profile.schema())
    fx=graphics.decode_template(original,dict(key=original[:16].hex(),id='cfad5aec',kind=7),codec)
    prototype=fx['Element definitions']['Element definitions'][0]
    elements=[]
    fx['Element definitions']['Element definitions']=elements
    fx['Static bounding box']=[[-50,-3,-20,1],[50,41,20,1]]
    fx['Offscreen processing']=True
    fx['Constant BoundingBox Update Enabled']=True
    base=material()
    parts={}
    for name,channels in tracks.items():
        parts[name]=shape(base,name,(folder/(name+'.vertices')).read_bytes())
        element=copy.deepcopy(prototype)
        element.update(Description=name,**{'Mesh template':guid(name),'Shader preset':'Default'})
        channels['Scale']=[[1.,1.,1.,0.],[]]
        for channel,(constant,keys) in channels.items():
            curve=element[channel]
            times=[0]+[15360+round(j*1024/24) for j in range(240)]+[25558] if keys else []
            require(len(keys)==len(times),'Pista de autor incompleta.')
            curve.update({'Interpolation type':1,'Constant value':constant,'Keys':keys,'KeyTimes':times,
                          'KeyFlags':[0]*len(times),'Loops':[{'$type':'EnvelopeLoop','Start':25557,'End':25558,'Name':'loop'}] if keys else []})
        elements.append(element)
    name='iv04_elevacion'
    parts[name]=bytes.fromhex(guid(name))+original[16:24]+codec.encode(fx['$type'],fx)
    for channel,width in [('ALB',256),('NOR',16)]:
        parts['FF_Invernia04_'+channel+'_00.texture']=atlas(width,(folder/(channel+'.bc3')).read_bytes())
    return parts

def generate(folder,dest):
    parts=create(folder)
    require(len(parts)==36 and fingerprint(parts)==PROFILE,'Invernia no coincide con los recursos de esta instalación.')
    with zipfile.ZipFile(dest,'x') as out:
        for name,body in sorted(parts.items()):
            out.writestr(zipfile.ZipInfo(name,(2026,12,21,0,0,0)),body,zipfile.ZIP_DEFLATED)

def fingerprint(parts):
    return frost.digest(b''.join(k.encode()+b'\0'+hashlib.sha256(v).digest() for k,v in sorted(parts.items())))
PROFILE='7a4d8b28a90fa1953127162693566602fa1b0c8d65ebfdccbfc8328430dc0d83'
