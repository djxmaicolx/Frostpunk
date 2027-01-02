from pathlib import Path
import sys, subprocess, plistlib
here=Path(__file__).resolve().parent
app=here.parents[2]/'Developer/AppEntry'
sys.path.insert(0,str(here))
from city_fixture import TrainerTests
test=TrainerTests()
test.fixture(0)
# Cámara y edificios sintéticos. El eje Z se proyecta en vertical.
test.put(0x102dbf120,'<Q',0xb60000)
test.put(0x102db9f60,'<Q',0xb70000)
test.put(0x102ddbf18+0xb8,'<i',0)
test.put(test.game+0x3f0,'<Q',0xbf0000)
test.put(0xbf00d0,'<f',1)
test.put(0x10174fbd0,'<Q',0x102dc8100)
test.put(0x102dc8100+0x204,'<3f',1,2,4)
test.put(0xb600e0,'<B',0)
test.put(0xb70048,'<B',0)
for obj,vp,ti in ((0xb60000,0x101816c98,0x101816db8),(0xb70000,0x1017a9578,0x1017a9698),
                  (0xb00000,0x1017d8308,0x1017d8428),(0xb10000,0x101835070,0x1018351c8),
                  (0xb20000,0x101915bc8,0x101915e08),(0xb30000,0x10182cf38,0x10182d178),
                  (0xb80000,0x1018d8870,0x1018d8a08),(0xb90000,0x1017c3cf8,0x1017c3e80),
                  (0xba0000,0x10187cfb8,0x10187d1b8),(0xbb0000,0x10182cf38,0x10182d178)):
    test.put(obj,'<Q',vp)
    test.put(vp-16,'<QQ',0,ti)
test.put(0x102dbbac8,'<Q',0xb00000)
test.put(0xb000a8,'<Q',0xb40000)
test.put(0xb40050,'<16f',1,0,0,0, 0,0,1,0, 0,1,0,0, 0,0,0,1)
test.put(0xb40110,'<16f',1,0,0,0, 0,1,0,0, 0,0,1,0, 0,0,0,1)
test.put(0x102dbfd28,'<Q',0xb10000)
test.put(test.state+0x58,'<Q',0)
panels=bytearray(test.memory[test.controller+0x70])
panels[67*8:68*8]=(0xb80000).to_bytes(8,'little')
test.memory[test.controller+0x70]=bytes(panels)
test.put(0xb80030,'<B',0)
test.put(0xb800c8,'<i',67)
test.put(0x102dbacc0,'<Q',0xb90000)
test.put(0xb92060,'<Q',0xb95000)
test.put(0xb92068,'<i',0)
test.put(0xb95000,'<Q',0xbe0000)
test.put(0x10174fb78,'<Q',0x102dbadd8)
test.put(0x102dbadd8+0xa8,'<Qi',0xbc0000,1)
test.put(0xbc0018,'<QQ',91,0)
test.put(0xba0045,'<QQ',91,0)
test.put(0xbb0028,'<Q',0xba0000)
test.put(0xbb0130,'<3f',0,0,1)
test.put(0xbb0140,'<3f',11,0,19)
test.put(0xb122d8,'<Q',0xb50000)
test.put(0xb122e0,'<i',3)
test.put(0xb122f4,'<i',3)
test.put(0xb50000,'<5Q',0xb20000,0,0xb30000,0xbb0000,0xbd0000)
for off in (0,0x28,0x130):test.memory[0xbd0000+off]=test.memory[0xbb0000+off]
test.put(0xbd0140,'<3f',31,0,27)
test.put(0xb20140,'<3f',-5,0,-10)
test.put(0xb30140,'<3f',7,0,25)
out=Path(sys.argv[1]).resolve()
if (out/'libsteam_api.dylib').exists() or not out.is_dir():
    raise ValueError('Usa un directorio temporal nuevo para la prueba de identidad.')
