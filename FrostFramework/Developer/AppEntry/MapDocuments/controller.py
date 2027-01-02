"""Buzón local y secuencial. El motor y el controlador solo intercambian JSON."""
import json
import os
from pathlib import Path
import tempfile
import zlib

import integration as api
from editor_actions import EditorActions
from project import Project
import frostmaps
import map_store
from live_view import View
from designs import Designs, _stamp, _ERRORS
from preview import live_catalog
from story import SCENES,TITLES


class Documents:
    def __init__(self, framework, output, source, projects, scratch, models=()):
        api.require(projects == map_store.directory(framework), 'EDITOR_MAPS_ONLY')
        profile = api.read_json(Path(frostmaps.__file__).with_name('MapProfile.json'))
        self.counter = 0
        self.hover_seq = 0
        import structures
        structures.prime(framework,profile)
        if models:
            from model_instances import bind
            bind(profile,models)
        self.plays = {}
        self.framework = framework
        self.box = output/'Editor'
        self.box.mkdir(mode=0o700)
        self._box_identity = self.box.lstat()
        self.sessions = {}
        self.views = {}
        self.projects = projects
        self.run = output.name
        templates = [('new' if i==0 else scene,Project.new(scene,profile,name=TITLES[scene]))
                     for i,scene in enumerate(SCENES)]
        assets = live_catalog(profile,templates[0][1])
        self.designs = Designs(profile,projects,set(assets))
        custom = None
        self.custom_key = None
        try:
            path = map_store.initial(framework, source)
            if path is not None:
                custom, self.custom_key = self.designs._read(path, _stamp(path))
        except _ERRORS:
            if source is not None:
                raise

            print('EDITOR_EXAMPLE_SKIPPED', flush=True)
        if custom is None:
            custom = Project.new(SCENES[0],profile,name=TITLES[SCENES[0]])
        for key,p in [*templates,('custom',custom)]:
            folder = scratch/('Design-'+key)
            folder.mkdir(mode=0o700)
            self.sessions[key] = EditorActions(framework,folder,p,
                destination=lambda revision, k=key: self.destination(k,revision))
            self.views[key] = View(self.box,self.sessions[key])

    def choose(self,key,session,cmd):
        status=session.dispatch({'op':'status','revision':cmd.get('revision')})
        if not status['ok']:
            return status
        if set(cmd)!={'op','revision','key'}:
            return dict(status,ok=False,error='EDITOR_COMMAND')
        if session.dirty and session.revision and (session._saved is not None or session._token):
            return dict(status,ok=False,error='EDITOR_UNSAVED')
        key='custom'
        session=self.sessions[key]
        if session.dirty and (session._saved is not None or session._token):
            return dict(status,ok=False,error='EDITOR_OTHER_UNSAVED')

        p=self.designs.open(cmd['key'])
        candidate=EditorActions(self.framework,session.folder,p,destination=session.destination)
        candidate.revision=session.revision+1
        view=View(self.box,candidate)
        reply=candidate.dispatch({'op':'list'})
        view.publish(reply,refresh=True)
        self.sessions[key]=candidate
        self.custom_key=cmd['key']
        self.views[key]=view
        return dict(reply,selected=True,sceneIndex=SCENES.index(p.scene))

    def destination(self,key,revision):
        return map_store.destination(self.framework, self.run, key, revision)

    def open(self, key, session):


        if (key != 'custom' or self.custom_key is None) and not session.revision and not session.project._saved:
            session.project.save(self.destination(key, 0))
            session._saved = session._saved_revision = 0
        reply = session.dispatch({'op':'list'})
        self.views[key].publish(reply, refresh=True)
        return reply

    def _verify_box(self):
        if api.platform_io:
            path = api.safe_path(self.framework, 'MapSessions/' + self.run + '/Editor')
            api.require(path == self.box and path.resolve(strict=True) == path and
                        os.path.samestat(self._box_identity, path.lstat()), 'EDITOR_SESSION_CHANGED')

    def cleanup(self):
        self._verify_box()

        for name in ('Height.r16','Preview.r16'):
            (self.box/name).unlink(missing_ok=True)
        for ticket in self.plays.values():
            folder = self.box/('Play'+str(ticket['slot']))
            if not folder.is_symlink() and folder.resolve()==folder:
                for name in ticket['hashes']:
                    (folder/name).unlink(missing_ok=True)
                if folder.exists() and not any(folder.iterdir()):
                    folder.rmdir()

    def play(self,session,command):
        import hot_play
        op = 'test'
        status = session.dispatch(dict(op='status'))
        try:
            api.require((set(command)=={'op','revision'} or
                         (set(command)=={'op','revision','reuse'} and command['reuse'] is True))
                        and type(command['revision']) is int
                        and command['revision']==session.revision,'EDITOR_STALE_REVISION')
            api.require(session.project.scene==frostmaps.BUILDERS,'PLAY_STORY_PENDING')
            api.require(not session.dirty,'EDITOR_SAVE_FIRST')
            saved = session.project.saved_copy()
            _,digest = saved._saved
            if digest not in self.plays:
                api.require(not command.get('reuse'),'PLAY_STORY_SLOTS')
                self.plays[digest]=hot_play.publish(self.box,self.framework,saved,
                                                   session.folder,len(self.plays))
            # La publicación privada no autoriza a arrancar una ciudad.
            launch = not api.platform_io or bool(getattr(api.platform_io, 'editor_play', False))
            return dict(status,op=op,launch=launch,testedRevision=session.revision,**self.plays[digest])
        except RuntimeError as err:
            code = str(err).split(' ',1)[0]
            print('Prueba bloqueada',code,flush=True)
            return dict(status,op=op,ok=False,error=code if code.startswith(('EDITOR_','PLAY_','MAP_'))
                        else 'EDITOR_VALIDATION')

    def preview_cursor(self):

        import placement
        source=self.box/'cursor.json'
        if not source.exists():
            return False
        sequence=0
        try:
            raw,_=api.read_verified(source,max_bytes=131072)
            item=api.parse_json(raw)
            api.require(type(item) is dict and set(item)=={'sequence','document','command'} and
                        type(item['sequence']) is int and self.hover_seq<item['sequence']<=2**53,
                        'EDITOR_COMMAND')
            sequence=self.hover_seq=item['sequence']
            cmd=item['command']
            api.require(type(cmd) is dict,'EDITOR_COMMAND')
            view=self.views[item['document']]
            if cmd.get('op')=='stroke':
                answer=view.stroke(cmd,preview=True)
            else:
                answer=placement.hover(view,cmd)
        except (OSError,ValueError,TypeError,RuntimeError,KeyError,RecursionError,zlib.error) as err:
            code=str(err).split(' ',1)[0]
            answer=dict(ok=False,error=code if code.startswith(('EDITOR_','MAP_')) else 'EDITOR_COMMAND')
        source.unlink(missing_ok=True)
        with tempfile.NamedTemporaryFile(dir=self.box,delete=False) as out:
            out.write(json.dumps(dict(answer,sequence=sequence),allow_nan=False).encode())
        os.replace(out.name,self.box/'cursor-result.json')
        return True

    def process(self):
        self._verify_box()
        n = self.counter+1
        request = self.box/f'command-{n}.json'
        if not request.exists():
            return self.preview_cursor()
        try:
            raw,_ = api.read_verified(request,max_bytes=131072)
            message = api.parse_json(raw)
            api.require(type(message) is dict and set(message)=={'document','command'} and
                        type(message['command']) is dict, 'EDITOR_COMMAND')
            key = message['document']
            session = self.sessions[key]
            cmd = message['command']
            if cmd.get('op')=='test':
                reply = self.play(session,cmd)
            elif cmd=={'op':'open'}:
                reply = self.open(key, session)
            elif cmd.get('op')=='choose':
                reply = self.choose(key,session,cmd)
                if reply.get('selected'):
                    key='custom'
                session = self.sessions[key]
            elif cmd.get('op')=='pick':
                reply = self.views[key].pick(cmd)
            elif cmd.get('op')=='drop':
                import placement
                try:
                    api.require(set(cmd)=={'op','revision','key','ray'},'EDITOR_COMMAND')
                    x,z=placement.target(self.views[key],{k:v for k,v in cmd.items() if k!='op'})
                    reply=session.dispatch(dict(op='structure',revision=cmd['revision'],key=cmd['key'],x=x,z=z))
                    if reply['ok']:
                        reply['items']=session.dispatch({'op':'list'})['items']
                        try:
                            self.views[key].publish(reply)
                        except (OSError,ValueError,RuntimeError,KeyError):
                            reply['viewError']=True
                except RuntimeError as err:
                    reply=dict(session.dispatch(dict(op='status')),op='structure',ok=False,error=str(err).split(' ',1)[0])
            else:
                reply = self.views[key].stroke(cmd) if cmd.get('op')=='stroke' else session.dispatch(cmd)
                try:
                    if reply.get('ok') and cmd.get('op') in ('resource','structure','move','remove','undo','reopen'):
                        reply['items']=session.dispatch({'op':'list'})['items']
                    self.views[key].publish(reply,refresh=cmd.get('op')=='list' and 'revision' in cmd)
                except (OSError,ValueError,RuntimeError,KeyError):
                    reply['viewError'] = True
            if reply['ok'] and reply['op'] in ('list','save','reopen'):
                reply['designs']=self.designs.rows()
                reply['title']=session.project.name
                if session.project._saved:
                    reply['currentDesign']=session.project._saved[1]
                elif key=='custom' and self.custom_key:
                    reply['currentDesign']=self.custom_key
                reply['canChoose']=not session.dirty or (session._saved is None and not session._token)
            if reply['ok'] and reply['op']=='save':
                print('Proyecto guardado',session.project._saved[0],flush=True)
        except (OSError,ValueError,RuntimeError,KeyError,TypeError,RecursionError,zlib.error):
            reply = dict(ok=False,error='EDITOR_IO')
        response = self.box/f'reply-{n}.json'
        with tempfile.NamedTemporaryFile(dir=self.box,delete=False) as out:
            out.write(json.dumps(reply,allow_nan=False,ensure_ascii=False).encode())
        temp = Path(out.name)
        try:
            os.link(temp,response)
        finally:
            temp.unlink(missing_ok=True)
        self.counter = n
        return True
