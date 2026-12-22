"""Contraste de la plantilla privada y del perfil local sin abrir Frostpunk."""
from copy import deepcopy
import json
from pathlib import Path
import sys
import unittest

root=Path(__file__).resolve().parents[3]
import os
sys.path.insert(0,str(Path(__file__).resolve().parent/'Readers'))
import menu_recipe as recipe
import ui

class MainMenu(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        folder=Path(os.environ['FROSTEDITOR_RESOURCES'])
        cls.raw=(folder/'MenuRecipe/base.bin').read_bytes()
        cls.profile=json.loads((folder/'Trees/Profile.js').read_text()[9:-1])
        cls.plan=cls.profile['plan']
        cls.folder=folder

    def test_resources(self):
        data=self.profile
        self.assertEqual(len(data['panels']),22)
        self.assertEqual(sum(len(x['nodes']) for x in data['panels'].values()),3086 if data['release'].get('news') else 3026)
        self.assertEqual(data['sizes'],{'law':[40,50],'tech':[52,48]})
        for row in data['textures'].values():
            if row:
                png=self.folder/'Trees/Textures'/(row['id']+'.png')
                self.assertEqual(png.read_bytes()[:8],b'\x89PNG\r\n\x1a\n')
        for frames in data['refs'].values():
            for frame in frames:self.assertTrue((self.folder/'Trees'/frame['file']).is_file())

    def test_worlds(self):
        folder=self.folder/'Trees'
        worlds=json.loads((folder/'Worlds.js').read_text()[13:-1])
        cities=json.loads((self.folder/'Maps.json').read_bytes())
        self.assertEqual(len(worlds),14)
        self.assertEqual({w['city'] for w in worlds},{c['id'] for c in cities})
        self.assertEqual(sum(len(w['points']) for w in worlds),4074)
        self.assertEqual(sum(len(w['variants']) for w in worlds),136)
        for w in worlds:
            self.assertTrue((folder/w['grid']['file']).is_file())
            self.assertEqual(len(w['layoutSha']),64)
            for v in w['variants']:
                active=[p for p in w['points'] if p['mask']&v['bit']]
                self.assertTrue(active)
                for k in ('id','source'):
                    self.assertEqual(len({p[k] for p in active}),len(active))

    def test_stories(self):
        folder=self.folder/'Trees'
        data=json.loads((folder/'Base.js').read_text()[11:-1])
        self.assertEqual(len(set(data['art'].values())),375)
        for key in set(data['art'].values()):
            self.assertTrue((folder/'Gallery'/(key+'.png')).is_file())
        resolved=sum(any((r.get(k) or {}).get('texture') in data['art'] for k in ('foreground','background'))
                     for r in data['catalog']['dilemma'])
        self.assertEqual(resolved,968)
        for campaign in data['campaigns']:
            self.assertTrue(any(r['enabled'] and data['dirs'][r['id']][2] in campaign['directories']
                                for r in data['catalog']['event']))

    def test_pages(self):
        folder=self.folder/'Trees'
        self.assertFalse((folder/'Storm.mp4').exists())
        self.assertGreater((folder/'MainMenu.jpg').stat().st_size,100000)
        self.assertNotIn('menu0.jpg',(folder/'Pages.js').read_text())
        for entry in self.profile['pages']['dlc']:
            self.assertTrue((folder/('cover-'+entry['art']+'.png')).is_file())
        # Las páginas no deben contaminar la receta del menú principal.
        with_pages=dict(self.plan,pages=self.profile['pages'])
        self.assertEqual(recipe.compose(self.raw,self.plan),recipe.compose(self.raw,with_pages))

    def test_native_panels(self):
        folder=self.folder/'Trees'
        for name in ('Settings.jpg','Expansions.jpg','Patch.png','MenuInk.png','Flurry.png'):
            self.assertGreater((folder/name).stat().st_size,10000)
        for key in ('f1e73ccd','251f9d26','f55b20b6'):
            self.assertEqual((folder/('banner-'+key+'.png')).read_bytes()[25],6)
        for f in ('Pages.js','Menu.css','Studio.css','Vanilla.css','Vanilla.js'):
            self.assertNotRegex((folder/f).read_text(),r'menu[0-9]+[.]jpg')
        groups=self.profile['pages']['settings']
        self.assertEqual([len(g['options']) for g in groups],[4,13,5,28])
        for group in groups:
            for o in group['options']:
                rule=self.profile['rules'][o['name']]
                if not rule.get('binding'):
                    self.assertIn(o['value'],rule['choices'])
        self.assertEqual(groups[3]['options'][0]['value'],'W / Flecha arr.')
        self.assertEqual(len(self.profile['pages']['dlc']),4)
        self.assertEqual(len(self.profile['store']),4)
        for link in self.profile['store'].values():
            self.assertIn('"'+link+'"',Path(__file__).with_name('TreePane.swift').read_text())

    def test_navigation(self):
        data=self.profile['selection']
        self.assertEqual(len(data['stories']),6)
        self.assertEqual([len(s['sliders']) for s in data['stories']],[4,4,4,4,5,4])
        self.assertEqual([m['switches'][0]['enabled'] for m in data['modes']],[True,False,False])
        self.assertEqual([m['disclaimer'] for m in data['modes']],[False,False,True])
        self.assertTrue(all(m['switches'][1]['requires']==0 and m['maps'][0]['art']=='cover-f6a3804f' for m in data['modes']))
        self.assertEqual([(m['code'],len(m['maps']),len(m['sliders'])) for m in data['modes']],
                         [('Endurance',8,3),('Builders',8,4),('Serenity',8,3)])
        self.assertEqual(len({m['name'] for mode in data['modes'] for m in mode['maps']}),24)
        for card in data['stories']+[m for mode in data['modes'] for m in mode['maps']]:
            self.assertTrue(data['texts'][card['name']])
            self.assertTrue((self.folder/'Trees'/(card['art']+'.png')).is_file())
        plan=deepcopy(self.plan)
        custom=dict(id='FE_000000000001',visible=True,text='Explorar el valle',target='ENDLESS_BUTTON')
        plan['items'].insert(2,custom)
        with self.assertRaises(ValueError):
            recipe.compose(self.raw,plan)
        plan['items'][4]['visible']=False
        tree=ui.parse(recipe.compose(self.raw,plan))
        button,=[n for n in recipe.layout(tree)['children'] if n['name']=='ENDLESS_BUTTON']
        self.assertEqual(recipe.caption(button)['properties']['Text']['value'],custom['text'])
        self.assertFalse(button['properties']['Hidden']['value'])
        plan['items'].append(dict(custom,id='FE_000000000002'))
        with self.assertRaises(ValueError):
            recipe.compose(self.raw,plan)

    def test_release(self):
        release=self.profile['release']
        self.assertEqual(json.loads((self.folder/'MenuRecipe/Version.json').read_text()),release['version'])
        self.assertEqual(release['watermark'],'FROSTPUNK '+release['version'])
        if 'news' not in release:
            self.assertEqual(release['version'],'v1.6.1')
            return
        import supplement
        patch=supplement.read(menu=True)
        self.assertEqual(release['version'],'v1.6.2')
        self.assertEqual(release['news']['name'],'Frostpunk 1.6.2')
        self.assertEqual(release['art'],'a4aed5c3')
        self.assertIn('"'+release['link']+'"',Path(__file__).with_name('TreePane.swift').read_text())
        fixes,=release['news']['sections']
        self.assertEqual({release['header'],release['news']['description'],fixes['name'],fixes['text']},set(patch['spanish'].values()))
        self.assertEqual(len(fixes['text'].splitlines()),8)
        self.assertIn('Definition475/',self.profile['selection']['stories'][4]['sliders'][1]['name'])

    def test_story_hover(self):
        plan=deepcopy(self.plan)
        original=ui.parse(self.raw)
        buttons=('NEWGAME_BUTTON','CONTINUE_BUTTON')
        def story_bytes(raw,tree):
            return {n['name']:raw[n['offset']:n['end']] for n in recipe.layout(tree)['children']
                    if n['name'] in buttons}
        # Disposición guardada por 0.28.0 con y sin el reemplazo de Infinito.
        for linked in (False,True):
            if linked:
                plan['items'][3]['visible']=False
                plan['items'].insert(3,dict(id='FE_123456789ABC',visible=True,text='Explorar el valle',target='ENDLESS_BUTTON'))
            raw=recipe.compose(self.raw,plan)
            tree=ui.parse(raw)
            self.assertTrue(story_bytes(raw,tree)==story_bytes(self.raw,original))
        for new,resume in ((True,False),(False,True),(True,True),(False,False)):
            plan['items'][0].update(visible=new,text='Comenzar')
            plan['items'][1].update(visible=resume,text='Seguir')
            nodes=recipe.layout(ui.parse(recipe.compose(self.raw,plan)))['children']
            for key,caption in zip(buttons,('Comenzar','Seguir')):
                button,=[n for n in nodes if n['name']==key]
                self.assertEqual(recipe.caption(button)['properties']['Text']['value'],caption)
                states={p['name']:p['properties']['Hidden']['value'] for p in button['presets']
                        if 'Hidden' in p['active_properties']}
                self.assertEqual(states,{'HIGHLIGHTED':False,'PRESSED':False})

    def test_layout(self):
        plan=deepcopy(self.plan)
        first=plan['items'].pop(0)
        first.update(visible=False,text='Nueva historia')
        plan['items'].append(first)
        plan['items'].insert(2,dict(id='FE_0123456789AB',text='Colonia de otoño',visible=True))
        plan.update(x=511,y=322,scale=76,gap=5)
        raw=recipe.compose(self.raw,plan)
        tree=ui.parse(raw)
        self.assertEqual(ui.serialize(tree),raw)
        box=recipe.layout(tree)
        self.assertEqual(box['properties']['Position']['value'][:2],[511,322])
        self.assertEqual(box['properties']['Vertical']['value'],5)
        nodes=[n for n in box['children'] if n['name']!='DOTS_UNDERLINE']
        self.assertEqual([x['name'] for x in nodes],[x['id'] for x in plan['items']])
        self.assertTrue(nodes[-1]['properties']['Hidden']['value'])
        for n in [nodes[-1],nodes[2]]:
            props=recipe.caption(n)['properties']
            self.assertFalse(props['Localized']['value'])
            self.assertIn(props['Text']['value'],('Nueva historia','Colonia de otoño'))
        self.assertTrue(recipe.caption(nodes[1])['properties']['Localized']['value'])

    def test_reject(self):
        for broken in [dict(scale=200),dict(x=-1),dict(gap=True),dict(items=self.plan['items'][:-1]),
                       dict(items=self.plan['items']*2),dict(items=[dict(i,visible=False) for i in self.plan['items']]),
                       dict(items=self.plan['items']+[dict(id='BAD',text='Colonia',visible=True)])]:
            with self.assertRaises(ValueError):recipe.compose(self.raw,dict(self.plan,**broken))
        with self.assertRaises(ValueError):recipe.compose(self.raw[:-1],self.plan)

if __name__=='__main__':unittest.main()
