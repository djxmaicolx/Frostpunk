-- El carbón se cobra sólo cuando puede confirmarse una carga completa.
if event == "toggle" and e.mode ~= "Emergencia" then
    e.testing = false
    e.enabled = not e.enabled
    e.mode = e.enabled and "En marcha" or "Inactivo"
elseif event == "test" and e.mode ~= "Emergencia" then
    if api.world.canSpend then
        api.notify("Hay conexión con el inventario. Se aplica el coste configurado.")
    else
        e.testing = not e.testing
        e.enabled = e.testing
        e.mode = e.testing and "Ensayo sin carbón" or "Inactivo"
        api.notify(e.mode)
    end
elseif event == "release" and e.pressure > 0 then
    local output = math.min(e.pressure, e.valve)
    e.pressure = e.pressure - output
    resources.steam = resources.steam + output
    e.vented = e.vented + output
    if api.heat(output) then e.heat = "Aplicado" end
    api.publish("steam", {units=output, source=id})
    api.emit("released", output)
    if e.mode ~= "Emergencia" then
        e.mode = e.enabled and "En marcha" or "Inactivo"
    end
elseif event == "tick" then
    if e.mode == "Emergencia" then return end
    if api.world.canSpend and e.testing then
        e.testing = false
        e.enabled = false
        api.notify("Inventario disponible. Reactiva el depósito para consumir carbón.")
    end
    if not e.enabled or not api.spend(e.testing and 0 or e.coalCost) then
        e.mode = "Inactivo"
        e.pressure = math.max(0, e.pressure - dt * e.loss)
        return
    end
    e.pressure = math.min(100, e.pressure + dt * e.rate)
    if e.pressure >= 100 then
        e.mode = "Emergencia"
        e.pressure = 0
        e.enabled = false
        e.failures = e.failures + 1
        api.after(30, "cooled")
        api.emit("rupture")
    elseif e.pressure >= 80 then
        if e.mode ~= "Sobrepresión" then api.emit("warning") end
        e.mode = "Sobrepresión"
    else
        e.mode = e.testing and "Ensayo sin carbón" or "En marcha"
    end
elseif event == "cooled" then
    e.mode = "Inactivo"
    api.notify("Reparación terminada. Puedes reactivar el depósito.")
elseif event == "rupture" then
    api.notify("Válvula dañada. Se pierde la carga y el depósito se detiene 30 minutos.")
    api.publish("emergency", {source=id})
elseif event == "warning" then
    api.notify("Sobrepresión. Libera vapor antes de alcanzar 100.")
elseif event == "released" then
    api.notify("Vapor liberado: " .. data)
elseif event == "remove" then
    api.publish("dismantled", {source=id})
end
