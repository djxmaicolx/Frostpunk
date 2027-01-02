-- Interfaz privada de la sala. Solo recibe eventos locales, sin bibliotecas externas.
local screen, action, choice = ...
local maps = {
    {"DEFAULT", "Nuevo hogar"},
    {"TECHHAVEN", "Las arcas"},
    {"REFUGEES", "Refugiados"},
    {"WINTERHOME", "La caída de Invernia"},
    {"BUILDERS", "El último otoño"},
    {"RECONQUEST", "Al límite"},
    {"ENDURANCE_765", "Fosas"},
    {"ENDURANCE_820", "Roca colgante"},
    {"ENDURANCE_027", "Montañas de nieve"},
    {"ENDURANCE_929", "Arboleda helada"},
    {"ENDURANCE_519", "Riscos"},
    {"ENDURANCE_112", "Cañón"},
    {"ENDURANCE_403", "Llanura"},
    {"ENDURANCE_715", "Cráter"}
}
local routes = {
    modes = {one="home", two="home"},
    home = {back="modes", create="maps", join="guest"},
    maps = {back="home", invite="host"},
    host = {back="maps", connected="room"},
    guest = {back="home", connected="room"},
    room = {back="home"}
}
local labels = {
    modes="MULTIJUGADOR|UNA CIUDAD|DOS CIUDADES",
    home="MULTIJUGADOR|CREAR PARTIDA|UNIRSE",
    maps="SELECCIONAR ESCENARIO|INVITAR AMIGO|VOLVER",
    host="INVITAR AMIGO|CONECTAR|VOLVER",
    guest="UNIRSE A PARTIDA|UNIRSE|VOLVER",
    room="SALA MULTIJUGADOR|CREAR PARTIDA|ESTOY LISTO"
}
local route = routes[screen]
-- El modo y el consentimiento pertenecen a la sala nativa. Aquí se resuelve
-- solo la navegación y se distingue la clave interna del título visible.
screen = (route and route[action]) or screen
local map = maps[choice]
if not map or not labels[screen] then return nil end
return screen, choice, map[1], map[2], labels[screen]
