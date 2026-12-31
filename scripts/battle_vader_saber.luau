--!strict
-- The saber for whoever plays as Darth Vader (vader-suit, event "vader:changed" {on, hero}). The hilt is the one in the person's Rogue One Vader mod,
-- the sounds are from their Star Wars mods (vader-suit\saber). V on the keyboard or D-pad right lights it and puts it out. LB or Q: a tap cuts, held and
-- let go is the wide cut -- Sukuna's slashes and arm poses (lib\battle_slash). The files hold no model of the blade, so none is drawn; its place glows red.
-- Test without the suit: event vader:saber {on}.
local Kit = require("battle_kit")
local Stage = require("battle_stage")
local Slash = require("battle_slash")
local BodyProp = require("body_prop")
local try, ask = Kit.try, Kit.ask
local MODEL = "glass_frag_tw3_09_rac_1m75_1m75" -- the hilt, in mods\stream\vader-saber
local RED = { 255, 30, 24 }
Stage.use({}, {}) -- no films of its own; this lets the stage know day from night for the slashes' blades

local him, lit = false, false
local prop: any = nil
local hum: number? = nil
local keep, was_key, was_down, hands, away = 0, false, false, false, 0
local swing = 0
local function held(button: string): boolean
    local ok, r = pcall(vise.input.pad_is_down, button :: any)
    return ok and r == true
end
local function key(name: string): boolean
    local ok, r = pcall(vise.input.is_down, name :: any)
    return ok and r == true
end
local function hand(ped: string): (number?, number, number, number)
    local i = ask("PED::GET_PED_BONE_INDEX", "h,u32->i32", ped, vise.joaat("SKEL_R_Hand"))
    if type(i) ~= "number" or i < 0 then return nil, 0, 0, 0 end
    local ok, x, y, z = try("ENTITY::GET_WORLD_POSITION_OF_ENTITY_BONE", "h,i32->v3", ped, i)
    if not ok or type(x) ~= "number" then return nil, 0, 0, 0 end
    return i, x, y, z
end
-- the hilt goes on where his right hand is while he stands, pointing ahead: body_prop measures the bone's own axes
local function wear(ped: string)
    local i, x, y, z = hand(ped)
    local px, py, pz = Kit.at(ped)
    if i == nil or px == nil or (ask("ENTITY::GET_ENTITY_SPEED", "h->f32", ped) or 1) > 0.2 then return end
    local a = ask("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0
    local dx, dy = x - px, y - py
    prop = BodyProp.new({
        models = { MODEL }, bone = i, pitch = 90, looks = 1,
        side = dx * math.cos(a) + dy * math.sin(a), forward = dy * math.cos(a) - dx * math.sin(a) + 0.04, height = z - pz - 0.03,
        place_key = "vader_saber_place", storage_key = "vader_saber_fit",
        log = function(s: string) vise.log("vader saber: " .. s) end,
    })
end
local function hush()
    if hum ~= nil then pcall(vise.audio.stop, hum) hum = nil end
end
local function put_away()
    lit = false
    hush()
    Slash.stop()
    Slash.drop()
    if prop ~= nil then pcall(prop.remove, prop, "put away") prop = nil end
    Stage.drop()
end
vise.events.on("vader:changed", function(p: any)
    him = type(p) == "table" and p.on == true
    if type(p) == "table" then Stage.hero(p.hero) end
    if not him then put_away() end
    away = 75
end)
vise.events.on("vader:saber", function(p: any) -- the test
    him = type(p) == "table" and p.on == true
    lit = him
    if not him then put_away() end
    away = 75
end)
local function sound(name: string, ped: string, volume: number): number?
    local x, y, z = Kit.at(ped)
    if x == nil then return nil end
    return Kit.sound(name, x, y, z, volume, 8, 90)
end
local function tick(dt: number)
    local ped = Kit.me()
    if ped == nil then return end
    keep -= dt
    if keep <= 0 then
        keep = 1.5
        Stage.fetch()
    end
    local down = key("V") or held("DPAD_RIGHT")
    if down and not was_key and Stage.can() then
        lit = not lit
        sound(if lit then "saber_on" else "saber_off", ped, 1)
        if not lit then hush() end
    end
    was_key = down
    if prop == nil then wear(ped) end
    if prop ~= nil then prop:update(dt, true) end
    local cut = lit and (held("LB") or key("Q"))
    if lit then
        local i, x, y, z = hand(ped)
        if i ~= nil then
            Kit.light(x, y, z, RED, 2.2, 3)
            if hum == nil then hum = Kit.sound("saber_hum", x, y, z, 0.45, 5, 40) else pcall(vise.audio.move, hum, x, y, z) end
        end
    end
    Slash.fetch(dt)
    Slash.tick(dt, cut, lit)
    Slash.after(dt)
    local now = Slash.hands()
    if now and not hands then
        swing = swing % 3 + 1
        sound("saber_swing" .. swing, ped, 1.1)
    end
    hands, was_down = now, cut
end
-- the hum is one long sound: it is begun again when it has run out
local again = 0
vise.events.on("slash:over", function(p: any)
    local ped = Kit.me()
    if him and ped ~= nil and type(p) == "table" and (p.people or 0) + (p.cars or 0) + (p.things or 0) > 0 then sound("saber_clash" .. math.random(1, 4), ped, 1) end
end)
-- His breathing: the person's own recording (vader-suit\saber\breath.py), all the time he is on, saber lit or not. The file begins and ends in the
-- quiet between two breaths and is begun again when it has run out. Its own handle, so nothing that hushes the moves' sounds stops it.
local BREATH, breath = 0.6, nil :: number?
local suited = false
local function stop_breath()
    if breath ~= nil then pcall(vise.audio.stop, breath) breath = nil end
end
local function breathe()
    if not suited then return stop_breath() end
    local ped = Kit.me()
    if ped == nil then return end
    local x, y, z = Kit.at(ped)
    if x == nil then return end
    Kit.hear()
    if breath ~= nil then
        local ok, on = pcall(vise.audio.playing, breath)
        if ok and on == true then
            pcall(vise.audio.move, breath, x, y, z)
            return
        end
    end
    local ok, id = pcall(vise.audio.play_at, "battle/vader_breathing.wav", x, y, z, { volume = BREATH, near = 25, far = 80 })
    breath = if ok then id else nil
end
vise.events.on("vader:changed", function(p: any)
    suited = type(p) == "table" and p.on == true
    if not suited then stop_breath() end
end)
vise.on_tick(function(dt: number)
    local fine, why = pcall(breathe)
    if not fine then vise.log("vader breathing: " .. tostring(why)) suited = false stop_breath() end
    if not him and away <= 0 then return end
    away -= dt
    Kit.models(dt)
    Kit.hear()
    if not him then return end
    away = 75
    again += dt
    if again > 2.55 then again = 0 hush() end
    local ok, err = pcall(tick, dt)
    if not ok then
        vise.log("vader saber: broke off: " .. tostring(err))
        put_away()
        him = false
    end
end)
vise.on_unload(function()
    stop_breath()
    put_away()
    Kit.stop_all()
end)
vise.log("vader saber: ready")
