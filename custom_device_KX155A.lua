--[[ XLua 2.0 ]]

-- Bendix/King KX 155A NAV/COM for X-Plane 12: radio, display and 3D motion.
-- Copyright (c) 2026 Laminar Research.
--
-- This file joins the units to X-Plane. Unit 1 is COM1 / NAV1, unit 2 (kx155a_config.ini) COM2 / NAV2;
-- each has its own channels, OBS, timer and knobs.
--
-- Files (same folder):
--   custom_device_KX155A.lua  this file (xLua runs the file named after its folder)
--   kx155a_config.ini         settings
--   kx155a_state.ini          the units' memory, written by this script (not shipped)
--   kx155a_logic.lua          how the radio works (no X-Plane calls)
--   kx155a_view.lua           which bars are lit (no X-Plane calls)
--   kx155a_draw.lua           draws the bars; all look settings are at its top
--   kx155a_table.lua          where every bar is (generated, do not edit)
--   efd_motion.lua            how keys and knobs ease from one position to the next
--   3D/                       KX155A_screen_1.obj and KX155A_bars_1.obj show the device laminar_kx155a
--
-- Names of commands and datarefs, prefix laminar/kx155a/ (unit 1), laminar/kx155a_2/ (unit 2)
--   key_<key>  (hold = held)          key_anim_<key>            0 up .. 1 down
--   knob_<knob>_cw / _ccw             knob_<knob>_angle         0 .. 360 deg; volume knobs -142 .. 142, with stops
--   knob_<knob>_pull (each press toggles)   knob_<knob>_anim_pull    0 in .. 1 out
--   key_light                         panel lettering, 0 .. 1
--
-- Log.txt lines: [KX155A] OK | INSTALL | BUG, never per frame.

require("XPLMDataAccess")
require("XPLMDisplay")
require("XPLMPanelGraphics")
require("XPLMPlanes")
require("XPLMProcessing")
require("XPLMUtilities")

local DEG_PER_CLICK = 15            -- [assumption] 24 detents per turn
local UNITS = {                     -- id: the screen device, same name in the unit's two screen OBJs
    { prefix = "laminar/kx155a/", id = "laminar_kx155a", title = "KX 155A" },
    { prefix = "laminar/kx155a_2/", id = "laminar_kx155a_2", title = "KX 155A no. 2" },
}
local SAVE_S, RETRY_S = 2, 30       -- the memory file is written this long after a change; after a failure, again after RETRY_S
local REDRAW_S = 10                 -- an unchanged screen is drawn again this often, should X-Plane ever lose the picture
local MIN_VOLTS = 10                -- [assumption] avionics on and at least this on bus 0: the unit has power
local FLICKER = 0.02                -- [assumption] flicker = 1 in the settings: at most this much up and down, part of the brightness
local FLICKER_MAX = 0.1             -- the most laminar/kx155a/dev/flicker takes
local VOL_STOP = 142                -- same number as the OBJ's two keyframes
local VOL_DEG_PER_CLICK = 14.2      -- [assumption] 20 clicks from stop to stop
-- Ours, not on the real unit: a fast mouse wheel must not switch
-- the unit off. One click above OFF the COMM volume knob goes on only when it was left alone for OFF_REST_S;
-- every click, also a refused one, starts the wait again; a frame counts for no more than OFF_FRAME_S
local OFF_REST_S, OFF_FRAME_S = 0.3, 0.1
local KEYS = { xfer_comm = "COMM transfer key", xfer_nav = "NAV transfer key", chan = "CHAN key", mode = "MODE key" }
local KNOBS = {
    comm_outer = { title = "COMM outer knob" }, comm_inner = { title = "COMM inner knob", pull = true },
    nav_outer = { title = "NAV outer knob" }, nav_inner = { title = "NAV inner knob", pull = true },
    comm_vol = { title = "COMM volume knob", pull = true, stop = VOL_STOP },
    nav_vol = { title = "NAV volume knob", pull = true, stop = VOL_STOP },
}

