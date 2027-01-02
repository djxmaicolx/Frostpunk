-- FrostBehaviors/1. No se entrega el entorno del host a los programas.
local function copy(t,depth)
    if type(t)~='table' then return t end
    assert((depth or 0)<32,'depth')
    local r=setmetatable({},getmetatable(t))
    for k,v in pairs(t) do r[k]=copy(v,(depth or 0)+1) end
    return r
end
local function sorted(t)
    local a={}
    for k in pairs(t) do a[#a+1]=k end
    table.sort(a)
    return a
end
local function text(v,n)
    assert(type(v)=='string' and #v<=(n or 96) and #v>0 and utf8.len(v),'text')
    return v
end
local function number(v,min,max)
    assert(type(v)=='number' and v>=min and v<=max,'number outside range')
    return v
end
local function compile(source,label)
    local chunk,err=load(source,label,'t',{})
    assert(chunk,err)
    return function(env)
        debug.setupvalue(chunk,1,env)
        return chunk()
    end
end
local function guarded(fn,...)
    local budget=0
    debug.sethook(function()
        budget=budget+1
        if budget>=400 then debug.sethook() error('instruction limit',0) end
    end,'',1000)
    local ok,r=pcall(fn,...)
    debug.sethook()
    if not ok then
        local msg=type(r)=='string' and r or 'behavior error'
        if #msg>512 or not utf8.len(msg) then msg='invalid diagnostic' end
        return nil,msg
    end
    return r
end
local fields={e=true,city=true,game=true,global=true,resources=true}
local function path(s)
    local scope,key=string.match(text(s),'^(%a+)%.([%w_]+)$')
    if not scope then scope,key='e',string.match(s,'^[%w_]+$') end
    assert(fields[scope] and key,'unknown field '..s)
    return scope,key
end
local function list(a)
    assert(type(a)=='table' and (#a>0 or not next(a)),'expected list')
    return a
end
local function prepare(mod)
    local b=mod.behavior
    assert(type(b)=='table' and b.api==1,'API version')
    number(b.version,1,1000000)
    assert(b.version%1==0,'version')
    local m={id=text(mod.id),b=b,byID={},handlers={},match={[text(b.template)]=true},
        interval=number(b.interval or 1,1,14400)}
    text(b.component)
    for _,name in ipairs(list(b.templates or {})) do m.match[text(name)]=true end
    for _,k in ipairs({'defaults','city','game','global','resources'}) do
        assert(type(b[k] or {})=='table' and not getmetatable(b[k]),'object '..k)
    end
    number(b.priority or 0,-100000,100000)
    if b.observe then
        for _,name in ipairs(list(b.observe)) do text(name) end
    end
    if b.panel then
        text(b.panel.title,160)
        local lines,buttons=list(b.panel.lines or {}),list(b.panel.buttons or {})
        assert(#lines<=24 and #buttons<=12,'panel limit')
        for _,line in ipairs(lines) do
            for key in string.gmatch(text(line,256),'{(.-)}') do path(key) end
        end
        for _,button in ipairs(buttons) do
            local ev=text(button.event)
            assert(ev~='tick' and ev~='create' and ev~='remove' and ev~='migrate','reserved button')
            text(button.label)
        end
    end
    local nodes=list(b.nodes or {})
    for _,n in ipairs(nodes) do
        local id=text(n.id)
        assert(not m.byID[id],'duplicate node '..id)
        m.byID[id]=n
        local op=n.op
        if op=='on' then
            local event=text(n.event)
            assert(not m.handlers[event],'duplicate event '..event)
            m.handlers[event]=id
        elseif op=='call' then text(n.event)
        else
            if op=='set' or op=='add' or op=='mul' then n.scope,n.field=path(n.key)
            elseif op=='after' or op=='publish' then text(n.event)
            else assert(op=='transition' or op=='if' or op=='repeat' or op=='spend' or op=='emit' or op=='notify','unknown node '..id) end
            n.eval=compile('return ('..text(n.value,4096)..')','@node/'..id)
        end
    end
    for _,n in ipairs(nodes) do
        for _,k in ipairs({'next','otherwise','body'}) do
            if n[k]=='' then n[k]=nil end
            assert(not n[k] or m.byID[n[k]],'missing link '..n.id)
        end
        if n.op=='call' then assert(m.handlers[n.event],'missing function '..n.event) end
    end
    if b.script and b.script~='' then m.script=compile(text(b.script,65536),'@'..m.id) end
    return m
end
local function graph(m,env,id,depth)
    assert(depth<24,'call depth')
    while id do
        local n=m.byID[id]
        id=n.next
        local op=n.op
        if op=='call' then graph(m,env,m.handlers[n.event],depth+1)
        elseif op~='on' then
            local v=n.eval(env)
            if op=='if' or op=='spend' then
                if op=='spend' then v=env.api.spend(v) end
                if not v then id=n.otherwise end
            elseif op=='emit' then env.api.emit(v)
            elseif op=='notify' then env.api.notify(v)
            elseif op=='after' then env.api.after(v,n.event)
            elseif op=='publish' then env.api.publish(n.event,v)
            elseif op=='transition' then env.api.transition(v)
            elseif op=='repeat' then
                for _=1,number(v,0,256) do graph(m,env,n.body,depth+1) end
            else
                local t,k=env[n.scope],n.field
                if op=='add' then v=t[k]+v elseif op=='mul' then v=t[k]*v end
                t[k]=v
            end
        end
    end
end
local function render(panel,env)
    local p={id=env.id,mod=env.mod,title=panel.title,lines=array(),buttons=panel.buttons or array()}
    for _,line in ipairs(panel.lines or {}) do
        p.lines[#p.lines+1]=string.gsub(line,'{(.-)}',function(s)
            local a,k=path(s)
            local v=env[a][k]
            return v==nil and '?' or tostring(v)
        end)
    end
    return p
end
local function scopes(m,s,id)
    return {mod=m.id,id=id,e=s.entities[id].e,city=s.city,global=s.global,game=s.game,resources=s.resources}
end
-- Cada mod calcula un candidato independiente. Sólo publicar eventos, gastos
-- y estado tras comprobar que el candidato se puede volver a cargar.
local function advance(m,old,input,elapsed,balance,cap,incoming,busy)
    local b=m.b
    local s=old and copy(old) or {version=b.version,entities={},serial=0,time=0,
        global=copy(b.global or {}),city=copy(b.city or {}),game=copy(b.game or {}),resources=copy(b.resources or {})}
    if input.globals and input.globals[m.id] then s.global=copy(input.globals[m.id]) end
    if input.games and input.games[m.id] then s.game=copy(input.games[m.id]) end
    assert(s.version<=b.version,'save version newer than mod')
    local output={spend=0,panels=array(),messages=array(),events=array(),outbox=array(),state=s}
    local queue=array()
    local function send(id,name,data)
        assert(#queue<1024,'event limit')
        queue[#queue+1]={id=id,event=text(name),data=data}
    end
    local function attach(id,template,native)
        assert(not s.entities[id],'duplicate entity')
        s.entities[id]={template=template,e=copy(b.defaults or {}),native=native,next=s.time+m.interval,timers=array()}
        send(id,'create')
    end
    local world={}
    for k,v in pairs(input) do if type(v)~='table' then world[k]=v end end
    local live={}
    if input.entities then
        for _,obj in ipairs(input.entities) do
            if m.match[obj.template] then
                local id=text(obj.id)
                assert(not live[id] and id:sub(1,1)~='@','native identity')
                live[id]=obj
            end
        end
    end
    if m.match['$city'] then live['$city']={template='$city'} end
    for _,id in ipairs(sorted(s.entities)) do
        local ent=s.entities[id]
        if ent.native and input.entities and not live[id] then send(id,'remove')
        elseif s.version<b.version then send(id,'migrate',s.version) end
    end
    s.version=b.version
    for _,id in ipairs(sorted(live)) do
        if not s.entities[id] then attach(id,live[id].template,true)
        else assert(s.entities[id].template==live[id].template,'template changed') end
    end
    local function broadcast(name,data)
        for _,id in ipairs(sorted(s.entities)) do send(id,name,copy(data)) end
    end
    for _,msg in ipairs(incoming) do broadcast('message:'..msg.event,msg) end
    -- Las observaciones pertenecen al adaptador. No deducir tasas a partir del reloj de pared.
    local changes={}
    s.observed=s.observed or {}
    for _,k in ipairs({'temperature','weatherIndex','coal','wood','steel','rawFood','foodRations','steamCores','paused','scenario'}) do
        if world[k]~=nil then
            local before=s.observed[k]
            if before~=nil and before~=world[k] then
                changes[#changes+1]={key=k,before=before,after=world[k]}
            end
            s.observed[k]=world[k]
        end
    end
    if b.observe then
        for _,change in ipairs(changes) do
            for _,name in ipairs(b.observe) do
                if name==change.key then broadcast('world:'..name,change) end
            end
        end
    end
    if input.action and input.action.mod==m.id then
        local a=input.action
        for _,btn in ipairs((b.panel or {}).buttons or {}) do
            if btn.event==a.event and s.entities[a.id] then send(a.id,a.event) break end
        end
    end
    local index=1
    local function drain()
        while index<=#queue do
            local msg=queue[index]
            index=index+1
            local id=msg.id
            local ent=s.entities[id]
            if ent then
                local env=scopes(m,s,id)
                local api={world=copy(world),native=copy(live[id] or {}),template=ent.template,time=s.time}
                api.world.coal=balance-output.spend
                if output.change then
                    local c=output.change
                    api.world[c.name]=input[c.name]+c.delta
                end
                function api.component(name,defaults,key)
                    local obj=assert(s.entities[key or id],'missing entity')
                    text(name)
                    if name==b.component then return obj.e end
                    obj.components=obj.components or {}
                    if not obj.components[name] then
                        assert(type(defaults or {})=='table','component defaults')
                        obj.components[name]=copy(defaults or {})
                    end
                    return obj.components[name]
                end
                function api.transition(name)
                    text(name,64)
                    local before=ent.e.state
                    if before~=name then
                        ent.e.state=name
                        send(id,'transition',{before=before,after=name})
                    end
                end
                function api.find(key) return s.entities[key] and s.entities[key].e end
                function api.list() return sorted(s.entities) end
                function api.create(template)
                    s.serial=s.serial+1
                    local key='@'..s.serial
                    attach(key,text(template),false)
                    return key
                end
                function api.remove(key)
                    assert(s.entities[key] and not s.entities[key].native,'virtual entities only')
                    send(key,'remove')
                end
                function api.emit(name,data)
                    assert(name~='remove' and name~='create' and name~='tick' and name~='migrate','reserved event')
                    send(id,name,data)
                end
                function api.publish(name,data)
                    assert(#output.outbox<32,'message limit')
                    output.outbox[#output.outbox+1]={from=m.id,event=text(name,60),data=decode(encode(data or {},4096))}
                end
                function api.after(minutes,name,data)
                    assert(#ent.timers<64 and name~='remove' and name~='create' and name~='tick' and name~='migrate','timer')
                    s.timerSerial=(s.timerSerial or 0)+1
                    table.insert(ent.timers,{at=s.time+number(minutes,1,5256000),event=text(name),data=data,token=s.timerSerial})
                    return s.timerSerial
                end
                function api.cancel(token)
                    assert(type(token)=='number','timer token')
                    for i,t in ipairs(ent.timers) do
                        if t.token==token then table.remove(ent.timers,i) return true end
                    end
                    return false
                end
                function api.notify(message)
                    assert(#output.messages<64,'notification limit')
                    output.messages[#output.messages+1]=text(message,512)
                end
                -- Una sola mutación nativa por paso. Una transacción parcial de
                -- dos recursos no se podría deshacer con seguridad.
                function api.change(name,delta)
                    local allowed={coal=true,wood=true,steel=true,steamCores=true,rawFood=true,foodRations=true}
                    assert(allowed[name],'unknown stock')
                    assert(type(delta)=='number' and delta%1==0 and delta~=0 and math.abs(delta)<=50,'stock delta')
                    if name=='steamCores' and delta~=1 and delta~=5 then return false end
                    local current=input[name]
                    if busy or output.change or output.spend>0 or not input.canSpend or input.canChange==false or not current then return false end
                    local target=current+delta
                    local capacity=input[name..'Capacity'] or 0
                    if target<0 or target>1000000 or delta>0 and capacity>0 and target>capacity then return false end
                    output.change={name=name,delta=delta}
                    api.world[name]=target
                    return true
                end
                function api.spend(amount)
                    number(amount,0,50)
                    assert(amount%1==0,'integer coal')
                    if amount==0 then return true end
                    if output.change or not input.canSpend or output.spend+amount>math.min(balance,cap) then return false end
                    output.spend=output.spend+amount
                    api.world.coal=balance-output.spend
                    return true
                end
                function api.heat() return false,'unavailable' end
                env.api,env.event,env.data,env.dt=api,msg.event,msg.data,msg.event=='tick' and m.interval or 0
                env.math={abs=math.abs,max=math.max,min=math.min,floor=math.floor,ceil=math.ceil,sqrt=math.sqrt,
                    sin=math.sin,cos=math.cos,pi=math.pi,exp=math.exp,log=math.log}
                env.pairs,env.ipairs,env.type,env.tonumber,env.tostring,env.assert=pairs,ipairs,type,tonumber,tostring,assert
                graph(m,env,m.handlers[msg.event],0)
                if m.script then m.script(env) end
                if #output.events<128 then output.events[#output.events+1]={mod=m.id,id=id,event=msg.event,time=s.time} end
                if msg.event=='remove' then s.entities[id]=nil end
            end
        end
    end
    drain()
    local stop=s.time+elapsed
    while s.time<stop do
        local nextTime=stop
        for _,ent in pairs(s.entities) do
            nextTime=math.min(nextTime,ent.next)
            for _,t in ipairs(ent.timers) do nextTime=math.min(nextTime,t.at) end
        end
        assert(nextTime>s.time,'invalid timer')
        s.time=nextTime
        for _,id in ipairs(sorted(s.entities)) do
            local ent=s.entities[id]
            local keep=array()
            for _,t in ipairs(ent.timers) do
                if t.at<=nextTime then send(id,t.event,t.data) else keep[#keep+1]=t end
            end
            ent.timers=keep
            if ent.next<=nextTime then send(id,'tick') ent.next=ent.next+m.interval end
        end
        drain()
    end
    if b.panel then
        for _,id in ipairs(sorted(s.entities)) do
            output.panels[#output.panels+1]=render(b.panel,scopes(m,s,id))
        end
    end
    encode(output,196608)
    return output
end
local mods,state,lastPanels,invalid={},nil,{},array()
-- El adaptador recibe el índice original de lastPanels. Una ficha nativa
-- nunca se duplica como ventana auxiliar ni cambia el destino de un botón.
local sheetOwner
local function configurePanels()
    if not presentPanel then return end
    local other,lines,buttons=false,0,0
    for _,m in ipairs(mods) do
        local b=m.b
        if b.building and b.building.sheet then
            assert(not sheetOwner and b.panel,'sheet owner')
            sheetOwner=m.id
            lines,buttons=#(b.panel.lines or {}),#(b.panel.buttons or {})
            assert(lines>=1 and lines<=4 and buttons<=2,'sheet shape')
        elseif b.panel then other=true end
    end
    presentPanel(-1,other,lines,buttons)
end
local function present(out,input)
    if not presentPanel then return end
    local regular,active,values={},0,{}
    local id,model='',''
    for i,p in ipairs(out.panels) do
        if p.mod~=sheetOwner then
            regular[#regular+1]=i
        elseif p.id==input.selectedId then
            local ent=out.state.mods[p.mod].entities[p.id]
            if ent and ent.native then
                active,id,model=i,p.id,ent.template
                for _,line in ipairs(p.lines) do values[#values+1]=line end
                for _,button in ipairs(p.buttons) do values[#values+1]=button.label end
            end
        end
    end
    presentPanel(0,#regular,out.errors[1] or out.messages[1] or '',out.spend,out.change,
        active,id,model,table.unpack(values))
    for position,i in ipairs(regular) do
        local p=out.panels[i]
        local labels={}
        for j,b in ipairs(p.buttons) do labels[j]=b.label end
        presentPanel(position,p.title,table.concat(p.lines,'\r\n'),p.id,i,table.unpack(labels))
    end
end
local function step(input)
    local start=millis()
    local now=number(input.minutes,0,1e12)
    local city=text(input.city)
    if input.restore and input.restore.state then
        local saved=input.restore.state
        input.restore=saved.state or saved
    end
    if input.prior and input.prior.state then
        input.globals={}
        for name,value in pairs(input.prior.state.mods) do input.globals[name]=value.global end
    end
    if input.click then
        local panel=lastPanels[input.click.panel]
        local button=panel and panel.buttons[input.click.button]
        if button and panel.id==input.click.id then
            input.action={mod=panel.mod,id=panel.id,event=button.event}
        end
    end
    local prev=input.restore or state or {api=1,city=city,minutes=now,mods={}}
    assert(prev.api==1 and prev.city==city and prev.minutes<=now,'city or timeline mismatch')
    local candidate={api=1,city=city,minutes=now,mods={},pending=array()}
    local out={panels=array(),messages=array(),errors=array(),events=array(),spend=0,state=candidate,profile={}}
    for _,err in ipairs(invalid) do table.insert(out.errors,err) end
    for _,m in ipairs(mods) do
        local t=millis()
        local result,err=guarded(advance,m,prev.mods[m.id],input,input.restore and 0 or now-prev.minutes,
            (input.coal or 0)-out.spend,out.change and 0 or 50-out.spend,prev.pending or {},out.change or out.spend>0)
        out.profile[m.id]=millis()-t
        if not result then
            candidate.mods[m.id]=prev.mods[m.id]
            out.errors[#out.errors+1]=m.id..': '..err
        else
            candidate.mods[m.id]=result.state
            out.spend=out.spend+result.spend
            out.change=out.change or result.change
            for _,key in ipairs({'panels','messages','events'}) do
                for _,v in ipairs(result[key]) do table.insert(out[key],v) end
            end
            for _,v in ipairs(result.outbox) do table.insert(candidate.pending,v) end
        end
    end
    out.ms=millis()-start
    local json=encode(out,2097152)
    present(out,input)
    state,lastPanels=candidate,out.panels
    return json
end
-- La metatabla del tipo string tampoco debe revelar string.dump, rep o pack.
local safeStrings={}
for _,k in ipairs({'byte','len','lower','upper','sub'}) do safeStrings[k]=string[k] end
getmetatable('').__index=safeStrings
return function(raw,init)
    local input=decode(raw)
    if not init then return step(input) end
    local result={errors=array(),results=array()}
    local items=input.mods or {{id='preview',behavior=input.behavior}}
    local seen={}
    for _,mod in ipairs(items) do
        local m,err=guarded(prepare,mod)
        if not m then table.insert(result.errors,tostring(mod.id)..': '..err)
        elseif seen[m.id] then table.insert(result.errors,'duplicate mod '..m.id)
        else mods[#mods+1]=m seen[m.id]=true end
    end
    if input.frames then
        if #result.errors==0 then
            for _,frame in ipairs(input.frames) do
                local ok,v=pcall(step,frame)
                if not ok then table.insert(result.errors,tostring(v)) break end
                result.results[#result.results+1]=decode(v)
            end
        end
    elseif #mods>0 then
        invalid=result.errors
        configurePanels()
        return 'OK'
    end
    return encode(result,8388608)
end
