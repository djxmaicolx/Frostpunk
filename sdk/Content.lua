-- SDK de desarrollo para Lua 5.1. Cada plan se resuelve en memoria y se
-- devuelve solo cuando todas sus referencias son válidas. Sin cambios en la partida.
local core, source = ...
if not core.ready or core.version ~= "0.1.0" then error("Unsupported FFCore") end
local modules = {"FrostAssets", "FrostUI", "FrostLaws", "FrostTech", "FrostScenarios", "FrostBuildings", "FrostEconomy"}
local function requireThat(ok, detail)
    if not ok then error(detail, 3) end
end
local function copy(t, depth)
    if type(t) ~= "table" then return t end
    depth = depth or 0
    requireThat(depth < 12 and getmetatable(t) == nil, "Invalid data table")
    local out = {}
    for k,v in pairs(t) do out[k] = copy(v, depth+1) end
    return out
end
local function text(s, limit)
    requireThat(type(s) == "string" and #s <= limit and s:find("%S") and not s:find("%c"), "Invalid text")
    return s
end
local function key(s)
    requireThat(text(s, 64):match("^[a-z][a-z0-9_]*$"), "Invalid identifier")
    return s
end
local function record(t, allowed)
    requireThat(type(t) == "table" and getmetatable(t) == nil, "Expected record")
    for field in pairs(t) do
        requireThat(allowed[field], "Unsupported field " .. tostring(field))
    end
end
local function array(t, limit)
    requireThat(type(t) == "table" and getmetatable(t) == nil and #t <= limit, "Expected bounded list")
    local n = 0
    for i in pairs(t) do
        requireThat(type(i) == "number" and i%1 == 0 and i >= 1 and i <= #t, "Invalid index")
        n = n+1
    end
    requireThat(n == #t, "Sparse list")
    return t
end

local catalog = copy(source)
local function component(name)
    local data = catalog[name]
    requireThat(not core.get(name) and type(data) == "table" and next(data), "Missing or occupied " .. name)
    local api = {version="0.1.0-dev", live=false}
    function api.get(id)
        requireThat(type(id) == "string" and data[id] ~= nil, name .. " unknown reference " .. tostring(id))
        return copy(data[id])
    end
    function api.list()
        local ids = {}
        for id in pairs(data) do ids[#ids+1] = id end
        table.sort(ids)
        return ids
    end
    return api
end
local api = {}
for _, name in ipairs(modules) do api[name] = component(name) end

-- Solo se pueden referenciar texturas del catálogo local verificado.
function api.FrostAssets.tile(path, columns, rows, x, y)
    local a = api.FrostAssets.get(path)
    for _,v in ipairs(array({columns, rows, x, y}, 4)) do
        requireThat(type(v) == "number" and v%1 == 0, "Invalid tile")
    end
    requireThat(columns and rows and x and y and columns > 0 and rows > 0 and
        a.width%columns == 0 and a.height%rows == 0 and x >= 0 and x < columns and
        y >= 0 and y < rows, "Tile outside texture")
    local w,h = a.width/columns, a.height/rows
    return {id=a.id, left=x*w, top=y*h, width=w, height=h}
end

-- El controlador del mod recibe acciones locales, nunca un número de panel.
function api.FrostUI.selector(spec)
    record(spec, {template=true, title=true, options=true})
    local out = {template=spec.template, hash=api.FrostUI.get(spec.template),
                 title=text(spec.title, 64), options={}}
    local seen = {back=true}
    requireThat(#array(spec.options, 2) == 2, "Two options required")
    for i, option in ipairs(spec.options) do
        record(option, {action=true, title=true, light=true})
        local action = key(option.action)
        requireThat(not seen[action], "Duplicate or reserved action")
        local side = i == 1 and "left" or "right"
        requireThat(option.light == "ui/menu/endless/city_choise_buildeers_" .. side .. ".texture", "Invalid lighting")
        seen[action] = true
        out.options[i] = {action=action, title=text(option.title, 64),
            light=api.FrostAssets.get(option.light).id}
    end
    requireThat(out.options[1].light ~= out.options[2].light, "Duplicate lighting")
    return out
end

-- Clonar o proponer un cambio de nombre y prerrequisitos dentro de un escenario.
-- Los nombres nativos son referencias exactas. @id apunta a otra fila del mismo plan.
local function tree(component, prefix)
    return function(namespace, definitions)
        key(namespace)
        local pending, visiting, order, patches = {}, {}, {}, {}
        for _,d in ipairs(array(definitions, 128)) do
            record(d, {id=true, base=true, title=true, requires=true, patch=true})
            local id = key(d.id)
            requireThat(not pending[id], "Duplicate id " .. id)
            component.get(d.base)
            requireThat(d.patch == nil or type(d.patch) == "boolean", "Invalid patch flag")
            if d.patch then
                requireThat(not patches[d.base], "Conflicting patch " .. d.base)
                patches[d.base] = true
            end
            pending[id] = {id=namespace .. "." .. prefix .. "." .. id, base=d.base,
                title=text(d.title, 96), patch=d.patch or false, requires=copy(array(d.requires == nil and {} or d.requires, 32))}
        end
        local function visit(id)
            local d = pending[id]
            requireThat(d, "Missing dependency " .. id)
            if visiting[id] == 2 then return d.id end
            requireThat(not visiting[id], "Dependency cycle " .. id)
            visiting[id] = 1
            local seen = {}
            for i, name in ipairs(d.requires) do
                text(name, 150)
                if name:sub(1,1) == "@" then
                    name = visit(key(name:sub(2)))
                else
                    component.get(name)
                    requireThat(not patches[name], "Reference a patched row by @id")
                end
                requireThat(not seen[name], "Duplicate prerequisite")
                seen[name] = true
                d.requires[i] = name
            end
            visiting[id] = 2
            order[#order+1] = d
            return d.id
        end
        for _,d in ipairs(definitions) do visit(d.id) end
        return order
    end
end
api.FrostLaws.plan = tree(api.FrostLaws, "law")
api.FrostTech.plan = tree(api.FrostTech, "tech")

function api.FrostScenarios.plan(namespace, spec)
    record(spec, {id=true, base=true, title=true, laws=true, tech=true, selector=true})
    requireThat(spec.selector == nil or type(spec.selector) == "table", "Invalid selector")
    local kind = api.FrostScenarios.get(spec.base)
    local id = key(namespace) .. "." .. key(spec.id)
    return {id=id, base=spec.base, kind=kind == "story" and "story" or "endless",
        title=text(spec.title, 96), preview=true,
        laws=api.FrostLaws.plan(namespace, spec.laws == nil and {} or spec.laws),
        tech=api.FrostTech.plan(namespace, spec.tech == nil and {} or spec.tech),
        selector=spec.selector and api.FrostUI.selector(spec.selector) or nil}
end

-- Los dos módulos comparten la propiedad de cada campo de una plantilla o receta.
-- Las propuestas se validan de nuevo al confirmar el lote completo de un mod.
local buildings, economy = api.FrostBuildings, api.FrostEconomy
local ledger = {}
local function positive(n)
    requireThat(type(n) == "number" and n > 0 and n - n == 0, "Expected positive number")
    return n
end

local function resolve(proposal, emit)
    record(proposal, {module=true, target=true, spec=true})
    local module, target, spec = proposal.module, proposal.target, proposal.spec
    requireThat(module == "FrostBuildings" or module == "FrostEconomy", "Invalid module")
    local base = catalog[module][target]
    requireThat(base, "Unknown gameplay target " .. tostring(target))
    local storage = catalog.FrostEconomy[target]
    if module == "FrostBuildings" then
        record(spec, {construction=true, capacityMultiplier=true})
    else
        record(spec, {capacity=true, capacityMultiplier=true, gathering=true,
                      upkeep=true, production=true, consumption=true})
    end
    requireThat(next(spec), "Empty modification")
    local function change(group, resource, amount)
        local data = group == "capacity" and storage or base
        local before = data and data[group] and data[group][resource]
        requireThat(before, "Unknown field " .. group .. "." .. tostring(resource))
        requireThat(positive(amount) <= 16777215, "Quantity out of range")
        if resource == "hours" or group == "gathering" or group == "upkeep" then
            requireThat(amount >= 2^-126, "Float out of range")
        else
            requireThat(amount % 1 == 0, "Expected integer quantity")
        end
        local id = data.id .. "." .. group .. "." .. resource
        emit(id, {id=data.id, target=target, group=group, resource=resource, before=before, after=amount})
    end
    for group, values in pairs(spec) do
        if group == "capacityMultiplier" then
            requireThat(storage and storage.capacity, "Not a resource depot")
            requireThat(spec.capacity == nil, "Conflicting capacity settings")
            for resource, amount in pairs(storage.capacity) do
                change("capacity", resource, amount * positive(values))
            end
        else
            requireThat(type(values) == "table" and getmetatable(values) == nil and next(values),
                        "Expected nonempty amounts")
            for resource, amount in pairs(values) do
                if group == "construction" and resource == "timeMultiplier" then
                    requireThat(base.construction.hours, "Separate construction stage")
                    change(group, "hours", base.construction.hours * positive(amount))
                else
                    requireThat(resource ~= "hours", "Use timeMultiplier")
                    change(group, resource, amount)
                end
            end
        end
    end
end

local function changes(owner)
    local result = {}
    for _, row in pairs(ledger) do
        if not owner or row.owner == owner then result[#result+1] = copy(row) end
    end
    table.sort(result, function(a,b)
        if a.id ~= b.id then return a.id < b.id end
        if a.group ~= b.group then return a.group < b.group end
        return a.resource < b.resource
    end)
    return result
end

local function remove(owner)
    key(owner)
    local count = 0
    for id, row in pairs(ledger) do
        if row.owner == owner then ledger[id] = nil; count = count+1 end
    end
    return count
end

local function apply(owner, proposals)
    key(owner)
    requireThat(#array(proposals, 256) > 0, "Empty batch")
    local pending = {}
    for _, proposal in ipairs(proposals) do
        resolve(proposal, function(id, row)
            requireThat(not pending[id], "Duplicate field " .. id)
            local previous = ledger[id]
            if previous and previous.owner ~= owner then
                error("Conflict with " .. previous.owner .. " on " .. id)
            end
            row.owner = owner
            pending[id] = row
        end)
    end
    remove(owner)
    for id, row in pairs(pending) do ledger[id] = row end
    return changes(owner)
end

local function gameplay(module)
    local unit = api[module]
    function unit.modify(target, spec)
        local proposal = {module=module, target=target, spec=spec}
        resolve(proposal, function() end)
        return copy(proposal)
    end
    function unit.preview(target)
        local out = unit.get(target)
        local storage = catalog.FrostEconomy[target]
        if module == "FrostBuildings" and storage and storage.capacity then
            out.capacity = copy(storage.capacity)
        end
        for _, row in pairs(ledger) do
            if row.id == out.id and out[row.group] then out[row.group][row.resource] = row.after end
        end
        return out
    end
    unit.apply, unit.remove, unit.changes = apply, remove, changes
end
gameplay("FrostBuildings")
gameplay("FrostEconomy")

-- Evitar registros parciales si alguno de los nombres estaba ocupado.
for _, name in ipairs(modules) do core.register(name, api[name]) end
return api
