-- JSON estricto. Nunca interpretar datos de partidas como código.
local arrayMT={}
local function array() return setmetatable({},arrayMT) end
local function decode(s)
    local i=1
    local function ws() i=assert(string.match(s,'^[ \r\n\t]*()',i)) end
    local function take(c)
        ws()
        if s:sub(i,i)==c then i=i+1 return true end
    end
    local function hex()
        local h=assert(string.match(s,'^%x%x%x%x',i),'unicode')
        i=i+4
        return tonumber(h,16)
    end
    local escapes={n='\n',r='\r',t='\t',f='\f',b='\b',['/']='/', ['"']='"',['\\']='\\'}
    local function quoted()
        assert(take('"'),'string')
        local a={}
        while true do
            local j=assert(string.find(s,'["\\%z\1-\31]',i),'unclosed string')
            a[#a+1]=s:sub(i,j-1)
            local c=s:sub(j,j)
            i=j+1
            if c=='"' then return table.concat(a) end
            assert(c=='\\','escape')
            c=s:sub(i,i)
            i=i+1
            if c=='u' then
                local n=hex()
                if n>=0xd800 and n<=0xdbff then
                    assert(s:sub(i,i+1)=='\\u','surrogate')
                    i=i+2
                    local low=hex()
                    assert(low>=0xdc00 and low<=0xdfff,'surrogate')
                    n=(n-0xd800)*1024+low-0xdc00+65536
                end
                assert(n<0xd800 or n>0xdfff,'surrogate')
                a[#a+1]=utf8.char(n)
            else a[#a+1]=assert(escapes[c],'escape') end
        end
    end
    local function parse(depth)
        assert(depth<=32,'depth')
        if take('{') then
            local o={}
            if take('}') then return o end
            repeat
                local key=quoted()
                assert(take(':') and o[key]==nil,'object')
                o[key]=parse(depth+1)
            until not take(',')
            assert(take('}'),'object end')
            return o
        elseif take('[') then
            local a=array()
            if take(']') then return a end
            repeat a[#a+1]=parse(depth+1) until not take(',')
            assert(take(']'),'array end')
            return a
        elseif s:sub(i,i)=='"' then return quoted()
        elseif s:sub(i,i+3)=='true' then i=i+4 return true
        elseif s:sub(i,i+4)=='false' then i=i+5 return false
        else
            local num=assert(string.match(s,'^%-?%d+%.?%d*[eE]?[+-]?%d*',i),'number')
            i=i+#num
            local n=assert(tonumber(num),'number')
            assert(math.abs(n)~=math.huge,'finite')
            return n
        end
    end
    assert(utf8.len(s),'UTF-8')
    local value=parse(0)
    ws()
    assert(i>#s,'trailing data')
    return value
end
local function quote(v)
    assert(utf8.len(v),'UTF-8')
    return '"'..string.gsub(v,'[%z\1-\31"\\]',function(c)
        if c=='"' or c=='\\' then return '\\'..c end
        return string.format('\\u%04x',c:byte())
    end)..'"'
end
local function encode(root,limit)
    local seen,size={},0
    local function pack(v,d)
        assert(d<=32,'state depth')
        local typ=type(v)
        if typ=='table' then
            assert(not seen[v],'cyclic state')
            seen[v]=true
            local a={}
            local list=getmetatable(v)==arrayMT or v[1]~=nil
            local count=0
            for k,x in pairs(v) do
                count=count+1
                if list then
                    assert(math.type(k)=='integer' and k>=1 and k<=#v,'array key')
                    a[k]=pack(x,d+1)
                else
                    assert(type(k)=='string','object key')
                    size=size+#k
                    a[count]=quote(k)..':'..pack(x,d+1)
                end
                size=size+2
                assert(size<=limit,'state size')
            end
            seen[v]=nil
            if list then
                assert(count==#v,'array holes')
                return '['..table.concat(a,',')..']'
            end
            table.sort(a)
            return '{'..table.concat(a,',')..'}'
        end
        assert(typ=='string' or typ=='boolean' or (typ=='number' and v==v and math.abs(v)~=math.huge),'state value')
        local s=typ=='string' and quote(v) or math.type(v)=='float' and string.gsub(string.format('%.17g',v),',','.') or tostring(v)
        size=size+#s
        assert(size<=limit,'state size')
        return s
    end
    return pack(root,0)
end
