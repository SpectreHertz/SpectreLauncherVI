-- Spectre Menu: small single-player menu for LarpCity / VODKA.
-- Loaded by VISE from <runner>\scripts\spectre_menu.luau.
-- F6 opens/closes the panel. NUMPAD1..5 toggle the features.
-- Native calls run only inside vise.on_tick. UI runs only in vise.ui.on_hud.

local MENU_KEY = "F6"

local menu_open = false
local god = false
local infinite_ammo = false
local never_wanted = false

local applied_god = false
local applied_ammo = false
local applied_wanted = false

local pending_cash = false
local pending_teleport = false
local dirty = true
local ticks = 0
local status = "Ready"

local WALLET = 0x96F2DE61

local function set_status(text: string)
    status = text
    vise.log("spectre_menu: " .. text)
end

local function get_ped()
    local ok, ped = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
    if not ok or not vise.native.handle_valid(ped) then
        return nil
    end
    return ped
end

local function apply_now(ped)
    if god or applied_god then
        local ok = pcall(vise.native.call, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, god)
        if ok then
            applied_god = god
        end
    end

    if infinite_ammo or applied_ammo then
        local ok1 = pcall(vise.native.call, "WEAPON::_SET_PED_INFINITE_AMMO_ALL", "h,b->", ped, infinite_ammo)
        local ok2 = pcall(vise.native.call, "WEAPON::_SET_PED_INFINITE_AMMO_CLIP", "h,b->", ped, infinite_ammo)
        if ok1 and ok2 then
            applied_ammo = infinite_ammo
        end
    end

    if never_wanted or applied_wanted then
        local ok1 = pcall(vise.native.call, "PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", ped, never_wanted)
        local ok2 = true
        if never_wanted then
            ok2 = pcall(vise.native.call, "PLAYER::CLEAR_PLAYER_WANTED_LEVEL", "h->", ped)
        end
        if ok1 and ok2 then
            applied_wanted = never_wanted
        end
    end

    dirty = false
end

local function give_cash(ped)
    local ok, balance = pcall(vise.native.call, "VISE::_ADD_CASH", "u32,i64->i64", WALLET, 10000)
    if ok then
        set_status("Cash added. Wallet: " .. tostring(balance))
    else
        set_status("Cash native unavailable.")
    end
end

local function teleport_to_waypoint(ped)
    local ok_active, active = pcall(vise.native.call, "MAP::IS_WAYPOINT_ACTIVE", "->b")
    if not ok_active or not active then
        set_status("No waypoint set.")
        return
    end

    local ok_pos, x, y, z = pcall(vise.native.call, "MAP::_GET_WAYPOINT_COORDS", "->v3")
    if not ok_pos or (x == 0 and y == 0) then
        set_status("Waypoint coordinates unavailable.")
        return
    end

    if z == 0 then
        local ok_here, _, _, here_z = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
        if ok_here and here_z then
            z = here_z
        end
    end

    local ok_set = pcall(
        vise.native.call,
        "ENTITY::SET_ENTITY_COORDS_NO_OFFSET",
        "h,v3,b,b,b,f32->",
        ped,
        x,
        y,
        z + 1.0,
        false,
        false,
        false,
        0.0
    )
    if ok_set then
        set_status("Teleported to waypoint.")
    else
        set_status("Teleport failed.")
    end
end

vise.on_tick(function()
    if not vise.native.available() then
        return
    end

    if vise.input.just_pressed(MENU_KEY) then
        menu_open = not menu_open
        set_status(menu_open and "Menu open." or "Menu closed.")
    end

    if menu_open then
        if vise.input.just_pressed("NUMPAD1") then
            god = not god
            dirty = true
            set_status("God mode " .. (god and "ON" or "OFF"))
        end
        if vise.input.just_pressed("NUMPAD2") then
            infinite_ammo = not infinite_ammo
            dirty = true
            set_status("Infinite ammo " .. (infinite_ammo and "ON" or "OFF"))
        end
        if vise.input.just_pressed("NUMPAD3") then
            never_wanted = not never_wanted
            dirty = true
            set_status("Never wanted " .. (never_wanted and "ON" or "OFF"))
        end
        if vise.input.just_pressed("NUMPAD4") then
            pending_cash = true
        end
        if vise.input.just_pressed("NUMPAD5") then
            pending_teleport = true
        end
    end

    local ped = get_ped()
    if not ped then
        return
    end

    ticks = ticks + 1
    if dirty or ticks % 30 == 0 then
        apply_now(ped)
    end

    if pending_cash then
        pending_cash = false
        give_cash(ped)
    end

    if pending_teleport then
        pending_teleport = false
        teleport_to_waypoint(ped)
    end
end)

vise.ui.on_hud(function()
    if not menu_open or not vise.ui.available() then
        return
    end

    local x, y, w, h = 30, 120, 350, 230
    vise.ui.draw_rect(x, y, w, h, 0.03, 0.02, 0.06, 0.92, 10.0)
    vise.ui.draw_rect(x, y, 4, h, 0.95, 0.24, 0.55, 1.0, 2.0)

    vise.ui.draw_text(x + 14, y + 8, "SPECTRE MENU", 1.0, 1.0, 1.0, 1.0)
    vise.ui.draw_text(x + 14, y + 28, "Single-player only. F6 closes.", 0.78, 0.76, 0.86, 1.0)

    local row = y + 58
    vise.ui.draw_text(x + 14, row, "[NUMPAD1] God mode: " .. (god and "ON" or "OFF"), 0.92, 0.92, 1.0, 1.0)
    vise.ui.draw_text(x + 14, row + 22, "[NUMPAD2] Infinite ammo: " .. (infinite_ammo and "ON" or "OFF"), 0.92, 0.92, 1.0, 1.0)
    vise.ui.draw_text(x + 14, row + 44, "[NUMPAD3] Never wanted: " .. (never_wanted and "ON" or "OFF"), 0.92, 0.92, 1.0, 1.0)
    vise.ui.draw_text(x + 14, row + 66, "[NUMPAD4] Give $10,000", 0.92, 0.92, 1.0, 1.0)
    vise.ui.draw_text(x + 14, row + 88, "[NUMPAD5] Teleport to waypoint", 0.92, 0.92, 1.0, 1.0)

    vise.ui.draw_text(x + 14, y + h - 24, status, 0.98, 0.56, 0.84, 1.0)
end)

vise.on_unload(function()
    menu_open = false
    god = false
    infinite_ammo = false
    never_wanted = false
    vise.log("spectre_menu: unloaded; restart the game to clear applied effects.")
end)
