-- kx155a_draw.lua: every bar, dot, arrow and fixed letter of the KX 155A display glass,
-- from the segment table (kx155a_table.lua).
-- No X-Plane calls and no radio logic: build(table) once, then draw(lit, light, emit).
--
-- Copyright (c) 2026 Laminar Research.
--
-- Table coordinates are mm from the bezel's top-left corner, x right, y DOWN. Inside this file
-- everything is mm with y UP (Y = -y); emit() gets canvas pixels, y up.

local D = {}

-- the screen glass, mm from the bezel's top-left, and its canvas
D.GLASS = { x0 = 7.2, x1 = 148.6, y0 = 5.6, y1 = 23.9 }
D.W, D.H = 2048, 268

-----------------------------------------------------------------------------
-- ALL the look settings are here. Colours are 0..1 screen values.
-----------------------------------------------------------------------------
D.LOOK = {
    ON = { 0.9853, 0.4921, 0.0737 },  -- a lit bar: the orange of the gas discharge display
    GLOW = 0.18,                   -- light an unlit bar takes from a lit one touching it (0..1 of TINT)
    GLOW_REACH = 1.0,              -- mm: at this distance it has dropped to 37 %
    GLOW_MAX = 0.22,               -- soft ceiling however many lit bars are near
    GLOW_FAR = 5.0,                -- in reaches: ignored beyond this
    -- light an unlit bar gives off at glow g, linear light: a g + b g^2 + c g^3 for red, green, blue.
    -- Fixed: it does not depend on the light in the cockpit. The unlit print is in the 3D model
    GLOW_LIGHT = { { 0.3114, 0.8622, 0.3745 }, { 0.06008, 0.1476, 0.05755 }, { 0.004644, 0, 0 } },
    HALO_W = 0.20,                 -- mm: light spilling into the glass round a lit bar, along its outline. Narrower than
                                   -- the 0.24 mm slits of the digits, which must stay visible. The
                                   -- slits in the letter cells go down to 0.06 mm
    HALO_A = 0.75,                 -- its strength at the bar's edge, 0 = off
    HALO_TINT = { 1.0, 0.33, 0.02 },-- redder than the bar: the glow in the glass is
    HALO_RINGS = { 0.35, 1 },      -- the rings, as parts of HALO_W; the strength falls with the square
    AA_W = 0.07,                   -- mm: soft edge, centred on the true outline (about 1 px)
    KNOT_MM = 0.45,                -- the glow is worked out every KNOT_MM along a bar
}

local DOT_SIDES = 16

