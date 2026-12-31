--!strict
-- What every move of the anime battle needs: calls that never break the script, things near a place, our own models, light, sound, and a list of
-- everything that was changed with its way back.
local Kit = {}
local native: any = vise.native.call

local refused: { [string]: boolean } = {}
function Kit.try(name: string, sig: string, ...: any): (boolean, ...any)
    local got = table.pack(pcall(native, name, sig, ...))
    if not got[1] and not refused[name] then
        refused[name] = true
        vise.log("battle: the game refused " .. name .. ": " .. tostring(got[2]))
    end
    return table.unpack(got, 1, got.n)
end
local try = Kit.try
function Kit.ask(name: string, sig: string, ...: any): any
    local ok, a = try(name, sig, ...)
    return if ok then a else nil
end
local ask = Kit.ask

-- ---------- numbers
function Kit.ramp(t: number, a: number, b: number): number
    local u = math.clamp((t - a) / (b - a), 0, 1)
    return u * u * u * (u * (6 * u - 15) + 10)
end
function Kit.mix(a: number, b: number, k: number): number return a + (b - a) * k end

-- ---------- people and places
function Kit.me(): string? return ask("PLAYER::PLAYER_PED_ID", "->h") end
function Kit.at(h: string): (number?, number, number)
    local ok, x, y, z = try("ENTITY::GET_ENTITY_COORDS", "h,b->v3", h, true)
    if ok and type(x) == "number" and math.abs(x) + math.abs(y) + math.abs(z) < 1e5 then return x, y, z end -- a thing may be nowhere (not a number; seen in the game)
    return nil, 0, 0
end
function Kit.there(h: string): boolean return ask("ENTITY::DOES_ENTITY_EXIST", "h->b", h) == true end
local zout, nout = buffer.create(4), buffer.create(16)
function Kit.ground(x: number, y: number, from: number): number?
    if ask("MISC::GET_GROUND_Z_AND_NORMAL_FOR_3D_COORD", "v3,buf,buf->b", x, y, from, zout, nout) == true then return buffer.readf32(zout, 0) end
    return nil
end

-- What is near a place. A handle from here is good for this frame: look again in the next one.
Kit.PED, Kit.CAR, Kit.THING = 1, 2, 3
local GET = { "MISC::_GET_PED_FROM_INDEXED_ITEM", "MISC::_GET_VEHICLE_FROM_INDEXED_ITEM", "MISC::_GET_OBJECT_FROM_INDEXED_ITEM" }
local set: number? = nil
function Kit.near(x: number, y: number, z: number, radius: number, kind: number): { string }
    local out: { string } = {}
    if set == nil then set = ask("ITEMSETS::CREATE_ITEMSET", "b->i32", true) end
    if set == nil then return out end
    try("ITEMSETS::_CLEAR_ITEMSET", "i32->", set)
    local n = ask("ENTITY::_GET_ENTITIES_NEAR_POINT", "v3,f32,i32,i32->i32", x, y, z, radius, set, kind) or 0
    for i = 0, math.min(n, 120) - 1 do
        local item = ask("ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET", "i32,i32->i32", i, set)
        local h = if item ~= nil then ask(GET[kind], "i32->h", item) else nil
        if h ~= nil and Kit.there(h) then table.insert(out, h) end
    end
    return out
end
function Kit.push(h: string, vx: number, vy: number, vz: number)
    if not (math.abs(vx) + math.abs(vy) + math.abs(vz) < 1000) then return end
    try("PHYSICS::ACTIVATE_PHYSICS", "h->", h)
    try("ENTITY::SET_ENTITY_VELOCITY", "h,v3->", h, vx, vy, vz)
end
function Kit.limp(ped: string)
    local b = buffer.create(128)
    buffer.writeu32(b, 0, vise.joaat("relax"))
    buffer.writei32(b, 4, 3000)
    buffer.writei32(b, 8, 6000)
    try("PED::SET_PED_CAN_RAGDOLL", "h,b->", ped, true)
    try("PED::_REQUEST_RAGDOLL_FOR_PED", "h,buf->b", ped, b)
end

