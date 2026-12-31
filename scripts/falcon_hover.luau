--!strict
-- The Falcon as a helicopter, and on the ground. The landing gear button (G, or a click on the left stick) turns hovering on and off: it stops in the air, levels itself, goes straight up and
-- down and drifts where the stick points; the same button gives it back to the jet's own way of flying. Set down it stands on its legs by itself (the jet's wheels are gone). The leave button then opens the
-- ramp and he stands at its top; whoever walks up it again sits at the controls. Owner, 2026-12-28: "I click a button and it turns into a helicopter flying mechanic so that way I just land like a helicopter".
-- Works on any Falcon near the player: put there by falcon.luau or called (falcon_call.luau; nothing is done here while that scene plays). Places are the ship's own: right, ahead, up.
local Kit = require("sw_kit")
local try, ask, mix = Kit.try, Kit.ask, Kit.mix
local Parts = require("falcon_parts")
local sin, cos, rad, pi, clamp, exp = math.sin, math.cos, math.rad, math.pi, math.clamp, math.exp

local JET, RAMP, SLOPE = "0x6C0088BE0B1440A1", "0xCB1176D48AEA3A3A", "0x83C661F35D97FCD5"
local FEET = 1.52 -- its feet stand this far below its middle
local LEGS = { { 0, 0 }, { 5.1, 4.5 }, { -5.1, 4.5 }, { 5.0, -5.2 }, { -5.0, -5.2 }, { 0, 8.6 } }
local HINGE, IN_MODEL, DOWN = { 3.175, 3.40, 0.52 }, { 0, -2.80, -0.84 }, rad(23.2)
-- how it hovers
local FORWARD, BACK, SIDE, RISE, SINK, TURN = 40, 18, 20, 14, 11, 0.85 -- metres a second; radians a second
local PULL, PULL_UP = 17, 9 -- the most its speed changes in a second: along the ground, up and down
local LEAN = rad(15)