-----------------------------------------------------------------------------
-- shapes: flat { x1, y1, x2, y2, ... } convex, counter-clockwise, mm, y up
-----------------------------------------------------------------------------
local function ccw(p)
    local n, area = #p / 2, 0
    for i = 1, n do
        local j = i % n + 1
        area = area + p[2 * i - 1] * p[2 * j] - p[2 * j - 1] * p[2 * i]
    end
    if area >= 0 then return p end
    local r = {}
    for i = n, 1, -1 do r[#r + 1] = p[2 * i - 1]; r[#r + 1] = p[2 * i] end
    return r
end

local function arc(out, cx, cy, r, a0, a1, n)
    for k = 0, n do
        local a = a0 + (a1 - a0) * k / n
        out[#out + 1] = cx + r * math.cos(a); out[#out + 1] = cy + r * math.sin(a)
    end
end

local function capsule(ax, ay, bx, by, r, n)
    local th = (ax == bx and ay == by) and 0 or math.atan2(by - ay, bx - ax)
    local out = {}
    arc(out, bx, by, r, th - math.pi / 2, th + math.pi / 2, n)
    arc(out, ax, ay, r, th + math.pi / 2, th + 1.5 * math.pi, n)
    return out
end

local function part_outline(q)
    if q.type == "poly" then
        local out = {}
        for _, v in ipairs(q.p) do out[#out + 1] = v[1]; out[#out + 1] = -v[2] end
        return ccw(out)
    elseif q.type == "dot" then
        local out, r = {}, q.d / 2
        for k = 0, DOT_SIDES - 1 do
            local a = (k + 0.5) * 2 * math.pi / DOT_SIDES
            out[#out + 1] = q.c[1] + r * math.cos(a); out[#out + 1] = -q.c[2] + r * math.sin(a)
        end
        return out
    elseif q.type == "bar" then
        local ax, ay, bx, by = q.p[1][1], -q.p[1][2], q.p[2][1], -q.p[2][2]
        local h = q.w / 2
        local dx, dy = bx - ax, by - ay
        local l = math.sqrt(dx * dx + dy * dy)
        assert(l > 1e-6, "bar of zero length")
        dx, dy = dx / l, dy / l
        local nx, ny = -dy * h, dx * h
        if q["end"] == "round" then
            return capsule(ax, ay, bx, by, h, 6)
        elseif q["end"] == "point" then       -- 45 deg tips, the tips on the end points
            local e = math.min(h, l / 2)
            local cx, cy, fx, fy = ax + dx * e, ay + dy * e, bx - dx * e, by - dy * e
            if l - 2 * e < 1e-6 then
                return ccw({ ax, ay, cx - nx, cy - ny, bx, by, cx + nx, cy + ny })
            end
            return ccw({ ax, ay, cx - nx, cy - ny, fx - nx, fy - ny, bx, by, fx + nx, fy + ny, cx + nx, cy + ny })
        end
        return ccw({ ax - nx, ay - ny, bx - nx, by - ny, bx + nx, by + ny, ax + nx, ay + ny })
    end
    error("unknown part type " .. tostring(q.type))
end

-- outline moved out by dist (in by -dist)
local function offset_poly(p, dist)
    local n, nx, ny, out = #p / 2, {}, {}, {}
    for i = 1, n do
        local j = i % n + 1
        local dx, dy = p[2 * j - 1] - p[2 * i - 1], p[2 * j] - p[2 * i]
        local l = math.max(math.sqrt(dx * dx + dy * dy), 1e-12)
        nx[i], ny[i] = dy / l, -dx / l
    end
    for i = 1, n do
        local q = (i - 2) % n + 1
        local k = dist / math.max(1 + nx[q] * nx[i] + ny[q] * ny[i], 0.3)   -- 0.3: no long spikes
        out[2 * i - 1] = p[2 * i - 1] + k * (nx[q] + nx[i])
        out[2 * i] = p[2 * i] + k * (ny[q] + ny[i])
    end
    return out
end

-- distance from a point to a convex counter-clockwise polygon, 0 inside
local function point_poly(px, py, p)
    local n, best, inside = #p / 2, 1e18, true
    for i = 1, n do
        local j = i % n + 1
        local ax, ay = p[2 * i - 1], p[2 * i]
        local dx, dy = p[2 * j - 1] - ax, p[2 * j] - ay
        if dx * (py - ay) - dy * (px - ax) < 0 then inside = false end
        local t = ((px - ax) * dx + (py - ay) * dy) / (dx * dx + dy * dy + 1e-18)
        if t < 0 then t = 0 elseif t > 1 then t = 1 end
        local qx, qy = ax + t * dx - px, ay + t * dy - py
        local d = qx * qx + qy * qy
        if d < best then best = d end
    end
    return inside and 0 or math.sqrt(best)
end

-- the longest edge's direction, the extent along it, and the half width across it
-- (dirx, diry: the direction when it is already known, a bar's middle line)
local function axis(p, dirx, diry)
    local n, best, ux, uy = #p / 2, -1, 1, 0
    if dirx then best, ux, uy = dirx * dirx + diry * diry, dirx, diry end
    for i = 1, dirx and 0 or n do
        local j = i % n + 1
        local dx, dy = p[2 * j - 1] - p[2 * i - 1], p[2 * j] - p[2 * i]
        if dx * dx + dy * dy > best + 1e-9 then best, ux, uy = dx * dx + dy * dy, dx, dy end
    end
    local l = math.sqrt(best)
    ux, uy = ux / l, uy / l
    local t0, t1, s0, s1 = 1e18, -1e18, 1e18, -1e18
    for i = 1, n do
        local x, y = p[2 * i - 1], p[2 * i]
        local t, s = x * ux + y * uy, y * ux - x * uy
        t0, t1, s0, s1 = math.min(t0, t), math.max(t1, t), math.min(s0, s), math.max(s1, s)
    end
    return { ux = ux, uy = uy, t0 = t0, t1 = t1, s = (s0 + s1) / 2, h = (s1 - s0) / 2 }
end

-- the outline with a vertex added wherever it crosses one of the knot lines
local function insert_knots(p, a, ts)
    local n, out, tv = #p / 2, {}, {}
    for i = 1, n do
        local j = i % n + 1
        local px, py, qx, qy = p[2 * i - 1], p[2 * i], p[2 * j - 1], p[2 * j]
        local tp, tq = px * a.ux + py * a.uy, qx * a.ux + qy * a.uy
        out[#out + 1] = px; out[#out + 1] = py; tv[#tv + 1] = tp
        local span = tq - tp
        if math.abs(span) > 1e-9 then
            local k0, k1, step = 1, #ts, 1
            if span < 0 then k0, k1, step = #ts, 1, -1 end
            for k = k0, k1, step do
                local f = (ts[k] - tp) / span
                if f > 1e-6 and f < 1 - 1e-6 then
                    out[#out + 1] = px + f * (qx - px); out[#out + 1] = py + f * (qy - py)
                    tv[#tv + 1] = ts[k]
                end
            end
        end
    end
    return out, tv
end

local function clip(p, a, c, sg)      -- the part with (t - c) * sg >= 0
    local out, n = {}, #p / 2
    for i = 1, n do
        local j = i % n + 1
        local px, py, qx, qy = p[2 * i - 1], p[2 * i], p[2 * j - 1], p[2 * j]
        local dp = (px * a.ux + py * a.uy - c) * sg
        local dq = (qx * a.ux + qy * a.uy - c) * sg
        if dp >= 0 then out[#out + 1] = px; out[#out + 1] = py end
        if (dp >= 0) ~= (dq >= 0) then
            local t = dp / (dp - dq)
            out[#out + 1] = px + t * (qx - px); out[#out + 1] = py + t * (qy - py)
        end
    end
    return out
end

-----------------------------------------------------------------------------
-- build: once, at load
-----------------------------------------------------------------------------
local function build_part(q, L)
    local P = { pts = part_outline(q) }
    local a
    if q.type == "bar" then a = axis(P.pts, q.p[2][1] - q.p[1][1], q.p[1][2] - q.p[2][2]) else a = axis(P.pts) end
    P.axis = a
    local h = math.min(L.AA_W / 2, a.h * 0.8)     -- a very thin bar keeps a core
    P.soft = h
    local n = math.max(1, math.ceil((a.t1 - a.t0) / L.KNOT_MM))
    if q.type == "dot" then n = 1 end
    P.ts, P.kx, P.ky = {}, {}, {}
    for k = 0, n do
        local t = a.t0 + (a.t1 - a.t0) * k / n
        P.ts[k + 1] = t
        P.kx[k + 1], P.ky[k + 1] = t * a.ux - a.s * a.uy, t * a.uy + a.s * a.ux
    end
    P.inner, P.outer = offset_poly(P.pts, -h), offset_poly(P.pts, h)
    -- soft ring with a vertex at every knot, and the core cut at the knots
    local ki, kt = insert_knots(P.pts, a, P.ts)
    P.kt, P.kinner, P.kouter = kt, offset_poly(ki, -h), offset_poly(ki, h)
    P.pieces = {}
    for k = 1, n do
        local c = P.inner
        if k > 1 then c = clip(c, a, P.ts[k], 1) end
        if k < n then c = clip(c, a, P.ts[k + 1], -1) end
        if #c >= 6 then P.pieces[#P.pieces + 1] = c end
    end
    return P
end

-- A bar made of several pieces (letters, arrows) is one body: pieces that share an edge are joined there, and only
-- the outline of the whole gets the soft edge and the halo. Pieces may meet in a T; those that only overlap stay apart.
-- Gives e.vx, e.vy (all corners), e.pieces (their numbers) and e.loops (outlines, bar on the left)
local function weld(e)
    local id_of, X, Y = {}, {}, {}
    local pieces = {}
    for k, P in ipairs(e.parts) do
        pieces[k] = {}
        for i = 1, #P.pts, 2 do
            local x, y = P.pts[i], P.pts[i + 1]
            local key = ("%.4f %.4f"):format(x, y)
            if not id_of[key] then X[#X + 1], Y[#Y + 1] = x, y; id_of[key] = #X end
            pieces[k][#pieces[k] + 1] = id_of[key]
        end
    end
    for k, list in ipairs(pieces) do                -- a corner of one piece on the edge of another: split that edge
        local out = {}
        for i, a in ipairs(list) do
            local b, on = list[i % #list + 1], {}
            local dx, dy = X[b] - X[a], Y[b] - Y[a]
            local l2 = dx * dx + dy * dy
            for c = 1, #X do
                if c ~= a and c ~= b then
                    local t = ((X[c] - X[a]) * dx + (Y[c] - Y[a]) * dy) / l2
                    local off = math.abs((X[c] - X[a]) * dy - (Y[c] - Y[a]) * dx) / math.sqrt(l2)
                    if t > 1e-4 and t < 1 - 1e-4 and off < 1e-3 then on[#on + 1] = { t, c } end
                end
            end
            table.sort(on, function(p, q) return p[1] < q[1] end)
            out[#out + 1] = a
            for _, o in ipairs(on) do out[#out + 1] = o[2] end
        end
        pieces[k] = out
    end
    local edge, next_of, order, loops = {}, {}, {}, {}
    for _, list in ipairs(pieces) do
        for i, a in ipairs(list) do edge[a .. " " .. list[i % #list + 1]] = true end
    end
    for _, list in ipairs(pieces) do
        for i, a in ipairs(list) do
            local b = list[i % #list + 1]
            if not edge[b .. " " .. a] then
                assert(not next_of[a], e.id .. ": two outlines meet in one corner")
                next_of[a] = b; order[#order + 1] = a
            end
        end
    end
    for _, a in ipairs(order) do
        if next_of[a] then
            local loop = {}
            while next_of[a] do loop[#loop + 1] = a; next_of[a], a = nil, next_of[a] end
            loops[#loops + 1] = loop
        end
    end
    e.vx, e.vy, e.pieces, e.loops = X, Y, pieces, loops
end

-- directions out of every corner of a closed outline: { corner, x, y }. A corner that sticks out gets several, so that
-- the halo goes round it; one that points in gets one, shorter where the edges beside it are too short for a halo reach wide: it would fold over
-- itself. dist * (x, y) is dist away from the outline
local FAN = math.rad(40)
local function rays(loop, X, Y, reach)
    local n, out, nx, ny, len = #loop, {}, {}, {}, {}
    for i, a in ipairs(loop) do
        local b = loop[i % n + 1]
        local dx, dy = X[b] - X[a], Y[b] - Y[a]
        local l = math.sqrt(dx * dx + dy * dy)
        nx[i], ny[i], len[i] = dy / l, -dx / l, l
    end
    for i, a in ipairs(loop) do
        local q = (i - 2) % n + 1
        local cr, dt = nx[q] * ny[i] - ny[q] * nx[i], nx[q] * nx[i] + ny[q] * ny[i]
        local turn = math.atan2(cr, dt)
        if turn > 0.1 then
            local m, a0 = math.ceil(turn / FAN), math.atan2(ny[q], nx[q])
            for k = 0, m do out[#out + 1] = { a, math.cos(a0 + turn * k / m), math.sin(a0 + turn * k / m) } end
        else
            local k = 1 / math.max(1 + dt, 0.3)
            if turn < -0.01 then k = k * math.min(1, math.min(len[q], len[i]) / (2 * math.tan(-turn / 2) * reach)) end
            out[#out + 1] = { a, k * (nx[q] + nx[i]), k * (ny[q] + ny[i]) }
        end
    end
    return out
end

-- soft edge and halo of a whole bar
local function finish(e, L)
    weld(e)
    local X, Y, h = e.vx, e.vy, L.AA_W / 2
    if #e.parts == 1 then h = e.parts[1].soft end
    e.ix, e.iy, e.ox, e.oy, e.halo = {}, {}, {}, {}, {}
    for c = 1, #X do e.ix[c], e.iy[c] = X[c], Y[c] end                  -- corners inside the bar stay
    for _, loop in ipairs(e.loops) do
        local p = {}
        for _, c in ipairs(loop) do p[#p + 1] = X[c]; p[#p + 1] = Y[c] end
        local a, b = offset_poly(p, -h), offset_poly(p, h)
        for i, c in ipairs(loop) do e.ix[c], e.iy[c], e.ox[c], e.oy[c] = a[2 * i - 1], a[2 * i], b[2 * i - 1], b[2 * i] end
        local ring, list = {}, rays(loop, X, Y, L.HALO_W)
        for _, d in ipairs(list) do ring[#ring + 1] = e.ix[d[1]]; ring[#ring + 1] = e.iy[d[1]] end
        local rings = { { ring, L.HALO_A } }                            -- the first one lies under the bar's soft edge
        for _, f in ipairs(L.HALO_RINGS) do
            ring = {}
            for _, d in ipairs(list) do ring[#ring + 1] = X[d[1]] + L.HALO_W * f * d[2]; ring[#ring + 1] = Y[d[1]] + L.HALO_W * f * d[3] end
            rings[#rings + 1] = { ring, L.HALO_A * (1 - f) ^ 2 }
        end
        e.halo[#e.halo + 1] = rings
    end
    if #e.parts > 1 then            -- the glow is worked out at the corners instead of along a middle line
        for k, P in ipairs(e.parts) do
            P.ts, P.kx, P.ky = {}, {}, {}
            for i, c in ipairs(e.pieces[k]) do P.ts[i], P.kx[i], P.ky[i] = i, X[c], Y[c] end
        end
    end
end

local function bbox(parts)
    local x0, y0, x1, y1 = 1e18, 1e18, -1e18, -1e18
    for _, P in ipairs(parts) do
        for i = 1, #P.pts, 2 do
            x0, x1 = math.min(x0, P.pts[i]), math.max(x1, P.pts[i])
            y0, y1 = math.min(y0, P.pts[i + 1]), math.max(y1, P.pts[i + 1])
        end
    end
    return { x0, y0, x1, y1 }
end

-- Build a display from a segment table. Returns an object with segs (in table order),
-- by_id, by_group[group][pos][seg] (pos 0: not part of a digit) and the drawing methods below.
function D.build(tbl, look)
    local L = {}
    for k, v in pairs(D.LOOK) do L[k] = v end
    for k, v in pairs(look or {}) do L[k] = v end
    local S = { look = L, segs = {}, by_id = {}, by_group = {} }
    for i, s in ipairs(tbl.segments) do
        assert(not S.by_id[s.id], "segment id used twice: " .. tostring(s.id))
        local e = { id = s.id, group = s.group, pos = s.pos or 0, seg = s.seg or s.id,
            never_lit = s.never_lit and true or false, confirm = s.confirm and true or false,
            index = i, parts = {} }
        for k, q in ipairs(s.parts) do e.parts[k] = build_part(q, L) end
        e.box = bbox(e.parts)
        finish(e, L)
        S.segs[i], S.by_id[s.id] = e, e
        local g = S.by_group[e.group] or {}
        S.by_group[e.group] = g
        g[e.pos] = g[e.pos] or {}
        g[e.pos][e.seg] = e
    end
    -- who can light whom, and how much at every knot: near[i] = { { j, w[part][knot] }, ... }
    S.near = {}
    local far = L.GLOW_REACH * L.GLOW_FAR
    for i, e in ipairs(S.segs) do
        local list, b = {}, e.box
        for j, f in ipairs(S.segs) do
            local c = f.box
            if i ~= j and math.max(c[1] - b[3], b[1] - c[3], c[2] - b[4], b[2] - c[4]) < far then
                local w, any = {}, false
                for p, P in ipairs(e.parts) do
                    w[p] = {}
                    for k = 1, #P.ts do
                        local d = 1e18
                        for _, Q in ipairs(f.parts) do d = math.min(d, point_poly(P.kx[k], P.ky[k], Q.pts)) end
                        w[p][k] = d < far and L.GLOW * math.exp(-d / L.GLOW_REACH) or 0
                        if w[p][k] > 0 then any = true end
                    end
                end
                if any then list[#list + 1] = { j, w } end
            end
        end
        S.near[i] = list
    end
    return setmetatable(S, { __index = D })
end

-----------------------------------------------------------------------------
-- colours
-----------------------------------------------------------------------------
-- lit: { [id] = true }. light: { power = 0..1 display brightness }
local function unit(v) return math.max(0, math.min(1, v)) end
local function srgb(c) return c <= 0.0031308 and c * 12.92 or 1.055 * c ^ (1 / 2.4) - 0.055 end

-- a function g -> r, g, b for an unlit bar with glow g (at full power), and the lit colour
local function shades(L, pw)
    local function out(g, k) return srgb(math.max(0, g * (k[1] + g * (k[2] + g * k[3])))) end
    local function unlit(g)
        g = g * pw
        return out(g, L.GLOW_LIGHT[1]), out(g, L.GLOW_LIGHT[2]), out(g, L.GLOW_LIGHT[3])
    end
    return unlit, { L.ON[1] * pw, L.ON[2] * pw, L.ON[3] * pw }
end

-- glow at every knot of one unlit bar, at full power: g[part][knot]
local function glow_of(self, i, lit)
    local L, out, src = self.look, {}, {}
    for _, nb in ipairs(self.near[i]) do if lit[self.segs[nb[1]].id] then src[#src + 1] = nb[2] end end
    for p, P in ipairs(self.segs[i].parts) do
        out[p] = {}
        for k = 1, #P.ts do
            local g = 0
            for _, w in ipairs(src) do g = g + w[p][k] end
            out[p][k] = L.GLOW_MAX * (1 - math.exp(-g / L.GLOW_MAX))
        end
    end
    return out
end

-- for tests and tuning: per segment { lit = true, c = colour } or { lit = false, k[part][knot] = colour }
function D:colours(lit, light)
    local pw = unit(light.power or 1)
    local unlit, on = shades(self.look, pw)
    local out = {}
    for i, e in ipairs(self.segs) do
        if lit[e.id] and pw > 0 then out[i] = { lit = true, c = on }
        else
            local cols = glow_of(self, i, lit)
            for _, ks in ipairs(cols) do
                for k, g in ipairs(ks) do local r, gr, b = unlit(g); ks[k] = { r, gr, b, g = g * pw } end
            end
            out[i] = { lit = false, k = cols }
        end
    end
    return out
end

-----------------------------------------------------------------------------
-- drawing: emit(kind, v), kind is always "strip" (XPLMQuadstripc),
-- v = flat { x, y, r, g, b, a, ... } in canvas pixels, y up. v is reused: do not keep or change it.
-- Positions are worked out only when the lit set changes; a brightness change only refills colours.
--
-- While a layout is being made a vertex is { x, y, what, alpha }: what = LIT, HALO or a step of the
-- glow scale (1 = none .. STEPS = GLOW_MAX), so a colour change is one short table of shades.
-----------------------------------------------------------------------------
local G = D.GLASS
-- the model puts the glass's edges MARGIN px inside the texture, on all four sides (UVs of KX155A_screen_1.obj and
-- KX155A_bars_1.obj); without it the lit bars sit up to 0.1 mm beside the unlit ones
D.MARGIN = 1.5
local SX, SY = (D.W - 2 * D.MARGIN) / (G.x1 - G.x0), (D.H - 2 * D.MARGIN) / (G.y1 - G.y0)
function D.to_canvas(x, y) return (x - G.x0) * SX + D.MARGIN, (y + G.y1) * SY + D.MARGIN end   -- y is up, mm

local LIT, HALO, STEPS = 0, -1, 512

local function add_v(v, x, y, what, a)
    local n = #v
    v[n + 1], v[n + 2] = D.to_canvas(x, y)
    v[n + 3], v[n + 4] = what, a
end

local function lerp(ts, gs, t)
    local n = #ts
    if t <= ts[1] then return gs[1] elseif t >= ts[n] then return gs[n] end
    for k = 2, n do
        if t <= ts[k] then
            return gs[k - 1] + (t - ts[k - 1]) / (ts[k] - ts[k - 1]) * (gs[k] - gs[k - 1])
        end
    end
end

local function strip(p, q, what, a0, a1)      -- closed ring between two outlines
    local v, n = {}, #p / 2
    for k = 0, n do
        local i = k % n + 1
        local c = type(what) == "number" and what or what(i)
        add_v(v, p[2 * i - 1], p[2 * i], c, a0)
        add_v(v, q[2 * i - 1], q[2 * i], c, a1)
    end
    return { "strip", v }
end

local function flat(out, P, what)
    local v = {}
    for i = 1, #P.inner, 2 do add_v(v, P.inner[i], P.inner[i + 1], what, 1) end
    out[#out + 1] = { "fan", v }
    out[#out + 1] = strip(P.inner, P.outer, what, 1, 0)
end

local function part_gradient(out, P, gs, L)
    local lo, hi = 1e18, -1e18
    for _, g in ipairs(gs) do lo, hi = math.min(lo, g), math.max(hi, g) end
    if hi <= 0 then return end         -- nothing to add
    local function step(g) return 1 + math.floor(g / L.GLOW_MAX * (STEPS - 1) + 0.5) end
    if hi - lo < 0.003 then return flat(out, P, step((lo + hi) / 2)) end
    local a = P.axis
    for _, piece in ipairs(P.pieces) do
        local v = {}
        for i = 1, #piece, 2 do
            add_v(v, piece[i], piece[i + 1], step(lerp(P.ts, gs, piece[i] * a.ux + piece[i + 1] * a.uy)), 1)
        end
        out[#out + 1] = { "fan", v }
    end
    out[#out + 1] = strip(P.kinner, P.kouter, function(i) return step(lerp(P.ts, gs, P.kt[i])) end, 1, 0)
end

-- a bar of several pieces: what(corner)
local function body(out, e, what)
    for _, list in ipairs(e.pieces) do
        local v = {}
        for _, c in ipairs(list) do add_v(v, e.ix[c], e.iy[c], what(c), 1) end
        out[#out + 1] = { "fan", v }
    end
    for _, loop in ipairs(e.loops) do
        local v = {}
        for i = 0, #loop do
            local c = loop[i % #loop + 1]
            add_v(v, e.ix[c], e.iy[c], what(c), 1); add_v(v, e.ox[c], e.oy[c], what(c), 0)
        end
        out[#out + 1] = { "strip", v }
    end
end

local function body_gradient(out, e, g, L)
    local at, any = {}, false
    for k, list in ipairs(e.pieces) do
        for i, c in ipairs(list) do at[c] = 1 + math.floor(g[k][i] / L.GLOW_MAX * (STEPS - 1) + 0.5); any = any or g[k][i] > 0 end
    end
    if any then body(out, e, function(c) return at[c] end) end
end

-- Everything goes out as a few long quad strips instead of over a thousand small calls: a fan becomes
-- a zigzag strip, and strips are joined by repeating the end vertices (quads without area).
local BATCH = 1500             -- vertices per call, at most (plus one shape)
local function batched(items)
    local out, cur, what, al = {}, {}, {}, {}
    local function push(v, i)
        local n, m = #cur, 4 * i - 3
        cur[n + 1], cur[n + 2], cur[n + 3], cur[n + 4], cur[n + 5], cur[n + 6] = v[m], v[m + 1], 0, 0, 0, v[m + 3]
        what[#what + 1] = v[m + 2]; al[#al + 1] = v[m + 3]
    end
    local function close() out[#out + 1] = { v = cur, what = what, alpha = al }; cur, what, al = {}, {}, {} end
    local pv, pi                                      -- the vertex pushed last
    for _, it in ipairs(items) do
        local v, order = it[2], {}
        local n = #v / 4
        if it[1] == "strip" then for i = 1, n do order[i] = i end
        else
            local lo, hi = 2, n
            order[1] = 1
            while lo <= hi do
                order[#order + 1] = lo; lo = lo + 1
                if lo <= hi then order[#order + 1] = hi; hi = hi - 1 end
            end
            if #order % 2 == 1 then order[#order + 1] = order[#order] end
        end
        if #what >= BATCH then close() end
        if #what > 0 then push(pv, pi); push(pv, pi); push(v, order[1]); push(v, order[1]) end
        for _, i in ipairs(order) do push(v, i) end
        pv, pi = v, order[#order]
    end
    if #what > 0 then close() end
    return out
end

-- The bars are kept in chunks of CHUNK. A bar that goes on or off makes only its own chunk and the
-- chunks of the bars it lights be laid out again. Each chunk has three layers, drawn in this order
-- over the whole glass: unlit bars, halos, lit bars.
local CHUNK = 20
local function chunk_of(i) return math.floor((i - 1) / CHUNK) + 1 end

local function chunk_layout(self, n, was)
    local L, lit, A, H, B = self.look, {}, {}, {}, {}
    for i, e in ipairs(self.segs) do lit[e.id] = was[i] end
    for i = (n - 1) * CHUNK + 1, math.min(n * CHUNK, #self.segs) do
        local e = self.segs[i]
        if was[i] then
            for _, rings in ipairs(L.HALO_A > 0 and e.halo or {}) do
                for k = 1, #rings - 1 do H[#H + 1] = strip(rings[k][1], rings[k + 1][1], HALO, rings[k][2], rings[k + 1][2]) end
            end
            if #e.parts == 1 then flat(B, e.parts[1], LIT) else body(B, e, function() return LIT end) end
        else
            local g = glow_of(self, i, lit)
            if #e.parts == 1 then part_gradient(A, e.parts[1], g[1], L) else body_gradient(A, e, g, L) end
        end
    end
    return { batched(A), batched(H), batched(B) }
end

local function palette(self, pw)
    local L, R, Gr, B = self.look, self.R, self.G, self.B
    local unlit, on = shades(L, pw)
    for k = 1, STEPS do R[k], Gr[k], B[k] = unlit((k - 1) / (STEPS - 1) * L.GLOW_MAX) end
    R[LIT], Gr[LIT], B[LIT] = on[1], on[2], on[3]
    R[HALO], Gr[HALO], B[HALO] = L.HALO_TINT[1], L.HALO_TINT[2], L.HALO_TINT[3]
end

local function recolour(self, chunk, pw)
    local R, Gr, B = self.R, self.G, self.B
    for _, layer in ipairs(chunk) do
        for _, b in ipairs(layer) do
            local v, what, alpha, m = b.v, b.what, b.alpha, 0
            for i = 1, #what do
                local c = what[i]
                v[m + 3], v[m + 4], v[m + 5] = R[c], Gr[c], B[c]
                if c == HALO then v[m + 6] = alpha[i] * pw end
                m = m + 6
            end
        end
    end
end

local NONE = {}
-- call after changing ON, GLOW_LIGHT, GLOW_MAX or HALO_TINT in self.look; the other settings are used
-- by build: build again
function D:invalidate() self.chunks = nil end
function D:draw(lit, light, emit)
    local pw = unit(light.power or 1)
    if pw == 0 then lit = NONE end
    if not self.chunks then
        self.chunks, self.was, self.pw = {}, {}, nil
        self.R, self.G, self.B = {}, {}, {}
        self.reach = {}                               -- reach[i] = the chunks that bar i's light falls on
        for i in ipairs(self.segs) do self.reach[i] = { [chunk_of(i)] = true } end
        for i in ipairs(self.segs) do
            for _, nb in ipairs(self.near[i]) do self.reach[nb[1]][chunk_of(i)] = true end
        end
    end
    local was, dirty, any = self.was, {}, false
    for i, e in ipairs(self.segs) do
        local on = lit[e.id] and true or false
        if was[i] ~= on then
            was[i], any = on, true
            for n in pairs(self.reach[i]) do dirty[n] = true end
        end
    end
    -- a change under half a percent is not worth a refill; full off and full on are always exact
    local function differs(v, last) return last == nil or (v ~= last and (v == 0 or v == 1 or math.abs(v - last) >= 0.005)) end
    local shade = differs(pw, self.pw)
    if shade then
        self.pw = pw
        palette(self, pw)
        self.refills = (self.refills or 0) + 1
    end
    for n = 1, chunk_of(#self.segs) do
        if dirty[n] then
            self.chunks[n] = chunk_layout(self, n, was)
            self.layouts = (self.layouts or 0) + 1        -- chunks laid out so far
        end
        if any and dirty[n] or shade then recolour(self, self.chunks[n], self.pw) end
    end
    for layer = 1, 3 do
        for _, c in ipairs(self.chunks) do
            for _, b in ipairs(c[layer]) do emit("strip", b.v) end
        end
    end
end

-----------------------------------------------------------------------------
-- characters: which bars make a character (7-segment digits)
-----------------------------------------------------------------------------
D.SEVEN = {
    ["0"] = "abcdef", ["1"] = "bc", ["2"] = "abdeg", ["3"] = "abcdg", ["4"] = "bcfg",
    ["5"] = "acdfg", ["6"] = "cdefg", ["7"] = "abc", ["8"] = "abcdefg", ["9"] = "abcfg",
    [" "] = "", ["-"] = "g", ["L"] = "def", ["O"] = "abcdef", ["C"] = "adef",
}   -- 6 without its top bar, 9 without its bottom bar: that is how the real unit draws them

-- light a 7-segment group from text such as "120.12"; a "." lights dp of the digit before it.
-- Nothing is changed when the text does not fit. never_lit segments and segments the table does not have are refused.
function D:put(lit, group, text)
    local g, pos, new = assert(self.by_group[group], "no such group: " .. tostring(group)), 0, {}
    for ch in text:gmatch(".") do
        local names
        if ch == "." then names = { "dp" } else
            pos, names = pos + 1, {}
            for c in assert(D.SEVEN[ch], "no 7-segment shape for " .. ch):gmatch(".") do names[#names + 1] = c end
        end
        for _, s in ipairs(names) do
            local e = g[pos] and g[pos][s]
            if s == "dp" and not e then        -- the group's only dot: it must sit right after this digit
                local dot, here, nxt = self.by_id[group .. ".dp"], g[pos] and g[pos].c, g[pos + 1]
                nxt = nxt and (nxt.e or nxt.c)
                if dot and here and dot.box[1] > here.box[1] and (not nxt or dot.box[3] < nxt.box[3]) then e = dot end
            end
            assert(e, ("%s has no segment %s at position %d"):format(group, s, pos))
            assert(not e.never_lit, e.id .. " is never lit on a KX 155A")
            new[e.id] = true
        end
    end
    for id in pairs(new) do lit[id] = true end
    return lit
end

-- The four star-burst cells of the second row. A cell owns eight bars (alnum.N.*); its uprights and
-- middle bar are needle bars of the CDI row.
local function cell_ids(n)
    local c = -12 + (n - 1) * 3                -- needle position of the cell's middle upright
    local function up(k, h) return ("cdi.n-%02d.%s"):format(-k, h) end
    local ids = { f = up(c - 1, "u"), e = up(c - 1, "l"), i = up(c, "u"), l = up(c, "l"),
        b = up(c + 1, "u"), c = up(c + 1, "l"),
        g1 = ("cdi.h-%02d"):format(-(c - 1)), g2 = ("cdi.h-%02d"):format(-c) }
    for _, s in ipairs({ "a1", "a2", "d1", "d2", "h", "j", "k", "m" }) do ids[s] = ("alnum.%d.%s"):format(n, s) end
    return ids
end
D.cell_ids = cell_ids

-- the letters as the real unit forms them; V and W are the usual 16-segment shapes, the real ones are not known
D.STAR = {
    F = "a1 a2 f e g1", L = "f e d1 d2", A = "a1 a2 f e b c g1 g2", G = "a1 a2 f e d1 d2 c g2", [" "] = "",
    S = "a1 a2 f g1 g2 c d1 d2", W = "f e b c k m", R = "a1 a2 f e b g1 g2 k", V = "f e j m",
    B = "a1 a2 b c d1 d2 i l g2", I = "a1 a2 d1 d2 i l", M = "f e b c h j", D = "a1 a2 b c d1 d2 i l",
    E = "a1 a2 f e d1 d2 g1",
}
function D:put_cells(lit, text)
    assert(#text <= 4, "the second row has four cells")
    local new = {}
    for n = 1, #text do
        local ids, ch = cell_ids(n), text:sub(n, n)
        for s in assert(D.STAR[ch], "no star-burst shape for " .. ch):gmatch("%S+") do
            assert(self.by_id[ids[s]], "no segment " .. ids[s])
            new[ids[s]] = true
        end
    end
    for id in pairs(new) do lit[id] = true end
    return lit
end

return D