-- ---------- given back at the end, last change first
local undo: { () -> () } = {}
function Kit.later(fn: () -> ()) table.insert(undo, fn) end
function Kit.give_back()
    for i = #undo, 1, -1 do
        local ok, err = pcall(undo[i])
        if not ok then vise.log("battle: not given back: " .. tostring(err)) end
    end
    table.clear(undo)
end

-- ---------- our own models: the game makes one a moment after it is asked and gives no handle, so it is looked for
export type Part = { model: string, h: string?, asked: boolean, t: number, shown: boolean, size: number, over: boolean, x: number, y: number, z: number }
local parts: { Part } = {}
local look = 0
local function low(v: any): number?
    return if type(v) == "string" then tonumber(string.sub(v, -8), 16) elseif type(v) == "number" then v % 4294967296 else nil
end
function Kit.model(model: string, x: number, y: number, z: number): Part
    try("STREAMING::REQUEST_MODEL", "u64->", model)
    local p: Part = { model = model, h = nil, asked = false, t = 0, shown = false, size = -1, over = false, x = x, y = y, z = z }
    table.insert(parts, p)
    return p
end
local function take_away(h: string)
    local b = buffer.create(16)
    buffer.writestring(b, 0, h, 16)
    try("OBJECT::DELETE_OBJECT", "buf->", b)
end
function Kit.place(p: Part, x: number, y: number, z: number, pitch: number, roll: number, yaw: number)
    p.x, p.y, p.z = x, y, z
    if p.h ~= nil then
        try("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", p.h, x, y, z, false, false, false, 0)
        try("ENTITY::SET_ENTITY_ROTATION", "h,v3,i32,b->", p.h, pitch, roll, yaw, 2, false)
    end
end
function Kit.move(p: Part, x: number, y: number, z: number) -- as it is turned now
    p.x, p.y, p.z = x, y, z
    if p.h ~= nil then try("ENTITY::SET_ENTITY_COORDS_NO_OFFSET", "h,v3,b,b,b,f32->", p.h, x, y, z, false, false, false, 0) end
end
function Kit.size(p: Part, s: number)
    if p.h ~= nil and math.abs(s - p.size) > 0.002 then
        p.size = s
        try("OBJECT::_SET_OBJECT_SCALE", "h,f32->", p.h, math.max(s, 0.01))
    end
end
function Kit.show(p: Part, on: boolean)
    if p.h ~= nil and p.shown ~= on then
        p.shown = on
        try("ENTITY::SET_ENTITY_VISIBLE", "h,b->", p.h, on)
    end
end
function Kit.models(dt: number)
    look -= dt
    local now = look <= 0
    if now then look = 0.15 end
    for i = #parts, 1, -1 do
        local p = parts[i]
        p.t += dt
        if not p.asked and not p.over and ask("STREAMING::HAS_MODEL_LOADED", "u64->b", p.model) == true then
            p.asked, p.t = true, 0
            try("VISE::_CREATE_OBJECT", "u64,v3,b->i32", p.model, p.x, p.y, p.z, false)
        elseif p.asked and p.h == nil and p.t > 5 then -- it never came or fell away under the ground: once more
            p.asked, p.t = false, 0
        elseif p.asked and p.h == nil and (now or p.t < 1) then -- at first in every picture: until it is held it falls
            for _, h in Kit.near(p.x, p.y, p.z, math.min(5 + 5 * p.t * p.t, 60), Kit.THING) do
                local taken = false
                for _, o in parts do taken = taken or o.h == h end
                if not taken and low(ask("ENTITY::GET_ENTITY_MODEL", "h->u64", h)) == low(p.model) then
                    p.h, p.shown = h, true
                    try("ENTITY::FREEZE_ENTITY_POSITION", "h,b->", h, true)
                    try("ENTITY::SET_ENTITY_COLLISION", "h,b,b,b->", h, false, false, false)
                    try("ENTITY::SET_ENTITY_LOD_DIST", "h,i32->", h, 600)
                    Kit.show(p, false)
                    break
                end
            end
        end
        if p.over and (p.h ~= nil or not p.asked or p.t > 8) then
            if p.h ~= nil then take_away(p.h) end
            try("STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", p.model)
            table.remove(parts, i)
        end
    end
