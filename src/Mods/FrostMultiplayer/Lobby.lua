-- The lobby handles local events without external libraries.
local screen, action, choice = ...
local maps = {
    {"DEFAULT", "A New Home"},
    {"TECHHAVEN", "The Arks"},
    {"REFUGEES", "The Refugees"},
    {"WINTERHOME", "The Fall of Winterhome"},
    {"BUILDERS", "The Last Autumn"},
    {"RECONQUEST", "On The Edge"},
    {"ENDURANCE_765", "The Rifts"},
    {"ENDURANCE_820", "Hanging Rock"},
    {"ENDURANCE_027", "Snowdrifts"},
    {"ENDURANCE_929", "Frozen Grove"},
    {"ENDURANCE_519", "The Crags"},
    {"ENDURANCE_112", "Canyon"},
    {"ENDURANCE_403", "The Flats"},
    {"ENDURANCE_715", "Crater"}
}
local routes = {
    modes = {one="home", two="home"},
    home = {back="modes", create="maps", join="guest"},
    maps = {back="home", invite="host"},
    host = {back="maps"},
    guest = {back="home"}
}
local labels = {
    modes="MULTIPLAYER|ONE CITY|TWO CITIES",
    home="MULTIPLAYER|CREATE GAME|JOIN",
    maps="SELECT SCENARIO|INVITE FRIEND|BACK",
    host="INVITE FRIEND|CONNECT|BACK",
    guest="JOIN GAME|JOIN|BACK",
    room="MULTIPLAYER LOBBY|CREATE GAME|READY"
}
local route = routes[screen]
screen = (route and route[action]) or screen
local map = maps[choice]
return screen, choice, map[1], map[2], labels[screen]