(out/'memory.plist').write_bytes(plistlib.dumps({str(k):v for k,v in test.memory.items()}))
test.ui([],88)
for obj,vp,ti in ((test.state,0x10178bc90,0x10178bd28),(test.controller,0x1017d1308,0x1017d14a8),
                  (0x950000,0x1017f2020,0x1017f21a8),(0x960000,0x101882490,0x101882618)):
    test.put(obj,'<Q',vp)
    test.put(vp-16,'<QQ',0,ti)
for panel,number in ((0x950000,88),(0x960000,91)):
    test.put(test.controller+0x70+number*8,'<Q',panel)
    test.put(panel+0x30,'<B',1)
    test.put(panel+0xc8,'<i',number)
for obj,vp,ti in ((0x990000,0x10178d8c0,0x10178da48),(0x9a0000,0x1017bbc40,0x1017bbdc8),
                  (0x9b1000,0x10190f728,0x10190fb40)):
    test.put(obj,'<Q',vp)
    test.put(vp-16,'<QQ',0,ti)
for panel,number in ((0x990000,97),(0x9a0000,98)):
    test.put(test.controller+0x70+number*8,'<Q',panel)
    test.put(panel+0x30,'<B',1)
    test.put(panel+0xc8,'<i',number)
test.put(0x9900a8,'<Q',0x999000)
test.put(0x999000,'<Q',0x9b0000)
test.put(0x9b0220,'<Q',0x9b1000)
test.put(0x9b1230,'<QQQ',0x9b0000,0,0)
test.put(0x9b1220,'<Q',0)
variant=int(sys.argv[3]) if len(sys.argv)>3 and sys.argv[2]=='--compile-only' else 0
assert variant in (0,1,2)
mode=0x9c0000+variant*0x128
test.put(0x9b1200,'<Q',mode)
test.put(0x102dbb2c8+0x58,'<Qi',0x9c0000,3)
test.put(mode+0x90,'<Qi',0x9d0000,8)
test.memory[mode]=bytes(16)
last=0x9d0000+7*0x98
test.put(last+0x50,'<B',1)
test.memory[last]=bytes.fromhex('e33e81078a26208ed84a310dfe3946b9')
test.memory[last+0x88]=bytes(16)
test.put(0x9a00d0,'<i',0)
test.put(0x9a00f0,'<QQi',mode,0x9e0000,2)
test.put(0x9e0000,'<QQ',0x9d0000,last)
test.put(0x9a0110,'<i',0)
test.put(test.controller+0x3e1,'<B',1)
test.put(0x9601a0,'<i',0)
test.put(0x9601c4,'<B',0)
test.put(0x9601f0,'<B',0)
test.put(0x9601a8,'<Qi',0x970000,1)
test.put(0x9601c0,'<i',-1)
test.put(0x970000,'<Q',0xa03000)
test.memory[0xa03263]=bytes(16)
test.put(0x102dbb4a0,'<Q',0x980000)
test.put(0x980000,'<Q',test.controller)
test.put(0x101791d98,'<QQ',0,0x1017921c0)
test.put(0x10174fc30,'<Q',0xf10000)
def difficulty(base,rows):
    keys=['c351947902fe6b8e334a70b177e3b316','390c177af15d3eba0b421f611ded1c31',
          '49dca628bf2d92a104453da91fb32fa3','11fa91892c934d82294fe6b800dd1522',
          '8bd876fd71886790e9419bfba4c5a277']
    for i,(category,n) in enumerate(rows):
        link=base+0x800+i*0x80
        test.put(base+0x200+i*0xb8+0x28,'<Qi',link,n)
        test.memory[link]=bytes.fromhex(keys[category-1])
