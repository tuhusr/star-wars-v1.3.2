--!strict
-- What Blue and Red do to the world (the owner, 2026-12-27). Neither ever just erases something: only Purple does.
-- Blue drags in everything in its reach, tears it apart, crushes it and swallows it, to be seen. Red throws everything back, torn-off parts too, and bursts when something runs into it.
local Kit = require("sw_kit")
local Force = {}
local try, ask = Kit.try, Kit.ask
local PACE = 0.75 -- how fast Blue takes a car in; 1 was slightly too fast (the owner, 2026-12-27: "maybe slow it down to 75%")
local DOORS = 5 -- four doors, hood, trunk: 0 to 5
local WRECK = "0x3CCDC7D7248BF342" -- prop_am_wreck_compact_blista2_01a: a car pressed flat, 4 m long, of the game itself. A real car cannot be made smaller, this can
type Held = { t: number, seen: number, doors: number, tear: number, limp: number, size: number, turn: number }
local held: { [string]: Held } = {} -- what Blue has hold of
local hit: { [string]: number } = {} -- when Red threw it last
type Crush = { part: Kit.Part, t: number, from: number, x: number, y: number, z: number, a: number, lift: number }
local wrecks: { Kit.Part } = {}
local crushed: { Crush } = {}
local clock, burst, odd = 0, -9, false
Force.WRECK = WRECK
-- His Infinity: what the moves throw about goes past him and does not push him (the owner, 2026-12-26: "his body should not be effected by the push and pull of red and blue")
local him: string? = nil
function Force.guard(ped: string?) him = ped end
local function past(h: string) if him ~= nil then try("ENTITY::SET_ENTITY_NO_COLLISION_ENTITY", "h,h,b->", h, him, false) end end
Force.past = past

function Force.ready(x: number, y: number, z: number) -- the wrecks are made before they are needed, one place each
    while #wrecks < 4 do table.insert(wrecks, Kit.model(WRECK, x + 14 * #wrecks - 21, y - 14, z)) end
end
function Force.clear()
    for _, p in wrecks do Kit.drop(p) end
    wrecks, crushed, held, hit = {}, {}, {}, {}
end
-- A car that is thrown about does not blow up or catch fire by itself, and its metal bends easily.
function Force.tame(h: string)
    for _, n in { "ENGINE_FIRES", "PETROL_TANK_DAMAGE", "PETROL_TANK_FIRES" } do try("VEHICLE::SET_DISABLE_VEHICLE_" .. n, "h,b->", h, true) end
    try("VEHICLE::SET_DISABLE_EXPLODE_FROM_BODY_DAMAGE_ON_COLLISION", "h,b->", h, true)
    try("VEHICLE::_SET_VEHICLE_DEFORMATION_SCALE", "h,f32->", h, 10)
    for w = 0, 7 do try("VEHICLE::SMASH_VEHICLE_WINDOW", "h,i32->", h, w) end
end
local function spin(h: string, much: number)
    try("ENTITY::SET_ENTITY_ANGULAR_VELOCITY", "h,v3->", h, (math.random() - 0.5) * much, (math.random() - 0.5) * much, (math.random() - 0.5) * much)
end
Force.spin = spin
function Force.tear(h: string, share: number) -- that part of its doors, hood and trunk
    for i = 0, DOORS do if math.random() < share then try("VEHICLE::SET_VEHICLE_DOOR_BROKEN", "h,i32,b->", h, i, false) end end
end
local function tear(h: string, i: number) try("VEHICLE::SET_VEHICLE_DOOR_BROKEN", "h,i32,b->", h, i, false) end -- it flies off as a thing of its own

local function press(h: string, x: number, y: number, z: number, px: number, py: number, pz: number): boolean -- the car becomes the wreck
    for _, p in wrecks do
        local free = p.h ~= nil
        for _, c in crushed do free = free and c.part ~= p end
        if free then
            local dx, dy = px - x, py - y
            table.insert(crushed, { part = p, t = 0, from = math.max(math.sqrt(dx * dx + dy * dy), 0.5), x = x, y = y, z = z, a = math.atan2(dy, dx), lift = pz - z })
            Kit.sound(if math.random() < 0.5 then "purple_hit1" else "purple_hit2", px, py, pz, 1.2, 14, 260)
            Kit.once("ent_core", "ent_dst_metal_frag", px, py, pz, 1.6)
            Kit.rumble(220, 200)
            return true
        end
    end
    return false
