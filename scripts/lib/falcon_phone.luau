--!strict
-- Jason takes out his phone, holds it to his ear, puts it away. Installed as scripts\lib\falcon_phone.luau (falcon_call.luau asks for "falcon_phone").
-- Where every number comes from: mod-plans\millennium-falcon.md, "Phone call".
--   Phone.call(ped)      1: the game's own call, as in the mission introboatchase. Call it once, not in every picture
--   Phone.call(ped, 2)   the same motion asked for as an item interaction
--   Phone.call(ped, 3)   the scenario stand_cellphone: he stands and looks at a phone, it does not go to his ear
--   Phone.hang_up(ped)   puts it away with its own motion; Phone.hang_up(ped, true) drops it at once
--   Phone.busy(ped)      true from taking it out until it is away: wait for false before he is sent walking
local Kit = require("battle_kit")
local try, ask = Kit.try, Kit.ask
local Phone = {}

local VOICECALL, PUT_AWAY = 4, 5 -- states of the phone in iteminteractioninfo.zmt
local VOICECALL_II = 0x8B82D28B -- the interaction of state 4
local STAND_CELLPHONE = 0xA98783F1
local used = 1

function Phone.call(ped: string, route: number?): boolean
    used = route or 1
    if used == 1 then
        local ok = try("MOBILE::_CREATE_MOBILE_PHONE_FOR_PED", "h,u32,i32,f32,b,u64,b->", ped, 0, VOICECALL, -1, true, 0, false)
        return ok
    elseif used == 2 then
        local b = buffer.create(96)
        buffer.writeu32(b, 4, VOICECALL_II)
        buffer.writei32(b, 52, 1)
        return ask("TASK::_START_ITEM_INTERACTION", "h,buf->b", ped, b) == true
    end
    local turn = ask("ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
    local ok = try("TASK::TASK_START_SCENARIO_IN_PLACE_HASH", "h,u32,i32,b,u32,f32,b->", ped, STAND_CELLPHONE, -1, true, 0, if type(turn) == "number" then turn else 0, false)
    return ok
end

function Phone.hang_up(ped: string, now: boolean?)
    if used == 3 then
        if now then
            try("TASK::CLEAR_PED_TASKS", "h,b,b->", ped, false, false)
        else
            try("PED::SET_PED_SHOULD_PLAY_NORMAL_SCENARIO_EXIT", "h->", ped)
        end
        return
    end
    try("MOBILE::_SET_MOBILE_PHONE_STATE_FOR_PED", "h,i32->", ped, PUT_AWAY)
    try("MOBILE::_DESTROY_MOBILE_PHONE_FOR_PED", "h,b,b->", ped, now == true, false)
end

function Phone.busy(ped: string): boolean
    if used == 3 then return ask("TASK::IS_PED_ACTIVE_IN_SCENARIO", "h,b->b", ped, false) == true end
    return ask("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK", "h,b->b", ped, false) == true
        or ask("TASK::IS_PED_RUNNING_TASK_ITEM_INTERACTION", "h,b->b", ped, false) == true
end

function Phone.log_state(ped: string)
    local function q(name: string, sig: string, ...: any): string return tostring(ask(name, sig, ped, ...)) end
    vise.log("falcon phone: route " .. used
        .. ", state " .. q("MOBILE::_GET_MOBILE_PHONE_STATE_FOR_PED", "h->i32")
        .. ", task " .. q("PED::IS_PED_RUNNING_MOBILE_PHONE_TASK", "h,b->b", false)
        .. ", item " .. q("TASK::IS_PED_RUNNING_TASK_ITEM_INTERACTION", "h,b->b", false)
        .. ", may use " .. q("MOBILE::_CAN_PED_USE_MOBILE_PHONE", "h->b")
        .. ", may call " .. q("MOBILE::_CAN_PED_ENTER_MOBILE_PHONE_STATE", "h,i32,b->b", VOICECALL, true)
        .. ", hud mode " .. q("MOBILE::_GET_PLAYER_MOBILE_PHONE_MODE", "h->i32"))
end

return Phone
