-- Load only the project core and four trusted examples.
local function evaluate(script)
  local registry={}
  FFCore={ready=true,version='0.1.0',get=function(k)return registry[k] end,
          register=function(k,v)registry[k]=v end}
  dofile(arg[1])
  dofile(script)
  local rows = {}
  for _,v in ipairs(FFCore.get('FrostBuildings').changes()) do
    rows[#rows+1]=table.concat({v.owner,v.id,v.group,v.resource,string.format('%.17g',v.after)},' ')
  end
  table.sort(rows)
  return table.concat(rows,'\n')
end
for _,name in ipairs({'Tent','Depot','Kitchen','WinterBalance'}) do
  local expected=evaluate(arg[2]..'/'..name..'.lua')
  local actual=evaluate(arg[3]..'/'..name..'.lua')
  assert(actual==expected and #actual>0, name..' no coincide')
  print(name,'Lua OK')
end