difficulty(0x962000,[(1,2),(2,6),(2,7),(3,1),(4,2),(5,1)])
difficulty(0x9a2000,[(1,2),(2,6),(4,2),(5,1)])
for panel,offset,cfg,cfgOffset,count in [(0x960000,0x1d8,0xf10000,0xdf0,6),(0x9a0000,0x1b0,mode,0xa8,4 if variant==1 else 3)]:
    base=panel+0x2000
    test.put(panel+offset,'<Qi',base,count)
    test.put(cfg+cfgOffset,'<Qi',base+0x200,count)
    for i in range(count):
        obj=base+0x1000+i*0x1000
        test.put(base+16*i,'<QQ',base+0x200+i*0xb8,obj)
        test.put(obj,'<Q',0x101791da8)
        test.put(obj+0x314,'<iii',1,0,3)
test.put(mode+0xc0,'<Qi',0xf30000,2)
test.put(0x9a01c8,'<Qi',0xf40000,2)
for i in range(2):
    obj=0xf50000+i*0x1000
    test.put(0xf40000+i*8,'<Q',obj)
    test.put(obj,'<Q',0x10190f728)
    test.put(obj+0x200,'<Q',0xf30000+0x31*i)
    test.put(obj+0x270,'<I',9 if i or variant else 73)
(out/'menu.plist').write_bytes(plistlib.dumps({str(k):v for k,v in test.memory.items()}))
# Menú nativo con los catorce mapas, separado de la prueba con índice filtrado.
import re
test.memory={}
test.put(0x9601a8,'<Qi',0x970000,6)
difficulty(0x962000,[(1,2),(2,7),(3,1),(4,2),(5,1)])
for i,k in enumerate(['DEFAULT','TECHHAVEN','REFUGEES','WINTERHOME','BUILDERS','RECONQUEST']):
    ptr=0x4200000+i*0x1000
    test.put(0x970000+8*i,'<Q',ptr)
    test.put(ptr,'<Q',ptr+0x300)
    test.memory[ptr+0x300]=k.encode()+bytes(1)
    test.memory[ptr+0x263]=bytes(16)
for i in range(2):
    test.memory[0xf30000+0x31*i+0x21]=bytes(16)
test.put(0x9a00d8,'<B',0)
test.put(0x9a00f0,'<Q',mode)
test.put(0x9a00f8,'<Qi',0x9e0000,8)
test.put(0x9a01b0,'<Q',0x9a2000)
test.put(0x9a01b8,'<i',3)
test.put(0x9a2030,'<QQ',0x9a2200+3*0xb8,0x9a6000)
test.put(0x9a6000,'<Q',0x101791da8)
test.put(0x9a6314,'<iii',1,0,3)
for i in range(3):
    mode=0x9c0000+i*0x128
    test.memory[mode]=bytes(16)
    test.put(mode+0x90,'<Qi',0x9d0000,8)
    test.put(mode+0xa8,'<Qi',0x9a2200,4 if i==1 else 3)
    test.put(mode+0xc0,'<Qi',0xf30000,2)
for i,guid in enumerate(re.findall(r'"ENDURANCE_[0-9]+",\{([0-9,]+)',(here.parent/'Economy.h').read_text())):
    ptr=0x9d0000+i*0x98
    test.put(0x9e0000+8*i,'<Q',ptr)
    test.memory[ptr]=bytes(map(int,guid.split(',')))
    test.put(ptr+0x50,'<B',1)
    test.memory[ptr+0x88]=bytes(16)
(out/'chooser.plist').write_bytes(plistlib.dumps({str(k):v for k,v in test.memory.items()}))
subprocess.run(['/usr/bin/clang','-arch','x86_64','-dynamiclib' ,here/'identity.c','-o',out/'libsteam_api.dylib'],check=True)
subprocess.run(['/usr/bin/clang','-arch','x86_64','-fobjc-arc','-fblocks','-framework','Cocoa',
                '-framework','QuartzCore','-I',app/'Native',here/'view.m','-o',out/'preview'],check=True)
if '--compile-only' in sys.argv:
    sys.exit(0)
subprocess.run([out/'preview',out/'memory.plist',sys.argv[2],sys.argv[3],out/'setup.png',out/'trade.png'],check=True)
