-- kx155a_view.lua: which bars are lit for the state of one KX 155A (kx155a_logic.lua). No X-Plane
-- calls, changes nothing. Pages: Pilot's Guide 006-18110-0000 pages 2-7, figures 2-18.
-- [A] = our own choice where the manual says nothing. Shapes and colours are in kx155a_table.lua and kx155a_draw.lua.
--
-- Copyright (c) 2026 Laminar Research.

local V = {}

V.FLASH_S = 0.5         -- [A] flashing: this long on, this long off

-- "3:05" as five places of the NAV standby group; from one hour on hours:minutes [A]
function V.timer_text(s)
    local a, b = math.floor(s / 60), s % 60
    if a >= 60 then a, b = math.floor(s / 3600) % 100, a % 60 end
    return (a > 0 and ("%3d"):format(a) or "   ") .. ("%02d"):format(b)
end

-- frequency text with the third decimal cut off, never rounded: 118025 kHz -> "118.02"
local function mhz(v10) return ("%3d.%02d"):format(math.floor(v10 / 100), v10 % 100) end
local function good(v10) return v10 and v10 >= 10000 and v10 < 20000 end      -- the first digit can only be a 1

local scales = setmetatable({}, { __mode = "k" })      -- the short dashes left and right, looked up once
local function scale_ids(S)
    local s = scales[S]
    if not s then
        s = { ["-"] = {}, ["+"] = {} }
        for id in pairs(S.by_id) do
            local side = id:match("^cdi%.h([+-])")
            if side then table.insert(s[side], id) end
        end
        scales[S] = s
    end
    return s
end

local function comm(u, L, lit, put, freq, flash)
    local inp = u.inp
    if not u.stuck or flash then freq("comm_act", math.floor(inp.com_act / 10)) end
    -- a stuck microphone: the unit has stopped sending, so no T [A]
    if inp.tx then if not u.stuck then lit["text.T"] = true end elseif inp.rx then lit["text.R"] = true end
    if u.chan then
        local f = u.mem.ch[u.ch]
        if not u.edit or flash then
            if f then freq("comm_sby", math.floor(f / 10)) else put("comm_sby", " ---") end
        end
        lit[u.chan == "select" and "text.CH" or "text.PG"] = true
        -- one digit stands on the left, as in figures 5-10
        if u.chan == "select" or u.edit or flash then put("chan", tostring(u.ch)) end
    elseif not u.com_direct then freq("comm_sby", math.floor(inp.com_sby / 10)) end
end

local function cdi(u, S, L, lit, put, flash, loc)
    local inp, obs = u.inp, L.obs(u)
    put("nav_sby", loc and "  LOC" or ("  %03d"):format(obs))
    if not loc and (not u.nav_pull or flash) then lit["text.OBS"] = true end
    for _, id in ipairs(scale_ids(S)["+"]) do lit[id] = true end
    if not inp.nav_valid then S:put_cells(lit, "FLAG"); return end
    for _, id in ipairs(scale_ids(S)["-"]) do lit[id] = true end
    local n, way
    if loc then n = L.place(inp.loc_dots / L.LOC_FULL_DOTS) else n, way = L.vor_needle(obs, inp.bearing) end
    if n == 0 then lit["cdi.n+00"] = true
    else
        local id = ("cdi.n%s%02d"):format(n < 0 and "-" or "+", math.abs(n))
        lit[id .. ".u"], lit[id .. ".l"] = true, true
    end
    for _, a in ipairs(loc and { "arrow.gt", "arrow.lt" } or { way == "TO" and "arrow.up" or "arrow.dn" }) do lit[a] = true end
end

local function timer(u, lit, put, flash)
    local T = u.timer
    if T.flash <= 0 or flash then
        put("nav_sby", V.timer_text(T.run == "down" and math.ceil(T.t) or math.floor(T.t)))
        lit["nav_sby.dp"], lit["nav_sby.colon_hi"] = true, true
    end
    if (T.run ~= "set" and T.flash <= 0) or flash then lit["text.ET"] = true end
end

-- S: the built display (kx155a_draw.lua), L: kx155a_logic.lua.
-- Returns the set of lit bars; nil when the unit is off.
function V.lit(u, S, L)
    if not u.on then return nil end
    local lit, inp = {}, u.inp
    local function put(g, t) S:put(lit, g, t) end
    local function freq(g, v10) if good(v10) then put(g, mhz(v10)) end end
    local flash = u.clock % (2 * V.FLASH_S) < V.FLASH_S
    lit["divider.right"] = true
    if u.boot > 0 then return lit end           -- just switched on
    comm(u, L, lit, put, freq, flash)
    if not u.config then freq("nav_act", inp.nav_act) end
    local page, loc = L.page(u), L.is_loc(inp.nav_act)
    if u.config then            -- as on the real unit: the name in the four letter cells, the value
                                -- right above it, both NAV frequencies dark. The COM side as usual [A]
        local name = L.CONFIG[u.config.page]
        S:put_cells(lit, name)
        put("nav_act", ("  %3d"):format(({ SWRV = L.VERSION, BRIM = u.config.brim, SIDE = u.config.side })[name]))
    elseif page == "standby" then
        if not u.nav_direct then freq("nav_sby", inp.nav_sby) end
    elseif page == "cdi" then cdi(u, S, L, lit, put, flash, loc)
    elseif page == "bearing" or page == "radial" then
        local ok = inp.nav_valid and not loc                    -- a localizer has no bearing [A]
        put("nav_sby", ok and ("  %03d"):format(L.course(inp.bearing + (page == "radial" and 180 or 0))) or "  ---")
        lit[page == "radial" and "text.FR" or "text.TO"] = true
    else timer(u, lit, put, flash) end
    return lit
end

return V
