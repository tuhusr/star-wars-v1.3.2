--!strict
-- Calling in the Falcon: Jason phones, the ship roars over his head, banks round, lands before him, lets its ramp down, he walks in, it lifts off and flies; then the stick is the player's.
-- F12 > Millennium Falcon > Call the Falcon, or the event falcon:call { film = true: at sunset }. Needs falcon.luau (which takes the ship over at the end), ramp.py's ramp (it goes by the name of a boiler) and sounds in scripts\falcon.
-- Everything is moved by this script from picture to picture along smooth curves. Places are the ship's own: right, ahead, up, in metres from its middle; its feet stand 1.52 below that.
local Kit = require("sw_kit")
local Parts = require("falcon_parts")
local try, ask, ramp, mix = Kit.try, Kit.ask, Kit.ramp, Kit.mix
local okp, Phone = pcall(require, "falcon_phone")

local JET, PAINTS = "0x6C0088BE0B1440A1", "0x21777E3935D9C091" -- lazer; mint_boiler_07a, which brings the ship's pictures
local RAMP, SLOPE = "0xCB1176D48AEA3A3A", "0x83C661F35D97FCD5" -- mint_boiler_02a (ramp.py); prop_am_racing_ramp_3x5_20deg_01a (unseen: what he really walks on)
local STARS = "0x39E77D3D4DFD5ECB" -- mint_boiler_08a: the streaks of the jump (hyper.py)
local FEET = 1.52
local HINGE, IN_MODEL = { 3.175, 3.40, 0.52 }, { 0, -2.80, -0.84 } -- where the ramp turns: in the ship, in its own model (ramp.py)
local DOWN = math.rad(23.2)
local HOUR, MINUTE = 19, 5
local sin, cos, rad, pi = math.sin, math.cos, math.rad, math.pi

local first = 1
local shot, t, clock = 0, 0, 0 -- the picture we are in, its time, the time of all
local stage = "off" -- off, load, wait, play
local ship: string? = nil
local board: any = nil
local cam: number? = nil
local L = { 0, 0, 0 } -- where it lands: under its middle, on the ground
local H = 0 -- which way it then looks
local pose = { x = 0, y = 0, z = 0, pitch = 0, roll = 0, yaw = 0 }
local open = 0 -- the ramp: 0 shut, 1 down
local power = 0.4 -- of the engines, for their light
local quake = 0
local indoors = false -- the lamps inside are lit
local said, bare, push = false, 0, 0
local hums: { [string]: number? } = {}
local function say(s: string) vise.log("falcon call: " .. s) end
local function low(v: any): number? return if type(v) == "string" then tonumber(string.sub(v, -8), 16) elseif type(v) == "number" then v % 4294967296 else nil end

-- ---------- turning: first right wing down, then nose up, then to the left
local function turned(v: { number }, pitch: number, roll: number, yaw: number): (number, number, number)
    local x, y, z = v[1] * cos(roll) + v[3] * sin(roll), v[2], v[3] * cos(roll) - v[1] * sin(roll)
    y, z = y * cos(pitch) - z * sin(pitch), y * sin(pitch) + z * cos(pitch)
    return x * cos(yaw) - y * sin(yaw), x * sin(yaw) + y * cos(yaw), z
end
local function on_ship(v: { number }): (number, number, number) -- a place of the ship as it is now, in the world
    local x, y, z = turned(v, pose.pitch, pose.roll, pose.yaw)
    return pose.x + x, pose.y + y, pose.z + z
end
local function landed(x: number, y: number, z: number): (number, number, number) -- a place of the ship as it will stand: z above the ground
    local a, b = turned({ x, y, 0 }, 0, 0, H)
    return L[1] + a, L[2] + b, L[3] + z
