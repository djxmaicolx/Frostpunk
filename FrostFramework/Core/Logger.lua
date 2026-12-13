
local type, pcall, error, tostring = type, pcall, error, tostring
local select = select
local getfenv, setfenv, setmetatable = getfenv, setfenv, setmetatable
local concat, sub, match, len = table.concat, string.sub, string.match, string.len
local fallback = print
local core = FFCore
if type(core) ~= "table" then error("FrostLogger: Core unavailable", 0) end

local logger = { version = "0.0.2-l3b.1" }
local BRIDGE_VERSION = "0.1.4-l3b.1"
local LIMIT = {
    frame = 4096, body = 3072, startup_records = 64, startup_bytes = 65536,
    output_bytes = 65536, output_records = 256, nonessential_bytes = 524288,
    file_bytes = 16777216, reserve = 65536, timeout_ms = 20000
}
local MAX_COUNT = 9007199254740991
local requested = type(FFBootstrapOptions) == "table"
    and FFBootstrapOptions.native_logger == true
local state = {
    requested = requested, registered = false, healthy = false,
    stage = requested and "WAITING" or "DISABLED", seq = 0, bytes = 0,
    startup = {}, startup_bytes = 0, startup_ordinal = 0,
    lost_records = 0, lost_bytes = 0, startup_open = requested,
    startup_coverage = requested and "COMPLETE" or "NOT_CAPTURED"
}
local operation
local reportFallbackFailure

local function fallbackText(destination,text)
    if type(destination)~="function" then return end
    local ok=pcall(destination,text)
    if not ok and not state.fallback_failed then
        state.fallback_failed=true
        if reportFallbackFailure then pcall(reportFallbackFailure) end
    end
end

local function safeFallback(text)
    fallbackText(fallback,text)
end

local function safeString(value)
    if type(value) == "string" then return value, true end
    local ok, text = pcall(tostring, value)
    if ok and type(text) == "string" then return text, true end
    return "", false
end

local function validGuid(value)
    if type(value) ~= "string" or len(value) ~= 36 then return false end
    local a,b,c,d,e = match(value,
        "^([0-9A-F]+)%-([0-9A-F]+)%-([0-9A-F]+)%-([0-9A-F]+)%-([0-9A-F]+)$")
    return a ~= nil and len(a)==8 and len(b)==4 and len(c)==4
        and len(d)==4 and len(e)==12
end
logger.isGuid = validGuid

local function validAtom(value, maximum)
    return type(value)=="string" and len(value)<=maximum
        and not string.find(value, "[%z\009\010\013]")
end

local function fail(reason)
    if state.stage == "FAILED" then return false end
    state.stage, state.healthy, state.reason = "FAILED", false, reason
    state.writer = nil
    safeFallback("[FFLOG] TRANSPORT_FAILED: " .. reason)
    return false
end

local function fieldsBody(fields)
    local out = {}
    for i=1,#fields do
        local item = fields[i]
        local value = type(item[2])=="number" and string.format("%.0f",item[2]) or item[2]
        if not validAtom(item[1],64) or not validAtom(value,512) then
            error("Invalid structured event field",0)
        end
        out[i] = item[1] .. "\t" .. value
    end
    return concat(out,"\n")
end

local function saturatingAdd(obj, field, amount)
    if amount > MAX_COUNT - obj[field] then
        obj[field], obj.counts_saturated = MAX_COUNT, true
    else obj[field] = obj[field] + amount end
end

local function snapshot(channel,event,session,rid,phase,text,complete,structured)
    if not validAtom(event,64) or not validAtom(phase,32)
        or (session~="-" and not validGuid(session))
        or (rid~="-" and not validGuid(rid)) then error("Invalid event identity",0) end
    local original = complete and len(text) or nil
    if structured and len(text)>LIMIT.body then error("Structured event too large",0) end
    local body = sub(text,1,LIMIT.body)
    return { channel=channel,event=event,session=session,request=rid,phase=phase,
        body=body, original=original,
        text_state=not complete and "UNAVAILABLE" or (len(body)<original and "TRUNCATED" or "COMPLETE"),
        origin="LIVE", producer=core, producer_logger=logger,
        bridge_producer=(event=="READY" or event=="VERSION") and FFBridgeV01 or nil }
end

