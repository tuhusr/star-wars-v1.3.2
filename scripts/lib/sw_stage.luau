--!strict
-- What a move needs of the one who does it and of the picture: his body and where he looks, our models kept hidden under him, light, and the world going dark.
-- For Sukuna's moves (battle_sukuna_moves.luau). Gojo's have the same inside battle_purple.luau, from which this was taken.
local Kit = require("sw_kit")
local Force = require("sw_force")
local Aim = require("sw_aim")
local try, ask = Kit.try, Kit.ask
local Stage = {}
local HELD = { "INPUT_ATTACK", "INPUT_AIM", "INPUT_COVER", "INPUT_MELEE_ATTACK", "INPUT_MELEE_BLOCK", "INPUT_MELEE_GRAPPLE", "INPUT_RELOAD", "INPUT_DUCK", "INPUT_DIVE", "INPUT_ENTER",
    "INPUT_TOGGLE_HOLSTER", "INPUT_OPEN_WHEEL_MENU", "INPUT_SELECT_NEXT_WEAPON", "INPUT_SELECT_PREV_WEAPON", "INPUT_QUICK_THROW", "INPUT_SPECIAL_ABILITY", "INPUT_SPRINT", "INPUT_JUMP" }
local DEEP = 20 -- the hidden models wait so far under him
local EYE = { day = -15.2, dusk = -14.4, night = -5.7 } -- how far the picture darkens (postfx_exposure_max): the lower, the darker

local ped: string? = nil
local base = { x = 0, y = 0, z = 0, h = 0 }
local models: { [string]: { hash: string } } = {}
local names: { string } = {}
Stage.parts = {} :: { [string]: Kit.Part }
local parts = Stage.parts
local set_of, eye_to = "", EYE.day
Stage.test = nil :: { t: number, hold: number, sweep: boolean, camera: boolean }? -- the test plays a move by itself

-- ---------- his body
local function hex(h: string): string return (string.gsub(h, ".", function(c) return string.format("%02x", string.byte(c)) end)) end
local function play(clip: string)
    if ped ~= nil and #ped == 16 then pcall(vise.events.emit, "vi_emotes:pose", { cmd = "play", clip = clip, ped = hex(ped) }) end
end
local function relax()
    if ped ~= nil and #ped == 16 then pcall(vise.events.emit, "vi_emotes:pose", { cmd = "stop", ped = hex(ped) }) end
end
-- a place as he sees it: to his left, ahead, over the middle of his body
local function place(left: number, ahead: number, up: number): (number, number, number)
    local s, c = math.sin(base.h), math.cos(base.h)
    return base.x - s * ahead - c * left, base.y + c * ahead - s * left, base.z + up