end
local function put_ship()
    if ship == nil then return end
    try("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ship, pose.x, pose.y, pose.z, false, false, false, 0)
    try("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", ship, pose.pitch, pose.roll, pose.yaw, 2, false)
    if board ~= nil then -- the ramp: its hinge on the ship's
        local a = -DOWN * open
        local _, hy, hz = turned(IN_MODEL, a, 0, 0)
        local x, y, z = on_ship({ HINGE[1] - IN_MODEL[1], HINGE[2] - hy, HINGE[3] - hz })
        Kit.place(board, x, y, z, pose.pitch + a, pose.roll, pose.yaw)
        Kit.show(board, true)
    end
end

-- ---------- the camera
local eye, aim, fov = { 0, 0, 0 }, { 0, 0, 0 }, 50
local tip = 0
local rigid = false -- the camera is fixed in the ship: it tilts with it
local function look()
    if cam == nil then return end
    local dx, dy, dz = aim[1] - eye[1], aim[2] - eye[2], aim[3] - eye[3]
    local q = quake * 0.012
    local a, b = q * (math.noise(clock * 9, 1.5) + 0.5 * math.noise(clock * 23, 4.5)), q * (math.noise(clock * 8, 7.5) + 0.5 * math.noise(clock * 21, 9.5))
    try("CAMERA::SET_CAM_COORD", "i32,v3,b->", cam, eye[1], eye[2], eye[3], true)
    if rigid then
        try("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", cam, pose.pitch + tip + a, pose.roll, pose.yaw + b, 2, true)
    else
        try("CAMERA::SET_CAM_ROT", "i32,v3,i32,b->", cam, math.atan2(dz, math.sqrt(dx * dx + dy * dy)) + a, 0, math.atan2(-dx, dy) + b, 2, true)
    end
    try("CAMERA::SET_CAM_FOV", "i32,f32->", cam, fov)
end
local function cut() -- a new camera for a new picture, so nothing of the last one is drawn along
    local old = cam
    local got = ask("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32", vise.joaat("DEFAULT_SCRIPTED_CAMERA"), eye[1], eye[2], eye[3], 0, 0, 0, fov, true, 2)
    if type(got) ~= "number" then return end
    cam = got
    look()
    try("CAMERA::SET_CAM_ACTIVE", "i32,b->", got, true)
    try("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, false, 0, true, false, 0)
    if old ~= nil then try("CAMERA::DESTROY_CAM", "i32,b->", old, false) end
end
local function sand(x: number, y: number): number -- how much higher than under the ship the ground is there (a beach slopes)
    local a, b = landed(x, y, 0)
    local g = Kit.ground(a, b, L[3] + 2.6)
    return if g ~= nil and g > L[3] and g < L[3] + 2.5 then g - L[3] else 0
end
local function eyes(x: number, y: number, z: number) eye = { landed(x, y, z + sand(x, y)) } end
local function at(x: number, y: number, z: number) aim = { landed(x, y, z + (if y > 10 then sand(x, y) else 0)) } end
local function at_ship(v: { number }) aim = { on_ship(v) } end

-- ---------- sound: our own files (sounds.py), heard from where the ship is
local function start(name: string, volume: number, far: number?, near: number?): number?
    local ok, id = pcall(vise.audio.play_at, "falcon/" .. name .. ".wav", pose.x, pose.y, pose.z, { volume = volume, near = near or 25, far = far or 900 })
    if ok and id ~= nil then
        hums[name] = id
        vise.log("falcon sound: " .. name)
        return id
    end
    return nil
end
local function hush() for name, id in hums do pcall(vise.audio.stop, id) hums[name] = nil end end

-- ---------- steam: the game's own fog jets, blown down from the edges of the opening while the ramp's locks let go
local jets: { number } = {}
local function steam_off()
    for _, id in jets do try("GRAPHICS::STOP_PARTICLE_FX_LOOPED", "i32->", id) end
    table.clear(jets)
end
local function steam(size: number)
    steam_off()
    if ask("STREAMING::HAS_NAMED_PTFX_ASSET_LOADED", "u32->b", vise.joaat("anm_fog")) ~= true then say("no steam yet") return end
    for _, q in { { 2.5, 4.0, 1 }, { 2.5, 5.7, 1 }, { 2.5, 7.4, 1 }, { 3.85, 4.0, -1 }, { 3.85, 5.7, -1 }, { 3.85, 7.4, -1 }, { 3.175, 8.45, 0 } } do
        local x, y, z = on_ship({ q[1], q[2], 0.40 })
        try("GRAPHICS::USE_PARTICLE_FX_ASSET", "u32->", vise.joaat("anm_fog"))
        -- it blows along its own up: turned upside down, leaning a little outward
        local id = ask("GRAPHICS::_START_PTFX_LOOPED_AT_COORD", "u32,v3,v3,f32,b,b,b,b,i32->i32", vise.joaat("anm_fog_machine_dir"), x, y, z, pi - 0.12, q[3] * 0.30, H, size, false, false, false, false, 0)
        if type(id) == "number" and id ~= 0 then table.insert(jets, id) end
    end
    say("steam: " .. #jets .. " jets")
end

-- ---------- Jason
local function me(): string? return Kit.me() end
local function stand(x: number, y: number, z: number, turn: number)
    local h = me()
    if h == nil then return end
    local a, b, c = landed(x, y, z + sand(x, y))
    try("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h->", h)
    try("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, a, b, c + 1, false, false, false, 0)
    try("ENTITY::SET_ENTITY_HEADING", "h,f32->", h, H + turn)
end
-- the game takes a walk as one block of 80 bytes: the place, the speed (1 walks), how long (-1: no end), the way he faces, in radians (he keeps to it: with another he walks backward, test 47)
local function walk(x: number, y: number, z: number, speed: number)
    local h = me()
    if h == nil then return end
    local block, cells = buffer.create(80), {}
    local a, b, c = landed(x, y, z)
    buffer.writef32(block, 0, a)
    buffer.writef32(block, 4, b)
    buffer.writef32(block, 8, c + 1)
    buffer.writef32(block, 0x10, speed)
    buffer.writei32(block, 0x14, -1)
    local hx, hy = Kit.at(h)
    buffer.writef32(block, 0x20, if hx ~= nil then math.atan2(-(a - hx), b - hy) else H)
    for k = 0, 9 do cells[k + 1] = string.format("0x%08X%08X", buffer.readu32(block, k * 8 + 4), buffer.readu32(block, k * 8)) end
    try("TASK::TASK_GO_STRAIGHT_TO_COORD", "h,u64,u64,u64,u64,u64,u64,u64,u64,u64,u64->", h, table.unpack(cells))
end
-- The unseen floors he walks on: the game's racing ramp, whose upper side runs from 2.5 behind its middle (at 0) to 2.22 ahead of it (at 1.709). Each lies along a stretch of his way, from one place of the
-- ship to another; `far`: its upper end lies at the second place (it then reaches back under the floor before), else its lower end at the first (it reaches on under what follows). Heights as in the ship.
local OWN = math.atan2(1.709, 4.72)
local FLOORS = {
    { { 3.175, 8.0, -1.42 }, { 3.175, 3.40, 0.57 }, true }, -- the ramp
    { { 3.175, 3.42, 0.60 }, { 3.175, 0, 0.60 }, false }, -- passage and landing
    { { 3.80, 0.10, 0.60 }, { 5.00, 0.10, 1.77 }, true }, -- the steps
    { { 6.50, -1.5, 1.77 }, { 6.50, 3.0, 1.77 }, false }, -- the ring corridor
    { { 5.40, 2.40, 1.775 }, { 7.60, 5.10, 1.775 }, false }, -- round the bend
    { { 7.40, 4.80, 1.78 }, { 9.00, 5.95, 2.49 }, true }, -- up toward the cockpit
    { { 9.00, 5.95, 2.49 }, { 10.6, 7.10, 2.49 }, false },
    { { 9.60, 6.95, 2.50 }, { 11.1, 8.35, 2.78 }, true }, -- the passage
    { { 11.28, 8.40, 2.75 }, { 11.28, 11, 2.75 }, false }, -- the cockpit
}
local slabs: { any } = {}
local stars: { any } = {}
local function lay(p: any, f: any)
    local a, b, far = f[1], f[2], f[3]
    local dx, dy, dz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
    local turn, pitch = math.atan2(-dx, dy), math.atan2(dz, math.sqrt(dx * dx + dy * dy)) - OWN
    local e = if far then { 0, 2.22, 1.709 } else { 0, -2.5, 0 }
    local x, y, z = turned(e, pitch, 0, H + turn)
    local X, Y, Z = landed(if far then b[1] else a[1], if far then b[2] else a[2], (if far then b[3] else a[3]) + FEET)
    Kit.place(p, X - x, Y - y, Z - z, pitch, 0, H + turn)
    if p.h ~= nil then
        Kit.show(p, false)
        try("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", p.h, true, true, false)
    end
end
local function make_solid() for i, p in slabs do lay(p, FLOORS[i]) end end
-- his way, place by place: right, ahead, floor
local WAY = { { 3.175, 3.0, 0.6 }, { 3.15, 0.55, 0.6 }, { 3.75, 0.10, 0.6 }, { 5.15, 0.10, 1.77 }, { 6.10, 0.45, 1.77 }, { 6.20, 2.0, 1.77 }, { 6.25, 3.5, 1.77 }, { 6.85, 4.62, 1.78 }, { 7.9, 5.15, 2.0 }, { 8.9, 5.85, 2.45 }, { 9.55, 7.0, 2.5 }, { 10.35, 7.75, 2.65 }, { 11.2, 8.45, 2.78 }, { 11.28, 9.0, 2.75 } }
local leg = 0
local trail: { { number } } = {}
local function him(): (number, number, number) -- where he is, as a place of the standing ship (z: the middle of his body)
    local h = me()
    if h == nil then return 0, 0, 0 end
    local x, y, z = Kit.at(h)
    if x == nil then return 0, 0, 0 end
    local dx, dy = x - L[1], y - L[2]
    return dx * cos(H) + dy * sin(H), dy * cos(H) - dx * sin(H), z - L[3] - FEET
end
local function go_on() -- on to the next place of his way before he has quite reached this one, so that he never stops
    if leg == 0 then return end
    local x, y, z = him()
    table.insert(trail, { x, y, z, clock })
    if #trail > 400 then table.remove(trail, 1) end
    local w = WAY[leg]
    if (x - w[1]) ^ 2 + (y - w[2]) ^ 2 < (if leg == #WAY then 0.09 else 0.42) then
        if leg == #WAY then leg = 0 return end
        leg += 1
        w = WAY[leg]
        walk(w[1], w[2], w[3] + FEET, 1)
    end
end
local function past(n: number): () -> boolean return function() return leg == 0 or leg > n end end
local function look_at_him(up: number)
    local x, y, z = him()
    aim = { landed(x, y, z + FEET + up) }
end
local function lights()
    -- the engines: a row of blue along the stern, stronger with more power; and the passage behind the ramp
    if open > 0.02 then
        for _, y in { 2.2, 4.8, 7.2 } do
            local a, b, c = on_ship({ 3.175, y, 2.2 })
            Kit.light(a, b, c, { 255, 226, 180 }, 4.5, 14 * math.min(open * 3, 1))
        end
    end
    if indoors then
        for _, q in { { 3.2, 0.4, 2.3, 45 }, { 4.6, 0.1, 3.2, 45 }, { 6.2, -0.6, 3.7, 80 }, { 6.2, 1.8, 3.7, 80 }, { 6.0, 3.8, 3.7, 80 }, { 7.4, 5.0, 3.7, 70 }, { 9.0, 6.0, 4.3, 70 }, { 10.3, 7.7, 4.4, 50 }, { 11.28, 8.9, 4.95, 90 }, { 11.28, 10.0, 5.05, 110 }, { 10.95, 10.95, 4.45, 60 }, { 10.4, 10.7, 4.05, 40, 1 }, { 12.1, 10.7, 4.05, 40, 1 } } do
            local a, b, c = on_ship({ q[1], q[2], q[3] })
            Kit.light(a, b, c, if q[5] then { 120, 170, 255 } else { 255, 238, 214 }, 4.2, q[4])
        end
    end
end

-- ---------- the pictures: how long, what happens at the start, what happens all along (k: 0 to 1)
local function level(x: number, y: number, z: number) -- where the ship is, from its landing place: right, ahead, height of its feet; standing as it will land
    local a, b, c = landed(x, y, z)
    pose.x, pose.y, pose.z = a, b, c + FEET
end
type Shot = { name: string, long: number, first: (() -> ())?, all: (number, number) -> (), till: (() -> boolean)? } -- long: its time, or its longest when it ends by `till`
local skip: { [string]: boolean } = { ["it lifts off"] = true } -- the take-off is seen from the cockpit; without the walk inside it is seen from the sand
local boarded, heard = false, false
local follow: { number }? = nil
local from: { number } = {}
local dimmed = false
local maps: { number }?, tried = nil, 0
-- the left chair at the front, as a chair of the world: with him in the vehicle's own seat the game would show its map. He stands before it, his back to it, and sits down (the call as in sit.luau)
local CHAIR = { 10.67, 10.00, 3.13 }
local sat = 0
local function stand_before_chair()
    local h = me()
    if h == nil then return end
    local a, b, c = landed(CHAIR[1], CHAIR[2] + 0.42, FEET + 2.76)
    try("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h->", h)
    try("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", h, a, b, c + 1, false, false, false, 0)
    try("ENTITY::SET_ENTITY_HEADING", "h,f32->", h, H)
    sat = 0
end
local told = 0
local function sit_down(s: number) -- called all along: asks once he stands, and once more in another way when he has not sat down
    local h = me()
    if h ~= nil and math.abs(s - told) > 0.5 then
        told = s
        local u, v, w = him()
        say(string.format("at %.1f: %.2f %.2f %.2f, facing %.2f, in a scenario %s", s, u, v, w, (ask("ENTITY::GET_ENTITY_HEADING", "h->f32", h) or 0) - H, tostring(ask("PED::IS_PED_USING_ANY_SCENARIO", "h->b", h))))
    end
    if h == nil or (sat == 0 and s < 0.15) or (sat == 1 and s < 9) or sat > 1 then return end
    if sat == 1 and ask("PED::IS_PED_USING_ANY_SCENARIO", "h->b", h) == true then
        say("he sits")
        sat = 9
        return
    end
    sat += 1
    local u, v, w = him()
    say(string.format("sit down, try %d; he is at %.2f %.2f %.2f", sat, u, v, w))
    local a, b, c = landed(CHAIR[1], CHAIR[2], FEET + CHAIR[3])
    try("TASK::TASK_START_SCENARIO_AT_POSITION", "h,u32,v3,f32,i32,b,b,i32,f32,b->", h, 0xCE2530B4, a, b, c + 0.05, H % (2 * pi), -1, true, sat == 2, 0, 0, false) -- the way he looks, in radians (in degrees he sat turned aside, test 51)
end
local function seat_him()
    local h = me()
    if h == nil or ship == nil then return end
    try("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, true)
    try("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", h, ship, -1)
end
local SHOTS: { Shot } = {
    { name = "the call", long = 4.4, first = function()
        level(0, -900, 300)
        power, open, quake = 0, 0, 0
        heard = false
    end, all = function(k)
        if k > 0.86 and not heard then -- it is heard before it is seen
            heard = true
            level(6, 330, 19)
            start("flyby", 1.0, 1200, 70)
            if okp and me() ~= nil then pcall(Phone.hang_up, me()) end
        end
        eyes(mix(5.0, 4.7, k), mix(27.6, 28.0, k), 1.72)
        at(3.2, 30, 1.55)
        fov = mix(38, 34, k)
    end },
    { name = "over his head", long = 4.2, first = function()
        power = 1
    end, all = function(k)
        -- from behind him out to sea, low and fast, climbing and leaning into its turn at the end
        local s = k * 4.2
        local d = 230 - 125 * s
        level(mix(9, 3, k), d, 19 + 0.9 * math.max(0, s - 1.8) ^ 2 * 6)
        pose.yaw, pose.pitch, pose.roll = H + pi, rad(4) + rad(10) * ramp(s, 2.2, 4.4), -rad(34) * ramp(s, 2.5, 4.4)
        eyes(2.4, 33.6, 0.75)
        local ax, ay, az = landed(3.0, 12, 9)
        local sx, sy, sz = on_ship({ 0, 0, 0 })
        local w = ramp(s, 1.65, 2.5) -- the camera waits, then follows it out
        aim = { mix(ax, sx, w), mix(ay, sy, w), mix(az, sz, w) }
        fov = mix(62, 46, ramp(s, 2.2, 4.2))
        quake = 5 * math.exp(-((s - 1.7) / 0.55) ^ 2)
    end },
    { name = "it banks round", long = 3.4, first = function() start("far", 0.8) end, all = function(k)
        -- a wide turn over the water, seen through a long lens
        local r, a = 230, mix(rad(-62), rad(64), k)
        level(-190 + r * sin(a), -520 - r * cos(a), mix(95, 62, k))
        pose.yaw = H - pi / 2 - a -- along the circle
        pose.roll, pose.pitch = rad(47) * (1 - 0.35 * ramp(k, 0.7, 1)), rad(3)
        power = 0.8
        eyes(-6, 27, 1.6)
        at_ship({ 0, 0, 0 })
        fov = mix(8.5, 9.5, k)
        quake = 0.35
    end },
    { name = "the approach", long = 4.6, first = function() start("land", 1.0) end, all = function(k)
        -- out of the sea light toward him, nose up to brake, to a stop over its place
        local u = 1 - k
        level(12 * u ^ 2.4, -260 * u ^ 2.4, 9 + 44 * u ^ 2)
        pose.yaw = H - rad(5) * u ^ 1.5
        pose.pitch, pose.roll = rad(11) * ramp(k, 0, 0.45) * (1 - ramp(k, 0.62, 1)), rad(6) * u
        power = mix(0.8, 0.55, k)
        eyes(mix(6.4, 5.8, k), 34.5, 1.35)
        local sx, sy, sz = on_ship({ 0, 4, 1 })
        aim = { sx, sy, mix(sz, sz - 1.2, k) }
        fov = mix(30, 58, ramp(k, 0, 0.85))
        quake = 0.6 + 1.6 * k
    end },
    { name = "it sets down", long = 4.3, first = function() end, all = function(k)
        local s = k * 4.3
        local z = 9 * (1 - ramp(s, 0, 3.5))
        level(0, 0, z - 0.03)
        pose.yaw, pose.pitch, pose.roll = H, rad(0.9) * sin(s * 1.9) * (1 - ramp(s, 1.6, 3.4)), rad(1.3) * sin(s * 1.4 + 0.6) * (1 - ramp(s, 1.6, 3.4))
        power = 0.55 * (1 - ramp(s, 3.2, 4.6))
        eyes(mix(9.5, 8.6, k), mix(21, 19.6, k), 0.55)
        at(3.4, 5, mix(5.2, 1.6, ramp(s, 0.2, 3.6)))
        fov = 60
        quake = 2.4 * (1 - ramp(s, 3.0, 3.6)) + 3 * math.exp(-((s - 3.4) / 0.16) ^ 2)
    end },
    { name = "the ramp comes down", long = 4.3, first = function()
        level(0, 0, -0.03)
        pose.pitch, pose.roll, power = 0, 0, 0
        stand(3.3, 17.5, 0, pi)
        start("ramp", 1.0, 120)
        steam(0.55)
    end, all = function(k)
        local s = k * 4.3
        open = ramp(s, 0.55, 3.6)
        if s > 2.3 then steam_off() end
        eyes(mix(0.6, 1.1, k), mix(13.2, 12.4, k), 1.05)
        at(3.3, 5.2, mix(1.75, 1.05, k))
        fov = 44
        quake = 0.12 + 0.5 * math.exp(-(s / 0.5) ^ 2)
    end },
    { name = "he walks to it", long = 3.9, first = function()
        make_solid()
        stand(3.25, 14.6, 0, pi)
        walk(3.175, 1.9, 0.60 + FEET, 1)
    end, all = function(k)
        open = 1
        eyes(mix(1.0, 1.3, k), mix(18.4, 15.2, k), 1.45)
        at(3.0, mix(9.5, 6, k), mix(1.35, 1.6, k))
        fov = 46
    end },
    { name = "up the ramp, from inside", long = 7, till = past(1), first = function()
        indoors = true
        leg = 1
        table.clear(trail)
        walk(WAY[1][1], WAY[1][2], WAY[1][3] + FEET, 1)
    end, all = function(k)
        eye = { landed(2.80, -0.36, FEET + 2.10) }
        aim = { landed(3.25, 8.5, mix(1.0, 1.9, math.min(k * 1.8, 1))) }
        fov = 58
    end },
    { name = "up the steps into the ring", long = 6, till = past(4), all = function(k)
        eye = { landed(6.98, mix(0.02, 0.10, k), FEET + 3.32) }
        aim = { landed(4.2, 0.10, FEET + mix(2.1, 2.7, math.min(k * 2, 1))) }
        fov = 66
    end },
    { name = "the ring corridor", long = 5, till = past(6), all = function(k)
        eye = { landed(mix(6.05, 6.35, k), mix(3.9, 4.3, k), FEET + 3.15) }
        look_at_him(0.45)
        fov = 58
    end },
    { name = "the ramp shuts", long = 2.3, first = function()
        start("ramp_up", 0.9, 120)
    end, all = function(k)
        open = 1 - ramp(k * 2.3, 0.05, 1.9)
        eyes(mix(-0.6, -0.2, k), mix(14.2, 14.8, k), 0.7)
        at(3.2, 5.6, 1.5)
        fov = 46
        quake = 0.1
    end },
    { name = "to the cockpit, behind him", long = 6, till = past(11), all = function(k)
        -- on his own trail, a second and a half behind: so it never leaves the corridor
        local q = trail[1]
        for _, r in trail do if r[4] <= clock - 1.45 then q = r end end
        if q ~= nil then
            follow = if follow == nil then { q[1], q[2], q[3] } else { mix(follow[1], q[1], 0.14), mix(follow[2], q[2], 0.14), mix(follow[3], q[3], 0.14) }
            eye = { landed(follow[1], follow[2], follow[3] + FEET + 0.62) }
        end
        look_at_him(0.35)
        fov = 60
    end },
    { name = "he comes into the cockpit", long = 5, till = function() return leg == 0 end, all = function(k)
        eye = { landed(11.62, mix(10.75, 10.6, k), FEET + 4.35) }
        aim = { landed(11.22, 8.4, FEET + 3.95) }
        fov = 62
    end },
    { name = "the engines wake", long = 3.4, first = function()
        leg, open = 0, 0
        stand_before_chair()
        if ship ~= nil then try("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", ship, true, true, false) end
        start("lift", 0.6, 900)
    end, all = function(k)
        sit_down(k * 3.4)
        power, quake = ramp(k, 0.1, 0.9), 0.9 * ramp(k, 0.1, 0.8)
        eyes(mix(-9.5, -8.6, k), mix(-24, -22.5, k), 0.9)
        at(0.5, -11, 3.6)
        fov = 48
    end },
    { name = "he takes his seat", long = 2.9, all = function(k)
        sit_down(3.4 + k * 2.9)
        if maps ~= nil then -- a test: which of the game's kinds of map shows none
            local n = math.floor(k * 3.99) + 1
            if n ~= tried then
                tried = n
                say("map kind " .. n .. ": " .. maps[n])
                try("MAP::_SET_RADAR_CONFIG_TYPE", "u32->", maps[n])
            end
        end
        eye = { landed(mix(11.40, 11.32, k), mix(11.25, 11.12, k), FEET + 4.12) }
        aim = { landed(10.42, 9.92, FEET + 3.84) }
        fov = 46
        power, quake = 0.5, 0.5
    end },
    { name = "lift-off from the cockpit", long = 6.6, first = function()
        local h = me()
        if h ~= nil then try("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false) end
        start("lift", 0.9)
    end, all = function(k)
        local s = k * 8
        level(0, -3 * ramp(s, 2.5, 6), 17 * ramp(s, 0.4, 6.4))
        pose.yaw = H + rad(75) * ramp(s, 2.6, 8.4)
        pose.roll, pose.pitch = -rad(9) * ramp(s, 2.8, 5) + rad(0.7) * sin(s * 2.1), -rad(3) * ramp(s, 1.2, 3) + rad(4) * ramp(s, 4, 7)
        power = mix(0.5, 1, ramp(s, 0, 4))
        rigid, tip = true, -rad(3)
        eye = { on_ship({ 11.28, 9.05, 4.42 }) }
        fov = 72
        quake = 1.3 * (1 - 0.6 * ramp(s, 2, 6))
    end },
    { name = "it lifts off", long = 5.2, first = function()
        rigid = false
        open = 0
        local h = me()
        if h ~= nil and ship ~= nil and not boarded then
            boarded = true
            try("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, false)
            try("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", ship, true, true, false)
        end
        start("lift", 1.0)
    end, all = function(k)
        local s = k * 5.4
        level(0, -3 * ramp(s, 2.5, 5.4), 15 * ramp(s, 0.5, 5.2))
        pose.yaw = H + rad(75) * ramp(s, 2.2, 5.9)
        pose.roll, pose.pitch = -rad(9) * ramp(s, 2.4, 4.2) + rad(0.8) * sin(s * 2.2), -rad(3) * ramp(s, 1.2, 3) + rad(5) * ramp(s, 3.6, 5.4)
        power = mix(0.5, 1, ramp(s, 0, 4))
        eyes(mix(15, 16.5, k), mix(20, 22, k), 0.6)
        at_ship({ 0, 0, -0.6 })
        fov = mix(56, 62, k)
        quake = 2.6 * (1 - 0.6 * ramp(s, 2, 5))
    end },
    { name = "away", long = 3.4, first = function() rigid, indoors = false, false start("away", 1.0) end, all = function(k)
        -- low over the beach and out, the camera on the sand turns after it
        local s = k * 4.4
        local d = 7 * s + 15 * s * s
        local y = H + rad(75) + rad(20) * ramp(s, 0, 3)
        local a, b = -sin(y), cos(y)
        local x0, y0 = landed(0, -3, 0)
        pose.x, pose.y, pose.z = x0 + a * d, y0 + b * d, L[3] + FEET + 15 + 2.2 * s * s
        pose.yaw, pose.roll, pose.pitch = y, -rad(9) - rad(16) * ramp(s, 0.6, 3), rad(5) + rad(7) * ramp(s, 0.8, 3)
        power = 1
        eyes(16.5, 22, 0.6)
        at_ship({ 0, 0, 0 })
        fov = mix(62, 34, ramp(s, 1, 4.4))
        quake = 1.8 * (1 - ramp(s, 1, 4))
    end },
    { name = "out over the sea", long = 4.0, first = function() start("cruise", 0.9) end, all = function(k)
        local s = k * 5.8
        local y = H + pi - rad(48) - rad(34) * ramp(s, 1.0, 5.8)
        if s < 0.02 or pose.t0 == nil then
            pose.t0 = true
            local x0, y0 = landed(-150, -120, 0)
            pose.x, pose.y, pose.z = x0, y0, L[3] + 46
        end
        pose.yaw, pose.roll, pose.pitch = y, rad(20) * sin(pi * ramp(s, 0.6, 5.8)), rad(2.5) + rad(3) * ramp(s, 3, 6)
        power = 1
        local x, yy, z = turned({ mix(-15, 13, ramp(s, 0, 5.8)), mix(-33, -40, k), mix(7.5, 10.5, k) }, 0, 0, y)
        eye = { pose.x + x, pose.y + yy, pose.z + z }
        at_ship({ 0, 6, 0.5 })
        fov = 58
        quake = 0.5
    end },
    { name = "the jump", long = 3.9, first = function()
        start("hyper", 1.0, 4000)
        from = { pose.x, pose.y, pose.z, pose.pitch, pose.roll, pose.yaw }
        pcall(Kit.effect_file, "anm_fog")
    end, all = function(k)
        -- it steadies, the stars stretch, and it is gone; what is left is their light rushing past
        local s = k * 3.9
        local q = from
        local still = ramp(s, 0, 1.2)
        pose.pitch, pose.roll, pose.yaw = mix(q[4], rad(4), still), q[5] * (1 - still), q[6]
        local gone = if s > 1.95 then math.min(26000 * (s - 1.95) ^ 3, 4000) else 0
        local d = 78 * s + 26 * math.max(0, s - 1.2) ^ 2
        local x, y, z = turned({ 0, 1, 0 }, pose.pitch, 0, pose.yaw)
        pose.x, pose.y, pose.z = q[1] + x * (d + gone), q[2] + y * (d + gone), q[3] + z * (d + gone)
        power = 1 + 3 * ramp(s, 0.6, 1.9)
        -- the camera goes along behind it, but does not jump
        local a, b, c = turned({ 0, -41, 8 }, pose.pitch, 0, pose.yaw)
        eye = { q[1] + x * d + a, q[2] + y * d + b, q[3] + z * d + c }
        aim = { eye[1] + x * 100, eye[2] + y * 100, eye[3] + z * 100 - 9 * (1 - ramp(s, 1.5, 2.1)) }
        fov = 58 - 8 * ramp(s, 0.4, 1.6) + 46 * ramp(s, 1.75, 2.15)
        quake = 0.5 + 3 * ramp(s, 1.0, 1.9) + 5 * math.exp(-((s - 2.0) / 0.18) ^ 2)
        for i, p in stars do -- they come from far ahead, faster and faster; the one that has passed begins again
            local u = 90 * math.max(0, s - 1.25) ^ 2 + 1500 * math.max(0, s - 1.85)
            local ahead = 790 - (u + (i - 1) * 395) % 780
            local m, n, o = turned({ 0, ahead, 0 }, pose.pitch, 0, pose.yaw)
            Kit.place(p, eye[1] + m, eye[2] + n, eye[3] + o, pose.pitch, i * 1.3, pose.yaw)
            Kit.show(p, s > 1.3 and s < 3.6)
        end
        if s > 1.9 then Kit.light(eye[1] + x * 30, eye[2] + y * 30, eye[3] + z * 30, { 170, 205, 255 }, 90, 900 * math.exp(-((s - 2.05) / 0.22) ^ 2)) end
        if s > 3.25 and not dimmed then
            dimmed = true
            try("CAMERA::_INITIATE_SCREEN_FADE_OUT", "u32,i32,i32,i32,i32,b,i32,i32->", vise.joaat("falcon_jump"), 380, 225, 238, 255, false, 0, 21) -- into light
        end
    end },
}

-- ---------- from start to end
local function clear_up(hand_over: boolean)
    if dimmed then try("CAMERA::_REVOKE_SCREEN_FADE_OUT", "u32,i32,i32->", vise.joaat("falcon_jump"), 900, 21) end
    dimmed = false
    if cam ~= nil then
        try("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, hand_over, 1200, true, false, 0)
        try("CAMERA::DESTROY_CAM", "i32,b->", cam, false)
        cam = nil
    end
    hush()
    Parts.drop()
    vise.events.emit("sit:quiet", { on = false })
    for _, p in slabs do Kit.drop(p) end
    table.clear(slabs)
    for _, p in stars do Kit.drop(p) end
    table.clear(stars)
    steam_off()
    leg, rigid, indoors, follow = 0, false, false, nil
    local h = me()
    if h ~= nil then try("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, true) end
end
local function finish()
    if dimmed then -- out of the jump: a kilometre and a half on, at a height to fly at
        local x, y = turned({ 0, 1500, 0 }, 0, 0, from[6])
        pose.x, pose.y, pose.z, pose.pitch, pose.roll, pose.yaw = from[1] + x, from[2] + y, L[3] + 300, rad(3), 0, from[6]
        put_ship()
    end
    -- the ramp hangs on the ship from now on, the ship is let go at speed and falcon.luau minds it
    if ship ~= nil then
        if board ~= nil and board.h ~= nil then
            try("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->", board.h, ship, 0, HINGE[1] - IN_MODEL[1], HINGE[2] - IN_MODEL[2], HINGE[3] - IN_MODEL[3], 0, 0, 0, false, false, false, false, 2)
        end
        local h = me() -- only now is he put in his seat: with him in it the game shows its map over the film
        if h ~= nil then
            try("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, true)
            try("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", h, ship, -1)
        end
        try("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ship, false)
        try("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", ship, true, true, false)
        try("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ship, true, true, false)
        try("PHYSICS::ACTIVATE_PHYSICS", "h->", ship)
        push = 0.9
        vise.events.emit("falcon:adopt", {})
    end
    clear_up(true)
    stage = "off"
    say("done")
    vise.events.emit("falcon:called", { done = true })
end
local function give_up(why: string)
    say("stopped: " .. why)
    clear_up(false)
    if ship ~= nil and Kit.there(ship) then
        local b = buffer.create(16)
        buffer.writestring(b, 0, ship, 16)
        try("VEHICLE::DELETE_VEHICLE", "buf->", b)
    end
    if board ~= nil then Kit.drop(board) end
    ship, board, stage = nil, nil, "off"
    vise.events.emit("falcon:called", { done = false, why = why })
end
-- Calling it just puts it there, parked (owner, 2026-12-31); the flight-in film only with { film = true }
local again = 0
vise.on_tick(function(dt: number)
    if again > 0 then
        again -= dt
        if again <= 0 then vise.events.emit("falcon:switch", { on = true }) end
    end
end)
vise.events.on("falcon:call", function(how: any)
    if stage ~= "off" then return end
    if not (type(how) == "table" and how.film == true) then
        vise.events.emit("falcon:switch", { on = false }) -- one at a time
        again = 0.5
        return
    end
    local h = me()
    if h == nil then return end
    local x, y, z = Kit.at(h)
    if x == nil then return end
    if board ~= nil then Kit.drop(board) board = nil end
    vise.events.emit("falcon:switch", { on = false }) -- one at a time
    -- it lands 30 m before him with its nose toward him
    local a = ask("ENTITY::GET_ENTITY_HEADING", "h->f32", h) or 0
    H = a + pi
    local ox, oy = turned({ 3.2, 30, 0 }, 0, 0, H) -- he is 3.2 m to the right of its middle, in line with the ramp
    local cx, cy = x - ox, y - oy
    L = { cx, cy, Kit.ground(cx, cy, z + 40) or (z - 1) }
    vise.events.emit("sit:quiet", { on = true })
    stage, t, boarded, ship, pose.t0 = "load", 0, false, nil, nil
    first = if type(how) == "table" and type(how.from) == "number" then how.from else 1 -- tests: begin with a later picture
    if type(how) == "table" and how.film == true then maps = how.maps try("CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", HOUR, MINUTE, 0, true) end -- sunset, as the owner chose for the film
    try("STREAMING::REQUEST_MODEL", "u64->", PAINTS)
    try("TASK::CLEAR_PED_TASKS", "h->", h)
    if okp then pcall(Phone.call, h) else say("no phone: " .. tostring(Phone)) end
    said = false
    Kit.effect_file("anm_fog")
    say(string.format("asked at %.1f %.1f, lands at %.1f %.1f %.2f", x, y, L[1], L[2], L[3]))
end)
vise.on_tick(function(dt: number)
    dt = math.min(dt, 0.1)
    Kit.models(dt)
    if push > 0 and ship ~= nil then -- let go in the air it stood still and fell (test 48): its speed is given to it until it keeps it
        push -= dt
        local x, y, z = turned({ 0, 85, 5 }, pose.pitch, 0, pose.yaw)
        try("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", ship, x, y, z)
    end
    if stage == "off" then
        if board ~= nil and (ship == nil or not Kit.there(ship)) then
            Kit.drop(board)
            board, ship = nil, nil
        end
        return
    end
    t += dt
    if stage == "load" then
        if ask("STREAMING::HAS_MODEL_LOADED", "u64->b", PAINTS) == true and t > 0.5 then -- ship and ramp only now: loaded before their pictures they stay white or black (tests 39, 43)
            try("STREAMING::REQUEST_MODEL", "u64->", JET)
            try("STREAMING::REQUEST_MODEL", "u64->", RAMP)
            if ask("STREAMING::HAS_MODEL_LOADED", "u64->b", RAMP) == true and ask("STREAMING::HAS_MODEL_LOADED", "u64->b", JET) == true then
                local x, y, z = landed(0, -60, 0)
                try("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", JET, x, y, z + 3, H)
                board = Kit.model(RAMP, x, y, z + 6)
                for i = 1, #FLOORS do slabs[i] = Kit.model(SLOPE, x - 16 + 4 * i, y - 12, z + 8) end
                for i = 1, 2 do stars[i] = Kit.model(STARS, x, y - 20 * i, z + 12) end
                stage, t = "wait", 0
            end
        elseif t > 15 then
            give_up("the pictures do not load")
        end
        return
    elseif stage == "wait" then
        if ship == nil then
            local x, y, z = landed(0, -60, 0)
            for _, h in Kit.near(x, y, z, 40, Kit.CAR) do
                if low(ask("ENTITY::GET_ENTITY_MODEL", "h->u64", h)) == low(JET) then
                    ship = h
                    try("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
                    try("VEHICLE::SET_VEHICLE_IS_STOLEN", "h,b->", h, false) -- his own ship, not a jet taken from the army
                    try("VEHICLE::SET_VEHICLE_HAS_BEEN_OWNED_BY_PLAYER", "h,b->", h, true)
                    try("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
                    try("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", h, false, false, false)
                    try("ENTITY::SET_ENTITY_LOD_DIST", "h,i32->", h, 3000)
                    try("VEHICLE::CONTROL_LANDING_GEAR", "h,i32->", h, 3)
                    break
                end
            end
        end
        local held = 0
        for _, p in slabs do if p.h ~= nil then held += 1 end end
        local all = ship ~= nil and board.h ~= nil and held == #FLOORS
        if (all and t > 1.6) or t > 12 then
            say(string.format("ship %s, ramp %s, floors %d of %d", tostring(ship ~= nil), tostring(board.h ~= nil), held, #FLOORS))
            if ship == nil then return give_up("the ship was not made") end
            pose.pitch, pose.roll, pose.yaw = 0, 0, H
            stage, shot, t, clock = "play", first - 1, 1e9, 0
        end
        return
    end
    -- play
    if clock > 1 and not said then
        said = true
        if okp and me() ~= nil then pcall(Phone.log_state, me()) end
    end
    bare -= dt
    if bare <= 0 and ship ~= nil then -- the jet's wheels and number: again and again, for its parts come one by one
        bare = 1
        for _, part in { 0x546DEA24, 0x549E9722, 0xCB364A52, 0xCCDBC720 } do try("VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", ship, part) end
    end
    if ship == nil or not Kit.there(ship) then return give_up("the ship is gone") end
    clock += dt
    local new = false
    go_on()
    if shot < first or t >= SHOTS[shot].long or (SHOTS[shot].till ~= nil and t > 0.8 and SHOTS[shot].till()) then
        shot += 1
        while skip[(SHOTS[shot] or {}).name] do shot += 1 end
        t, new = 0, true
        if shot > #SHOTS then return finish() end
        say("shot " .. shot .. ": " .. SHOTS[shot].name)
        local f = SHOTS[shot].first
        if f ~= nil then f() end
    end
    local s = SHOTS[shot]
    s.all(math.clamp(t / s.long, 0, 1), dt)
    if s.name == "out over the sea" then -- flies on by itself: no fixed path
        local x, y, z = turned({ 0, 78, 0 }, pose.pitch, 0, pose.yaw)
        pose.x += x * dt
        pose.y += y * dt
        pose.z += z * dt
        s.all(math.clamp(t / s.long, 0, 1), dt)
    end
    put_ship()
    lights()
    if new then cut() else look() end
    for _, id in hums do pcall(vise.audio.move, id, pose.x, pose.y, pose.z) end
    if ship ~= nil and Kit.there(ship) then Parts.set(math.min(dt, 0.1), ship, pose.z - FEET - L[3] < 12, power > 0.02, (power - 0.5) * 2) end
    pcall(vise.audio.listener, eye[1], eye[2], eye[3], math.atan2(-(aim[1] - eye[1]), aim[2] - eye[2]))
end)
vise.on_unload(function() if stage ~= "off" then give_up("the script was unloaded") end end)
say("ready")
