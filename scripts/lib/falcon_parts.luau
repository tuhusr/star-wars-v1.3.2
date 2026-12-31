--!strict
-- The Falcon's moving parts (parts.py): seven legs that go up into their wells behind 14 doors, and the engines' glow. Fixed to the ship, so they never trail it.
-- One set per script: set(dt, ship, legs wanted down, engine running, how fast 0..1), and drop(). Places are the ship's own: right, ahead, up.
local Kit = require("battle_kit")
local try = Kit.try
local sin, cos, rad, clamp = math.sin, math.cos, math.rad, math.clamp
local LEG, FOOT, DOOR, GLOW = "0xD314F5181331084C", "0xA5E52C7BC0680738", "0x0781E13426B493CF", "0x3981C7FC8CD0975B"
local AT = { leg = { -0.102, 1.124, -1.591 }, foot = { -0.027, 1.509, -1.635 }, door = { 0.083, -0.335, -0.997 }, glow = { 0.012, -11.086, 2.249 } }
local TIME = 3 -- seconds to go up or down
-- the doors' hinges: right, ahead, and on which edge of its well (1: left, -1: right)
local HINGES: { { number } } = {}
for _, w in { { 0, 9.15 }, { -5, 4.1 }, { 5, 4.1 }, { -5, -4.1 }, { 5, -4.1 }, { -5, -6.5 }, { 5, -6.5 } } do
    table.insert(HINGES, { w[1] - 1.05, w[2], 1 })
    table.insert(HINGES, { w[1] + 1.05, w[2], -1 })
end
local up, lit, clock, hard = 0, false, 0, 0 -- legs: 0 down, 1 up; how long the engine has run; how hard it blows
-- the blast, of the game's own effects (exp_core): a gas jet tinted blue, heat shimmer behind it, and a puff of light when the engines catch or are opened up
local FILE = "exp_core"
local PLUMES = { -7.5, -4.5, -1.5, 1.5, 4.5, 7.5 }
local plumes: { number } = {}
local shimmer: { number } = {}
local was, rest, told = 0, 0, false
local function stern(ship: string, x: number, further: number): (number, number, number)
    local ok, a, b, c = try("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", ship, x, -14.2 + 0.0275 * x * x - further, 1.1)
    if ok and type(a) == "number" then return a, b, c end
    return 0, 0, 0
end
local function loop(name: string, x: number, y: number, z: number, size: number): number?
    try("GRAPHICS::USE_PARTICLE_FX_ASSET", "u32->", vise.joaat(FILE))
    local id = Kit.ask("GRAPHICS::_START_PTFX_LOOPED_AT_COORD", "u32,v3,v3,f32,b,b,b,b,i32->i32", vise.joaat(name), x, y, z, 0, 0, 0, size, false, false, false, false, 0)
    return if type(id) == "number" and id ~= 0 then id else nil
end
local function quiet()
    for _, list in { plumes, shimmer } do
        for _, id in list do try("GRAPHICS::STOP_PARTICLE_FX_LOOPED", "i32->", id) end
        table.clear(list)
    end
end
local function blast(dt: number, ship: string, on: boolean)
    Kit.effect_file(FILE)
    if Kit.ask("STREAMING::HAS_NAMED_PTFX_ASSET_LOADED", "u32->b", vise.joaat(FILE)) ~= true then return end
    rest -= dt
    -- a burst: the moment the strip catches, and each time the engines are opened up sharply
    local punch = on and rest <= 0 and (was < 0 or hard - was > 0.08)
    if on then was += (hard - was) * math.min(dt * 1.5, 1) else was = -1 end
    if punch then
        rest, was = 1.5, hard
        for _, x in { -4.5, 4.5 } do
            local a, b, c = stern(ship, x, 0.8)
            try("GRAPHICS::USE_PARTICLE_FX_ASSET", "u32->", vise.joaat(FILE))
            try("GRAPHICS::SET_PARTICLE_FX_NON_LOOPED_COLOUR", "f32,f32,f32->", 0.25, 0.55, 1)
            try("GRAPHICS::_TRIGGER_PARTICLE_FX_NON_LOOPED_AT_COORD", "u32,v3,v3,f32,b,b,b,b,i32->i32", vise.joaat("exp_sht_steam_jet"), a, b, c, 0, 0, 0, 3 + 3 * hard, false, false, false, false, 0)
        end
    end
    if not on or hard < 0.06 then quiet() return end
    local ok, _, _, heading = try("ENTITY::GET_ENTITY_ROTATION", "h,i32->v3", ship, 2)
    local yaw = if ok and type(heading) == "number" then heading else 0
    for i, x in PLUMES do
        local a, b, c = stern(ship, x, 0.4)
        local id = plumes[i] or loop("exp_sht_rocket_trail", a, b, c, 1) -- its flames are blue and violet (seen in the game)
        if id == nil then
            if not told then told = true vise.log("falcon: blast, the game refused the flame") end
            break
        end
        if not told then told = true vise.log("falcon: blast flames lit, id " .. tostring(id)) end
        plumes[i] = id
        try("GRAPHICS::SET_PARTICLE_FX_LOOPED_OFFSETS", "i32,v3,v3->", id, a, b, c, 0, 0, yaw)
        try("GRAPHICS::SET_PARTICLE_FX_LOOPED_SCALE", "i32,f32->", id, 1.5 + 3 * hard * (0.85 + 0.3 * math.random()))
    end
    for i, x in { -4.5, 4.5 } do
        local a, b, c = stern(ship, x, 1.5 + 3 * hard)
        local id = shimmer[i] or loop("sp_interaction_flame_heat_distort", a, b, c, 1)
        if id == nil then break end
        shimmer[i] = id
        try("GRAPHICS::SET_PARTICLE_FX_LOOPED_OFFSETS", "i32,v3,v3->", id, a, b, c, 0, 0, yaw)
        try("GRAPHICS::SET_PARTICLE_FX_LOOPED_SCALE", "i32,f32->", id, 2 + 5 * hard)
    end