end
local function face(dt: number) -- he turns to where the camera looks
    if ped == nil then return end
    local x, y, z = Kit.at(ped)
    if x ~= nil then base.x, base.y, base.z = x, y, z end
    if Stage.test ~= nil and not Stage.test.camera then return end
    local ok, _, _, turn = try("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2)
    if ok and type(turn) == "number" then
        local d = (turn - base.h + math.pi) % (2 * math.pi) - math.pi
        if math.abs(d) > 0.004 then
            base.h += d * math.min(1, dt * 7)
            try("ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, base.h)
        end
    end
end
-- ---------- what is never touched: he himself, the hero who waits unseen beside him, our own models
local mine: { [number]: boolean } = {}
local hero: number? = nil
local stays: { [string]: boolean } = {}
local function low(v: any): number? return if type(v) == "string" then tonumber(string.sub(v, -8), 16) elseif type(v) == "number" then v % 4294967296 else nil end
Stage.low = low
function Stage.hero(model: any) hero = low(model) end
local function skip(h: string): boolean
    if h == ped then return true end
    local s = stays[h]
    if s == nil then
        local m = low(ask("ENTITY::GET_ENTITY_MODEL", "h->u64", h))
        s = m == nil or mine[m] == true or m == hero
        stays[h] = s
    end
    return s
end
-- ---------- light and darkness
local function glow(x: number, y: number, z: number, c: { number }, reach: number, power: number) Kit.light(x, y, z, c, reach, power * 5 * 2 ^ (-6 - eye_to)) end -- the darker the picture, the stronger
local dark, told = 0, 0
function Stage.darken(dt: number, on: boolean, more: number?) -- more: a moment far from it, black below 0 and white above; at once
    dark = math.clamp(dark + (if on then dt / 0.6 else -dt / 0.8), 0, 1)
    local want = if more ~= nil then 100 + more else dark
    if want == told then return end
    told = want
    local eye = if more ~= nil then eye_to + more else eye_to + 1.6 * (1 - dark * dark * (3 - 2 * dark))
    for n, v in { postfx_exposure_max = eye, postfx_exposure_min = if more ~= nil then eye else math.min(eye, -12.9) } do
        if want == 0 then try("VISE::_CLEAR_TIMECYCLE_VAR_OVERRIDE", "u32->b", vise.joaat(n)) else try("VISE::_SET_TIMECYCLE_VAR_OVERRIDE", "u32,f32->b", vise.joaat(n), v) end
    end
end
-- ---------- our models. The glow is fixed in a file, so there is a set for the day and one for the night
function Stage.use(m: any, n: { string })
    models, names = m, n
    for _, x in m do mine[low(x.hash) :: number] = true end
    mine[low(Force.WRECK) :: number] = true
end
function Stage.own(hash: string) mine[low(hash) :: number] = true end -- a model of ours that is not in the list (the slashes make many of one): no move touches it
function Stage.hour(): string return if set_of ~= "" then set_of else "day" end -- which set shines now
function Stage.fetch()
    local p = Kit.me()
    if p == nil then return end
    local x, y, z = Kit.at(p)
    if x == nil then return end
    local h = ask("CLOCK::GET_CLOCK_HOURS", "->i32") or 12
    eye_to = if h >= 8 and h < 18 then EYE.day elseif h >= 6 and h < 20 then EYE.dusk else EYE.night
    local want = if h >= 6 and h < 20 then "day" else "night"
    if want ~= set_of then
        Stage.drop()
        set_of = want
    end
    for i, n in names do
        local q = parts[n]
        if q == nil then parts[n] = Kit.model(models[n .. "_" .. want].hash, x + 5 * (i - #names / 2), y, z - DEEP) -- each at a place of its own, or it is not found
        elseif q.h ~= nil and not q.shown and math.abs(q.x - x) + math.abs(q.y - y) > 60 then Kit.place(q, x, y, z - DEEP, 0, 0, 0) end
    end
end
function Stage.drop()
    for n, p in parts do
        Kit.drop(p)
        parts[n] = nil
    end
end
function Stage.hide(list: { string }?)
    for _, n in list or names do
        if parts[n] ~= nil then Kit.show(parts[n], false) end
    end
end
-- a film: its pictures are models, name0 to name(n-1), and one is shown at a time. Along a way, so far up and so far round (0: north); size 0: not there
function Stage.film(name: string, n: number, picture: number, x: number, y: number, z: number, up: number, heading: number, size: number)
    local now, p = 0, nil :: Kit.Part?
    for step = 0, n - 1 do -- a picture the game has not made is passed over
        now = (math.floor(picture) + step) % n
        p = parts[name .. now]
        if p ~= nil and p.h ~= nil then break end
    end
    if p == nil or p.h == nil then return end
    if size > 0.02 then
        Kit.place(p, x, y, z, up, 0, heading)
        Kit.size(p, size)
        Kit.show(p, true)
    end
    for i = 0, n - 1 do
        local q = parts[name .. i]
        if q ~= nil and (i ~= now or size <= 0.02) then Kit.show(q, false) end
    end
end
-- ----------
Stage.body = {
    ped = function() return ped end, place = place, heading = function() return base.h end, glow = glow, play = play, relax = relax, skip = skip,
    sphere = function() end, tail = function() end, hide = function() end, swallow = function() end,
    auto = function() return Stage.test ~= nil and not Stage.test.camera end,
    follow = function(dt: number)
        if ped == nil then return end
        if (ask("ENTITY::GET_ENTITY_SPEED", "h->f32", ped) or 0) > 0.4 and Stage.test == nil then -- his legs turn him; only the place is followed
            local x, y, z = Kit.at(ped)
            if x ~= nil then base.x, base.y, base.z = x, y, z end
            base.h = ask("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or base.h
        else
            face(dt * 0.45) -- the arms lead, his body comes after
        end
    end,
    sweep = function()
        local s = Stage.test
        if s == nil or not s.sweep then return 0, 0 end
        return 0.12 + 0.42 * math.sin(s.t * 1.9), 0.75 * math.sin(s.t * 1.25)
    end,
    walks = function() return ped ~= nil and (ask("ENTITY::GET_ENTITY_SPEED", "h->f32", ped) or 0) > 0.4 end,
} :: Aim.Body
function Stage.can(): boolean -- a move may begin; takes hold of who he is and where
    ped = Kit.me()
    if ped == nil or not Stage.fit() then return false end
    local x, y, z = Kit.at(ped)
    if x == nil then return false end
    base = { x = x, y = y, z = z, h = ask("ENTITY::GET_ENTITY_HEADING", "h->f32", ped) or 0 }
    stays = {}
    Force.guard(ped)
    return true
end
function Stage.fit(): boolean
    return ped ~= nil and ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", ped, false, false, false) ~= true and ask("ENTITY::IS_ENTITY_DEAD", "h,b->b", ped, false) ~= true
end
function Stage.buttons() -- the game itself gets none of these while he holds a move
    for _, n in HELD do try("PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, vise.joaat(n), false) end
end
function Stage.police(quiet: boolean)
    local p = Kit.me()
    if p == nil then return end
    for _, n in { "LAW::_SUPPRESS_LAW_REACTIONS_TO_PED", "LAW::_SUPPRESS_WITNESS_REPORTS_FOR_PED" } do try(n, "h,b->", p, quiet) end
end
return Stage
