--!strict
-- The Falcon as a helicopter, and on the ground. The landing gear button (G, or a click on the left stick) turns hovering on and off: it stops in the air, levels itself, goes straight up and
-- down and drifts where the stick points; the same button gives it back to the jet's own way of flying. Set down it stands on its legs by itself (the jet's wheels are gone). The leave button then opens the
-- ramp and he stands at its top; whoever walks up it again sits at the controls. Owner, 2026-12-28: "I click a button and it turns into a helicopter flying mechanic so that way I just land like a helicopter".
-- Works on any Falcon near the player: put there by falcon.luau or called (falcon_call.luau; nothing is done here while that scene plays). Places are the ship's own: right, ahead, up.
local Kit = require("battle_kit")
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
    local ok, id = pcall(vise.audio.play_at, "falcon/" .. name .. ".wav", p.x, p.y, p.z, { volume = volume, near = 30, far = 500 })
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
    if mode == "down" then volume = 0.35 elseif mode == "fly" then name, long = "cruise", 11.2 end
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
local function hands(): (number, number, number, number)
    local up = key("W") - key("S") + math.max(stick("RT"), 0) - math.max(stick("LT"), 0)
    local ahead = key("SHIFT") - key("CTRL") + stick("LY")
    local right = key("D") - key("A") + stick("LX")
    local left = key("Q") - key("E") + pad("LB") - pad("RB")
    return clamp(up, -1, 1), clamp(ahead, -1, 1), clamp(right, -1, 1), clamp(left, -1, 1)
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
local FLOORS = { { { 3.175, 8.0, -1.42 }, { 3.175, 3.40, 0.57 }, true }, { { 3.175, 3.42, 0.60 }, { 3.175, 0, 0.60 }, false } }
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

local function start_hover()
    if ship == nil then return end
    read()
    local ok, x, y, z = try("ENTITY::GET_ENTITY_VELOCITY", "h->v3", ship)
    if not ok or type(x) ~= "number" then x, y, z = 0, 0, 0 end
    v.f, v.s, v.u, v.turn = y * cos(p.yaw) - x * sin(p.yaw), x * cos(p.yaw) + y * sin(p.yaw), clamp(z, -25, 25), 0
    hold, mode = p.z, "hover"
    gear_up()
    feel()
    hint("Hover: W and S up and down, Shift and Ctrl forward and back, A and D to the sides, Q and E turn. G flies on.")
    say(string.format("hovers from %.0f m a second at %.0f m", v.f, p.z))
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

local stuck = 0
-- one moment of hovering. wanted: speeds; away: it is on its way to flying
local function hover(dt: number, away: boolean)
    local up, ahead, right, left = hands()
    if away then up, ahead, right, left = 0.25, 2, 0, 0 end
    local above = p.z - FEET - ground
    -- the nearer the ground, the slower: it cannot be slammed down
    local sink = math.min(SINK, 0.40 + math.max(above - 0.4, 0) * 0.42)
    local slow = clamp(above / 6, 0.12, 1) -- and it does not race along with its feet in the sand
    local wf = (if ahead > 0 then ahead * FORWARD else ahead * BACK) * slow
    local ws, wu = right * SIDE * slow, if up > 0 then up * RISE else up * sink
    local function toward(now: number, want: number, tau: number, most: number): number
        local step = (want - now) * (1 - exp(-dt / tau))
        return clamp(step, -most * dt, most * dt)
    end
    local df, ds, du = toward(v.f, wf, 0.9, if away then 26 else PULL), toward(v.s, ws, 0.9, PULL), toward(v.u, wu, if wu > v.u and v.u < 0 then 0.22 else 0.45, PULL_UP + math.abs(v.u) * 2)
    v.f, v.s, v.u = v.f + df, v.s + ds, v.u + du
    v.turn = near(v.turn, left * TURN * (0.35 + 0.65 * slow), dt, 0.35)
    p.yaw += v.turn * dt
    -- it leans the way it speeds up, nose up when it brakes
    local fade = clamp(above / 2.5, 0, 1)
    local pitch = clamp(-(df / dt) * 0.016 - v.f * 0.0016, -LEAN, LEAN) * fade
    local roll = clamp((ds / dt) * 0.016 + v.s * 0.004 - v.turn * v.f * 0.006, -LEAN, LEAN) * fade
    calm += dt
    p.pitch = near(p.pitch, pitch + rad(0.35) * sin(calm * 0.9) * fade, dt, 0.4)
    p.roll = near(p.roll, roll + rad(0.5) * sin(calm * 0.7 + 1) * fade, dt, 0.4)
    hold += v.u * dt
    local floor = ground + FEET + (if wet then 2.2 elseif not level then 0.35 else -0.03)
    if hold < floor then hold, v.u = floor, math.max(v.u, 0) end
    hold = clamp(hold, p.z - 3, p.z + 3)
    if ship == nil then return end
    local vx, vy = v.s * cos(p.yaw) - v.f * sin(p.yaw), v.s * sin(p.yaw) + v.f * cos(p.yaw)
    try("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", ship, p.pitch, p.roll, p.yaw, 2, false)
    try("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", ship, vx, vy, v.u + clamp((hold - p.z) * 4, -4, 4))
    stuck += dt
    if up <= 0 and not away and above < 3 and stuck >= 1 then -- why it does not stand, once a second
        stuck = 0
        say(string.format("not down yet: above %.2f, level %s, water %s, legs down %s, speed %.1f, up speed %.2f, at %.1f %.1f", above, tostring(level), tostring(wet), tostring(Parts.down()), math.abs(v.f) + math.abs(v.s), v.u, p.x, p.y))
    end
    if not away and not wet and level and above < 0.12 and Parts.down() and up <= 0 and math.abs(v.f) + math.abs(v.s) < 2.5 then
        set_down()
        loop_off()
        holdoff = 3
        sound("touch", 0.8)
        steam(LEG_JETS, 1.1, 0.4)
        hint("Down. I shuts the engines off. Leave the ship and the ramp opens.")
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
local function leave(me: string)
    local x, y, z = at({ 3.175, 2.2, 0.62 + 1 })
    try("TASK::CLEAR_PED_TASKS_IMMEDIATELY", "h->", me)
    try("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", me, x, y, z, false, false, false, 0)
    try("ENTITY::SET_ENTITY_HEADING", "h,f32->", me, p.yaw)
    ramp_to(1)
    out = 0
    say("he leaves")