end
local LAST = 0.85 / PACE -- seconds from the car to nothing
-- the wrecks on their way into the core: pressed together, whirled round it, smaller and smaller
function Force.crushing(dt: number, x: number?, y: number?, z: number?)
    clock += dt
    for i = #crushed, 1, -1 do
        local c = crushed[i]
        c.t += dt
        if x ~= nil and y ~= nil and z ~= nil then c.x, c.y, c.z = x, y, z end
        local k = math.min(c.t / LAST, 1)
        local far, a = c.from * (1 - k) ^ 1.6, c.a + k * k * 9
        Kit.place(c.part, c.x + math.cos(a) * far, c.y + math.sin(a) * far, c.z + c.lift * (1 - k) ^ 2, k * 7, k * 5, a * 1.7)
        Kit.size(c.part, 0.95 * (1 - k) ^ 0.75 + 0.03)
        Kit.show(c.part, k < 1)
        if k >= 1 then table.remove(crushed, i) end
    end
end

-- skip: what is not touched. swallow: takes it out of the world. other: the middle of Red; what is nearer to it is Red's
type Place = { x: number, y: number, z: number }
local function nearer(px: number, py: number, pz: number, d: number, other: Place?): boolean
    return other ~= nil and (px - other.x) ^ 2 + (py - other.y) ^ 2 + (pz - other.z) ^ 2 < d * d
