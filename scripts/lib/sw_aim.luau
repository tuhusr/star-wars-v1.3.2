--!strict
-- What Red and Blue share: an arm that follows the camera like a weapon held in one hand, and what lies in the line of sight.
local Kit = require("sw_kit")
local Aim = {}
local try, ask = Kit.try, Kit.ask
export type Body = {
    ped: () -> string?, place: (number, number, number) -> (number, number, number), heading: () -> number, follow: (number) -> (),
    sphere: (string, number, number, number, number, boolean) -> (), glow: (number, number, number, { number }, number, number) -> (),
    play: (string) -> (), relax: () -> (), skip: (string) -> boolean, tail: (string, number, number, number, number) -> (), hide: (string) -> (), auto: () -> boolean,
    sweep: () -> (number, number), swallow: (string, number, number, number, number) -> (), walks: () -> boolean,
}
-- up, left: where it points, from where he faces, in radians. One still clip for each direction, 4 degrees apart up and down and 8 to the sides; the plugin fades from one to the next.
export type Arm = { name: string, side: number, up: number, left: number, clip: string, wait: number }
function Aim.arm(name: string, side: number): Arm return { name = name, side = side, up = 0, left = 0, clip = "", wait = 0 } end
local function cell(v: number, step: number): number return math.round(math.deg(v) / step) * step end
-- how: the letter of the set of clips; b: drawn back for the throw, a coarser set
function Aim.point(a: Arm, body: Body, dt: number, how: string)
    a.wait -= dt
    local rough = how == "b" or string.match(how, "^[nmb]%d$") ~= nil
    local u, l = cell(a.up, if rough then 20 else 4), cell(a.left, if rough then 32 else 8)
    local want = string.format("battle_%s_%s_%d_%d", a.name, how, math.clamp(u, -40, 60), math.clamp(l, -64, 64))
    if want ~= a.clip and (a.wait <= 0 or rough) then
        a.clip, a.wait = want, 0.05
        body.play(want)
    end
end
-- where the camera is and looks; nil: the test holds the aim
function Aim.view(body: Body): (number?, number, number, number, number, number)
    if body.auto() then return nil, 0, 0, 0, 0, 0 end
    local ok, x, y, z = try("CAMERA::GET_FINAL_RENDERED_CAM_COORD", "->v3")
    local good, high, _, turn = try("CAMERA::GET_FINAL_RENDERED_CAM_ROT", "i32->v3", 2)
    if not ok or not good or type(x) ~= "number" or type(high) ~= "number" then return nil, 0, 0, 0, 0, 0 end
    return x, y, z, -math.sin(turn) * math.cos(high), math.cos(turn) * math.cos(high), math.sin(high)
end
-- the arm turns to a place 40 m off in the middle of the picture, so that arm and picture agree
function Aim.track(a: Arm, body: Body, dt: number)
    local u, l = a.up, a.left
    local cx, cy, cz, vx, vy, vz = Aim.view(body)
    if cx ~= nil then
        local sx, sy, sz = body.place(0.17 * a.side, 0.05, 0.44)
        local dx, dy, dz = cx + vx * 40 - sx, cy + vy * 40 - sy, cz + vz * 40 - sz
        u = math.atan2(dz, math.sqrt(dx * dx + dy * dy))
        l = (math.atan2(-dx, dy) - body.heading() + math.pi) % (2 * math.pi) - math.pi
    elseif body.auto() then
        u, l = body.sweep()
    end
    local k = 1 - math.exp(-dt * 16)
    a.up += (math.clamp(u, -0.70, 1.05) - a.up) * k
    a.left += (math.clamp(l, -1.12, 1.12) - a.left) * k
end
-- a place before the open palm. The shoulder goes along with the chest (measured on the clips, export_moves.py)
function Aim.palm(a: Arm, body: Body, far: number): (number, number, number)
    local u, l, s = a.up, a.left, a.side
    return body.place(0.19 * s + 0.031 * l - 0.044 * s * l * l + math.sin(l) * math.cos(u) * far, 0.02 - 0.116 * s * l - 0.072 * u + math.cos(l) * math.cos(u) * far, 0.45 + 0.04 * u + math.sin(u) * far)