local mode = "none" -- none, fly (the jet's own way), hover, away (from hovering to flying), down (it stands)
local ship: string? = nil
local scene, quiet = false, 0
local look, press, calm = 0, 0, 0
local p = { x = 0, y = 0, z = 0, pitch = 0, roll = 0, yaw = 0 }
local v = { f = 0, s = 0, u = 0, turn = 0 } -- its speed: ahead, to the right, up; turning to the left
local hold = 0 -- the height it keeps
local ground, level = 0, true -- under its feet: how high, and whether it is even enough to stand
local wet = false
local open, wish = 0, 0 -- the ramp: 0 shut, 1 down; what it is on its way to
local board: string? = nil
local hung = false
local slabs: { any } = {}
local jets: { number } = {}
local steam_left = 0
local hum = 0
local engine, warm, holdoff = false, 0, 0 -- running; seconds until it can lift; seconds the loop waits for a one-off sound
local loop_id: any, loop_key = nil, ""
local function say(s: string) vise.log("falcon hover: " .. s) end
local function low(x: any): number? return if type(x) == "string" then tonumber(string.sub(x, -8), 16) elseif type(x) == "number" then x % 4294967296 else nil end
local function text(s: string): buffer return buffer.fromstring(s .. "\0") end
local function hint(s: string) try("VISE::_SHOW_HINT", "buf,buf,f32,u32,u32,u32,u32->i32", text("Millennium Falcon"), text(s), 7, 0, 0, 0, 0) end

local function turned(q: { number }, pitch: number, roll: number, yaw: number): (number, number, number)
    local x, y, z = q[1] * cos(roll) + q[3] * sin(roll), q[2], q[3] * cos(roll) - q[1] * sin(roll)
    y, z = y * cos(pitch) - z * sin(pitch), y * sin(pitch) + z * cos(pitch)
    return x * cos(yaw) - y * sin(yaw), x * sin(yaw) + y * cos(yaw), z
end
local function at(q: { number }): (number, number, number)
    local x, y, z = turned(q, p.pitch, p.roll, p.yaw)
    return p.x + x, p.y + y, p.z + z
end
local function near(value: number, want: number, dt: number, tau: number): number return value + (want - value) * (1 - exp(-dt / tau)) end
local function sound(name: string, volume: number): any
    vise.log("falcon sound: " .. name)
    local ok, id = pcall(vise.audio.play_at, "falcon/" .. name .. ".wav", p.x, p.y, p.z, { volume = volume, near = 8, far = 220 })
    return if ok then id else nil
end
local function loop_off()
    if loop_id ~= nil then pcall(vise.audio.stop, loop_id) end
    loop_id, loop_key, hum = nil, "", 0
end
local function power(on: boolean) -- the engines: our sounds, the game's engine, and the glow with it
    engine = on
end
-- while it runs: idle on the ground, the hover sound, or the cruise; it goes with the ship. A blue light at the stern
local function running(dt: number)
    warm, holdoff = warm - dt, holdoff - dt
    if not engine then return end
    if holdoff > 0 then return end
    local name, volume, long = "hover", 0.8, 7.6
    if mode == "down" then volume = 0.35 elseif math.abs(v.f) > 40 then name, long = "cruise", 11.2 end
    hum -= dt
    if loop_key ~= name .. volume or hum <= 0 then
        if loop_key ~= name .. volume then loop_off() end
        loop_id, loop_key, hum = sound(name, volume), name .. volume, long
    end
    if loop_id ~= nil then pcall(vise.audio.move, loop_id, p.x, p.y, p.z) end
end

-- ---------- hands: keys and pad alike, as the game's own helicopters are flown
local function key(k: string): number
    local ok, down = pcall(vise.input.is_down, k :: any)
    return if ok and down == true then 1 else 0
end
local function pad(k: string): number
    local ok, down = pcall(vise.input.pad_is_down, k :: any)
    return if ok and down == true then 1 else 0
end
local function stick(k: string): number
    local ok, x = pcall(vise.input.pad_axis, k :: any)
    if not ok or type(x) ~= "number" or math.abs(x) < 0.14 then return 0 end
    return x
end
-- as the fighter jet is flown, with no limits (owner, 2026-12-31); the stick pushed up raises the nose
local function hands(): (number, number, number, number) -- nose up, throttle, roll right, yaw right
    local up = key("UP") - key("DOWN") + stick("LY")
    local go = key("W") - key("S") + math.max(stick("RT"), 0) - math.max(stick("LT"), 0)
    local roll = key("RIGHT") - key("LEFT") + stick("LX")
    local yaw = key("D") - key("A") + pad("RB") - pad("LB")
    return clamp(up, -1, 1), clamp(go, -1, 1), clamp(roll, -1, 1), clamp(yaw, -1, 1)
end
local held: { [string]: boolean } = {}
local function pressed(name: string, k: string, b: string): boolean -- once for each press
    local now = key(k) + pad(b) > 0
    local new = now and not held[name]
    held[name] = now
    return new
end

-- ---------- the ground under its legs. Water counts as ground nobody can stand on
local function feel()
    local most, least = -1e9, 1e9
    for _, l in LEGS do
        local x, y = turned({ l[1], l[2], 0 }, 0, 0, p.yaw)
        local g = Kit.ground(p.x + x, p.y + y, p.z + 1.2)
        if g ~= nil then most, least = math.max(most, g), math.min(least, g) end
    end
    if most < -1e8 then most, least = -50, -50 end
    wet = most < 0.12
    ground, level = math.max(most, 0), most - least < 1.7
end

-- ---------- steam and ramp
local function steam(places: { { number } }, seconds: number, size: number)
    for _, id in jets do try("GRAPHICS::STOP_PARTICLE_FX_LOOPED", "i32->", id) end
    table.clear(jets)
    steam_left = 0
    Kit.effect_file("anm_fog")
    if ask("STREAMING::HAS_NAMED_PTFX_ASSET_LOADED", "u32->b", vise.joaat("anm_fog")) ~= true then return end
    for _, q in places do
        local x, y, z = at(q)
        try("GRAPHICS::USE_PARTICLE_FX_ASSET", "u32->", vise.joaat("anm_fog"))
        local id = ask("GRAPHICS::_START_PTFX_LOOPED_AT_COORD", "u32,v3,v3,f32,b,b,b,b,i32->i32", vise.joaat("anm_fog_machine_dir"), x, y, z, pi - 0.12, (q[4] or 0) * 0.3, p.yaw, size, false, false, false, false, 0)
        if type(id) == "number" and id ~= 0 then table.insert(jets, id) end
    end
    steam_left = seconds
end
local RAMP_JETS = { { 2.5, 4.0, 0.4, 1 }, { 2.5, 5.7, 0.4, 1 }, { 2.5, 7.4, 0.4, 1 }, { 3.85, 4.0, 0.4, -1 }, { 3.85, 5.7, 0.4, -1 }, { 3.85, 7.4, 0.4, -1 } }
local LEG_JETS = { { 5.1, 4.5, -0.3, -1 }, { -5.1, 4.5, -0.3, 1 }, { 5.0, -5.2, -0.3, -1 }, { -5.0, -5.2, -0.3, 1 }, { 0, 8.6, -0.3, 0 } }
local function find_board()
    if board ~= nil and Kit.there(board) then return end
    board = nil
    for _, h in Kit.near(p.x, p.y, p.z, 40, Kit.THING) do
        if low(ask("ENTITY::GET_ENTITY_MODEL", "h->u64", h)) == low(RAMP) then board = h break end
    end
end
local function hang() -- shut and fixed to the ship
    if board == nil or ship == nil then return end
    try("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->", board, ship, 0, HINGE[1] - IN_MODEL[1], HINGE[2] - IN_MODEL[2], HINGE[3] - IN_MODEL[3], 0, 0, 0, false, false, false, false, 2)
    hung = true
end
local function swing(dt: number)
    if open == wish then
        if open == 0 and not hung then hang() end
        return
    end
    if board == nil then find_board() end
    if board == nil then open = wish return end
    if hung then
        try("ENTITY::DETACH_ENTITY", "h,b,b->", board, false, false)
        try("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", board, true)
        try("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", board, false, false, false)
        hung = false
    end
    local step = dt / 2.6
    open = if open < wish then math.min(open + step, wish) else math.max(open - step, wish)
    local a = -DOWN * Kit.ramp(open, 0, 1)
    local _, hy, hz = turned(IN_MODEL, a, 0, 0)
    local x, y, z = at({ HINGE[1] - IN_MODEL[1], HINGE[2] - hy, HINGE[3] - hz })
    try("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", board, x, y, z, false, false, false, 0)
    try("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", board, p.pitch + a, p.roll, p.yaw, 2, false)
end

-- ---------- what he walks on while it stands: the game's racing ramp, unseen (see falcon_call.luau)
local OWN = math.atan2(1.709, 4.72)
local FLOORS = { -- ramp to cockpit, as falcon_call.luau lays them
    { { 3.175, 8.0, -1.42 }, { 3.175, 3.40, 0.57 }, true }, { { 3.175, 3.42, 0.60 }, { 3.175, 0, 0.60 }, false },
    { { 3.80, 0.10, 0.60 }, { 5.00, 0.10, 1.77 }, true }, { { 6.50, -1.5, 1.77 }, { 6.50, 3.0, 1.77 }, false },
    { { 5.40, 2.40, 1.775 }, { 7.60, 5.10, 1.775 }, false }, { { 7.40, 4.80, 1.78 }, { 9.00, 5.95, 2.49 }, true },
    { { 9.00, 5.95, 2.49 }, { 10.6, 7.10, 2.49 }, false }, { { 9.60, 6.95, 2.50 }, { 11.1, 8.35, 2.78 }, true },
    { { 11.28, 8.40, 2.75 }, { 11.28, 11, 2.75 }, false },
}
local laid = false
local function floors(dt: number)
    if #slabs == 0 then
        for i = 1, #FLOORS do slabs[i] = Kit.model(SLOPE, p.x - 6 + 6 * i, p.y, p.z + 14) end
        laid = false
    end
    if laid then return end
    for _, s in slabs do if s.h == nil then return end end
    for i, s in slabs do
        local f = FLOORS[i]
        local a, b, far = f[1] :: { number }, f[2] :: { number }, f[3]
        local dx, dy, dz = b[1] - a[1], b[2] - a[2], b[3] - a[3]
        local way, tilt = math.atan2(-dx, dy), math.atan2(dz, math.sqrt(dx * dx + dy * dy)) - OWN
        local e = if far then { 0, 2.22, 1.709 } else { 0, -2.5, 0 }
        local x, y, z = turned(e, tilt, 0, p.yaw + way)
        local X, Y, Z = at(if far then b else a)
        Kit.place(s, X - x, Y - y, Z - z, tilt, 0, p.yaw + way)
        Kit.show(s, false)
        try("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", s.h, true, true, false)
    end
    laid = true
end
local function no_floors()
    for _, s in slabs do Kit.drop(s) end
    table.clear(slabs)
    laid = false
end

-- ---------- where it is, from the game; and put there
local function read()
    if ship == nil then return end
    local x, y, z = Kit.at(ship)
    if x == nil then return end
    p.x, p.y, p.z = x, y, z
    local ok, a, b, c = try("ENTITY::GET_ENTITY_ROTATION", "h,i32->v3", ship, 2)
    if ok and type(a) == "number" then p.pitch, p.roll, p.yaw = a, b, c end
end
local function free(on: boolean)
    if ship == nil then return end
    try("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", ship, not on)
    if on then try("PHYSICS::ACTIVATE_PHYSICS", "h->", ship) end
end
local function gear_up() if ship ~= nil then try("VEHICLE::CONTROL_LANDING_GEAR", "h,i32->", ship, 3) end end -- the jet's legs never come out: the Falcon has its own

local landing, tapped, told = false, -1, false
local clockf, boost = 0, 0
-- which way it points, as three directions, so it can loop and roll all the way round
local F, U, S = { 0, 1, 0 }, { 0, 0, 1 }, { 1, 0, 0 } -- forward, up, right
local function point()
    F = { turned({ 0, 1, 0 }, p.pitch, p.roll, p.yaw) }
    U = { turned({ 0, 0, 1 }, p.pitch, p.roll, p.yaw) }
    S = { turned({ 1, 0, 0 }, p.pitch, p.roll, p.yaw) }
end
local function spin(a: { number }, b: { number }, angle: number): ({ number }, { number }) -- a turns toward b
    local c, n = cos(angle), sin(angle)
    return { a[1] * c + b[1] * n, a[2] * c + b[2] * n, a[3] * c + b[3] * n }, { b[1] * c - a[1] * n, b[2] * c - a[2] * n, b[3] * c - a[3] * n }
end
local function angles()
    p.pitch = math.asin(clamp(F[3], -1, 1))
    p.yaw = math.atan2(-F[1], F[2])
    p.roll = math.atan2(-S[3], U[3])
end
local rate = { 0, 0, 0 }
local function solid(on: boolean) if ship ~= nil then try("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", ship, on, on, false) end end
local function start_flight()
    if ship == nil then return end
    read()
    local ok, x, y, z = try("ENTITY::GET_ENTITY_VELOCITY", "h->v3", ship)
    if not ok or type(x) ~= "number" then x, y, z = 0, 0, 0 end
    v.f, v.s, v.u, v.turn = y * cos(p.yaw) - x * sin(p.yaw), 0, z, 0
    mode, landing, boost = "fly", false, 0
    rate = { 0, 0, 0 }
    point()
    solid(true)
    gear_up()
    feel()
    hint("Left stick: nose and roll. LB / RB: turn. RT / LT: faster, brake. Near the ground, double-tap X to land.")
    say(string.format("flies from %.0f m", p.z))
end
local function set_down()
    p.pitch, p.roll, p.z = 0, 0, ground + FEET - 0.03
    if ship ~= nil then
        try("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", ship, 0, 0, 0)
        try("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", ship, p.x, p.y, p.z, false, false, false, 0)
        try("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", ship, 0, 0, p.yaw, 2, false)
    end
    free(false)
    v.f, v.s, v.u, v.turn = 0, 0, 0, 0
    mode = "down"
    say(string.format("stands at %.1f %.1f %.2f, ground %.2f", p.x, p.y, p.z, ground))
end

local TOP, REVERSE, THRUST, BRAKE, LOW = 170, 25, 55, 80, 30
local function fly(dt: number)
    local up, go, roll, yaw = hands()
    local above = p.z - FEET - ground
    clockf += dt
    local low = above < LOW and not wet and level
    if low and not told and not landing then hint("Double-tap X to land.") end
    if above > LOW + 8 then told = false elseif low then told = true end
    if pressed("land", "X", "X") then
        if clockf - tapped < 0.45 then
            tapped = -1
            if landing then landing = false hint("Landing off.")
            elseif low then landing = true hint("Landing. Move the stick to take over.")
            else hint(if above >= LOW then "Too high to land. Go lower." else "No level ground here.") end
        else tapped = clockf end
    end
    if landing and (math.abs(up) > 0.5 or math.abs(go) > 0.5 or math.abs(roll) > 0.5) then landing = false hint("Landing off.") end
    if landing then
        angles()
        p.pitch, p.roll = near(p.pitch, 0, dt, 0.35), near(p.roll, 0, dt, 0.35)
        point()
        rate = { 0, 0, 0 }
        v.f = near(v.f, 0, dt, 0.4)
    else
        rate[1], rate[2], rate[3] = near(rate[1], up * 1.8, dt, 0.1), near(rate[2], roll * 3.2, dt, 0.1), near(rate[3], yaw * 1.3, dt, 0.12)
        F, U = spin(F, U, rate[1] * dt)
        S, U = spin(S, { -U[1], -U[2], -U[3] }, rate[2] * dt)
        U = { -U[1], -U[2], -U[3] }
        F, S = spin(F, S, rate[3] * dt)
        angles()
        point()
        if go > 0 then v.f = math.min(v.f + go * THRUST * dt, TOP)
        elseif go < 0 then v.f = math.max(v.f + go * BRAKE * dt, -REVERSE)
        else v.f = near(v.f, 0, dt, 12) end
    end
    boost = near(boost, 0, dt, 1.2)
    if ship == nil then return end
    local vx, vy, vz = F[1] * v.f, F[2] * v.f, F[3] * v.f + boost
    if landing then vz = -math.clamp(above * 0.9, 0.7, 9) end
    local floor = ground + FEET - 0.03
    if p.z < floor then vz = math.max(vz, (floor - p.z) * 4) end
    v.u = vz
    try("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", ship, p.pitch, p.roll, p.yaw, 2, false)
    try("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", ship, vx, vy, vz)
    if landing and above < 0.2 and Parts.down() and math.abs(v.f) < 4 then
        landing = false
        set_down()
        loop_off()
        holdoff = 3
        sound("touch", 0.8)
        steam(LEG_JETS, 1.1, 0.4)
        hint("Down. F / Y: get up and walk out.")
    end
end

-- ---------- out of the ship and in again
local function him(): (number, number, number)
    local h = Kit.me()
    if h == nil then return 0, 0, 99 end
    local x, y, z = Kit.at(h)
    if x == nil then return 0, 0, 99 end
    local dx, dy = x - p.x, y - p.y
    return dx * cos(p.yaw) + dy * sin(p.yaw), dy * cos(p.yaw) - dx * sin(p.yaw), z - p.z
end
local function ramp_to(n: number)
    if wish == n then return end
    wish = n
    sound(if n == 1 then "ramp" else "ramp_up", 0.9)
    if n == 1 then steam(RAMP_JETS, 2.1, 0.55) end
    say(if n == 1 then "ramp down" else "ramp up")
end
local out, found = 0, 0
local seated = false
local function leave(me: string) -- he gets up where the pilot's seat is and walks out by himself
    local x, y, z = at({ 11.2, 9.4, 2.75 + 1 })
    try("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h->", me)
    try("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", me, x, y, z, false, false, false, 0)
    try("ENTITY::SET_ENTITY_HEADING", "h,f32->", me, p.yaw + pi)
    ramp_to(1)
    out = 0
    say("he gets up")
end
local function board_it(me: string)
    if ship == nil then return end
    try("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", me, ship, -1)
    ramp_to(0)
    if not engine then power(true) warm, holdoff = 2.0, 4.4 sound("start", 0.9) end
    hint("RT or left stick up (W) lifts off. F / Y gets up.")
    say("he is aboard")
end

local function let_go()
    for _, id in jets do try("GRAPHICS::STOP_PARTICLE_FX_LOOPED", "i32->", id) end
    table.clear(jets)
    no_floors()
    landing, told = false, false
    if ship ~= nil and Kit.there(ship) then free(true) solid(true) end
    loop_off()
    Parts.drop()
    ship, board, mode, open, wish, hung, engine = nil, nil, "none", 0, 0, false, false
end
local low_down = true
local function moving_parts(dt: number)
    local above = p.z - FEET - ground
    if mode == "down" or landing then low_down = true
    elseif above < 14 and v.u < -0.3 then low_down = true
    elseif above > 3.5 and v.u > 0.3 then low_down = false end
    local speed = math.abs(v.f) / 60
    Parts.set(dt, ship :: string, low_down, engine, speed)
end
local function tick(dt: number)
    Kit.models(dt)
    if steam_left > 0 then
        steam_left -= dt
        if steam_left <= 0 then
            for _, id in jets do try("GRAPHICS::STOP_PARTICLE_FX_LOOPED", "i32->", id) end
            table.clear(jets)
        end
    end
    if scene then
        if ship ~= nil then loop_off() Parts.drop() ship, board, mode, open, wish, hung, engine = nil, nil, "none", 0, 0, false, false no_floors() end
        return
    end
    quiet -= dt
    if quiet > 0 then return end
    local me = Kit.me()
    if me == nil then return end
    if ship == nil then
        look -= dt
        if look > 0 then return end
        look = 0.5
        local x, y, z = Kit.at(me)
        if x == nil then return end
        for _, h in Kit.near(x, y, z, 70, Kit.CAR) do
            if low(ask("ENTITY::GET_ENTITY_MODEL", "h->u64", h)) == low(JET) then ship = h break end
        end
        if ship == nil then return end
        read()
        feel()
        find_board()
        hung = true
        if ask("PED::IS_PED_IN_VEHICLE", "h,h,b->b", me, ship, false) == true then
            engine = true
            start_flight()
        else
            found += 1
            if board == nil or found < 3 then ship = nil return end -- its ramp is still being made and hung
            found = 0
            set_down()
            power(false)
        end
        say("minds the ship: " .. mode)
        return
    end
    if not Kit.there(ship) then
        say("the ship is gone")
        let_go()
        return
    end
    local aboard = ask("PED::IS_PED_IN_VEHICLE", "h,h,b->b", me, ship, false) == true
    press -= dt
    if ship ~= nil then
        try("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", ship, false, true, true) -- this script flies it, not the jet
        try("AUDIO::ENABLE_STALL_WARNING_SOUNDS", "h,b->", ship, false)
    end
    Kit.hear() -- sounds fade and pan by where the camera is
    running(dt)
    moving_parts(dt)
    local ignition = pressed("engine", "I", "A")
    local leaving = pressed("leave", "F", "Y")
    if mode ~= "down" then
        read()
        if not aboard then -- he jumped out in the air: the jet is the game's again
            free(true)
            local x, y, z = Kit.at(me)
            if x == nil or (x - p.x) ^ 2 + (y - p.y) ^ 2 + (z - p.z) ^ 2 > 400 ^ 2 then let_go() end
            return
        end
        feel()
    end
    if mode == "fly" then
        fly(dt)
    elseif mode == "down" then
        swing(dt)
        if aboard then
            if wish == 1 then ramp_to(0) end
            local up = hands()
            if ignition and open == 0 then
                loop_off()
                power(not engine)
                if engine then warm, holdoff = 3.5, 4.4 sound("start", 0.9) else holdoff = 3.5 sound("stop", 0.9) end
                say(if engine then "engine on" else "engine off")
            elseif leaving then
                leave(me)
            elseif (up > 0.3 or select(2, hands()) > 0.3 or key("W") > 0) and engine and warm <= 0 and open == 0 and wish == 0 then
                no_floors()
                free(true)
                v.f, v.s, v.u, v.turn, mode, told, boost = 0, 0, 7, 0, "fly", true, 7
                p.pitch, p.roll = 0, 0
                rate = { 0, 0, 0 }
                point()
                solid(true)
                loop_off()
                holdoff = 5
                sound("lift", 0.8)
                steam(LEG_JETS, 0.8, 0.4)
                say("lifts off")
            end
        else
            floors(dt)
            out += dt
            local x, y, z = him()
            -- the door opens as he comes to it, and stays open until he is well away
            local d = math.sqrt((x - 3.175) ^ 2 + (y - 9) ^ 2)
            ramp_to(if d < 14 or (wish == 1 and d < 30) then 1 else 0)
            solid(x * x + y * y > 20 * 20) -- near it, the jet's own shape inside the ship must not be in his way
            if x > 10.2 and x < 12.4 and y > 8.8 and y < 11.5 and z > 2.8 and z < 4.8 then -- in the cockpit
                if not seated then seated = true hint("F / Y: take the pilot's seat.") end
                if leaving then board_it(me) end
            else seated = false end
            if x * x + y * y > 600 * 600 then let_go() end
        end
    end
end
vise.events.on("falcon:call", function(how: any) scene = type(how) == "table" and how.film == true end)
vise.events.on("falcon:called", function() scene, quiet = false, 1.4 end)
vise.on_tick(function(dt: number)
    local ok, err = pcall(tick, math.min(dt, 0.1))
    if not ok then
        say("broke off: " .. tostring(err))
        pcall(let_go)
        quiet = 5
    end
end)
vise.on_unload(function() pcall(let_go) Kit.drop_all() end)
say("ready")