end
function Force.blue(at: Place, size: number, reach: number, dt: number, skip: (string) -> boolean, swallow: (string, number, number, number, number) -> (), other: Place?, gain: number?, keep: boolean?) -- gain: how much stronger; keep: people are only dragged, not swallowed
    odd = not odd
    for _, kind in if odd then { Kit.CAR, Kit.PED, Kit.THING } else { Kit.CAR, Kit.PED } do -- things only in every second picture: there are many
        for _, h in Kit.near(at.x, at.y, at.z, reach, kind) do
            local e = held[h]
            if e ~= nil and e.seen < 0 or e == nil and skip(h) then continue end
            local px, py, pz = Kit.at(h)
            if px == nil then continue end
            local high = if kind == Kit.CAR then 1.0 else 0 -- cars come in over the top, where one sees it
            local dx, dy, dz = at.x - px, at.y - py, at.z + high - pz
            local d = math.max(math.sqrt(dx * dx + dy * dy + dz * dz), 0.05)
            if nearer(px, py, pz, d, other) then continue end
            if e == nil then
                e = { t = 0, seen = 0, doors = 0, tear = 0.12, limp = 0, size = 1, turn = if math.random() < 0.5 then 1 else -1 }
                held[h] = e
                past(h)
                if kind == Kit.CAR then
                    Force.tame(h)
                    try("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true) -- else traffic takes it away
                    spin(h, 8 * PACE)
                end
            end
            e.t += dt
            local k = math.clamp(1 - d / reach, 0, 1)
            if kind == Kit.CAR then
                e.tear -= dt
                if e.tear <= 0 and e.doors <= DOORS and k > 0.2 then
                    tear(h, e.doors)
                    e.doors += 1
                    e.tear = 0.09 / PACE
                    spin(h, 14 * PACE)
                end
                if d < size + 2.1 and e.t > 0.35 and press(h, at.x, at.y, at.z, px, py, pz) then
                    e.seen = -1
                    swallow(h, kind, px, py, pz)
                    continue
                end
            elseif kind == Kit.PED then
                e.limp -= dt
                if e.limp <= 0 then
                    e.limp = 1.2
                    Kit.limp(h)
                end
                if d < size and not keep then
                    e.seen = -1
                    swallow(h, kind, px, py, pz)
                    continue
                end
            else
                if e.doors == 0 and (k > 0.55 or e.t > 0.5) then
                    e.doors = 1
                    try("ENTITY::_FORCE_SHATTER_ENTITY", "h,h->", h, h)
                end
                local s = math.clamp((d - size * 0.5) / 3, 0.06, 1) -- squeezed the nearer it comes
                if s < e.size - 0.03 then
                    e.size = s
                    try("OBJECT::_SET_OBJECT_SCALE", "h,f32->", h, s)
                end
                if d < size + 0.2 then
                    e.seen = -1
                    swallow(h, kind, px, py, pz)
                    continue
                end
            end
            local v = (7 + 17 * k) * (if kind == Kit.CAR then PACE else 1) * (gain or 1) -- metres a second; the owner: it "aggressively attracts everything in its radius"
            if keep and kind == Kit.PED then v *= math.clamp((d - size - 0.4) / 1.5, -0.4, 1) end -- they hang round it
            local round = v * 0.6 * e.turn * math.min(1, d / 3)
            local flat = math.max(math.sqrt(dx * dx + dy * dy), 0.05)
            Kit.push(h, dx / d * v - dy / flat * round, dy / d * v + dx / flat * round, dz / d * v + (if kind == Kit.CAR then 2.5 else 1.5) * (1 - k))
        end
    end
end
-- true: something ran into it, it bursts
function Force.red(at: Place, size: number, reach: number, skip: (string) -> boolean, other: Place?, small: boolean?): boolean -- small: only things, the cars and people are for the blast
    local run = false
    clock += if small then 0.034 else 0
    for _, kind in if small then { Kit.THING } elseif odd then { Kit.CAR, Kit.PED } else { Kit.CAR, Kit.PED, Kit.THING } do
        for _, h in Kit.near(at.x, at.y, at.z, reach, kind) do
            if clock - (hit[h] or -9) < 0.3 or skip(h) then continue end
            local px, py, pz = Kit.at(h)
            if px == nil then continue end
            local dx, dy, dz = px - at.x, py - at.y, pz - at.z
            local d = math.max(math.sqrt(dx * dx + dy * dy + dz * dz), 0.05)
            if nearer(px, py, pz, d, other) then continue end
            local first = hit[h] == nil
            hit[h] = clock
            if first then past(h) end
            local close = d < size + (if kind == Kit.CAR then 2.6 else 0.9)
            run = run or close and clock - burst > 0.5
            local k = math.clamp(1 - (d - size) / reach, 0, 1)
            local v = (if kind == Kit.CAR then 12 + 22 * k else 9 + 17 * k) * (if close then 1.25 else 1)
            local flat = math.max(math.sqrt(dx * dx + dy * dy), 0.05)
            if kind == Kit.CAR then
                if first then
                    Force.tame(h)
                    local sure = math.random(0, DOORS) -- one part comes off in any case
                    for i = 0, DOORS do if i == sure or math.random() < 0.35 + 0.65 * k then tear(h, i) end end -- the parts are things of their own now: next time they are thrown too
                end
                spin(h, 12 * k + 4)
            elseif kind == Kit.PED then
                Kit.limp(h)
            elseif first and k > 0.5 then
                try("ENTITY::_FORCE_SHATTER_ENTITY", "h,h->", h, h)
            end
            Kit.push(h, dx / flat * v, dy / flat * v, 4 + 7 * k)
        end
    end
    if run then
        burst = clock
        Kit.sound(if math.random() < 0.5 then "purple_hit1" else "purple_hit2", at.x, at.y, at.z, 1.5, 18, 320)
        Kit.rumble(260, 255)
    end
    return run
end
-- ---------- the blast at the end of a throw: everything in reach flies, nothing is erased. lv 1: people get up again, 2: badly hurt, 3: dead
local function hurt(h: string, k: number, lv: number, ped: string)
    if lv == 1 then return end -- he gets up again
    local now = ask("ENTITY::GET_ENTITY_HEALTH", "h->i32", h)
    if type(now) ~= "number" or now <= 0 then return end
    local left = if lv == 3 and k > 0.2 then 0 else math.max(math.floor(now * 0.3), 1)
    try("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", h, left, ped, false, false)
end
function Force.burst(x: number, y: number, z: number, reach: number, throw: number, lv: number, skip: (string) -> boolean, ped: string): (number, number, number) -- cars, people, things
    local n, cars, people = 0, 0, 0
    for _, kind in { Kit.CAR, Kit.PED, Kit.THING } do
        for _, h in Kit.near(x, y, z, reach + 1.5, kind) do
            if skip(h) then continue end
            local px, py, pz = Kit.at(h)
            if px == nil then continue end
            local ox, oy = px - x, py - y
            local flat = math.max(math.sqrt(ox * ox + oy * oy), 0.4)
            local k = math.clamp(1 - math.max(math.sqrt(flat * flat + (pz - z) ^ 2) - 1.5, 0) / reach, 0, 1)
            local v = throw * (0.35 + 0.65 * k)
            if kind == Kit.CAR then
                cars += 1
                Force.tame(h)
                Force.tear(h, 0.25 * lv * k)
                Force.spin(h, (3 + 4 * lv) * k + 1)
                v *= if lv == 1 then 0.6 else 0.85
            elseif kind == Kit.PED then
                people += 1
                Kit.limp(h)
                hurt(h, k, lv, ped)
            else
                n += 1
                if n > 60 then break end
                if k > 0.15 then try("ENTITY::_FORCE_SHATTER_ENTITY", "h,h->", h, ped) end
            end
            past(h)
            Kit.push(h, ox / flat * v, oy / flat * v, 3 + v * 0.28)
        end
    end
    for i = 1, 3 + 2 * lv do
        local a, far = i * 2.4, reach * (0.15 + 0.45 * i / (3 + 2 * lv))
        Kit.once("ent_core", "ent_dst_dust", x + math.cos(a) * far, y + math.sin(a) * far, z - 0.3, 0.8 + 0.7 * lv)
    end
    Kit.sound(if lv == 3 then "purple_born" elseif lv == 2 then "purple_hit2" else "purple_hit1", x, y, z, 1 + 0.35 * lv, 16 + 8 * lv, 200 + 80 * lv)
    Kit.rumble(180 + 160 * lv, 120 + 45 * lv)
    return cars, people, n
end
-- 1 when Red has just burst, then quickly back to 0
function Force.kick(): number return math.exp(-(clock - burst) * 7) end
function Force.let_go() held, hit = {}, {} end
return Force
