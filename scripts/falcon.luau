--!strict
-- Millennium Falcon: the game's fastest aircraft, the P-996 Lazer, whose model files are the Falcon's (make_falcon.py). This puts one in front of the player.
-- F12 > Millennium Falcon. Events: falcon:ask -> falcon:there {on, why}; falcon:switch {on}.
local Kit = require("battle_kit")
local try, ask = Kit.try, Kit.ask

local JET = "0x6C0088BE0B1440A1" -- lazer
local PAINTS = "0x21777E3935D9C091" -- mint_boiler_07a: its pictures are the Falcon's (pictures.py). Loaded before the ship and kept, never shown
local RAMP = "0xCB1176D48AEA3A3A" -- mint_boiler_02a: the shut boarding ramp (ramp.py)
local AWAY = 34 -- its middle lies this far ahead, so its nose and cockpit stay clear of the player
local want, t = false, 0
local stage = "off" -- off, paints, loading, coming, on
local jet: string? = nil
local cam: number? = nil
local spot = { 0, 0, 0, 0 }
local board: any = nil -- the boarding ramp, shut: a model of its own (ramp.py), it goes by the name of RAMP
local theirs = false -- the ship came by call (falcon_call.luau), which keeps its ramp
local adopt = false
local bare = 0

local function low(v: any): number?
    return if type(v) == "string" then tonumber(string.sub(v, -8), 16) elseif type(v) == "number" then v % 4294967296 else nil
end
local function tell(why: string?)
    if why ~= nil then vise.log("falcon: " .. why) end
    vise.events.emit("falcon:there", { on = want, why = why })
end
-- the ship is far bigger than the jet, whose own camera sits inside it: ours trails behind, fixed to the jet, so it moves as smoothly as the jet does
local function chase(on: boolean)
    if on and cam == nil and jet ~= nil then
        local got = ask("CAMERA::CREATE_CAMERA_WITH_PARAMS", "u32,v3,v3,f32,b,i32->i32", vise.joaat("DEFAULT_SCRIPTED_CAMERA"), 0, 0, 0, 0, 0, 0, 60, true, 2)
        if type(got) == "number" then
            cam = got
            try("CAMERA::ATTACH_CAM_TO_ENTITY", "i32,h,v3,b->", got, jet, 0, -48, 15, true)
            try("CAMERA::POINT_CAM_AT_ENTITY", "i32,h,v3,b->", got, jet, 0, 0, 2, true)
            try("CAMERA::SET_CAM_ACTIVE", "i32,b->", got, true)
            try("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", true, true, 800, true, false, 0)
        end
    elseif not on and cam ~= nil then
        try("CAMERA::RENDER_SCRIPT_CAMS", "b,b,i32,b,b,i32->", false, true, 800, true, false, 0)
        try("CAMERA::DESTROY_CAM", "i32,b->", cam, false)
        cam = nil
    end
end
local fired, calmed, was = false, false, false
local function calm(me: string, on: boolean)
    if on == calmed then return end
    calmed = on
    -- suppressing the law's reactions and the witnesses did not keep the five stars away (test 52); no stars to be had does. 6 is the game's own most
    try("PLAYER::SET_MAX_WANTED_LEVEL", "i32->", if on then 0 else 6)
end
local function gone()
    local me = Kit.me()
    if me ~= nil then calm(me, false) end
    chase(false)
    if jet ~= nil and Kit.there(jet) then
        local b = buffer.create(16)
        buffer.writestring(b, 0, jet, 16)
        try("VEHICLE::DELETE_VEHICLE", "buf->", b)
    end
    if board ~= nil then Kit.drop(board) board = nil end
    jet, stage, theirs = nil, "off", false
    try("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", JET)
    try("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", PAINTS)
end
local function give_up(why: string)
    want = false
    gone()
    tell(why)
end