end
function Kit.drop(p: Part) p.over = true end
function Kit.drop_all()
    for _, p in parts do
        if p.h ~= nil then take_away(p.h) end
    end
    table.clear(parts)
end

-- ---------- effects of the game
local files: { [string]: boolean } = {}
function Kit.effect_file(file: string)
    if not files[file] then
        files[file] = true
        try("STREAMING::REQUEST_NAMED_PTFX_ASSET", "u32->", vise.joaat(file))
    end
end
local function ready(file: string): boolean
    Kit.effect_file(file)
    return ask("STREAMING::HAS_NAMED_PTFX_ASSET_LOADED", "u32->b", vise.joaat(file)) == true
end
function Kit.once(file: string, name: string, x: number, y: number, z: number, size: number): boolean -- true: it was there
    if not ready(file) then return false end
    try("GRAPHICS::USE_PARTICLE_FX_ASSET", "u32->", vise.joaat(file))
    try("GRAPHICS::_TRIGGER_PARTICLE_FX_NON_LOOPED_AT_COORD", "u32,v3,v3,f32,b,b,b,b,i32->i32", vise.joaat(name), x, y, z, 0, 0, 0, size, false, false, false, false, 0)
    return true
end
-- an effect that goes on until it is stopped: after so many seconds, or at the end
local running: { { id: number, left: number } } = {}
local function put_out(id: number) try("GRAPHICS::STOP_PARTICLE_FX_LOOPED", "i32->", id) end
function Kit.effect(file: string, name: string, x: number, y: number, z: number, turn: number, size: number, seconds: number)
    if not ready(file) then return end
    try("GRAPHICS::USE_PARTICLE_FX_ASSET", "u32->", vise.joaat(file))
    local id = ask("GRAPHICS::_START_PTFX_LOOPED_AT_COORD", "u32,v3,v3,f32,b,b,b,b,i32->i32", vise.joaat(name), x, y, z, 0, 0, turn, size, false, false, false, false, 0)
    if type(id) == "number" and id ~= 0 then table.insert(running, { id = id, left = seconds }) end
end
function Kit.effects(dt: number)
    for i = #running, 1, -1 do
        running[i].left -= dt
        if running[i].left <= 0 then
            put_out(running[i].id)
            table.remove(running, i)
        end
    end
end
function Kit.light(x: number, y: number, z: number, c: { number }, reach: number, power: number)
    try("GRAPHICS::DRAW_LIGHT_WITH_RANGE", "v3,i32,i32,i32,f32,f32->", x, y, z, c[1], c[2], c[3], reach, power)
end
function Kit.rumble(ms: number, strength: number) try("PAD::SET_CONTROL_SHAKE", "i32,i32,i32->", 0, ms, math.floor(strength)) end

-- ---------- sounds: files beside the script, heard from the camera
local ids: { number } = {}
function Kit.sound(name: string, x: number, y: number, z: number, volume: number, near: number?, far: number?): number?
    local ok, id = pcall(vise.audio.play_at, "battle/" .. name .. ".wav", x, y, z, { volume = volume, near = near or 12, far = far or 260 })
    if ok and id ~= nil then
        table.insert(ids, id)
        if #ids > 40 then table.remove(ids, 1) end
        return id
    end
    return nil
end
function Kit.hear()
    local ok, x, y, z = try("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local good, _, _, turn = try("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2)
    if ok and good and type(x) == "number" and type(turn) == "number" then pcall(vise.audio.listener, x, y, z, turn) end
end
function Kit.quiet()
    for _, id in ids do pcall(vise.audio.stop, id) end
    table.clear(ids)
end
function Kit.stop_all()
    for _, e in running do put_out(e.id) end
    table.clear(running)
    Kit.give_back()
    Kit.quiet()
    Kit.drop_all()
    for file in files do try("STREAMING::REMOVE_NAMED_PTFX_ASSET", "u32->", vise.joaat(file)) end
    table.clear(files)
    if set ~= nil then
        try("ITEMSETS::DESTROY_ITEMSET", "i32->", set)
        set = nil
    end
end
return Kit
