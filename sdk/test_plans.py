"""Test plan merging with synthetic data."""
import json
from pathlib import Path
import tempfile
import unittest
import export as check

class Plans(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root=Path(tmp.name).resolve()
        self.profile={'fields':{'a.capacity.wood':['aa',1,'<i',300],'b.production.food':['bb',2,'<i',4]}}
        self.a=check.preset(self.profile,'deposit a capacity wood 300 600')
        self.b=check.preset(self.profile,'recipe b production food 4 7')
        self.a['mods']['deposit']['enabled']=True

    def write(self,doc):
        path=self.root/str(len(list(self.root.iterdir())))
        path.write_text(doc if isinstance(doc,str) else json.dumps(doc))
        return path

    def test_roundtrip(self):
        paths=[self.write(d) for d in (self.a,self.b)]
        plan,text=check.combine(paths,self.profile)
        self.assertTrue(all(not v['enabled'] for v in plan['mods'].values()))
        self.assertTrue(json.loads(paths[0].read_text())['mods']['deposit']['enabled'])
        self.assertEqual(list(check.decode_changes(text))[0][1][-2:],(300,600))
        out=self.root/'merged'
        check.export_plan(out,plan)
        self.assertEqual(check.combine([out],self.profile)[0],plan)
        with self.assertRaises(FileExistsError):
            check.export_plan(out,plan)

    def test_conflicts(self):
        self.b['mods']['recipe']['changes']={'a.capacity.wood':500}
        src=self.write(self.a)
        for other in (self.write(self.b),src):
            with self.assertRaises(ValueError):
                check.combine([src,other],self.profile)

    def test_invalid_disabled(self):
        for value in (0,-1,1.5,True,2**31):
            self.b['mods']['recipe']['changes']['b.production.food']=value
            with self.assertRaises(RuntimeError):
                check.combine([self.write(self.b)],self.profile)

    def test_integer_bounds(self):
        for value in (2**24, 2**31 - 1):
            self.b['mods']['recipe']['changes']['b.production.food'] = value
            plan, _ = check.combine([self.write(self.b)], self.profile)
            self.assertEqual(plan, self.b)

    def test_float_bounds(self):
        self.profile['fields']['b.production.food'][2] = '<f'
        for value in (2**-126, float.fromhex('0x1.fffffep127')):
            plan = check.preset(self.profile, f'recipe b production food 4 {value}')
            self.assertEqual(check.combine([self.write(plan)], self.profile)[0], plan)
        for value in (2**-127, 2**128):
            plan = check.preset(self.profile, f'recipe b production food 4 {value}')
            with self.assertRaises(RuntimeError):
                check.combine([self.write(plan)], self.profile)

    def test_identity(self):
        for doc in (dict(self.a,profile='other'),dict(self.a,mods={}), '{"mods":{},"mods":{}}'):
            with self.assertRaises((ValueError,RuntimeError)):
                check.combine([self.write(doc)],self.profile)

    def test_size(self):
        out=self.root/'large'
        with self.assertRaises(ValueError):
            check.export_plan(out,dict(mods={'x':'x'*131072}))
        self.assertFalse(out.exists())
