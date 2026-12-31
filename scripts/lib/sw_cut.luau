--!strict
-- What a slash does to what it passes. People: the game's own cut-off limbs, carried to the game by one very small unseen blast on the line
-- of the cut (mod-plans\real-cutting.md). Cars: heavily dented where the blade lands; they stay, nothing tears off, nothing blows up (the
-- owner, 2026-12-28, until cars can really be split). Things: they burst. Walls and ground: a mark that glows, cools and stays.
local Kit = require("sw_kit")
local Force = require("sw_force")
local Aim = require("sw_aim")
local Stage = require("sw_stage")
local try, ask = Kit.try, Kit.ask
local Cut = {}
local SMALL = 41 -- the kind of explosion: 1.5 m, nothing beyond
local A_PICTURE = 8 -- things broken in one picture at most
local MARKS, HOT, STAY = 26, 0.45, 40 -- how many marks, how long they glow, how long they stay
Cut.people, Cut.cars, Cut.things = 0, 0, 0
local clock, room, blood = 0, 0, 0
local hx, hy = 1e9, 1e9

-- ---------- marks
type Mark = { part: Kit.Part, hot: Kit.Part?, t: number, on: boolean, size: number, x: number, y: number, z: number, p: number, r: number, h: number }
local marks: { Mark } = {}
local hots: { Kit.Part } = {}
local turn, now_hot = 0, 0
function Cut.make(models: any, x: number, y: number, z: number): boolean -- one more is asked for, long before the first slash; false: all are there
    if #hots < 8 then
        table.insert(hots, Kit.model(models["hot0_" .. Stage.hour()].hash, x - 20 + 5 * #hots, y + 6, z))
    elseif #marks < MARKS then
        local n = #marks
        table.insert(marks, { part = Kit.model(models.mark0_day.hash, x - 32 + 5 * (n % 13), y + 12 + 6 * (n // 13), z), t = 99, on = false, size = 1, x = 0, y = 0, z = 0, p = 0, r = 0, h = 0 })
    else
        return false
    end
    return true
end
function Cut.drop()
    for _, m in marks do Kit.drop(m.part) end
    for _, p in hots do Kit.drop(p) end
    marks, hots = {}, {}
end
-- the turn (pitch, roll, heading; order 2) that lays the x of a model along a and its z along n
local function turned(ax: number, ay: number, az: number, nx: number, ny: number, nz: number): (number, number, number)
    local yx, yy, yz = ny * az - nz * ay, nz * ax - nx * az, nx * ay - ny * ax -- y = n x a
    return math.asin(math.clamp(yz, -1, 1)), math.atan2(-az, nz), math.atan2(-yx, yy)
end
Cut.turned = turned
function Cut.mark(x: number, y: number, z: number, ax: number, ay: number, az: number, nx: number, ny: number, nz: number, size: number)
    if #marks == 0 then return end
    local d = ax * nx + ay * ny + az * nz -- along the surface
    ax, ay, az = ax - d * nx, ay - d * ny, az - d * nz
    local l = math.sqrt(ax * ax + ay * ay + az * az)
    if l < 0.05 then return end
    ax, ay, az = ax / l, ay / l, az / l
    turn = turn % #marks + 1
    local m = marks[turn]
    m.p, m.r, m.h = turned(ax, ay, az, nx, ny, nz)
    m.x, m.y, m.z, m.t, m.on, m.size = x + nx * 0.012, y + ny * 0.012, z + nz * 0.012, 0, true, size
    Kit.place(m.part, m.x, m.y, m.z, m.p, m.r, m.h)
    Kit.size(m.part, size)
    Kit.show(m.part, true)
    if #hots > 0 then
        now_hot = now_hot % #hots + 1
        local h = hots[now_hot]
        for _, o in marks do if o.hot == h then o.hot = nil end end
        m.hot = h
        Kit.place(h, m.x + nx * 0.006, m.y + ny * 0.006, m.z + nz * 0.006, m.p, m.r, m.h)
        Kit.size(h, size)
        Kit.show(h, true)
    end
end
-- ---------- it is a cut: the blade passes through and pushes nothing (the owner, 2026-12-28: "they may stumble back slightly as they get
-- cut, but they should not be getting thrown and exploded"). The blast that carries the part to the game does push, so whoever was cut is
-- held to a small step back for a moment.
local STEP, HOLD = 1.0, 0.7 -- metres a second back, and for how long
local NUDGE = 0.6 -- the same for a car
type Held = { x: number, y: number, z: number, dx: number, dy: number, left: number }
local held: { Held } = {}
type Car = { x: number, y: number, z: number, dx: number, dy: number, left: number }
local dented: { Car } = {}
local function cars(dt: number)
    for i = #dented, 1, -1 do
        local e = dented[i]
        e.left -= dt
        local best: string?, near = nil, 9
        for _, h in Kit.near(e.x, e.y, e.z, 3, Kit.CAR) do
            local x, y, z = Kit.at(h)
            if x ~= nil then
                local d = (x - e.x) ^ 2 + (y - e.y) ^ 2 + (z - e.z) ^ 2
                if d < near then best, near = h, d end
            end
        end
        if best ~= nil then
            local x, y, z = Kit.at(best)
            e.x, e.y, e.z = x :: number, y, z
            local ok, vx, vy, vz = try("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", best, -1)
            if ok and type(vx) == "number" and (vx * vx + vy * vy > 1 or vz > 0.3) then Kit.push(best, e.dx * NUDGE, e.dy * NUDGE, math.min(vz, 0)) end
            try("VEHICLE::SET_VEHICLE_DOORS_SHUT", "h,b->", best, true)
            try("FIRE::STOP_ENTITY_FIRE", "h,b,b->", best, false, true)
            try("FIRE::STOP_FIRE_IN_RANGE", "v3,f32->", e.x, e.y, e.z, 3)
        end
        if e.left <= 0 then table.remove(dented, i) end
    end
end
-- the blade meets a car: the damage sits where it lands
local function dent(h: string, px: number, py: number, pz: number, dx: number, dy: number, ax: number, ay: number, az: number, force: number, ped: string)
    for _, what in { "ENGINE_FIRES", "PETROL_TANK_DAMAGE", "PETROL_TANK_FIRES" } do try("VEHICLE::SET_DISABLE_VEHICLE_" .. what, "h,b->", h, true) end
    try("VEHICLE::SET_DISABLE_EXPLODE_FROM_BODY_DAMAGE_ON_COLLISION", "h,b->", h, true)
    try("VEHICLE::SET_VEHICLE_EXPLODES_ON_HIGH_EXPLOSION_DAMAGE", "h,b->", h, false)
    try("VEHICLE::_SET_VEHICLE_DEFORMATION_SCALE", "h,f32->", h, 10)
    local x, y, z = Aim.wall(px - dx * 5, py - dy * 5, pz + 0.2, px, py, pz + 0.2, ped, 2) -- the side of it the blade comes to
    if x == nil then x, y, z = px - dx, py - dy, pz + 0.2 end
    for i = if force > 1 then -1 else 0, if force > 1 then 1 else 0 do -- a Cleave: along its edge
        local hx_, hy_, hz_ = (x :: number) + ax * 0.7 * i, y + ay * 0.7 * i, z + az * 0.4 * i
        try("FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", hx_, hy_, hz_, SMALL, 1, false, true, 0)
        Kit.once("ent_core", "ent_dst_metal_frag", hx_, hy_, hz_, 1 + 0.3 * force)
    end
    table.insert(dented, { x = px, y = py, z = pz, dx = dx, dy = dy, left = HOLD })
    Kit.push(h, dx * NUDGE, dy * NUDGE, 0)
end
local function steady(dt: number)
    cars(dt)
    for i = #held, 1, -1 do
        local e = held[i]
        e.left -= dt
        local best: string?, near = nil, 9
        for _, h in Kit.near(e.x, e.y, e.z, 3, Kit.PED) do
            local x, y, z = Kit.at(h)
            if x ~= nil then
                local d = (x - e.x) ^ 2 + (y - e.y) ^ 2 + (z - e.z) ^ 2
                if d < near then best, near = h, d end
            end
        end
        if best ~= nil then
            local x, y, z = Kit.at(best)
            e.x, e.y, e.z = x :: number, y, z
            local ok, vx, vy, vz = try("ENTITY::GET_ENTITY_VELOCITY", "h,i32->v3", best, -1)
            if ok and type(vx) == "number" and (vx * vx + vy * vy > (STEP * 1.6) ^ 2 or vz > 0.4) then
                Kit.push(best, e.dx * STEP, e.dy * STEP, math.min(vz, 0))
            end
        end
        if e.left <= 0 then table.remove(held, i) end
    end
end
function Cut.tick(dt: number, ped: string)
    steady(dt)
    clock += dt
    room = A_PICTURE
    blood = 6
    local x, y = Kit.at(ped)
    if x ~= nil then hx, hy = x, y end
    for _, m in marks do
        if not m.on then continue end
        m.t += dt
        if m.hot ~= nil and m.t > HOT then
            Kit.show(m.hot, false)
            m.hot = nil
        end
        if m.t > STAY then -- it closes
            local k = 1 - (m.t - STAY) / 1.5
            Kit.size(m.part, m.size * math.max(k, 0.02))
            if k <= 0.02 then
                m.on = false
                Kit.show(m.part, false)
            end
        end
    end
end

function Cut.after(_ped: string) end

-- the part the game is to take off at a height over the middle of a body (our plugin, mod-plans\real-cutting.md)
local function part(high: number): number
    local left = math.random() < 0.5
    if high > 0.45 then return 1 end -- the head
    if high > 0.15 then return if left then 5 else 8 end -- upper arm
    if high > -0.1 then return if left then 4 else 7 end -- forearm
    if high > -0.45 then return if left then 11 else 14 end -- thigh
    return if left then 10 else 13 -- calf
end
function Cut.through(h: string, kind: number, px: number, py: number, pz: number, dx: number, dy: number, ax: number, ay: number, az: number, force: number, ped: string, high: number): boolean
    if kind == Kit.PED then
        Cut.people += 1
        try("ENTITY::SET_ENTITY_HEALTH", "h,i32,h,b,b->", h, 0, ped, false, false)
        local up = pz + high
        if (px - hx) ^ 2 + (py - hy) ^ 2 > 9 then -- the game's own blast, unseen, carries the part that comes off
            vise.events.emit("battle:cut", { arm = true, part = part(high), x = px, y = py, z = up })
            try("FIRE::ADD_EXPLOSION", "v3,i32,f32,b,b,f32->", px, py, up, SMALL, 0.05, false, true, 0)
        end
        if blood > 0 then
            blood -= 1
            Kit.once("core", "blood_entry_melee_sharp", px, py, up, 1.6)
            Kit.once("core_blood", "blood_dismemberment_limb", px, py, up, 1.2)
        end
        try("PED::APPLY_PED_DAMAGE_PACK", "h,u32,f32,f32->", h, 1339615167, 0, 1)
        Kit.push(h, dx * STEP, dy * STEP, 0)
        table.insert(held, { x = px, y = py, z = pz, dx = dx, dy = dy, left = HOLD })
        Kit.sound(if Cut.people % 2 == 0 then "slash_flesh1" else "slash_flesh2", px, py, pz, 0.9, 8, 90)
        return true
    elseif kind == Kit.CAR then
        -- nobody near him is blasted
        if (px - hx) ^ 2 + (py - hy) ^ 2 <= 16 then return false end
        Cut.cars += 1
        dent(h, px, py, pz, dx, dy, ax, ay, az, force, ped)
        Kit.sound(if Cut.cars % 2 == 0 then "slash_metal1" else "slash_metal2", px, py, pz, 1.1, 12, 200)
        return true
    end
    if room <= 0 then return false end -- in the next picture
    room -= 1
    Cut.things += 1
    try("ENTITY::_FORCE_SHATTER_ENTITY", "h,h->", h, ped)
    Force.past(h)
    return true
end
-- against a wall or into the ground
function Cut.stone(x: number, y: number, z: number, size: number, loud: boolean)
    Kit.once("ent_core", "ent_dst_dust", x, y, z, size)
    if loud then Kit.sound(if math.random() < 0.5 then "slash_stone1" else "slash_stone2", x, y, z, 0.9, 12, 220) end
end
function Cut.stop() held, dented = {}, {} end
return Cut