end
local hit_, at_, way_, who_ = buffer.create(16), buffer.create(16), buffer.create(16), buffer.create(16)
function Aim.wall(ax: number, ay: number, az: number, bx: number, by: number, bz: number, but: string, what: number?): (number?, number, number, number, number, number) -- the first thing of the map between two places, and which way it looks
    local id = ask("SHAPETEST::START_EXPENSIVE_SYNCHRONOUS_SHAPE_TEST_LOS_PROBE", "v3,v3,i32,h,i32->i32", ax, ay, az, bx, by, bz, what or 1, but, 7)
    if type(id) ~= "number" or id == 0 then return nil, 0, 0, 0, 0, 1 end
    if ask("SHAPETEST::GET_SHAPE_TEST_RESULT", "i32,buf,buf,buf,buf,b->i32", id, hit_, at_, way_, who_, false) ~= 2 or buffer.readi32(hit_, 0) == 0 then return nil, 0, 0, 0, 0, 1 end
    return buffer.readf32(at_, 0), buffer.readf32(at_, 4), buffer.readf32(at_, 8), buffer.readf32(way_, 0), buffer.readf32(way_, 4), buffer.readf32(way_, 8)
end
-- the line of sight; in the test the line of the arm, from x, y, z
function Aim.line(a: Arm, body: Body, x: number, y: number, z: number): (number, number, number, number, number, number)
    local cx, cy, cz, vx, vy, vz = Aim.view(body)
    if cx ~= nil then return cx, cy, cz, vx, vy, vz end
    local h = body.heading() + a.left
    return x, y, z, -math.sin(h) * math.cos(a.up), math.cos(h) * math.cos(a.up), math.sin(a.up)
end
-- somebody or a car near a line and ahead of x, y, z: the nearest to the line within `most` radians
function Aim.near(body: Body, cx: number, cy: number, cz: number, vx: number, vy: number, vz: number, x: number, y: number, most: number): string?
    local best, who = most, nil :: string?
    for _, kind in { Kit.PED, Kit.CAR } do
        for _, reach in { 14, 45 } do -- a ball round a place on the line, near and far
            for _, e in Kit.near(cx + vx * reach, cy + vy * reach, cz + vz * reach, reach * 0.75, kind) do
                if body.skip(e) then continue end
                local px, py, pz = Kit.at(e)
                if px == nil then continue end
                local ox, oy, oz = px - cx, py - cy, pz - cz
                local along = ox * vx + oy * vy + oz * vz
                if along < 3 or (px - x) * vx + (py - y) * vy < 1 then continue end
                local off = math.sqrt(math.max(ox * ox + oy * oy + oz * oz - along * along, 0)) / along
                if off < best then best, who = off, e end
            end
        end
    end
    return who
end
-- from x, y, z to what one looks at: somebody near the line of sight (within `help` radians), else the wall behind it, else `far` metres on
function Aim.toward(a: Arm, body: Body, x: number, y: number, z: number, ped: string, far: number, help: number): (number, number, number, string?)
    local cx, cy, cz, vx, vy, vz = Aim.line(a, body, x, y, z)
    local who = Aim.near(body, cx, cy, cz, vx, vy, vz, x, y, help)
    local tx, ty, tz = nil :: number?, 0, 0
    if who ~= nil then tx, ty, tz = Kit.at(who) end
    if tx == nil then tx, ty, tz = Aim.wall(cx + vx, cy + vy, cz + vz, cx + vx * far, cy + vy * far, cz + vz * far, ped) end
    if tx == nil then tx, ty, tz = cx + vx * far, cy + vy * far, cz + vz * far end
    local dx, dy, dz = tx - x, ty - y, tz - z
    local l = math.sqrt(dx * dx + dy * dy + dz * dz)
    if l < 1 or dx * vx + dy * vy + dz * vz <= 0 then return vx, vy, vz, nil end
    return dx / l, dy / l, dz / l, who
end
-- ---------- the charge: seconds since the hand went out, three levels
Aim.LEVELS = { 0, 0.75, 1.5 }
Aim.OUT = 0.32 -- the arm is nearly out: the ball comes
function Aim.level(t: number): number return if t >= Aim.LEVELS[3] then 3 elseif t >= Aim.LEVELS[2] then 2 else 1 end
function Aim.grown(t: number, sizes: { number }): number -- without steps through the three
    local two = t >= Aim.LEVELS[2]
    local k = if two then (t - Aim.LEVELS[2]) / (Aim.LEVELS[3] - Aim.LEVELS[2]) else (t - Aim.OUT) / (Aim.LEVELS[2] - Aim.OUT)
    k = math.clamp(k, 0, 1)
    return Kit.mix(sizes[if two then 2 else 1], sizes[if two then 3 else 2], k * k * (3 - 2 * k)) * math.clamp((t - Aim.OUT) / 0.15, 0, 1)
end
return Aim