local function serialize(record,nextseq)
    local header = concat({"FFMSG/1",state.config.run,string.format("%.0f",nextseq),
        record.channel,record.event,record.session,record.request,record.origin,
        record.phase,record.text_state,tostring(len(record.body)),
        record.original and tostring(record.original) or "-"},"\t") .. "\n"
    if len(header)>1024 then error("Event header too large",0) end
    local payload = header .. record.body
    if len(payload)<1 or len(payload)>LIMIT.frame then error("Event payload too large",0) end
    local physical = len("FROSTLOGGER_FRAME_V1: " .. tostring(len(payload)) .. ":")
        + 2*len(payload) + 1
    return payload,physical
end

local function omitted(record)
    if operation then
        if record.channel=="OUTPUT" then
            saturatingAdd(operation,"omitted_records",1)
            saturatingAdd(operation,"omitted_bytes",record.original or 0)
        else saturatingAdd(operation,"diagnostic_omitted_records",1) end
    end
end

local function sameIdentity()
    local ok,same=pcall(function()
        return FFCore==core and core.get("Logger")==logger
            and (not state.bound or (core.ready==true and FFBridgeV01==state.bridge
                and (type(state.bridge)~="table" or state.bridge.session==state.bridge_session)))
    end)
    return ok and same
end

local function writeRecord(record,essential)
    if state.stage~="REGISTERING" and state.stage~="ACTIVE" then return false end
    if not sameIdentity() then return fail("Core, Logger or Bridge identity changed") end
    if state.seq>=MAX_COUNT then return fail("Sequence exhausted") end
    local ok,payload,physical = pcall(serialize,record,state.seq+1)
    if not ok then return fail("Event serialization failed") end
    if not essential then
        if state.bytes+physical>LIMIT.file_bytes-LIMIT.reserve
            or (operation and operation.nonessential_bytes+physical>LIMIT.nonessential_bytes) then
            omitted(record)
            return true,"OMITTED"
        end
    elseif state.bytes+physical>LIMIT.file_bytes then return fail("File quota exhausted") end
    state.seq, state.bytes = state.seq+1, state.bytes+physical
    if operation and not essential then
        operation.nonessential_bytes = operation.nonessential_bytes+physical
    end
    local wrote,result = pcall(state.writer,payload)
    if not wrote or result~=true then return fail("Native writer failed") end
    return true,"WRITTEN"
end