local function tick(dt: number)
    t += dt
    local me = Kit.me()
    if me == nil then return end
    Kit.models(dt)
    if adopt then -- a called ship is in the air with the player in it: from now on it is minded here
        adopt = false
        local x, y, z = Kit.at(me)
        if x ~= nil and stage == "off" then
            for _, h in Kit.near(x, y, z, 80, Kit.CAR) do
                if low(ask("ENTITY::GET_ENTITY_MODEL", "h->u64", h)) == low(JET) then
                    jet, stage, want, theirs, t = h, "on", true, true, 0
                    tell(nil)
                    break
                end
            end
        end
    end
    bare -= dt
    if stage == "on" and jet ~= nil and bare <= 0 then -- the jet's wheels (three parts) and its number: they come one by one, and again when the ship was far away
        bare = 2
        for _, part in { 0x546DEA24, 0x549E9722, 0xCB364A52, 0xCCDBC720 } do try("VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", jet, part) end
    end
    if stage == "on" and board ~= nil and board.h ~= nil and not board.hung and jet ~= nil then
        board.hung = true
        try("ENTITY::ATTACH_ENTITY_TO_ENTITY", "h,h,i32,v3,v3,b,b,b,b,i32->", board.h, jet, 0, 3.175, 6.20, 1.36, 0, 0, 0, false, false, false, false, 2)
        Kit.show(board, true)
    end
    if stage == "off" then
        if not want then return end
        try("STREAMING::REQUEST_MODEL", "u64->", PAINTS)
        stage, t = "paints", 0
    elseif stage == "paints" then
        local ok = ask("STREAMING::HAS_MODEL_LOADED", "u64->b", PAINTS) == true
        if not want then
            gone()
        elseif ok or t > 10 then -- without its pictures the ship still comes, in white
            vise.log("falcon: pictures " .. (ok and "loaded" or "did not load"))
            try("STREAMING::REQUEST_MODEL", "u64->", JET)
            stage, t = "loading", 0
        end
    elseif stage == "loading" then
        if not want then
            gone()
        elseif ask("STREAMING::HAS_MODEL_LOADED", "u64->b", JET) == true then
            local x, y, z = Kit.at(me)
            if x == nil then return give_up("no place") end
            local heading = ask("ENTITY::GET_ENTITY_HEADING", "h->f32", me) or 0
            x, y = x - math.sin(heading) * AWAY, y + math.cos(heading) * AWAY
            spot = { x, y, z, heading }
            try("VISE::_CREATE_VEHICLE", "u64,v3,f32->i32", JET, x, y, (Kit.ground(x, y, z + 30) or z) + 1.6, heading + math.pi / 2)
            stage, t = "coming", 0
        elseif t > 15 then
            give_up("the jet does not load")
        end
    elseif stage == "coming" then
        if not want then return gone() end
        for _, h in Kit.near(spot[1], spot[2], spot[3], 30, Kit.CAR) do
            if low(ask("ENTITY::GET_ENTITY_MODEL", "h->u64", h)) == low(JET) then
                try("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
                try("VEHICLE::SET_VEHICLE_IS_STOLEN", "h,b->", h, false) -- his own ship, not a jet taken from the army
                try("VEHICLE::SET_VEHICLE_HAS_BEEN_OWNED_BY_PLAYER", "h,b->", h, true)
                try("VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", h, true, 0, true)
                jet, stage, t = h, "on", 0
                board = Kit.model(RAMP, spot[1], spot[2], spot[3] + 8)
                return tell(nil)
            end
        end
        if t > 8 then give_up("the ship was not made") end
    elseif stage == "on" then
        local there = jet ~= nil and Kit.there(jet)
        if not there then return give_up("the game took the jet away") end
        if not want then
            if (ask("ENTITY::GET_ENTITY_HEIGHT_ABOVE_GROUND", "h->f32", jet) or 0) > 4 then
                want = true
                return tell("land first")
            end
            gone()
            return tell(nil)
        end
        local aboard = ask("PED::IS_PED_IN_VEHICLE", "h,h,b->b", me, jet, false) == true
        chase(aboard)
        -- the game reports whoever flies this jet ten seconds after the start (tests 48 to 51). In the Falcon it does not, until he fires at something
        if aboard and ask("PED::IS_PED_SHOOTING", "h->b", me) == true then fired = true end
        if aboard and not was and (ask("PLAYER::GET_PLAYER_WANTED_LEVEL", "h->i32", me) or 0) > 0 then fired = true end -- already wanted when he came aboard: he stays so
        was = aboard
        calm(me, aboard and not fired)
        if not aboard then fired = false end
    end
end

vise.on_unload(function() if calmed then try("PLAYER::SET_MAX_WANTED_LEVEL", "i32->", 6) end end)
vise.events.on("falcon:ask", function() tell(nil) end)
vise.events.on("falcon:adopt", function() adopt = true end)
vise.events.on("falcon:board", function()
    local me = Kit.me()
    if stage == "on" and jet ~= nil and me ~= nil then try("PED::SET_PED_INTO_VEHICLE", "h,h,i32->", me, jet, -1) end
end)
vise.events.on("falcon:switch", function(p: any) want = p.on == true end)
vise.on_tick(function(dt: number)
    local ok, err = pcall(tick, dt)
    if not ok then
        vise.log("falcon: broke off: " .. tostring(err))
        want = false
        pcall(gone)
    end
end)
vise.on_unload(function() pcall(gone) Kit.drop_all() end)
vise.log("falcon: ready (F12 > Millennium Falcon)")
