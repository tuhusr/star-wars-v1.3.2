--!strict
-- Sukuna's slashes (the owner, 2026-12-26 and 28). LB tapped: Dismantle, three to five crossing slashes that fly far, tap after tap, right and left hand in turn. LB held and let go: Cleave,
-- one huge wide slash, more power, shorter reach. He flicks two fingers, almost bored; for Cleave he swings the whole arm. The blades: tools\slash.py. What they do: battle_cut.luau.
local Kit = require("sw_kit")
local Force = require("sw_force")
local Aim = require("sw_aim")
local Stage = require("sw_stage")
local Cut = require("sw_cut")
local Models: any = require("sw_slash_models")
local try = Kit.try
local Slash = {}
local body = Stage.body
-- ---------- seconds, metres
local HOLD, FULL = 0.25, 0.85 -- longer than this is a Cleave; it is fully grown after so long
local LEAVE, SWING = 0.11, 0.14 -- from letting go to the blade leaving the hand
local PAUSE, AFTER = 0.06, 0.50 -- between two Dismantles; the pause after a Cleave
local ONE = { speed = 72, far = 62, grow = 6 } -- Dismantle
local BIG = { speed = 60, far = 27, grow = 10 } -- Cleave
local HELP = 0.05 -- radians: it goes for somebody so near the line of sight
local RED = { 255, 46, 38 }
local BREAKS = 14 -- things one slash breaks: the pieces are things too, and were broken again and again (165 in four taps)
local EACH = 8 -- blades of each of the three shapes: enough for five Dismantles in the air

type Blade = { part: Kit.Part, a: number, side: number, up: number, back: number, size: number }
type Fly = { x: number, y: number, z: number, dx: number, dy: number, dz: number, gone: number, far: number, speed: number, grow: number, big: boolean, power: number, blades: { Blade }, done: { [string]: boolean }, cut: number, t: number, broke: number }
local pool: { [string]: { Kit.Part } } = {}
local busy: { [Kit.Part]: boolean } = {}
local flying: { Fly } = {}
local aim = Aim.arm("slash", 1)
local stage, t, hand, cool, rest, stiff = "idle", 0, 0, 0, 0, 0 -- stage: idle, press, charge, leave (Dismantle), swing (Cleave)
local power, again, flicker = 1, false, 0
local hum: number? = nil
local sets, wait = "", 0
Slash.test = nil :: { t: number, taps: number, every: number, hold: number }? -- the test plays it by itself: so many taps, or held so long
for _, m in Models do Stage.own(m.hash) end