local function log(kind, text) XPLMDebugString("[KX155A] " .. kind .. " " .. text .. "\n") end

local function script_dir()
    local info = debug and debug.getinfo and debug.getinfo(1, "S")
    local src = info and info.source or ""
    if string.sub(src, 1, 1) == "@" then
        local d = string.gsub(string.sub(src, 2), "\\", "/"):match("^(.*)/[^/]*$")
        if d and d ~= "" then return d end
    end
    -- no path in the debug information: work it out from the aircraft's folder
    local ok, model = pcall(XPLMGetNthAircraftModel, 0)
    local acf = ok and type(model) == "table" and string.gsub(model.outPath or model[2] or "", "\\", "/") or ""
    return (acf:match("^(.*)/[^/]*$") or ".") .. "/plugins/xlua/scripts/custom_device_KX155A"
end

-- The one folder for modules, settings and memory: relative to the X-Plane folder where that works
-- (Windows cannot open some full paths with letters of other alphabets), else the full path (when X-Plane runs from
-- another folder)
local FOLDER = (function()
    local full, sys = script_dir() .. "/", XPLMGetSystemPath()
    if type(sys) == "table" then sys = sys.outSystemPath or sys[1] end
    sys = string.gsub(tostring(sys or ""), "\\", "/")
    if sys ~= "" and sys:sub(-1) ~= "/" then sys = sys .. "/" end
    if sys ~= "" and full:sub(1, #sys) == sys then
        local short = full:sub(#sys + 1)
        local f = io.open(short .. "kx155a_logic.lua", "rb")
        if f then f:close(); return short end
    end
    return full
end)()

local function load_module(name)
    local chunk, err = loadfile(FOLDER .. name .. ".lua")
    if not chunk then error("loadfile " .. FOLDER .. name .. ".lua: " .. tostring(err), 0) end
    return chunk()
end

local function read_file(name)
    local f = io.open(FOLDER .. name, "rb")
    if not f then return "" end
    local text = f:read("*a")
    f:close()
    return text or ""
end
-- a crash between the two steps of a save on Windows leaves only the new file
local function read_state()
    local text = read_file("kx155a_state.ini")
    return text ~= "" and text or read_file("kx155a_state.ini.tmp")
end
local function write_whole(path, text)
    local f = io.open(path, "wb")
    if not f then return false end
    local ok = f:write(text) ~= nil
    return (f:close() and ok) == true
end
-- a new file first, then renamed, so that a crash leaves the old one whole
local function write_file(name, text)
    local path = FOLDER .. name
    if not (os and os.rename and os.remove) then return write_whole(path, text) end
    local tmp = path .. ".tmp"
    if not write_whole(tmp, text) then os.remove(tmp); return false end
    if os.rename(tmp, path) then return true end
    os.remove(path)                     -- Windows renames only onto a free name
    if os.rename(tmp, path) then return true end
    local ok = write_whole(path, text)
    os.remove(tmp)
    return ok
end

local Motion = load_module("efd_motion")
local Draw = load_module("kx155a_draw")
local Logic = load_module("kx155a_logic")
local View = load_module("kx155a_view")
local Bars = load_module("kx155a_table")

local config = { units = 1, dimmer = 0, restore_frequencies = 1, flicker = 0 }
for line in read_file("kx155a_config.ini"):gmatch("[^\r\n]+") do
    local k, v = line:match("^%s*([%w_]+)%s*=%s*(%d+)%s*$")
    if k and config[k] then config[k] = tonumber(v) end
end
config.units = math.max(1, math.min(#UNITS, config.units))
config.dimmer = math.min(31, config.dimmer)

-----------------------------------------------------------------------------
-- registration of datarefs and commands
-----------------------------------------------------------------------------

local reg = { entries = {}, setters = {}, datarefs = {}, commands = {}, next_id = 0 }

local function guarded(what, fn, fallback)
    local said = false
    return function(...)
        local ok, r = pcall(fn, ...)
        if ok then return r end
        if not said then said = true; log("BUG", what .. ": " .. tostring(r)) end
        return fallback
    end
end

local dr_get = guarded("dataref read", function(ref)
    local e = reg.entries[ref]
    return e and e() or 0
end, 0)

local dr_set = guarded("dataref write", function(ref, value)
    local f = reg.setters[ref]
    if f and tonumber(value) then f(tonumber(value)) end
end)

local function reg_dataref(name, getter, setter)
    reg.next_id = reg.next_id + 1
    local id = reg.next_id
    reg.entries[id], reg.setters[id] = getter, setter
    local h = XPLMRegisterDataAccessor(name, XPLMDataTypeID.xplmType_Float, setter ~= nil,
        nil, nil, dr_get, setter and dr_set or nil, nil, nil, nil, nil, nil, nil, nil, nil, id, id)
    if h == nil then error("dataref " .. name .. " refused", 0) end
    reg.datarefs[#reg.datarefs + 1] = h
end

local cmd_handler = guarded("command", function(cmd, phase, ref)
    local f = reg.entries[ref]
    if f == nil then return true end
    f(phase)
    return false
end, true)

local function reg_command(name, description, fn)
    local cmd = XPLMCreateCommand(name, description)
    reg.next_id = reg.next_id + 1
    local id = reg.next_id
    reg.entries[id] = fn
    XPLMRegisterCommandHandler(cmd, cmd_handler, true, id)
    reg.commands[#reg.commands + 1] = { cmd = cmd, id = id }
end

local function release_all()
    for _, h in ipairs(reg.datarefs) do pcall(XPLMUnregisterDataAccessor, h) end
    for _, c in ipairs(reg.commands) do pcall(XPLMUnregisterCommandHandler, c.cmd, cmd_handler, true, c.id) end
    reg.entries, reg.setters, reg.datarefs, reg.commands = {}, {}, {}, {}
end

local BEGIN, END = 0, 2

-----------------------------------------------------------------------------
-- X-Plane values. A missing one reads as zero and is not written
-----------------------------------------------------------------------------

local ACT, IND = "sim/cockpit2/radios/actuators/", "sim/cockpit2/radios/indicators/"
local RADIO = {
    com_act = ACT .. "com%d_frequency_hz_833", com_sby = ACT .. "com%d_standby_frequency_hz_833",
    nav_act = ACT .. "nav%d_frequency_hz", nav_sby = ACT .. "nav%d_standby_frequency_hz",
    com_power = ACT .. "com%d_power", nav_power = ACT .. "nav%d_power",
    comm_vol = ACT .. "audio_volume_com%d", nav_vol = ACT .. "audio_volume_nav%d",
    nav_listen = ACT .. "audio_selection_nav%d",
    obs = ACT .. "nav%d_obs_deg_mag_pilot", tx = "sim/atc/com%d_tx", rx = "sim/atc/com%d_rx",
    bearing = IND .. "nav%d_bearing_deg_mag", signal = IND .. "nav%d_display_horizontal",
    dots = IND .. "nav%d_hdef_dots_pilot",
}
local AIRCRAFT = {
    run_time = "sim/time/total_running_time_sec",
    paused = "sim/time/paused", replay = "sim/time/is_in_replay",
    avionics = "sim/cockpit2/switches/avionics_power_on", volts = "sim/cockpit2/electrical/bus_volts",
    -- the knob's own value, with electrical failures. The one without _manual is dimmed once more by the light
    -- outside (measured: x photo_auto_atten, 0.31 at dusk), which left the lettering almost black at night
    dimmer = "sim/cockpit2/electrical/instrument_brightness_ratio_manual",
}
local function find(names, n)
    local dr = {}
    for key, name in pairs(names) do
        name = string.gsub(name, "%%d", tostring(n))
        dr[key] = XPLMFindDataRef(name)
        if dr[key] == nil then log("INSTALL", "dataref " .. name .. " not found: left out") end
    end
    return dr
end
local function geti(h) return h and tonumber(XPLMGetDatai(h)) or 0 end
local function getf(h)
    local v = h and tonumber(XPLMGetDataf(h)) or 0
    return (v == v and math.abs(v) < 1e9) and v or 0
end
local one = {}
local function element(h, i)
    if not h then return 0 end
    one[1] = 0
    XPLMGetDatavf(h, one, i, 1)
    return tonumber(one[1]) or 0
end

local aircraft = {}                                     -- handles
local now = { powered = false, sim_dt = 0, key_light = 0, replay = false }     -- the same for both units
local seen_ambient = 1              -- X-Plane's light at the screen, for laminar/kx155a/dev/ambient
-- a hint of the display's scanning, as a camera sees it. Every second frame takes back what the one before
-- gave, so the mean stays full brightness x ambient and there is no slow pulsing at any frame rate
local flicker = { size = config.flicker ~= 0 and FLICKER or 0, now = 0, back = nil }
local function step_flicker(paused)
    if flicker.size == 0 or paused then flicker.now, flicker.back = 0, nil
    elseif flicker.back then flicker.now, flicker.back = flicker.back, nil
    else
        flicker.now = 2 * math.random() - 1
        flicker.back = -flicker.now
    end
end
local last_run = nil
local function read_aircraft()
    local volts = element(aircraft.volts, 0)
    now.powered = geti(aircraft.avionics) ~= 0 and volts >= MIN_VOLTS
    -- lettering: X-Plane's instrument light as it is, also with the unit off [assumption]
    now.key_light = volts >= MIN_VOLTS and math.max(0, math.min(1, element(aircraft.dimmer, config.dimmer))) or 0
    -- the units' timers run on sim time: they stop in a pause and in a replay; a jump (new
    -- situation) is ignored
    local t = getf(aircraft.run_time)
    local dt = last_run and t - last_run or 0
    last_run = t
    now.replay = geti(aircraft.replay) ~= 0
    local paused = geti(aircraft.paused) ~= 0
    step_flicker(paused)
    now.sim_dt = (not paused and not now.replay and dt > 0 and dt < 60) and dt or 0
end

-----------------------------------------------------------------------------
-- one unit
-----------------------------------------------------------------------------

local function vol_angle(v) return math.max(0, math.min(1, v)) * 2 * VOL_STOP - VOL_STOP end
local function vol_value(a) return (a + VOL_STOP) / (2 * VOL_STOP) end

local function new_unit(n, saved)
    local U = { n = n, names = UNITS[n], lit = nil }
    local dr, inp = {}, {}
    local mem = Logic.load_text(n, saved)
    if config.restore_frequencies == 0 then mem.com_act, mem.com_sby, mem.nav_act, mem.nav_sby = nil, nil, nil, nil end
    local unit = Logic.new(mem, function(key, v) if dr[key] then XPLMSetDatai(dr[key], v) end end)
    local screen = Draw.build(Bars)
    U.unit, U.screen = unit, screen

    -- moving parts: state the commands write, eased values the datarefs read
    local presses, turns = {}, {}
    for key in pairs(KEYS) do presses["key_anim_" .. key] = { press = Motion.press(), down = false, value = 0 } end
    for name, k in pairs(KNOBS) do
        turns[name] = { stop = k.stop, value = 0, target = 0, move = k.stop and Motion.tween(0) or Motion.knob(0) }
        if k.pull then presses["knob_" .. name .. "_anim_pull"] = { press = Motion.press(), down = false, value = 0, latch = true } end
    end

    -- volume knobs. They follow X-Plane's volume when something else changes it. The COMM knob at its
    -- stop is OFF, for COM and NAV together. X-Plane's two power switches are written only when the pilot turns this
    -- knob into or out of OFF: other radios in the panel may share them. When something else
    -- switches COM, this unit goes dark or lights up with it and leaves NAV alone
    local comm = turns.comm_vol
    local rest = OFF_REST_S                         -- seconds since the COMM volume knob's last click
    local switch = nil                              -- X-Plane's COM power as last seen or written
    local function aim(t, angle) t.target = angle; t.move:to(angle, Motion.KNOB_TURN_S) end
    local function is_on() return comm.target > -VOL_STOP + 0.01 end
    local function power(on)
        switch = on and 1 or 0
        if dr.com_power then XPLMSetDatai(dr.com_power, switch) end
        if dr.nav_power then XPLMSetDatai(dr.nav_power, switch) end
    end
    local function follow_volume(name, lowest)
        local t, h = turns[name], dr[name]
        if not h then return end
        local v = getf(h)
        if t.seen == nil or math.abs(v - t.seen) > 1e-4 then
            t.seen = v
            aim(t, math.max(lowest, vol_angle(v)))
            if not t.placed then t.move:set(t.target) end       -- at load the knob stands there already
            t.placed = true
        end
    end
    local function follow_aircraft()
        local p = dr.com_power and (geti(dr.com_power) ~= 0 and 1 or 0)
        if p and p ~= switch then
            local lowest = vol_value(-VOL_STOP + VOL_DEG_PER_CLICK)
            -- on again: the knob goes where the volume is. The turn to OFF left that at zero
            if switch == 0 and dr.comm_vol and getf(dr.comm_vol) < lowest then XPLMSetDataf(dr.comm_vol, lowest) end
            switch = p
            comm.seen = nil
            if p == 0 then aim(comm, -VOL_STOP) end
        end
        if switch ~= 0 then follow_volume("comm_vol", -VOL_STOP + VOL_DEG_PER_CLICK) end
        follow_volume("nav_vol", -VOL_STOP)
        if dr.nav_listen then presses.knob_nav_vol_anim_pull.down = geti(dr.nav_listen) ~= 0 end
    end

    local function turn(name, direction)
        local t = turns[name]
        Logic.touch(unit)
        if not t.stop then
            t.move:turn(direction * DEG_PER_CLICK)
            local side, ring = name:match("^(%a+)_(%a+)$")
            Logic[side == "comm" and "turn_com" or "turn_nav"](unit, ring == "outer", direction)
            return
        end
        local was, to = is_on(), t.target + direction * VOL_DEG_PER_CLICK
        if t == comm then
            local first, rested = -VOL_STOP + VOL_DEG_PER_CLICK, rest >= OFF_REST_S - 1e-6
            rest = 0
            if was and to < first - 0.01 then       -- the next stop is the last click above OFF, then OFF
                if t.target > first + 0.01 then to = first elseif not rested then return end
            end
        end
        aim(t, math.max(-t.stop, math.min(t.stop, to)))
        t.seen = vol_value(t.target)
        if dr[name] then XPLMSetDataf(dr[name], t.seen) end
        if is_on() ~= was then power(not was) end
    end

    local function pull(name)
        local p = presses["knob_" .. name .. "_anim_pull"]
        p.down = not p.down
        Logic.touch(unit)
        if name == "nav_vol" and dr.nav_listen then XPLMSetDatai(dr.nav_listen, p.down and 1 or 0)
        elseif name == "comm_inner" then unit.com_pull = p.down
        elseif name == "nav_inner" then unit.nav_pull = p.down end
    end

    function U.find() dr = find(RADIO, n) end

    function U.register()
        local prefix, title = U.names.prefix, U.names.title .. " "
        for key, what in pairs(KEYS) do
            local p = presses["key_anim_" .. key]
            reg_command(prefix .. "key_" .. key, title .. what, function(phase)
                if phase == BEGIN then p.down = true; p.press:hit(); Logic.key(unit, key, true)
                elseif phase == END then p.down = false; Logic.key(unit, key, false) end
            end)
        end
        for name, k in pairs(KNOBS) do
            local id = prefix .. "knob_" .. name
            reg_command(id .. "_cw", title .. k.title .. " clockwise", function(phase) if phase == BEGIN then turn(name, 1) end end)
            reg_command(id .. "_ccw", title .. k.title .. " counter-clockwise", function(phase) if phase == BEGIN then turn(name, -1) end end)
            reg_dataref(id .. "_angle", function() return turns[name].value end)
            if k.pull then
                reg_command(id .. "_pull", title .. k.title .. " pull / push", function(phase) if phase == BEGIN then pull(name) end end)
            end
        end
        for name, p in pairs(presses) do reg_dataref(prefix .. name, function() return p.value end) end
        reg_dataref(prefix .. "key_light", function() return now.key_light end)
        -- for checking in X-Plane, read only: the unit's own OBS; the needle on the screen, -15 .. 15, right positive,
        -- 0 also without one; how far off the course, degrees; 1 = TO, 2 = FROM, 0 = neither
        local function vor(what)
            local i = unit.inp
            if not unit.on or not i.nav_valid or Logic.is_loc(i.nav_act or 0) then return 0 end
            local d, way = Logic.deviation(Logic.obs(unit), i.bearing)
            return what == "deg" and d or (way == "TO" and 1 or 2)
        end
        reg_dataref(prefix .. "dev/obs", function() return Logic.obs(unit) end)
        reg_dataref(prefix .. "dev/needle_deg", function() return vor("deg") end)
        reg_dataref(prefix .. "dev/to_from", function() return vor("way") end)
        reg_dataref(prefix .. "dev/needle", function()
            local i = unit.inp
            if not unit.on or not i.nav_valid then return 0 end
            return Logic.is_loc(i.nav_act or 0) and Logic.place(i.loc_dots / Logic.LOC_FULL_DOTS) or (Logic.vor_needle(Logic.obs(unit), i.bearing))
        end)
    end

    -- ease every part toward its latest target
    U.move = guarded("motion, unit " .. n, function(dt)
        dt = math.max(0, math.min(tonumber(dt) or 0, 0.5))
        rest = math.min(OFF_REST_S, rest + math.min(dt, OFF_FRAME_S))
        for _, p in pairs(presses) do p.value = p.press:update(dt, p.down) end
        for _, t in pairs(turns) do t.value = t.move:update(dt) end
    end)

    U.step = guarded("radio, unit " .. n, function(dt)
        U.lit = nil                 -- an error below leaves the screen dark, never frozen on old numbers
        follow_aircraft()
        inp.on = now.powered and is_on()
        inp.com_act, inp.com_sby = geti(dr.com_act), geti(dr.com_sby)
        inp.nav_act, inp.nav_sby = geti(dr.nav_act), geti(dr.nav_sby)
        inp.tx, inp.rx = geti(dr.tx) ~= 0, geti(dr.rx) ~= 0
        inp.nav_valid, inp.bearing, inp.loc_dots = geti(dr.signal) ~= 0, getf(dr.bearing), getf(dr.dots)
        inp.sim_dt, inp.replay = now.sim_dt, now.replay
        if not mem.obs then mem.obs = Logic.course(getf(dr.obs)) end    -- the first time ever: the aircraft's OBS
        Logic.step(unit, math.min(dt, 0.25), inp)       -- a long stutter must not turn a short press into a long one
        U.lit = View.lit(unit, screen, Logic)
    end)

    function U.disable()
        U.lit = nil
        Logic.drop_keys(unit)       -- a held key is dropped, not counted as a press
        for _, p in pairs(presses) do if not p.latch then p.down = false end end     -- a pulled knob stays pulled
    end
    return U
end

-----------------------------------------------------------------------------
-- the memory file
-----------------------------------------------------------------------------

local units = {}
local unsaved_s, save_failed = nil, false
local function save()
    local text = { "; KX 155A memory, written by the script: kHz for COM and channels, 10 kHz for NAV\n" }
    for _, U in ipairs(units) do
        text[#text + 1] = Logic.save_text(U.n, U.unit.mem)
        U.unit.mem_changed = false
    end
    unsaved_s = nil
    if units.other then text[#text + 1] = units.other end
    if write_file("kx155a_state.ini", table.concat(text)) then return end
    unsaved_s = SAVE_S - RETRY_S        -- still to be written, at the latest on closing
    if not save_failed then
        save_failed = true
        log("INSTALL", "kx155a_state.ini cannot be written: changes are lost if that is still so when the aircraft closes")
    end
end
local save_step = guarded("memory", function(dt)
    for _, U in ipairs(units) do if U.unit.mem_changed then unsaved_s = unsaved_s or 0 end end
    if unsaved_s then
        unsaved_s = unsaved_s + dt
        if unsaved_s >= SAVE_S then save() end
    end
end)

-----------------------------------------------------------------------------
-- screen devices
-----------------------------------------------------------------------------

local LIGHT = { power = 1 }    -- the brightness callback dims print and bars together
local CORNERS = { { x = 0, y = 0 }, { x = 0, y = Draw.H }, { x = Draw.W, y = Draw.H }, { x = Draw.W, y = 0 } }
local black, colours, verts = nil, {}, setmetatable({}, { __mode = "k" })
local function q(c) return math.floor(math.max(0, math.min(1, c)) * 255 + 0.5) end
local function colour(r, g, b, a)
    r, g, b, a = q(r), q(g), q(b), q(a)
    local key = ((a * 256 + r) * 256 + g) * 256 + b
    local c = colours[key]
    if c == nil then c = XPLMMakeColor(r / 255, g / 255, b / 255, a / 255); colours[key] = c end
    return c
end
-- a strip's table is new whenever its bars change, and LIGHT never changes: converted once and kept
local function emit(_, v)
    local list = verts[v]
    if list == nil then
        list = {}
        for i = 1, #v / 6 do
            local o = 6 * i - 5
            list[i] = { x = v[o], y = v[o + 1], color = colour(v[o + 2], v[o + 3], v[o + 4], v[o + 5]) }
        end
        verts[v] = list
    end
    XPLMQuadstripc(list, #list)
end
local function draw(U)
    black = black or XPLMMakeColor(0, 0, 0, 1)
    XPLMPolygon(black, CORNERS, 4)          -- X-Plane does not clear the device
    if U.lit then U.screen:draw(U.lit, LIGHT, emit) end
end
-- Brightness: the full brightness in nits, declared in the screen and thin-bar OBJs and only there, x X-Plane's ambient light, and nothing else; X-Plane's eye adaptation does the rest.
-- The real unit has a photocell and no brightness knob, so this is its only
-- mode; the pilot's Minimum Brightness (BRIM) only keeps it from going lower than that
local function brightness(U, ambient)
    ambient = math.max(0, math.min(1, tonumber(ambient) or 1))
    if U.n == 1 then seen_ambient = ambient end
    local base = math.max(ambient, Logic.min_brightness(Logic.brim(U.unit)))
    -- up only as far as there is room: at full brightness there is none, so by day nothing flickers
    return base * (1 + flicker.now * math.min(flicker.size, 1 / base - 1))
end

-- The screen is drawn again only when other bars are lit; until then X-Plane keeps the last picture
local function same(a, b)
    if a == nil or b == nil then return a == b end
    for id in pairs(a) do if not b[id] then return false end end
    for id in pairs(b) do if not a[id] then return false end end
    return true
end
local function refresh(U, now_s)
    if U.device == nil or (U.drawn and now_s - U.drawn < REDRAW_S and same(U.lit, U.drawn_lit)) then return end
    U.drawn, U.drawn_lit = now_s, U.lit
    XPLMAvionicsNeedsDrawing(U.device)
end

local function create_device(U)
    U.drawn = false                         -- a new screen is empty
    U.device = XPLMCreateAvionicsEx({
        screenWidth = Draw.W, screenHeight = Draw.H, bezelWidth = Draw.W, bezelHeight = Draw.H,
        screenOffsetX = 0, screenOffsetY = 0, drawOnDemand = true,
        drawCallback = guarded("screen draw, unit " .. U.n, function() draw(U) end), 
        brightnessCallback = guarded("screen brightness, unit " .. U.n, function(_, ambient) return brightness(U, ambient) end, 1),
        deviceID = U.names.id, deviceName = U.names.title, refcon = "cockpit",
        contentType = XPLMWindowContentType.xplm_WindowContentTypePanelGraphics, windowWithChrome = 0,
    })
    if U.device == nil then error("XPLMCreateAvionicsEx " .. U.names.id .. " refused", 0) end
    pcall(XPLMSetAvionicsPopupVisible, U.device, false)
end

-----------------------------------------------------------------------------
-- flight loop, start and stop
-----------------------------------------------------------------------------

local flight_loop, last_time = nil, nil
local read_step = guarded("aircraft values", read_aircraft)
local loop_cb = function()
    -- dt from the elapsed time; 0 on the first frame
    local t = XPLMGetElapsedTime()
    local dt = last_time and math.max(0, t - last_time) or 0
    last_time = t
    read_step()
    for _, U in ipairs(units) do U.move(dt); U.step(dt); refresh(U, t) end
    save_step(dt)
    return -1
end

function XPluginStart()
    local ok, err = pcall(function()
        local saved = read_state()
        aircraft = find(AIRCRAFT)
        for n = 1, config.units do
            units[n] = new_unit(n, saved)
            units[n].find()
            units[n].register()
        end
        -- the memory of a unit that is not in use now stays in the file
        for n = config.units + 1, #UNITS do
            units.other = Logic.save_text(n, Logic.load_text(n, saved))
        end
        -- for checking in X-Plane: no animation uses it
        local dev = UNITS[1].prefix .. "dev/"
        reg_dataref(dev .. "ambient", function() return seen_ambient end)
        reg_dataref(dev .. "flicker", function() return flicker.size end, function(v) if v == v then flicker.size = math.max(0, math.min(FLICKER_MAX, v)) end end)
    end)
    if not ok then
        log("BUG", "start failed (" .. tostring(err) .. ")")
        release_all()
        return false
    end
    log("OK", #units .. " unit(s) up: " .. #reg.commands .. " commands, " .. #reg.datarefs .. " datarefs")
    return true
end

function XPluginEnable()
    local ok, err = pcall(function()
        flight_loop = XPLMCreateFlightLoop({
            phase = XPLMFlightLoopPhaseType.xplm_FlightLoop_Phase_AfterFlightModel,
            callbackFunc = loop_cb, refcon = nil,
        })
        XPLMScheduleFlightLoop(flight_loop, -1, true)
    end)
    if not ok then log("BUG", "flight loop failed (" .. tostring(err) .. ")"); return false end
    -- without its screen a unit still works
    for _, U in ipairs(units) do
        ok, err = pcall(create_device, U)
        if not ok then log("BUG", "display off: " .. tostring(err)) end
    end
    return true
end

function XPluginDisable()
    if flight_loop then XPLMDestroyFlightLoop(flight_loop); flight_loop = nil end
    for _, U in ipairs(units) do
        if U.device then pcall(XPLMDestroyAvionics, U.device); U.device = nil end
        U.disable()
        if U.unit.mem_changed then unsaved_s = unsaved_s or 0 end
    end
    if unsaved_s then pcall(save) end
    last_time, last_run = nil, nil
end

function XPluginStop()
    release_all()
end

function XPluginReceiveMessage(from, msg, param) end
