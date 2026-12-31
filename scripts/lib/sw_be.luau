--!strict
-- Being somebody else, and being yourself again: Gojo (battle_gojo.luau) and Sukuna (battle_sukuna.luau). He is a person of his own; control passes to
-- him, and Jason or Lucia waits unseen, unharmed and close by. While he is on, the game's own saves wait (battle-save-hold.asi), for a save needs its hero.
-- Events, id = "gojo" or "sukuna": <id>:ask -> <id>:there {on, busy, why}; <id>:switch {on}; <id>:changed {on, hero} once it has happened.
local Kit = require("sw_kit")
local try, ask = Kit.try, Kit.ask
local Be = {}
-- first: asked before he comes; not before it says true
export type Who = { id: string, name: string, model: string, others: { string }, first: (() -> boolean)? }
function Be.start(who: Who)
    local id, MODEL = who.id, who.model
    local KEY = tonumber(string.sub(MODEL, -8), 16)

    local want = false
    local stage = "off" -- off, loading, coming, on
    local t, beat, near = 0, 0, 0
    local own: string? = nil -- Jason or Lucia
    local others: { [string]: boolean } = {} -- who else is being played or on the way in or out
    local waited = 0
    local him: string? = nil
    local held = false -- the saves, by the plugin
    local why = ""

    local function tell() vise.events.emit(id .. ":there", { on = want, why = why, busy = stage ~= "off" }) end
    local function say(text: string)
        why = text
        vise.log(id .. ": " .. text)
    end
    local function low(v: any): number?
        return if type(v) == "string" then tonumber(string.sub(v, -8), 16) elseif type(v) == "number" then v % 4294967296 else nil
    end
    local function is_him(h: string): boolean return low(ask("ENTITY::GET_ENTITY_MODEL", "h->u64", h)) == KEY end
    local function hold(yes: boolean)
        beat = if yes then 1 else 0 -- asked again every second; after letting go the next time asks at once
        vise.events.emit("battle:hold_saves", { on = yes })
    end
    vise.events.on("battle:saves", function(p: any)
        if type(p) == "table" then held = p.held == true end
    end)
    local function saving(): boolean
        return ask("MISC::_GET_STATUS_OF_SAVEGAME_OPERATION", "i32->i32", 0) == 1 or ask("MISC::_GET_STATUS_OF_SAVEGAME_OPERATION", "i32->i32", 1) == 1
    end
    -- parked: unseen, without a body, held where they are, unhurt
    local function park(h: string, yes: boolean)
        try("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, not yes)
        try("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", h, not yes, not yes, false)
        try("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, yes)
        try("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", h, yes)
    end
    local function remove(h: string)
        if not Kit.there(h) then return end
        local b = buffer.create(16)
        buffer.writestring(b, 0, h, 16)
        try("PED::DELETE_PED", "buf->", b)
    end
    local function control(h: string): boolean
        local player = ask("PLAYER::GET_PLAYER_INDEX", "->i32")
        if type(player) ~= "number" then return false end
        -- not CHANGE_PLAYER_PED: that one is another function in this game and does nothing here (seen 2026-12-27)
        return ask("PLAYER::_CHANGE_PLAYER_TO_PED", "i32,h,b,b,b->b", player, h, false, true, false) == true
    end
    local function heading(h: string): number return ask("ENTITY::GET_ENTITY_HEADING", "h->f32", h) or 0 end
    local function in_car(h: string): boolean return ask("PED::IS_PED_IN_ANY_VEHICLE", "h,b,b,b->b", h, false, false, false) == true end

    -- why it cannot be done now, or nil
    local function refuse(): string?
        local p = Kit.me()
        if p == nil then return "wait until you are in control" end
        if ask("ENTITY::IS_ENTITY_DEAD", "h,b->b", p, false) == true then return "wait until you are back on your feet" end
        if in_car(p) then return "get out of the vehicle first" end
        if ask("CAMERA::IS_SCREEN_FADED_OUT", "->b") == true then return "wait until the picture is back" end
        if saving() then return "the game is saving, one moment" end
        return nil
    end
    local function finish(on: boolean)
        stage = if on then "on" else "off"
        t = 0
        if not on then
            him, own = nil, nil
            hold(false)
            try("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", MODEL)
        end
        vise.log(if on then id .. ": you are him now" .. (if held then ", saves wait" else ", SAVES ARE NOT HELD") else id .. ": you are yourself again")
        vise.events.emit(id .. ":changed", { on = on, hero = if own ~= nil and Kit.there(own) then ask("ENTITY::GET_ENTITY_MODEL", "h->u64", own) else nil }) -- hero: stands parked beside him, no move may touch them
        tell()
    end
    -- back to Jason or Lucia, at the place where Gojo stands
    local function back(): boolean
        local h, me = him, own
        if me == nil or not Kit.there(me) then -- the game has taken the hero back by itself
            if h ~= nil and Kit.me() ~= h then remove(h) end
            finish(false)
            return true
        end
        if h ~= nil and Kit.there(h) then
            local x, y, z = Kit.at(h)
            if x ~= nil then try("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", me, x, y, z, false, false, false, 0) end
            try("ENTITY::SET_ENTITY_HEADING", "h,f32->", me, heading(h))
            park(h, true)
        end
        park(me, false)
        if Kit.me() ~= me and not control(me) then
            park(me, true)
            if h ~= nil then park(h, false) end
            return false
        end
        if h ~= nil then remove(h) end
        finish(false)
        return true
    end
    local function give_up(text: string)
        want = false
        say(text)
        if own ~= nil and Kit.there(own) then park(own, false) end
        if own ~= nil and Kit.there(own) and Kit.me() ~= own then control(own) end
        if own ~= nil then
            local x, y, z = Kit.at(own)
            for _, h in (if x ~= nil then Kit.near(x, y, z, 8, Kit.PED) else {}) do
                if is_him(h) then remove(h) break end
            end
        end
        finish(false)
    end

    local function tick(dt: number)
        t += dt
        if stage ~= "off" or want then
            beat -= dt
            if beat <= 0 then hold(true) end
        end
        if stage == "off" then
            if not want then
                waited = 0
                return
            end
            for o, on in others do
                if on then -- only one at a time: the other one goes first
                    if waited == 0 then vise.events.emit(o .. ":switch", { on = false }) end
                    waited += dt
                    if waited < 10 then return end
                    want = false
                    say("somebody else is still being played")
                    hold(false)
                    tell()
                    return
                end
            end
            if who.first ~= nil and not who.first() then return end
            local no = refuse()
            if no == nil and ask("VISE::_IS_MISSION_ACTIVE", "->b") == true then no = "not during a mission" end
            if no ~= nil then
                want = false
                say(no)
                hold(false)
                tell()
                return
            end
            waited = 0
            try("STREAMING::REQUEST_MODEL", "u64->", MODEL)
            stage, t = "loading", 0
        elseif stage == "loading" then
            if not want then
                finish(false)
            elseif ask("STREAMING::HAS_MODEL_LOADED", "u64->b", MODEL) == true and (held or t > 1) then
                local no = refuse()
                local p = Kit.me()
                if no ~= nil or p == nil then return give_up(no or "wait until you are in control") end
                local x, y, z = Kit.at(p)
                if x == nil then return give_up("no place") end
                own = p
                park(p, true)
                try("VISE::_CREATE_PED", "u64,v3,f32->i32", MODEL, x, y, z, heading(p))
                stage, t = "coming", 0
            elseif t > 12 then
                give_up("his model does not load")
            end
        elseif stage == "coming" then
            local me = own :: string
            if not Kit.there(me) then return give_up("you were moved by the game") end
            local p = Kit.me()
            if p ~= nil and is_him(p) then
                him = p -- this handle lasts; one from a search is good for its frame only
                local x, y, z = Kit.at(me)
                if x ~= nil then try("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", p, x, y, z, false, false, false, 0) end -- made a metre too high, and he would hang there
                try("ENTITY::SET_ENTITY_VISIBLE", "h,b->", p, true)
                try("ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", p, true) -- nothing reaches him
                finish(true)
                return
            end
            local x, y, z = Kit.at(me)
            for _, h in Kit.near(x or 0, y, z, 6, Kit.PED) do
                if is_him(h) then
                    try("ENTITY::SET_ENTITY_AS_MISSION_ENTITY", "h,b,b->", h, true, true)
                    try("ENTITY::SET_ENTITY_VISIBLE", "h,b->", h, true)
                    control(h)
                    break
                end
            end
            if t > 5 then give_up("the game did not make him or did not hand him over") end
        elseif stage == "on" then
            local h, me = him :: string, own :: string
            local p = Kit.me()
            if p == nil then return end -- a load or a cut: wait
            if not is_him(p) then -- the game itself has changed who is played (a mission, a respawn, the wheel)
                want = false
                if Kit.there(me) then park(me, false) end
                if Kit.there(h) then remove(h) end
                say("the game made you somebody else")
                finish(false)
                return
            end
            local mission = ask("VISE::_IS_MISSION_ACTIVE", "->b") == true
            if (not want or mission) and not in_car(h) and ask("ENTITY::IS_ENTITY_DEAD", "h,b->b", h, false) ~= true and not saving() then
                if mission and want then
                    want = false
                    say("a mission begins: it needs you as yourself")
                end
                if not back() and t > 3 then
                    t = 0
                    vise.log(id .. ": the way back was refused, trying again")
                end
                return
            end
            near -= dt
            if near <= 0 then -- the hero stays close, so the game keeps them
                near = 1
                local x, y, z = Kit.at(h)
                if x ~= nil and Kit.there(me) then try("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", me, x, y, z, false, false, false, 0) end
            end
        end
    end

    vise.events.on(id .. ":ask", tell)
    for _, o in who.others do
        vise.events.on(o .. ":there", function(p: any)
            if type(p) == "table" then others[o] = p.on == true or p.busy == true end
        end)
    end
    vise.events.on(id .. ":switch", function(p: any)
        want = type(p) == "table" and p.on == true
        why = ""
        if not want and stage == "on" and him ~= nil and in_car(him) then say("get out of the vehicle, then you are yourself again") end
        tell()
    end)
    vise.on_tick(function(dt: number)
        local ok, err = pcall(tick, dt)
        if not ok then
            vise.log(id .. ": broke off: " .. tostring(err))
            want = false
            if stage ~= "off" then pcall(back) end
        end
    end)
    vise.on_unload(function()
        if stage == "on" then
            pcall(back)
        elseif stage ~= "off" then
            pcall(give_up, "script stopped")
        end
        Kit.stop_all()
    end)
    vise.log(id .. ": ready (F12 > " .. who.name .. ")")
end
return Be