-- ---------- the blades wait hidden under him
function Slash.fetch(dt: number)
    wait -= dt
    if wait > 0 then return end
    local p = Kit.me()
    if p == nil then return end
    local x, y, z = Kit.at(p)
    if x == nil then return end
    z -= 22
    if sets ~= Stage.hour() then
        if sets ~= "" then Slash.drop() end -- it happens twice a day
        sets = Stage.hour()
    end
    wait = 0.12
    local n = 0
    for i = 0, 2 do -- one more in turn, so that a few of each are there soon
        local list = pool["blade" .. i] or {}
        pool["blade" .. i] = list
        n += #list
    end
    if n < 3 * EACH then
        local q = Kit.model(Models["blade" .. n % 3 .. "_" .. sets].hash, x - 30 + 6 * (n % 11), y - 8 - 7 * (n // 11), z)
        table.insert(pool["blade" .. n % 3], q)
        return
    end
    local two = pool.big or {}
    pool.big = two
    if #two < 2 then
        local q = Kit.model(Models["big0_" .. sets].hash, x - 10 + 20 * #two, y - 34, z)
        table.insert(two, q)
        return
    end
    if Cut.make(Models, x, y, z) then return end
    wait = 1.2
    local k = 0
    for _, list in pool do
        for _, q in list do
            k += 1
            if q.h ~= nil and not q.shown and math.abs(q.x - x) + math.abs(q.y - y) > 60 then Kit.place(q, x - 30 + 6 * (k % 11), y - 8 - 7 * (k // 11), z, 0, 0, 0) end
        end
    end
end
function Slash.drop()
    for _, f in flying do for _, b in f.blades do busy[b.part] = nil end end
    flying = {}
    for _, list in pool do for _, q in list do Kit.drop(q) end end
    pool, busy, sets = {}, {}, ""
    Cut.drop()
end
local function take(name: string): Kit.Part?
    for _, q in pool[name] or {} do
        if q.h ~= nil and not busy[q] then
            busy[q] = true
            return q
        end
    end
    return nil
end
local function put(q: Kit.Part, x: number, y: number, z: number, p: number, r: number, h: number, size: number, on: boolean)
    Kit.place(q, x, y, z, p, r, h)
    Kit.size(q, size)
    Kit.show(q, on)
end
local function give(q: Kit.Part)
    Kit.show(q, false)
    busy[q] = nil
end

-- ---------- across the flight: to its right, and up
local function across(f: Fly): (number, number, number, number, number, number)
    local l = math.max(math.sqrt(f.dx * f.dx + f.dy * f.dy), 0.01)
    local rx, ry = f.dy / l, -f.dx / l
    return rx, ry, 0, ry * f.dz, -rx * f.dz, rx * f.dy - ry * f.dx
end
local function grown(f: Fly): number
    local k = math.min(f.gone / f.grow, 1)
    return (0.16 + 0.84 * k * (2 - k)) * math.clamp((f.far - f.gone) / (0.14 * f.far), 0.02, 1)
end
local function show(f: Fly)
    local rx, ry, rz, ux, uy, uz = across(f)
    local s = grown(f)
    for _, b in f.blades do
        local c, d = math.cos(b.a), math.sin(b.a)
        local ax, ay, az = rx * c + ux * d, ry * c + uy * d, rz * c + uz * d
        local p, r, h = Cut.turned(ax, ay, az, ay * f.dz - az * f.dy, az * f.dx - ax * f.dz, ax * f.dy - ay * f.dx)
        local on = f.gone > b.back
        put(b.part, f.x - f.dx * b.back + (rx * b.side + ux * b.up) * s, f.y - f.dy * b.back + (ry * b.side + uy * b.up) * s, f.z - f.dz * b.back + (rz * b.side + uz * b.up) * s, p, r, h, b.size * s, on)
    end
end
local function half(f: Fly): number -- so far to each side it cuts now
    return (if f.big then 8.2 * f.power else 2.4) * grown(f)
end
local function over(f: Fly)
    for _, b in f.blades do give(b.part) end
    table.remove(flying, table.find(flying, f) :: number)
    if #flying == 0 then vise.events.emit("slash:over", { people = Cut.people, cars = Cut.cars, things = Cut.things }) end
end
-- the cuts it leaves where it ends
local function wall(f: Fly, x: number, y: number, z: number, nx: number, ny: number, nz: number, ped: string)
    local rx, ry, rz, ux, uy, uz = across(f)
    local s = grown(f)
    for i, b in f.blades do
        local c, d = math.cos(b.a), math.sin(b.a)
        local ax, ay, az = rx * c + ux * d, ry * c + uy * d, rz * c + uz * d
        local size = if f.big then 1.7 else 0.95 * s
        for try_ = 1, 3 do -- a mark never sticks out over a corner
            local whole = true
            for e = -1, 1, 2 do
                local px, py, pz = x + ax * 1.8 * size * e, y + ay * 1.8 * size * e, z + az * 1.8 * size * e
                whole = whole and Aim.wall(px + nx * 0.5, py + ny * 0.5, pz + nz * 0.5, px - nx * 0.25, py - ny * 0.25, pz - nz * 0.25, ped) ~= nil
            end
            if whole then
                Cut.mark(x + (rx * b.side + ux * b.up) * s * 0.5, y + (ry * b.side + uy * b.up) * s * 0.5, z + (rz * b.side + uz * b.up) * s * 0.5, ax, ay, az, nx, ny, nz, size)
                break
            end
            size *= 0.55
        end
        if i <= 3 then Cut.stone(x + nx * 0.3 + ax * (i - 2), y + ny * 0.3 + ay * (i - 2), z + nz * 0.3 + az * (i - 2), if f.big then 2.2 else 1.1, i == 1) end
    end
end
-- the lower end of a blade runs through the ground and leaves a furrow along its way
local function furrow(f: Fly, ped: string)
    local rx, ry, rz, ux, uy, uz = across(f)
    local best, bx, by, bz = 0, 0, 0, 0
    local h = half(f)
    for _, b in f.blades do
        local c, d = math.cos(b.a), math.sin(b.a)
        local az = rz * c + uz * d
        if math.abs(az) > best then
            local e = if az > 0 then -1 else 1
            best, bx, by, bz = math.abs(az), (rx * c + ux * d) * e, (ry * c + uy * d) * e, az * e
        end
    end
    if best * h < 0.4 then return end
    local x, y, z, nx, ny, nz = Aim.wall(f.x, f.y, f.z, f.x + bx * h, f.y + by * h, f.z + bz * h, ped)
    if x == nil or nz < 0.6 then return end
    Cut.mark(x, y, z, f.dx, f.dy, f.dz, nx, ny, nz, 1.25)
    Cut.stone(x, y, z + 0.1, 0.9, f.cut % 3 == 1)
end
local function fly(f: Fly, dt: number, ped: string)
    f.t += dt
    local left = math.min(f.speed * dt, 8)
    while left > 0 do
        local step = math.min(left, 2.5)
        left -= step
        local nx, ny, nz = f.x + f.dx * step, f.y + f.dy * step, f.z + f.dz * step
        local wx, wy, wz, ax, ay, az = Aim.wall(f.x, f.y, f.z, nx + f.dx * 0.3, ny + f.dy * 0.3, nz + f.dz * 0.3, ped)
        f.x, f.y, f.z = nx, ny, nz
        f.gone += step
        local h = half(f)
        local rx, ry, _, ux, uy, uz = across(f)
        local tilt = if f.big then math.tan(f.blades[1].a) else 0
        for _, kind in { Kit.PED, Kit.CAR, Kit.THING } do
            for _, e in Kit.near(nx, ny, nz, h + 1.6, kind) do
                if f.done[e] or body.skip(e) then continue end
                if kind == Kit.THING and f.broke >= BREAKS then break end
                local px, py, pz = Kit.at(e)
                if px == nil then continue end
                local ox, oy, oz = px - nx, py - ny, pz - nz
                local along, side, up = ox * f.dx + oy * f.dy + oz * f.dz, ox * rx + oy * ry, ox * ux + oy * uy + oz * uz
                local fat = if kind == Kit.CAR then 1.7 else 0.4
                if math.abs(along) > step + fat or math.abs(side) > h + fat then continue end
                local off = up - side * tilt
                if f.big and (off > 1.5 + fat or off < -3) or not f.big and (off > h + fat or off < -h - fat) then continue end
                local b = f.blades[1 + #flying % #f.blades]
                local c, d = math.cos(b.a), math.sin(b.a)
                if Cut.through(e, kind, px, py, pz, f.dx, f.dy, rx * c + ux * d, ry * c + uy * d, uz * d, if f.big then 2 else 1, ped, math.clamp(-off + (math.random() - 0.5) * 1.1, -0.7, 0.7)) then
                    f.done[e] = true
                    if kind == Kit.THING then f.broke += 1 end
                end
            end
        end
        if not f.big and f.gone > 4 + 4.4 * f.cut and f.cut < 6 then
            f.cut += 1
            furrow(f, ped)
        elseif f.big and f.gone > 5 * (f.cut + 1) and f.cut < 5 then -- its wind tears up the dust
            f.cut += 1
            for i = -2, 2 do
                local px, py = nx + rx * h * i * 0.42, ny + ry * h * i * 0.42
                local g = Kit.ground(px, py, nz + 0.5)
                if g ~= nil and nz - g < 4 then Kit.once("ent_core", "ent_dst_dust", px, py, g + 0.1, 1.5) end
            end
        end
        if wx ~= nil then
            wall(f, wx, wy, wz, ax, ay, az, ped)
            return over(f)
        end
        if f.gone >= f.far then return over(f) end
    end
    show(f)
end

-- ---------- his hands
local function play(how: string)
    Aim.track(aim, body, 1)
    aim.clip = ""
    Aim.point(aim, body, 0, how)
end
local function quiet()
    if hum ~= nil then pcall(vise.audio.stop, hum) hum = nil end
end
local function steady(ped: string) -- his own blasts and the cars that fly do not throw him over
    if stiff <= 0 then try("PED::SET_PED_CAN_RAGDOLL", "h,b->", ped, false) end
    stiff = 2.5
end
local function start(big: boolean, ped: string)
    local side = if big or hand == 0 then -1 else 1
    local x, y, z = body.place(0.14 * side, 0.7, 0.42)
    local dx, dy, dz = Aim.toward(aim, body, x, y, z, ped, if big then BIG.far else ONE.far, HELP)
    local w = if big then BIG else ONE
    local f: Fly = { x = x, y = y, z = z, dx = dx, dy = dy, dz = dz, gone = 0, far = w.far, speed = w.speed, grow = w.grow, big = big, power = power, blades = {}, done = {}, cut = 0, t = 0, broke = 0 }
    if big then
        local q = take("big")
        if q ~= nil then table.insert(f.blades, { part = q, a = -0.10 - 0.10 * math.random(), side = 0, up = 0, back = 0, size = power }) end
    else
        local n = math.random(3, 5)
        local first = math.random() * math.pi
        for i = 1, n do
            local q = take("blade" .. (i + hand) % 3) or take("blade" .. (i + 1) % 3) or take("blade" .. i % 3)
            if q ~= nil then table.insert(f.blades, { part = q, a = first + (i + 0.45 * math.random()) * math.pi / n, side = (math.random() - 0.5) * 1.1, up = (math.random() - 0.35) * 0.8, back = (i - 1) * 1.1, size = 0.72 + 0.36 * math.random() }) end
        end
    end
    if #f.blades == 0 then return end -- the game has not made them yet
    table.insert(flying, f)
    Kit.sound(if big then "slash_big" else "slash_flick" .. math.random(1, 3), x, y, z, if big then 1.5 else 0.85, 12, 260)
    Kit.rumble(if big then 420 else 90, if big then 255 else 120)
    show(f)
end
function Slash.busy(): boolean return stage ~= "idle" or #flying > 0 end
function Slash.hands(): boolean return stage ~= "idle" or rest > 0 end -- his arms are in it: no Flame Arrow now
function Slash.dark(): boolean return (stage == "charge" or stage == "swing") and Stage.hour() == "day" end -- at night one would not see him any more (slash-test-3)
function Slash.stop()
    quiet()
    for i = #flying, 1, -1 do over(flying[i]) end
    Cut.stop()
    if Slash.hands() then body.relax() end
    local p = body.ped()
    if p ~= nil and stiff > 0 then try("PED::SET_PED_CAN_RAGDOLL", "h,b->", p, true) end
    if stage == "charge" and p ~= nil then try("PED::_CLEAR_PED_MAX_MOVE_BLEND_RATIO", "h->", p) end
    stage, t, rest, cool, stiff, again = "idle", 0, 0, 0, 0, false
end
-- lines of cuts that flash up round his hand while he holds it
local spark: Kit.Part? = nil
local function flash(dt: number)
    flicker -= dt
    if flicker > 0 then return end
    if spark ~= nil then
        give(spark)
        spark = nil
        flicker = 0.02 + 0.03 * math.random()
        return
    end
    spark = take("blade" .. math.random(0, 2))
    flicker = 0.045
    if spark ~= nil then
        local r = function() return (math.random() - 0.5) * 2 end
        local x, y, z = body.place(0.3 + 0.7 * r(), 0.45 + 0.5 * r(), 0.25 + 0.7 * r())
        put(spark, x, y, z, r(), r() * 1.5, body.heading() + r(), 0.10 + 0.22 * math.min(t / FULL, 1) * math.random(), true)
    end
end
local function dim()
    if spark ~= nil then
        give(spark)
        spark = nil
    end
end
-- down: LB is held; free: he may begin (no Flame Arrow in his hands)
local was = false
function Slash.tick(dt: number, down: boolean, free: boolean)
    local s = Slash.test
    if s ~= nil then
        s.t += dt
        if s.hold > 0 then down = s.t < s.hold else down = s.t < s.taps * s.every and s.t % s.every < 0.08 end
        if s.t > math.max(s.hold, s.taps * s.every) + 0.7 then Slash.test, Stage.test = nil, nil end
    end
    local struck, let = down and not was, was and not down
    was = down
    cool -= dt
    if struck and free then
        if stage == "idle" and cool <= 0 and Stage.can() then stage, t = "press", 0
        elseif stage ~= "charge" then again = true end -- tapped faster than he can: one more follows
    end
    if stage == "idle" and #flying == 0 and rest <= 0 and stiff <= 0 then return end
    local ped = body.ped()
    if ped == nil or not Stage.fit() then return Slash.stop() end
    t += dt
    if stage ~= "idle" or rest > 0 then
        Stage.buttons()
        body.follow(dt * 2.4)
    end
    if stage == "press" then
        if not down then
            hand = 1 - hand
            stage, t = "leave", 0
            steady(ped)
            play("n" .. hand)
        elseif t > HOLD then
            stage = "charge"
            steady(ped)
            play("b0")
            local x, y, z = body.place(0, 0.4, 0.4)
            hum = Kit.sound("slash_charge", x, y, z, 0.9, 9, 90)
        end
    elseif stage == "charge" then
        try("PED::SET_PED_MAX_MOVE_BLEND_RATIO", "h,f32->", ped, 1)
        flash(dt)
        local k = math.min(t / FULL, 1)
        local x, y, z = body.place(0.4, 0.4, 0.4)
        body.glow(x, y, z, RED, 3 + 2 * k, 2 + 4 * k * (1 + 0.3 * math.sin(t * 40)))
        if t >= FULL and t - dt < FULL then Kit.rumble(200, 200) end
        if let or not down then
            power = 0.6 + 0.4 * k
            stage, t = "swing", 0
            quiet()
            dim()
            try("PED::_CLEAR_PED_MAX_MOVE_BLEND_RATIO", "h->", ped)
            play("m0")
        end
    elseif stage == "leave" and t >= LEAVE then
        start(false, ped)
        stage, rest, cool = "idle", 0.42, PAUSE
    elseif stage == "swing" and t >= SWING then
        start(true, ped)
        stage, rest, cool = "idle", 0.55, AFTER
    end
    if stage == "idle" then
        if again and cool <= 0 and free then
            again = false
            if down then stage, t = "press", 0 else
                hand = 1 - hand
                stage, t = "leave", 0
                steady(ped)
                play("n" .. hand)
            end
        elseif rest > 0 then
            rest -= dt
            if rest <= 0 then body.relax() end
        end
        if #flying == 0 and stiff > 0 then
            stiff -= dt
            if stiff <= 0 then try("PED::SET_PED_CAN_RAGDOLL", "h,b->", ped, true) end
        end
    end
end
-- in every picture, also when his hands are free again
function Slash.after(dt: number)
    local ped = body.ped()
    if ped == nil then return end
    Cut.tick(dt, ped)
    for i = #flying, 1, -1 do
        local f = flying[i]
        if f ~= nil then fly(f, dt, ped) end
    end
    Cut.after(ped)
end
return Slash