end
local Parts = {}
local all: any = nil
local function make(x: number, y: number, z: number)
    all = { leg = Kit.model(LEG, x, y, z + 14), foot = Kit.model(FOOT, x, y, z + 17), doors = {}, glow = {} }
    for i = 1, #HINGES do all.doors[i] = Kit.model(DOOR, x, y, z + 20 + i) end
    for i = 1, 3 do all.glow[i] = Kit.model(GLOW, x, y, z + 36 + i) end
end
local function fix(part: any, ship: string, x: number, y: number, z: number, roll: number, yaw: number)
    if part.h == nil then return end
    try("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", part.h, false, false, false)
    try("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->", part.h, ship, 0, x, y, z, 0, roll, yaw, false, false, false, false, 2)
end
function Parts.down(): boolean return up == 0 end
function Parts.drop()
    quiet()
    was, rest = -1, 0
    if all == nil then return end
    for _, part in { all.leg, all.foot } do Kit.drop(part) end
    for _, part in all.doors do Kit.drop(part) end
    for _, part in all.glow do Kit.drop(part) end
    all, up, lit, clock, hard = nil, 0, false, 0, 0
end
function Parts.set(dt: number, ship: string, gear_down: boolean, engine: boolean, speed: number)
    if all == nil then
        local x, y, z = Kit.at(ship)
        if x == nil then return end
        make(x, y, z)
        up = if gear_down then 0 else 1 -- already in the air: no legs to be seen going up
    end
    up = clamp(up + (if gear_down then -dt else dt) / TIME, 0, 1)
    -- feet tuck in first, then the legs go up, then the doors close (and the other way round coming out)
    local foot, leg = 1.6 * Kit.ramp(up, 0, 0.5), 1.0 * Kit.ramp(up, 0.2, 0.65)
    fix(all.leg, ship, AT.leg[1], AT.leg[2], AT.leg[3] + leg, 0, 0)
    fix(all.foot, ship, AT.foot[1], AT.foot[2], AT.foot[3] + foot, 0, 0)
    Kit.show(all.leg, up < 1)
    Kit.show(all.foot, up < 1)
    local r = rad(92) * (1 - Kit.ramp(up, 0.65, 1))
    local q = AT.door
    local x, z = q[1] * cos(r) + q[3] * sin(r), q[3] * cos(r) - q[1] * sin(r)
    for i, h in HINGES do
        local s = h[3]
        fix(all.doors[i], ship, h[1] + s * x, h[2] + s * q[2], -0.02 + z, r, if s > 0 then 0 else math.pi)
        Kit.show(all.doors[i], true)
    end
    -- the jets: the strip lights when the engine does (a short stutter first), and with speed blows further back and flickers harder
    clock = if engine then clock + dt else 0
    hard += ((if engine then clamp(speed, 0, 1) else 0) - hard) * math.min(dt * 2.5, 1)
    lit = engine and (clock > 1.1 or math.random() < clock)
    for i, part in all.glow do
        local back = (i - 1) * (0.06 + 0.75 * hard) * (0.85 + 0.3 * math.random())
        fix(part, ship, AT.glow[1], AT.glow[2] - back, AT.glow[3], 0, 0)
        Kit.show(part, lit and (i == 1 or (hard > 0.08 and math.random() < 1.05 - 0.25 * (i - 1) * (1 - hard))))
    end
    blast(dt, ship, lit)
    if lit then
        local flick = 1 + (math.random() - 0.5) * (0.12 + 0.6 * hard)
        for _, bx in { -5.5, 0, 5.5 } do
            local ok, a, b, c = try("ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", ship, bx, -14.2 + 0.0275 * bx * bx - 1.5 * hard, 1.1)
            if ok and type(a) == "number" then Kit.light(a, b, c, { 70, 160, 255 }, 10 + 14 * hard, (35 + 190 * hard) * flick) end
        end
    end
end
return Parts
