"""Build a synthetic city in memory for the multiplayer view tests."""
import struct


class TrainerTests:
    def put(self,a,fmt,*v): self.memory[a]=struct.pack(fmt,*v)
    def fixture(self,slide=0x270000):
        self.slide=slide; self.memory={}; self.counts={}; self.fail_on_second=None
        self.game=0x102dbcc60+slide; self.state=0x200000; self.controller=0x300000
        self.economy=0x400000; self.entries=0x500000
        self.put(0x10174fbc8+slide,'<Q',self.game)
        for obj,vp,ti in ((self.game,0x101808b28,0x101808ae0),(self.state,0x1017cf188,0x1017cf228),
                          (self.controller,0x101815bd0,0x101815d78),(self.economy,0x101793bc8,0x101793d58)):
            self.put(obj,'<Q',vp+slide); self.put(vp+slide-16,'<QQ',0,ti+slide)
        self.put(self.game+0x410,'<5Qi',0,self.state,0,0,0,1)
        self.put(self.state+0x50,'<i',3); self.put(self.state+0x18,'<Q',self.controller)
        self.put(0x102db86f8+slide,'<Q',self.economy)
        self.input=0xa00000; self.cinema=0xa01000; self.panel=0x800000+54*0x200
        for obj,vp,ti in ((self.input,0x1018e9448,0x1018e95c8),(self.cinema,0x1018e0360,0x1018e0480),
                          (0xa02000,0x101809200,0x101809320),(self.panel,0x1018d80d0,0x1018d8258)):
            self.put(obj,'<Q',vp+slide); self.put(vp+slide-16,'<QQ',0,ti+slide)
        self.put(0x102dc9600+slide,'<Q',self.input); self.put(0x102dc8f60+slide,'<Q',self.cinema)
        self.put(self.controller+0x840,'<i',0); self.put(self.input+0xa8,'<i',0)
        self.put(self.input+0x6c0,'<i',0); self.put(self.cinema+0x4c,'<B',0)
        self.put(0x102dbeae0+slide,'<Q',0xa02000); self.put(0xa02068,'<Q',0xa03000)
        self.put(0xa03000,'<Q',0xa04000); self.memory[0xa04000]=b'TechHaven\0'
        self.ui([54],35)
        self.put(self.panel+0x120,'<Q',0xa05000)
        self.put(0xa05020,'<Qi',0xa06000,2)
        self.put(0xa06000,'<QQ',0xa07000,0xa08000)
        self.put(0xa07028,'<Qi',0xa09000,5); self.put(0xa08028,'<Qi',0xa09050,1)
        self.put(self.economy+0x2240,'<Qi',self.entries,11)
        names=(b'Coal',b'Wood',b'Steel',b'Steam Cores',b'Raw Food',b'Food Rations',b'Wooden Materials',
               b'Steel Plates',b'Steam Tools',b'Augmentation parts',b'Bodies')
        for i,name in enumerate(names):
            entry=0x600000+i*0x100; string=0x700000+i*0x100
            self.put(self.entries+i*0x70,'<QiiB',entry,100+i if i<6 else 0,1000+i,1)
            self.put(entry,'<Q',string); self.memory[string]=name+b'\0'
            self.memory[entry+8]=bytes([1+i])*16
        self.memory[0xa09000]=b''.join(self.memory[0x600008+i*0x100] for i in range(len(names)))
    def ui(self,opened,top):
        panels=[0]*87
        for i in [3,39,49,54,81,83,84,85,86]:
            p=0x800000+i*0x200
            panels[i]=p
            self.put(p+0x30,'<B',int(i in opened)); self.put(p+0xc8,'<i',i)
        self.put(self.controller+0x70,'<87Q',*panels)
        self.put(self.controller+0x3c8,'<Q',0x940000)
        self.put(self.controller+0x3d0,'<i',int(top is not None))
        self.put(0x940000,'<i',top or 0)
        self.put(0x99099d,'<B',0)