local function retain(record)
    if state.startup_ordinal>=MAX_COUNT then return fail("Startup ordinal exhausted") end
    state.startup_ordinal = state.startup_ordinal+1
    local size = len(record.body)+len(record.event)+len(record.phase)+len(record.channel)
        +len(record.session)+len(record.request)+32
    if #state.startup>=LIMIT.startup_records or state.startup_bytes+size>LIMIT.startup_bytes then
        if state.lost_records>=MAX_COUNT or state.lost_bytes>MAX_COUNT-size then
            return fail("Startup loss counter exhausted")
        end
        state.lost_records = state.lost_records+1
        state.lost_bytes = state.lost_bytes+size
        state.startup_coverage = "PARTIAL"
        return true
    end
    record.origin = "STARTUP:" .. tostring(state.startup_ordinal)
    state.startup[#state.startup+1] = record
    state.startup_bytes = state.startup_bytes+size
    return true
end

local function deliver(record,essential)
    if not requested then return true end
    if state.stage=="WAITING" and state.startup_open then return retain(record) end
    return writeRecord(record,essential)
end

local function protectedEvent(channel,event,session,rid,phase,content,structured,essential,legacy)
    local ok,result = pcall(function()
        local text,complete
        if structured then text,complete=fieldsBody(content),true
        else text,complete=safeString(content) end
        local rec=snapshot(channel,event,session or "-",rid or "-",phase,text,complete,structured)
        return deliver(rec,essential)
    end)
    if not ok then result=fail("Event preparation failed") end
    if legacy then safeFallback(legacy) end
    return result==true
end

reportFallbackFailure=function()
    if state.stage=="FAILED" or not requested then return end
    protectedEvent("DIAGNOSTIC","LOG",operation and operation.session or nil,
        operation and operation.id or nil,"TRANSPORT","Legacy print fallback failed",false,false,nil)
end

function logger.control(event,session,rid,phase,fields,legacy)
    return protectedEvent("PROTOCOL",event,session,rid,phase,fields,true,true,legacy)
end

function logger.diagnostic(event,session,rid,phase,message,legacy,essential)

    if event=="TRANSPORT_FAILED" and state.stage=="FAILED" then return false end
    return protectedEvent("DIAGNOSTIC",event,session,rid,phase,message,false,essential~=false,legacy)
end

function logger.protocolError(session,rid,phase,message,unavailable)
    local text,complete="",false
    if not unavailable then text,complete=safeString(message) end
    local legacy="[FFBRIDGE] ERROR "..session.." "..rid.." "
        ..(complete and text or "[error text unavailable]")
    local ok,result=pcall(function()
        return deliver(snapshot("PROTOCOL","ERROR",session,rid,phase,text,complete,false),true)
    end)
    if not ok then result=fail("Error event preparation failed") end
    safeFallback(legacy)
    return result==true
end

function logger.nativeStatus()
    local c=state.config or {}
    if state.stage=="ACTIVE" and not sameIdentity() then fail("Core, Logger or Bridge identity changed") end
    return { requested=requested,registered=state.registered,healthy=state.healthy,
        run=c.run,pid=c.pid,process_start=c.process_start,build_id=c.build_id,
        startup_coverage=state.startup_coverage,output_scope="COMMAND_ENV",
        reason=state.reason,stage=state.stage,bytes=state.bytes,seq=state.seq,
        fallback_healthy=not state.fallback_failed }
end

function logger.canProcess()
    if not requested then return true end
    local s=logger.nativeStatus()
    if not s.registered or not s.healthy then return false,s.reason or "Native registration pending" end
    if state.bytes+LIMIT.reserve>LIMIT.file_bytes then
        fail("Control reserve unavailable")
        return false,"Control reserve unavailable"
    end
    return true
end

local function bridgeLive()
    local b=FFBridgeV01
    local h=core.get("HookManager")
    return core.ready==true and FFCore==core and core.get("Logger")==logger
        and type(b)=="table" and b.version==BRIDGE_VERSION and b.active==true and validGuid(b.session)
        and type(b.hook)=="function" and LuaGameDelegate==b.delegate
        and LuaGameDelegate.OnTick==b.hook and type(h)=="table"
        and h.owns("FrostBridge",b.hook), b
end

function logger.connectionFields(nonce)
    local live,b=bridgeLive()
    local c=state.config or {}
    local out={}
    if nonce then out[#out+1]={"nonce",nonce} end
    out[#out+1]={"pid",c.pid or "-"}
    out[#out+1]={"process_start",c.process_start or "-"}
    out[#out+1]={"build_id",c.build_id or "-"}
    out[#out+1]={"core_ready",core.ready==true and "1" or "0"}
    out[#out+1]={"bridge_active",type(b)=="table" and b.active==true and "1" or "0"}
    out[#out+1]={"hook_owned",live and "1" or "0"}
    out[#out+1]={"startup_coverage",state.startup_coverage}
    out[#out+1]={"output_scope","COMMAND_ENV"}
    return out,live
end

function logger.versionFields()
    return {{"core_version",core.version},{"logger_version",logger.version},
        {"bridge_version",BRIDGE_VERSION},{"schema","FFMSG/1"},
        {"build_id",state.config and state.config.build_id or string.rep("0",64)}}
end

function logger.registerNative(write,config)
    if not requested then return false,"Native profile was not requested" end
    if type(write)~="function" or type(config)~="table" then return false,"Invalid registration arguments" end
    if state.stage=="ACTIVE" then
        if not sameIdentity() then
            fail("Core, Logger or Bridge identity changed")
            return false,state.reason
        end
        local c=state.config
        if state.writer==write and c.run==config.run and c.pid==config.pid
            and c.process_start==config.process_start and c.image_sha256==config.image_sha256
            and c.build_id==config.build_id and c.profile==config.profile then
            local live,b=bridgeLive(); return true,live and b.session or "-"
        end
        return false,"Another native instance is registered"
    end
    if state.stage~="WAITING" then return false,state.reason or "Registration cannot restart" end
    if FFCore~=core or core.ready~=true or core.get("Logger")~=logger then return false,"Core identity mismatch" end
    if not validGuid(config.run) or not validAtom(config.process_start,128)
        or len(config.process_start)==0 or type(config.pid)~="string"
        or not match(config.pid,"^[1-9][0-9]*$") or len(config.pid)>12
        or not validAtom(config.image_sha256,64) or len(config.image_sha256)~=64
        or not match(config.image_sha256,"^[0-9a-f]+$")
        or not validAtom(config.build_id,64) or len(config.build_id)~=64
        or not match(config.build_id,"^[0-9a-f]+$") or config.profile~="NATIVE" then
        return false,"Invalid native identity"
    end
    state.config={run=config.run,pid=config.pid,process_start=config.process_start,
        image_sha256=config.image_sha256,build_id=config.build_id,profile="NATIVE"}
    state.writer,state.stage=write,"REGISTERING"
    local b=FFBridgeV01
    state.bound,state.bridge,state.bridge_session=true,b,type(b)=="table" and b.session or nil
    local fields={{"pid",config.pid},{"process_start",config.process_start},
        {"image_sha256",config.image_sha256},{"build_id",config.build_id},
        {"core_version",core.version},{"logger_version",logger.version},
        {"bridge_version",type(b)=="table" and b.version or "-"},{"profile","NATIVE"},
        {"frame_max",LIMIT.frame},{"body_max",LIMIT.body},
        {"startup_records_max",LIMIT.startup_records},{"startup_bytes_max",LIMIT.startup_bytes},
        {"output_bytes_max",LIMIT.output_bytes},{"output_records_max",LIMIT.output_records},
        {"nonessential_physical_bytes_max",LIMIT.nonessential_bytes},
        {"file_bytes_max",LIMIT.file_bytes},{"control_reserve_bytes",LIMIT.reserve},
        {"client_timeout_ms",LIMIT.timeout_ms}}
    local ok,err=pcall(function()
        if not writeRecord(snapshot("DIAGNOSTIC","REGISTERED","-","-","ATTACH",fieldsBody(fields),true,true),true) then
            error("Native registration write failed",0)
        end
        for i=1,#state.startup do
            local record=state.startup[i]
            if record.producer~=core or record.producer_logger~=logger then error("Startup producer changed",0) end
            if record.bridge_producer and record.bridge_producer.session~=record.session then
                error("Startup session identity changed",0)
            end
            if record.event=="VERSION" then

                record.body=string.gsub(record.body,"build_id\t[0-9a-f]+$","build_id\t"..config.build_id)
                record.original=len(record.body)
            end
            if not writeRecord(record,true) then error("Startup flush failed",0) end
        end
        if state.lost_records>0 then
            local body=fieldsBody({{"lost_records",state.lost_records},{"lost_bytes",state.lost_bytes}})
            if not writeRecord(snapshot("DIAGNOSTIC","STARTUP_GAP","-","-","BOOT",body,true,true),true) then
                error("Startup gap write failed",0)
            end
        end
        state.startup,state.startup_open={},false
        local cfields,live=logger.connectionFields()
        if live then
            if not writeRecord(snapshot("PROTOCOL","ATTACHED",FFBridgeV01.session,"-","ATTACH",
                fieldsBody(cfields),true,true),true) then error("Attachment write failed",0) end
        end
    end)
    if not ok then fail("Registration did not complete"); return false,state.reason end
    if not sameIdentity() then
        fail("Registration identity changed")
        return false,state.reason
    end
    state.stage,state.registered,state.healthy="ACTIVE",true,true
    local live,current=bridgeLive()
    return true,live and current.session or "-"
end

function logger.startRequest(session,rid,action)
    if operation then return false,"Another request is active" end
    local ready,reason=logger.canProcess()
    if not ready then return false,reason end
    operation={session=session,id=rid,action=action,admitted_bytes=0,omitted_bytes=0,
        emitted_records=0,omitted_records=0,diagnostic_omitted_records=0,
        nonessential_bytes=0,counts_saturated=false}
    return true
end

local function outputText(context,text)
    local op=operation
    if not context.active or not op or op.id~=context.id or op.session~=context.session then return end
    local available=LIMIT.output_bytes-op.admitted_bytes
    local rec=snapshot("OUTPUT","PRINT",op.session,op.id,"OUTPUT",text,true,false)
    if op.emitted_records>=LIMIT.output_records or available<=0 then
        omitted(rec); return
    end
    rec.body=sub(rec.body,1,available)
    if len(rec.body)<rec.original then rec.text_state="TRUNCATED" end
    local ok,result=writeRecord(rec,false)
    if ok and result=="WRITTEN" then
        saturatingAdd(op,"admitted_bytes",len(rec.body))
        saturatingAdd(op,"emitted_records",1)
        saturatingAdd(op,"omitted_bytes",rec.original-len(rec.body))
    elseif not ok then omitted(rec) end
end

function logger.runCommand(fn,session,rid)
    if not requested then local ok,result=pcall(fn); return ok,result,true,false,true end
    local old
    local prepared,why=pcall(function() old=getfenv(fn); if type(old)~="table" then error("Invalid command environment",0) end end)
    if not prepared then return false,why,true,false,false end
    local context={active=true,session=session,id=rid,formatting=false,scope_changed=false}
    local originalPrint=old.print
    local function scopeChanged()
        if not context.scope_changed then
            context.scope_changed=true
            logger.diagnostic("OUTPUT_SCOPE_CHANGED",context.session,context.id,"OUTPUT","print was reassigned",nil,false)
        end
    end
    local function scopedPrint(...)
        if not context.active then
            if type(originalPrint)=="function" then pcall(originalPrint,...) end
            return
        end
        local capture=old.print==originalPrint
        if not capture then scopeChanged() end
        if context.formatting then error("FrostLogger: recursive output formatting",0) end
        context.formatting=true
        local arguments={n=select("#",...),...}
        local ok,text=pcall(function()
            local chunks={}
            for i=1,arguments.n do
                local value=tostring(arguments[i])
                if type(value)~="string" then error("FrostLogger: invalid tostring result",0) end
                chunks[i]=value
            end
            return concat(chunks,"\t")
        end)
        context.formatting=false
        if not ok then
            context.conversion_failed=true; context.conversion_error=text
            error(text,0)
        end
        if capture then
            local logged=pcall(outputText,context,text)
            if not logged then fail("Output preparation failed") end
        end
        fallbackText(originalPrint,text)
    end
    local env=setmetatable({}, {
        __index=function(_,key)
            if key=="print" and context.active and old.print==originalPrint then return scopedPrint end
            if key=="print" and context.active and not context.scope_changed then
                scopeChanged()
            end
            return old[key]
        end,
        __newindex=old
    })
    local installed,installerr=pcall(setfenv,fn,env)
    if not installed then
        context.active,context.session,context.id=false,nil,nil
        return false,installerr,true,false,false
    end
    local ok,result=pcall(fn)
    local unavailable=not ok and context.conversion_failed and type(result)~="string"
        and result==context.conversion_error
    context.active,context.session,context.id=false,nil,nil
    context.conversion_error=nil
    local restored=pcall(setfenv,fn,old)
    local verified,actual=pcall(getfenv,fn)
    return ok,result,restored and verified and actual==old,unavailable,true
end

function logger.finishRequest()
    local op=operation
    if not op then return true end
    local result=true
    if requested and (op.omitted_bytes>0 or op.omitted_records>0 or op.diagnostic_omitted_records>0) then
        local fields={{"admitted_bytes",op.admitted_bytes},{"omitted_bytes",op.omitted_bytes},
            {"emitted_records",op.emitted_records},{"omitted_records",op.omitted_records},
            {"diagnostic_omitted_records",op.diagnostic_omitted_records},
            {"counts_saturated",op.counts_saturated and "1" or "0"},
            {"limit_bytes",LIMIT.output_bytes},{"record_limit",LIMIT.output_records},
            {"physical_limit_bytes",LIMIT.nonessential_bytes}}
        result=protectedEvent("DIAGNOSTIC","OUTPUT_TRUNCATED",op.session,op.id,"OUTPUT",fields,true,true,nil)
    end
    operation=nil
    return result
end

function logger.emit(tag,message)
    if type(tag)~="string" or not match(tag,"^[A-Z0-9_]+$") then error("Invalid logger tag",0) end
    local text,complete=safeString(message)
    local rendered="["..tag.."] "..(complete and text or "[text unavailable]")
    logger.diagnostic("LOG",operation and operation.session or nil,operation and operation.id or nil,
        operation and "EXECUTE" or (state.stage=="WAITING" and "BOOT" or "TRANSPORT"),rendered,rendered,false)
end
function logger.write(level,component,message)
    local a=safeString(level); local b=safeString(component); local c=safeString(message)
    logger.emit("FFLOG",a.." "..b..": "..c)
end
function logger.info(component,message) logger.write("INFO",component,message) end
function logger.warn(component,message) logger.write("WARN",component,message) end
function logger.error(component,message) logger.write("ERROR",component,message) end

core.register("Logger",logger)
