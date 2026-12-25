-- kx155a_logic.lua: how one KX 155A works: tuning, transfer keys, channels, pages, OBS, timer,
-- memory. No X-Plane calls: radios are read from u.inp and written through u.write(name, value).
-- Page numbers are those of the Bendix/King Pilot's Guide 006-18110-0000.
-- [A] = our own choice where the manual says nothing.
--
-- Copyright (c) 2026 Laminar Research.

local L = {}

L.COM = { lo = 118, hi = 136, unit = 1000, push = 50, pull = 25, grid = 25 }   -- kHz. 8.33 would go here
L.NAV = { lo = 108, hi = 117, unit = 100, push = 5, pull = 5, grid = 5 }       -- 10 kHz
L.PAGES = { "standby", "cdi", "bearing", "radial", "timer" }                   -- the MODE key's order
L.CHANNELS = 32
L.HOLD_S = 2.0              -- a key held this long does its second function
L.BOOT_S = 1                -- switched on, the line between COM and NAV is lit alone first: as the real
                            -- unit does; how long is ours [A]
L.LOAD_S = 2                -- not when the power is there within this time of the script's start: a reload, or an
                            -- aircraft that loads with its power on
L.CONFIG_S = 4              -- MODE alone held this long opens the configuration too: a mouse cannot hold
                            -- two keys. For X-Plane only, the real unit wants both keys (page 8)