end
local function board_it(me: string)
    if ship == nil then return end
    try("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", me, ship, -1)
    ramp_to(0)
    if not engine then power(false) end
    hint(if engine then "W lifts off, straight up. G flies on." else "I (pad A) starts the engines.")
    say("he is aboard")
end

local function let_go()
    for _, id in jets do try("GRAPHICS::STOP_PARTICLE_FX_LOOPED", "i32->", id) end
    table.clear(jets)
    no_floors()
    if ship ~= nil and Kit.there(ship) and (mode == "down" or mode == "hover") then free(true) end
    loop_off()
    Parts.drop()
    ship, board, mode, open, wish, hung, engine = nil, nil, "none", 0, 0, false, false
end
local low_down = true
local function moving_parts(dt: number)
    local above = p.z - FEET - ground
    if mode == "down" then low_down = true
    elseif mode == "fly" or mode == "away" then low_down = false
    elseif above < 14 and v.u < -0.3 then low_down = true
    elseif above > 3.5 and v.u > 0.3 then low_down = false end
    local speed = math.abs(v.f) / 60
    if mode == "fly" then
        local s: any = ask("ENTITY::GET_ENTITY_SPEED", "h->f32", ship)
        speed = (if type(s) == "number" then s else 0) / 90
    end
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
            mode, engine = "fly", true
            gear_up()
            hint("G, or a click on the left stick: hover like a helicopter, to land anywhere.")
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
        try("VEHICLE::SET_VEHICLE_ENGINE_ON", "h,b,b,b->", ship, engine and mode == "fly", true, true)
        try("AUDIO::ENABLE_STALL_WARNING_SOUNDS", "h,b->", ship, false)
    end
    running(dt)
    moving_parts(dt)
    local ignition = pressed("engine", "I", "A")
    local toggle = pressed("hover", "G", "LS") and press <= 0
    local leaving = pressed("leave", "F", "Y")
    if mode ~= "down" then
        read()
        if not aboard then -- he jumped out in the air: the jet is the game's again
            if mode ~= "fly" then free(true) end
            mode = "fly"
            local x, y, z = Kit.at(me)
            if x == nil or (x - p.x) ^ 2 + (y - p.y) ^ 2 + (z - p.z) ^ 2 > 400 ^ 2 then let_go() end
            return
        end
        feel()
    end
    if mode == "fly" then
        if toggle then
            press = 0.6
            start_hover()
        end
    elseif mode == "hover" then
        if toggle then
            press = 0.6
            mode = "away"
            gear_up()
            say("flies on")
        end
        hover(dt, mode == "away")
    elseif mode == "away" then
        if toggle then
            press = 0.6
            mode = "hover"
        end
        hover(dt, mode == "away")
        if v.f > 66 then
            mode = "fly"
            gear_up()
            hint("G hovers again.")
            say("is let go at 66 m a second")
        end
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
            elseif leaving and open == 0 then
                leave(me)
            elseif up > 0.3 and engine and warm <= 0 and open == 0 and wish == 0 then
                no_floors()
                free(true)
                v.f, v.s, v.u, v.turn, hold, mode = 0, 0, 0.5, 0, p.z, "hover"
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
            if open == 1 and out > 3 and math.abs(x - 3.175) < 0.75 and y < 2.0 and y > -0.6 and z > 0.9 and z < 2.6 then board_it(me) end
            if x * x + y * y > 600 * 600 then let_go() end
        end
    end
end
vise.events.on("falcon:call", function() scene = true end)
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