L.SELECT_S = 5              -- channel selection ends by itself (Pilot's Guide; the Installation Manual says 2)
L.PROGRAM_S = 20            -- so does channel programming
L.STUCK_S = 33              -- microphone keyed longer than this
L.ZERO_FLASH_S = 15         -- the timer flashes this long after a countdown
L.VOR_FULL_DEG = 10         -- [A] a VOR needle at the end of the scale
L.LOC_FULL_DOTS = 2.5       -- [A] X-Plane's localizer deflection at the end of the scale
L.NEEDLE_MAX = 15           -- needle places on each side of the centre one
L.CONFIG = { "SWRV", "BRIM", "SIDE" }          -- the pilot configuration pages (page 8), in the MODE key's order
L.BRIM, L.SIDE = 20, 127    -- factory settings: KX 165A Maintenance Manual page 5-8, table 5-2 [A: the 155A's are the same]
L.VERSION = 1               -- [A] SWRV: the revision of this script, the real unit's is not known
L.DARKEST = 0.002           -- the darkest the screen goes, part of its full brightness (in the OBJs): the nits follow when that changes
L.DEFAULT_COM, L.DEFAULT_NAV = 120000, 11000   -- power up with a transfer key held

-----------------------------------------------------------------------------
-- numbers
-----------------------------------------------------------------------------

local function wrap180(d) return (d + 180) % 360 - 180 end
local function course(d) d = math.floor(d + 0.5) % 360; return d == 0 and 360 or d end      -- 1..360
L.course = course

-- 108.10, 108.15 .. 111.95 with an odd first decimal is a localizer; f in 10 kHz
function L.is_loc(f) return f >= 10800 and f < 11200 and math.floor(f / 10) % 2 == 1 end

function L.valid(band, f)
    return type(f) == "number" and f == f and f >= band.lo * band.unit and f < (band.hi + 1) * band.unit
end

-- the outer knob: the MHz, round and round. The rest stays, on the unit's own grid
function L.coarse(band, f, dir)
    local n, mhz = band.hi - band.lo + 1, math.floor(f / band.unit)
    local rest = f - mhz * band.unit
    return (band.lo + (mhz - band.lo + dir) % n) * band.unit + math.floor(rest / band.grid) * band.grid
end

-- the inner knob: the part after the dot, round and round, without a carry into the MHz [A].
-- Between two steps (.025 with the knob in, or an 8.33 channel set elsewhere) it goes to the next one that way [A]
function L.fine(band, f, dir, step)
    local mhz = math.floor(f / band.unit)
    local rest = f - mhz * band.unit
    rest = dir > 0 and math.floor(rest / step) * step + step or math.ceil(rest / step) * step - step
    return mhz * band.unit + rest % band.unit
end

-- the least the screen shines, part of its full brightness, for the Minimum Brightness setting 0..255: 0 = no
-- limit of its own, 255 = always full; equal steps on the knob are equal steps to the eye [A]
function L.min_brightness(brim) return L.DARKEST ^ (1 - brim / 255) end

-- needle place -15..15 (right positive), and "TO" / "FROM" for a VOR
function L.place(x)
    local n = math.min(math.floor(math.abs(x) * L.NEEDLE_MAX + 0.5), L.NEEDLE_MAX)
    return x < 0 and -n or n
end
-- degrees off the course, right positive: how far the needle should stand to the right
function L.deviation(obs, bearing)
    local d, way = wrap180(bearing - obs), "TO"
    if math.abs(d) > 90 then d, way = -wrap180(d + 180), "FROM" end
    return d, way
end
function L.vor_needle(obs, bearing)
    local d, way = L.deviation(obs, bearing)
    return L.place(d / L.VOR_FULL_DEG), way
end

-----------------------------------------------------------------------------
-- state. mem is what the unit remembers without power: com_act, com_sby, nav_act, nav_sby, obs,
-- brim, side (0..255), last_ch, ch = { [1..32] = kHz or nil }. mem_changed is set when it needs saving
-----------------------------------------------------------------------------

function L.new(mem, write)
    mem = mem or {}
    mem.ch = mem.ch or {}
    mem.last_ch = mem.last_ch or 1
    mem.brim, mem.side = mem.brim or L.BRIM, mem.side or L.SIDE
    return {
        mem = mem, mem_changed = false, write = write or function() end, inp = {},
        on = false, boot = 0,       -- boot: seconds left of the line alone; keys and knobs do nothing in them
        clock = 0, held = {}, page = 1,
        com_direct = false, nav_direct = false,
        chan = nil,                 -- nil, "select" or "program"
        ch = 1, edit = false,       -- the channel shown; its frequency is being changed
        idle = 0,                   -- seconds without a key or knob in the channel modes
        com_pull = false, nav_pull = false,
        timer = { run = "up", t = 0, flash = 0 },      -- run: "up", "down" or "set" (stopped, ET flashes)
        tx_s = 0, stuck = false,
        config = nil,               -- pilot configuration: { page = 1..3, brim, side }, saved on the way out
    }
end

local function remember(u, key, v)
    if u.mem[key] ~= v then u.mem[key] = v; u.mem_changed = true end
end
local function set(u, key, v)
    u.inp[key] = v                  -- a second click in the same frame starts from here
    u.write(key, v)
    remember(u, key, v)
end
local function swap(u, a, b, band)
    local x, y = u.inp[a], u.inp[b]
    if L.valid(band, x) and L.valid(band, y) then set(u, a, y); set(u, b, x) end
end
local function page(u) return L.PAGES[u.page] end
L.page = page

function L.obs(u) return u.mem.obs or 360 end

-- the Minimum Brightness in force; while it is being set, the new one
function L.brim(u) return (u.config or u.mem).brim end

-----------------------------------------------------------------------------
-- channels
-----------------------------------------------------------------------------

-- the next programmed channel from c (c itself is looked at last); nil when there is none
local function next_channel(u, c, dir)
    for i = 1, L.CHANNELS do
        local k = (c - 1 + dir * i) % L.CHANNELS + 1
        if u.mem.ch[k] then return k end
    end
end

local function choose(u, c)
    if not c then u.ch = 1; return end              -- none programmed: channel 1 with dashes
    u.ch = c
    remember(u, "last_ch", c)
    set(u, "com_sby", u.mem.ch[c])
end

local function chan_short(u)
    if u.chan then u.chan, u.edit = nil, false; return end
    u.chan, u.com_direct = "select", false          -- [A] it ends direct tuning: the channel needs the standby window
    choose(u, u.mem.ch[u.mem.last_ch] and u.mem.last_ch or next_channel(u, u.mem.last_ch, 1))
end

local function chan_hold(u)
    if u.chan ~= "program" then u.chan, u.edit, u.ch = "program", false, u.mem.last_ch end
end

-- the outer knob has one more place between 136 and 118: dashes, the channel is skipped
local function edit_channel(u, outer, dir)
    local B, f = L.COM, u.mem.ch[u.ch]
    if outer then
        local mhz = f and math.floor(f / B.unit)
        if not f then f = (dir > 0 and B.lo or B.hi) * B.unit + (u.edit_khz or 0)
        elseif (dir > 0 and mhz == B.hi) or (dir < 0 and mhz == B.lo) then u.edit_khz = f % B.unit; f = nil
        else f = L.coarse(B, f, dir) end
    elseif f then f = L.fine(B, f, dir, u.com_pull and B.pull or B.push) end
    if u.mem.ch[u.ch] ~= f then u.mem.ch[u.ch] = f; u.mem_changed = true end
end

-- any key or knob keeps the programming mode open (page 4); the selection only looks at its own
function L.touch(u) if u.chan == "program" then u.idle = 0 end end

-----------------------------------------------------------------------------
-- knobs: one click, dir = 1 or -1
-----------------------------------------------------------------------------

local function ready(u) return u.on and u.boot <= 0 end

function L.turn_com(u, outer, dir)
    if not ready(u) then return end
    u.idle = 0
    if u.chan == "select" then
        local c = next_channel(u, u.ch, dir)
        if c then choose(u, c) end
    elseif u.chan == "program" then
        if u.edit then edit_channel(u, outer, dir)
        elseif not outer then u.ch = (u.ch - 1 + dir) % L.CHANNELS + 1; u.edit_khz = nil end
    else
        local key, B = u.com_direct and "com_act" or "com_sby", L.COM
        local f = u.inp[key]
        if not L.valid(B, f) then return end
        set(u, key, outer and L.coarse(B, f, dir) or L.fine(B, f, dir, u.com_pull and B.pull or B.push))
    end
end

function L.turn_nav(u, outer, dir)
    if not ready(u) then return end
    if u.config then
        local C, key = u.config, ({ BRIM = "brim", SIDE = "side" })[L.CONFIG[u.config.page]]
        if key then C[key] = math.max(0, math.min(255, C[key] + dir * (outer and 10 or 1))) end      -- [A] it stops at the ends
        return
    end
    local p, T = page(u), u.timer
    if p == "timer" then
        if T.run ~= "set" then return end           -- [A] a running timer page has nothing to turn
        local m, s = math.floor(T.t / 60), T.t % 60
        if outer then m = (m + dir) % 60 else s = (s + dir * (u.nav_pull and 1 or 10)) % 60 end     -- [A] up to 59:59
        T.t = m * 60 + s
        return
    end
    if p == "cdi" and not outer and u.nav_pull and not L.is_loc(u.inp.nav_act or 0) then
        remember(u, "obs", course(L.obs(u) + dir))
        return
    end
    local key, B = (p == "standby" and not u.nav_direct) and "nav_sby" or "nav_act", L.NAV
    local f = u.inp[key]
    if not L.valid(B, f) then return end
    set(u, key, outer and L.coarse(B, f, dir) or L.fine(B, f, dir, u.nav_pull and B.pull or B.push))
end

-----------------------------------------------------------------------------
-- keys: "xfer_comm", "xfer_nav", "chan", "mode". The short function comes on release, the long
-- one after two seconds, so that a long press never does both
-----------------------------------------------------------------------------

local SHORT, HOLD = {}, {}

local function open_config(u)
    u.config = { page = 1, brim = u.mem.brim, side = u.mem.side }
    if u.held.mode then u.held.mode.dead = true end             -- one press opens it once
end

function SHORT.xfer_comm(u)
    if u.chan == "program" then u.edit = not u.edit; return end
    if u.chan == "select" then
        local has = u.mem.ch[u.ch] ~= nil
        u.chan = nil
        if has then swap(u, "com_act", "com_sby", L.COM) end
    elseif u.com_direct then u.com_direct = false
    else swap(u, "com_act", "com_sby", L.COM) end
end
function HOLD.xfer_comm(u) if not u.chan then u.com_direct = true end end

function SHORT.xfer_nav(u, h)
    if u.config then                                -- out, and only now the settings are kept
        remember(u, "brim", u.config.brim)
        remember(u, "side", u.config.side)
        u.config = nil
        return
    end
    if h.config then return end                     -- let go too early on the way to the configuration
    local p, T = page(u), u.timer
    if p == "timer" then
        if T.run == "set" then T.run, T.flash = T.t > 0 and "down" or "up", 0 end
    elseif p == "standby" and u.nav_direct then u.nav_direct = false
    elseif not u.nav_pull then swap(u, "nav_act", "nav_sby", L.NAV) end    -- page 7: with the inner knob pushed in
end
function HOLD.xfer_nav(u, h)
    if u.config then return end
    if h.config then
        if u.held.mode then open_config(u) end
        return
    end
    local p, T = page(u), u.timer
    if p == "standby" then u.nav_direct = true
    elseif p == "timer" then T.run, T.t, T.flash = "set", 0, 0 end
end

SHORT.chan, HOLD.chan = chan_short, chan_hold

function SHORT.mode(u)
    if u.config then u.config.page = u.config.page % #L.CONFIG + 1; return end
    u.page, u.nav_direct = u.page % #L.PAGES + 1, false
end
function HOLD.mode(u)
    local i = u.inp
    if u.config then return end
    if page(u) == "cdi" and i.nav_valid and not L.is_loc(i.nav_act or 0) then remember(u, "obs", course(i.bearing)) end
end

function L.key(u, name, down)
    L.touch(u)
    if down then
        if not u.held[name] then
            local m = u.held.mode
            u.held[name] = { t = u.clock, done = not ready(u), dead = not ready(u),
                -- MODE held for two seconds, and now this key as well: the way into the configuration
                config = name == "xfer_nav" and m ~= nil and not m.dead and u.clock - m.t >= L.HOLD_S }
        end
        if name == "chan" or name == "xfer_comm" then u.idle = 0 end
    else
        local h = u.held[name]
        u.held[name] = nil
        if h and not h.done and ready(u) then SHORT[name](u, h) end
    end
end

function L.drop_keys(u) u.held = {} end

-----------------------------------------------------------------------------
-- time
-----------------------------------------------------------------------------

local REMEMBERED = { com_act = L.COM, com_sby = L.COM, nav_act = L.NAV, nav_sby = L.NAV }

local function power_up(u)
    u.on, u.page, u.com_direct, u.nav_direct = true, 1, false, false       -- [A] first page
    u.chan, u.edit, u.idle, u.tx_s, u.config = nil, false, 0, 0, nil
    u.timer = { run = "up", t = 0, flash = 0 }
    for key, band in pairs(REMEMBERED) do
        local f = u.mem[key]
        if L.valid(band, f) and f ~= u.inp[key] then set(u, key, f) end
    end
    if u.held.xfer_comm or u.held.xfer_nav then     -- page 8: blind tuning with a broken display
        u.com_direct, u.nav_direct = true, true
        set(u, "com_act", L.DEFAULT_COM)
        set(u, "nav_act", L.DEFAULT_NAV)
    end
    for _, h in pairs(u.held) do h.done, h.dead = true, true end
    u.boot = u.clock > L.LOAD_S and L.BOOT_S or 0
end

-- dt: real seconds (key holds, flashing, idle time); inp.sim_dt: sim seconds (timer, microphone).
-- inp: on, com_act, com_sby (kHz), nav_act, nav_sby (10 kHz), nav_valid, bearing (to the station,
-- deg mag), loc_dots, tx, rx, replay
function L.step(u, dt, inp)
    u.inp, u.clock = inp, u.clock + dt
    local sim_dt = inp.sim_dt or dt
    if not inp.on then
        if u.on then for _, h in pairs(u.held) do h.done, h.dead = true, true end end
        u.on, u.boot, u.chan, u.edit, u.stuck, u.tx_s, u.config = false, 0, nil, false, false, 0, nil     -- [A] unsaved settings are lost
        return
    end
    if not u.on then power_up(u)
    else
        u.boot = math.max(0, u.boot - dt)
        if not inp.replay then
            for key, band in pairs(REMEMBERED) do
                if L.valid(band, inp[key]) then remember(u, key, inp[key]) end
            end
        end
        local T = u.timer
        if T.run == "up" then T.t, T.flash = T.t + sim_dt, math.max(0, T.flash - sim_dt)
        elseif T.run == "down" then
            T.t = T.t - sim_dt
            if T.t <= 0 then T.run, T.t, T.flash = "up", -T.t, math.max(0, L.ZERO_FLASH_S + T.t) end
        end
    end
    u.tx_s = inp.tx and u.tx_s + sim_dt or 0
    u.stuck = u.tx_s > L.STUCK_S
    for name, h in pairs(u.held) do
        if not h.done and u.clock - h.t >= L.HOLD_S then h.done = true; HOLD[name](u, h) end
    end
    local m = u.held.mode
    if m and not m.dead and not u.config and not u.held.xfer_nav and u.clock - m.t >= L.CONFIG_S then open_config(u) end
    if u.chan then
        local f, sby = u.mem.ch[u.ch], inp.com_sby
        if u.chan == "select" and f and f ~= sby and L.valid(L.COM, sby) then u.chan = nil end     -- tuned elsewhere: show that
        u.idle = u.idle + dt
        if u.held.chan or u.held.xfer_comm then u.idle = 0 end
        if u.chan and u.idle >= (u.chan == "select" and L.SELECT_S or L.PROGRAM_S) then u.chan, u.edit = nil, false end    -- [A] what was changed is kept
    end
end

-----------------------------------------------------------------------------
-- memory as text lines "u1.com_act = 118000", for the file next to the script
-----------------------------------------------------------------------------

function L.save_text(n, mem)
    local out = {}
    local function line(k, v) if v then out[#out + 1] = ("u%d.%s = %d"):format(n, k, v) end end
    for _, k in ipairs({ "com_act", "com_sby", "nav_act", "nav_sby", "obs", "last_ch", "brim", "side" }) do line(k, mem[k]) end
    for c = 1, L.CHANNELS do line(("ch%02d"):format(c), mem.ch[c]) end
    return table.concat(out, "\n") .. "\n"
end

-- anything that is not a value this unit could have is left out
function L.load_text(n, text)
    local mem, v = { ch = {} }, {}
    for u, k, x in (text or ""):gmatch("u(%d+)%.([%w_]+)%s*=%s*(%d+)") do
        if tonumber(u) == n then v[k] = tonumber(x) end
    end
    for key, band in pairs(REMEMBERED) do if L.valid(band, v[key]) then mem[key] = v[key] end end
    if v.obs and v.obs >= 1 and v.obs <= 360 then mem.obs = v.obs end
    for _, k in ipairs({ "brim", "side" }) do if v[k] and v[k] <= 255 then mem[k] = v[k] end end
    if v.last_ch and v.last_ch >= 1 and v.last_ch <= L.CHANNELS then mem.last_ch = v.last_ch end
    for c = 1, L.CHANNELS do
        local f = v[("ch%02d"):format(c)]
        if L.valid(L.COM, f) and f % L.COM.grid == 0 then mem.ch[c] = f end
    end
    return mem
end

return L
