-- Spectre Estates v0.16: single-player property mod for LarpCity / VODKA (VISE).
-- Loaded by VISE from <runner>\scripts\spectre_estates.luau.
-- INSERT opens/closes. LEFT/RIGHT switch page, UP/DOWN select, ENTER confirms, BACKSPACE sells/cancels.
-- Curated listings (Homestead-style): choose real interiors in game, save them as models,
-- then attach each model to a chosen building entrance (no random community candidates).
-- Native calls run only inside vise.on_tick; UI draws only inside vise.ui.on_hud.

local MENU_KEY = "INSERT"
local STORAGE_KEY = "spectre_estates_v1"
local NEARBY_RADIUS = 5.0

local WALLET = 0x96F2DE61 -- PATHSET_PLAYER_CURRENCY
local BANK = 0x545AA73A -- PATHSET_PLAYER_CURRENCY_BANK

local MAP_STYLE_FOR_SALE = "estates_for_sale"
local MAP_STYLE_OWNED = "estates_owned"
local MAP_STYLE_VISIT = "estates_visit"
local BLIP_STYLE_SAFEHOUSE = 0xFA79D23F
local PHONE_OVERLAY_TOKEN = 0x53455354

local PRICES = {
    apartment = 120000,
    garage = 25000,
}

local KIND_LABEL = {
    apartment = "Appartamento",
    garage = "Garage",
}

local GameUI = nil
do
    local ok, mod = pcall(require, "game_ui")
    if ok and type(mod) == "table" and type(mod.map) == "table" then
        GameUI = mod
    end
end

local PhoneApp = nil
do
    local ok, mod = pcall(require, "phone_app")
    if ok and type(mod) == "table" and type(mod.create_app) == "function" then
        PhoneApp = mod
    end
end

-- Curated catalog (Homestead-style, filled with chosen properties). Each entry:
-- { id = "...", kind = "apartment"|"garage", name = "...", price = 120000,
--   entrance = { x, y, z }, interior = { x, y, z } or nil,
--   spots = { { x, y, z, heading } } }
-- Community candidate markers were removed: most buildings marked "enterable"
-- only have lobbies, parking, pools, rooftops or are gang hideouts. Instead we
-- capture real interiors in game as reusable models and bind them to curated
-- entrances selected by us.
-- First curated Homestead-style listing: Bayside Apartment 201.
-- Interior captured in game with "Salva interno qui come modello" (20/12/2026).
local BUILTIN: { any } = {
    {
        id = "bayside_201",
        kind = "apartment",
        name = "Bayside Apartment 201",
        price = 120000,
        entrance = { x = -473, y = 1219, z = 0.0 },
        interior = { x = -468.46, y = 1239.57, z = 8.12, heading = 2.45 },
        spots = {},
    },
}

-- Curated inspection spots: houses, villas and apartments to visit in game.
-- Blue map markers only (not for sale, not in the phone app). Tell us which
-- ones look suitable, then we capture their interior and turn them into curated
-- listings. Coordinates are approximate exterior pins from public community maps.
-- Removed after in-game checks: Archipelago Apartments N/S (hotel: only reception,
-- rooftop and pool accessible), Parlor/Venture (gang/story locations), La Vilette
-- (hotel), The Zaffre (parking only), Heathcliff Heights (lobby/pool/roof only),
-- Starfish Island - Vercetti Estate (interior doors locked: exteriors only),
-- Luxx Artemis Heights (only the exterior penthouse terrace is accessible),
-- Pegassi Residences East/North and South towers (only parking, hotel lobby,
-- rooftop bar/pool: no accessible apartment interior).
-- Peacock Estates - Gil's Mansion (interiors exist only during the Safe Word
-- story mission, not accessible in free roam).
-- Leaf Links: only the golf course/island is accessible (no mansion interior).
-- Tallaloko: pin lands in the middle of the lake / resort not accessible as a home.
local VISIT_SPOTS: { any } = {}

local DEV_ACTIONS = {
    "Nuovo appartamento qui",
    "Nuovo garage qui",
    "Imposta ingresso qui (selezionato)",
    "Imposta interno qui (selezionato)",
    "Aggiungi posto auto qui (garage)",
    "Elimina immobile (selezionato)",
    "Scrivi catalogo nel log",
    "Salva interno qui come modello",
    "Assegna ultimo modello (selezionato)",
}

local function clamp(value: number, lo: number, hi: number): number
    if value < lo then
        return lo
    end
    if value > hi then
        return hi
    end
    return value
end

local function fmt_money(value: number): string
    local out = tostring(math.max(0, math.floor(value + 0.5)))
    while true do
        local replaced, count = out:gsub("^(-?%d+)(%d%d%d)", "%1.%2")
        out = replaced
        if count == 0 then
            break
        end
    end
    return "$" .. out
end

local state = { custom = {}, owned = {}, models = {}, next_custom = 1 }

local menu_open = false
local tab = 1 -- 1 = IMMOBILI, 2 = SVILUPPO
local prop_index = 1
local dev_index = 1
local confirm: { action: string, id: string, price: number, name: string }? = nil
local status = "Pronto."
local catalog: { any } = {}
local nearby_kind = ""
local nearby_id = ""
local nearby_name = ""
local nearby_sub = ""
local bank_cache = -1
local wallet_cache = -1
local ticks = 0
local map_style_sale: number? = nil
local map_style_owned: number? = nil
local map_style_visit: number? = nil
local blip_handles: { [string]: number } = {}
local markers_dirty = true
local markers_retry_at = 0
local map_text_ok = true
local map_warned = false
local phone_view_open = false
local phone_tile_id: number? = nil
local phone_tile_retry_at = 0
local phone_tile_warned = false
local phone_selected_key = ""
local phone_index = 1
local phone_status_msg = ""
local phone_status_ok = false
local phone_status_until = 0
local phone_app_inst: any = nil

local function set_status(text: string)
    status = text
    vise.log("spectre_estates: " .. text)
end

local function copy_coords(source: { any }): { any }
    return { x = source.x, y = source.y, z = source.z }
end

local function save_state(): boolean
    local ok, result = pcall(vise.storage.set, STORAGE_KEY, state)
    if not ok or result == false then
        vise.log("spectre_estates: salvataggio non riuscito")
        return false
    end
    return true
end

local function load_state()
    local ok, raw = pcall(vise.storage.get, STORAGE_KEY)
    if not ok or type(raw) ~= "table" then
        return
    end
    if type(raw.custom) == "table" then
        state.custom = raw.custom
    end
    if type(raw.owned) == "table" then
        state.owned = raw.owned
    end
    if type(raw.models) == "table" then
        state.models = raw.models
    end
    if type(raw.next_custom) == "number" then
        state.next_custom = math.max(1, math.floor(raw.next_custom))
    end
end

local function rebuild_catalog()
    local list: { any } = {}
    for _, p in ipairs(BUILTIN) do
        list[#list + 1] = {
            id = p.id,
            kind = p.kind,
            name = p.name,
            price = p.price,
            entrance = p.entrance,
            interior = p.interior,
            spots = p.spots or {},
            custom = false,
        }
    end
    for _, p in ipairs(state.custom) do
        list[#list + 1] = {
            id = p.id,
            kind = p.kind,
            name = p.name,
            price = p.price,
            entrance = p.entrance,
            interior = p.interior,
            spots = p.spots or {},
            custom = true,
            source = p,
        }
    end
    catalog = list
    if #catalog > 0 then
        prop_index = clamp(prop_index, 1, #catalog)
    else
        prop_index = 1
    end
end

local function find_property(id: string): any?
    for _, p in ipairs(catalog) do
        if p.id == id then
            return p
        end
    end
    return nil
end

local function selected_property(): any?
    return catalog[prop_index]
end

local function get_ped()
    local ok, ped = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
    if not ok or not vise.native.handle_valid(ped) then
        return nil
    end
    return ped
end

local function get_vehicle(ped)
    local ok, veh = pcall(vise.native.call, "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
    if ok and vise.native.handle_valid(veh) then
        return veh
    end
    return nil
end

local function entity_pose(entity): { any }?
    local ok, x, y, z = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", entity, true)
    if not ok or type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then
        return nil
    end
    local heading = 0.0
    local ok_h, h = pcall(vise.native.call, "ENTITY::GET_ENTITY_HEADING", "h->f32", entity)
    if ok_h and type(h) == "number" then
        heading = h
    end
    return { x = x, y = y, z = z, heading = heading }
end

local function ped_pose(): { any }?
    local ped = get_ped()
    if not ped then
        return nil
    end
    return entity_pose(ped)
end

local function cash_call(bucket: number, delta: number): number
    local ok, balance = pcall(vise.native.call, "VISE::_ADD_CASH", "u32,i64->i64", bucket, delta)
    if ok and type(balance) == "number" then
        return balance
    end
    return -1
end

local function read_cash(bucket: number): number
    return cash_call(bucket, 0)
end

local function refresh_cash_cache()
    bank_cache = read_cash(BANK)
    wallet_cache = read_cash(WALLET)
end

local function pay(amount: number): (boolean, string)
    local bank = read_cash(BANK)
    if bank >= amount then
        local after = cash_call(BANK, -amount)
        if after >= 0 then
            return true, "Banca"
        end
        return false, "addebito in Banca non riuscito"
    end

    local wallet = read_cash(WALLET)
    if wallet >= amount then
        local after = cash_call(WALLET, -amount)
        if after >= 0 then
            return true, "Portafoglio"
        end
        return false, "addebito dal Portafoglio non riuscito"
    end

    return false,
        "fondi insufficienti (Banca " .. fmt_money(math.max(0, bank)) .. ", Portafoglio " .. fmt_money(math.max(0, wallet)) .. ")"
end

local function refund(amount: number, source: string): (boolean, string)
    local bucket = BANK
    local where = "Banca"
    if source == "Portafoglio" then
        bucket = WALLET
        where = "Portafoglio"
    end
    local after = cash_call(bucket, amount)
    if after >= 0 then
        return true, where
    end
    local fallback_bucket = if bucket == BANK then WALLET else BANK
    local fallback_where = if bucket == BANK then "Portafoglio" else "Banca"
    local after2 = cash_call(fallback_bucket, amount)
    if after2 >= 0 then
        return true, fallback_where
    end
    return false, ""
end

local function buy_property(p)
    local ok, source_or_error = pay(p.price)
    if not ok then
        set_status("Acquisto non riuscito: " .. source_or_error .. ".")
        return
    end
    local source = source_or_error
    state.owned[p.id] = true
    if not save_state() then
        state.owned[p.id] = nil
        refund(p.price, source)
        set_status("Salvataggio non riuscito: acquisto annullato.")
        return
    end
    refresh_cash_cache()
    markers_dirty = true
    set_status("Acquistato: " .. p.name .. " (" .. fmt_money(p.price) .. ", " .. source .. ").")
end

local function sell_property(p)
    if not state.owned[p.id] then
        set_status("Non possiedi questo immobile.")
        return
    end
    state.owned[p.id] = nil
    if not save_state() then
        state.owned[p.id] = true
        set_status("Salvataggio non riuscito: vendita annullata.")
        return
    end
    local ok, where = refund(p.price, "Banca")
    if not ok then
        set_status("Venduto: " .. p.name .. ", ma rimborso non riuscito.")
        return
    end
    refresh_cash_cache()
    markers_dirty = true
    set_status("Venduto: " .. p.name .. " (+" .. fmt_money(p.price) .. " in " .. where .. ").")
end

local function warp_to(p)
    local ped = get_ped()
    if not ped then
        set_status("Giocatore non disponibile.")
        return
    end
    if get_vehicle(ped) then
        set_status("Scendi dal veicolo per usare il teletrasporto.")
        return
    end
    local target = p.interior or p.entrance
    if type(target) ~= "table" or type(target.x) ~= "number" then
        set_status("Destinazione non valida.")
        return
    end
    local ok = pcall(
        vise.native.call,
        "ENTITY::SET_ENTITY_COORDS_NO_OFFSET",
        "h,v3,b,b,b,f32->",
        ped,
        target.x,
        target.y,
        target.z,
        false,
        false,
        false,
        0.0
    )
    if ok then
        if target.heading ~= nil then
            pcall(vise.native.call, "ENTITY::SET_ENTITY_HEADING", "h,f32->", ped, tonumber(target.heading) or 0.0)
        end
        local suffix = if p.interior then "" else " (ingresso)"
        set_status("Teletrasportato: " .. p.name .. suffix .. ".")
    else
        set_status("Teletrasporto non riuscito.")
    end
end

local function create_property(kind: string)
    local pose = ped_pose()
    if not pose then
        set_status("Giocatore non disponibile.")
        return
    end
    local n = state.next_custom
    state.next_custom = n + 1
    local id = "custom_" .. n
    local name = KIND_LABEL[kind] .. " " .. n
    local price = PRICES[kind]
    local record = {
        id = id,
        kind = kind,
        name = name,
        price = price,
        entrance = { x = pose.x, y = pose.y, z = pose.z },
        interior = nil,
        spots = {},
    }
    state.custom[#state.custom + 1] = record
    if not save_state() then
        state.custom[#state.custom] = nil
        state.next_custom = n
        set_status("Salvataggio non riuscito.")
        return
    end
    rebuild_catalog()
    prop_index = #catalog
    markers_dirty = true
    set_status("Creato: " .. name .. " (" .. fmt_money(price) .. "). Ora registra l'interno.")
end

local function set_entrance_here()
    local p = selected_property()
    if not p then
        set_status("Nessun immobile selezionato.")
        return
    end
    if not p.custom then
        set_status("Gli immobili del catalogo base non si modificano qui.")
        return
    end
    local pose = ped_pose()
    if not pose then
        set_status("Giocatore non disponibile.")
        return
    end
    local target = p.source
    local old = target.entrance
    target.entrance = { x = pose.x, y = pose.y, z = pose.z }
    if not save_state() then
        target.entrance = old
        rebuild_catalog()
        set_status("Salvataggio non riuscito.")
        return
    end
    rebuild_catalog()
    markers_dirty = true
    set_status("Ingresso aggiornato: " .. p.name .. ".")
end

local function set_interior_here()
    local p = selected_property()
    if not p then
        set_status("Nessun immobile selezionato.")
        return
    end
    if not p.custom then
        set_status("Gli immobili del catalogo base non si modificano qui.")
        return
    end
    local pose = ped_pose()
    if not pose then
        set_status("Giocatore non disponibile.")
        return
    end
    local target = p.source
    local old = target.interior
    target.interior = { x = pose.x, y = pose.y, z = pose.z, heading = pose.heading }
    if not save_state() then
        target.interior = old
        rebuild_catalog()
        set_status("Salvataggio non riuscito.")
        return
    end
    rebuild_catalog()
    set_status("Interno aggiornato: " .. p.name .. ".")
end

local function add_parking_spot()
    local p = selected_property()
    if not p then
        set_status("Nessun immobile selezionato.")
        return
    end
    if not p.custom then
        set_status("Gli immobili del catalogo base non si modificano qui.")
        return
    end
    if p.kind ~= "garage" then
        set_status("Il selezionato non e un garage.")
        return
    end
    local ped = get_ped()
    if not ped then
        set_status("Giocatore non disponibile.")
        return
    end
    local entity = get_vehicle(ped) or ped
    local pose = entity_pose(entity)
    if not pose then
        set_status("Posizione non disponibile.")
        return
    end
    local target = p.source
    target.spots = target.spots or {}
    target.spots[#target.spots + 1] = { x = pose.x, y = pose.y, z = pose.z, heading = pose.heading }
    if not save_state() then
        target.spots[#target.spots] = nil
        rebuild_catalog()
        set_status("Salvataggio non riuscito.")
        return
    end
    rebuild_catalog()
    set_status("Posto auto aggiunto a " .. p.name .. " (" .. tostring(#target.spots) .. ").")
end

local function delete_custom_property(id: string)
    local p = find_property(id)
    if not p then
        set_status("Immobile non trovato.")
        return
    end
    if not p.custom then
        set_status("Gli immobili del catalogo base non si eliminano.")
        return
    end
    local removed_index = nil
    for i, item in ipairs(state.custom) do
        if item.id == id then
            removed_index = i
            break
        end
    end
    if not removed_index then
        return
    end
    local record = table.remove(state.custom, removed_index)
    local was_owned = state.owned[id]
    state.owned[id] = nil
    if not save_state() then
        table.insert(state.custom, removed_index, record)
        if was_owned ~= nil then
            state.owned[id] = was_owned
        end
        rebuild_catalog()
        set_status("Salvataggio non riuscito.")
        return
    end
    rebuild_catalog()
    markers_dirty = true
    set_status("Eliminato: " .. p.name .. ".")
end

local function log_catalog()
    vise.log("spectre_estates: catalogo (" .. tostring(#catalog) .. " immobili)")
    for i, p in ipairs(catalog) do
        local e = p.entrance or {}
        local it = p.interior
        local spot_count = if type(p.spots) == "table" then #p.spots else 0
        vise.log(
            string.format(
                "spectre_estates: %d|%s|%s|%s|%d|%.2f,%.2f,%.2f|%s|spots=%d|owned=%s",
                i,
                tostring(p.id),
                tostring(p.kind),
                tostring(p.name),
                math.floor(tonumber(p.price) or 0),
                tonumber(e.x) or 0,
                tonumber(e.y) or 0,
                tonumber(e.z) or 0,
                if it and type(it.x) == "number" then string.format("%.2f,%.2f,%.2f", it.x, it.y, it.z) else "-",
                spot_count,
                if state.owned[p.id] then "yes" else "no"
            )
        )
    end
    set_status("Catalogo scritto nel log (" .. tostring(#catalog) .. ").")
end

local function save_interior_model()
    local pose = ped_pose()
    if not pose then
        set_status("Giocatore non disponibile.")
        return
    end
    state.models = state.models or {}
    local n = #state.models + 1
    local id = "model_" .. n
    local record = {
        id = id,
        name = "Interno " .. n,
        interior = { x = pose.x, y = pose.y, z = pose.z },
        heading = pose.heading,
    }
    state.models[#state.models + 1] = record
    if not save_state() then
        state.models[#state.models] = nil
        set_status("Salvataggio non riuscito.")
        return
    end
    vise.log(
        string.format(
            "spectre_estates: modello interno %s|%s|%.2f,%.2f,%.2f|heading=%.2f",
            id,
            record.name,
            pose.x,
            pose.y,
            pose.z,
            pose.heading
        )
    )
    set_status(string.format("Modello interno salvato: %s a %.1f, %.1f, %.1f.", record.name, pose.x, pose.y, pose.z))
end

local function assign_last_model()
    local p = selected_property()
    if not p then
        set_status("Nessun immobile selezionato.")
        return
    end
    if not p.custom then
        set_status("Gli immobili del catalogo base non si modificano qui.")
        return
    end
    if not state.models or #state.models == 0 then
        set_status("Nessun modello interno salvato.")
        return
    end
    local model = state.models[#state.models]
    local mi = model and model.interior
    if type(mi) ~= "table" or type(mi.x) ~= "number" then
        set_status("Modello interno non valido.")
        return
    end
    local target = p.source
    local old = target.interior
    target.interior = { x = mi.x, y = mi.y, z = mi.z, heading = model.heading }
    if not save_state() then
        target.interior = old
        rebuild_catalog()
        set_status("Salvataggio non riuscito.")
        return
    end
    rebuild_catalog()
    set_status("Interno assegnato: " .. p.name .. " <- " .. tostring(model.name) .. ".")
end

local function run_dev_action(index: number)
    if index == 1 then
        create_property("apartment")
    elseif index == 2 then
        create_property("garage")
    elseif index == 3 then
        set_entrance_here()
    elseif index == 4 then
        set_interior_here()
    elseif index == 5 then
        add_parking_spot()
    elseif index == 6 then
        local p = selected_property()
        if not p then
            set_status("Nessun immobile selezionato.")
        elseif not p.custom then
            set_status("Gli immobili del catalogo base non si eliminano.")
        else
            confirm = { action = "delete", id = p.id, price = p.price, name = p.name }
        end
    elseif index == 7 then
        log_catalog()
    elseif index == 8 then
        save_interior_model()
    elseif index == 9 then
        assign_last_model()
    end
end

local function property_near_xy(x: number, y: number, radius: number): boolean
    local r2 = radius * radius
    for _, p in ipairs(catalog) do
        local e = p.entrance
        if type(e) == "table" and type(e.x) == "number" and type(e.y) == "number" then
            local dx = e.x - x
            local dy = e.y - y
            if dx * dx + dy * dy <= r2 then
                return true
            end
        end
    end
    return false
end

local function update_nearby(ped)
    nearby_kind, nearby_id, nearby_name, nearby_sub = "", "", "", ""
    local pose = entity_pose(ped)
    if not pose then
        return
    end
    local best = nil
    local best_dist = NEARBY_RADIUS * NEARBY_RADIUS
    for _, p in ipairs(catalog) do
        local e = p.entrance
        if type(e) == "table" and type(e.x) == "number" and type(e.y) == "number" then
            local dx = pose.x - e.x
            local dy = pose.y - e.y
            local dist = dx * dx + dy * dy
            if dist < best_dist then
                best_dist = dist
                best = p
            end
        end
    end
    if best then
        nearby_kind = "property"
        nearby_id = best.id
        nearby_name = best.name
        if state.owned[best.id] then
            nearby_sub = "Proprieta tua - INSERT per aprire"
        else
            nearby_sub = fmt_money(best.price) .. " - INSERT per aprire e comprare"
        end
    end
end

local function refresh_map_markers()
    if not markers_dirty then
        return
    end
    if GameUI == nil then
        markers_dirty = false
        return
    end
    local map = GameUI.map
    if type(map.style) ~= "function" or type(map.blip) ~= "function" then
        markers_dirty = false
        return
    end

    if map_style_sale == nil or map_style_owned == nil or map_style_visit == nil then
        local sale, sale_err = map.style(MAP_STYLE_FOR_SALE, {
            parent = BLIP_STYLE_SAFEHOUSE,
            sprite_color = 0xF5C451,
            frame_color = 0x2A1F0A,
        })
        local owned, owned_err = map.style(MAP_STYLE_OWNED, {
            parent = BLIP_STYLE_SAFEHOUSE,
            sprite_color = 0x58D68D,
            frame_color = 0x0E2A1A,
        })
        local visit, visit_err = map.style(MAP_STYLE_VISIT, {
            parent = BLIP_STYLE_SAFEHOUSE,
            sprite_color = 0x59B7FF,
            frame_color = 0x0C2338,
        })
        if sale and owned and visit then
            map_style_sale = sale
            map_style_owned = owned
            map_style_visit = visit
        else
            map_style_sale = nil
            map_style_owned = nil
            map_style_visit = nil
            markers_dirty = false
            markers_retry_at = ticks + 300
            if not map_warned then
                map_warned = true
                vise.log("spectre_estates: stili mappa non disponibili (" .. tostring(sale_err or owned_err or visit_err) .. ")")
            end
            return
        end
    end

    for _, blip_id in pairs(blip_handles) do
        pcall(map.remove_blip, blip_id)
    end
    blip_handles = {}

    local failures = 0
    local function place_blip(key: string, coords: { any }, style: number?, label: string)
        local made: number? = nil
        if map_text_ok then
            local id, err = map.blip(coords, { style = style, text = label })
            if id then
                made = id
            else
                map_text_ok = false
                if err then
                    vise.log("spectre_estates: etichette mappa non disponibili (" .. tostring(err) .. ")")
                end
            end
        end
        if made == nil then
            local id = map.blip(coords, { style = style })
            made = id
        end
        if made then
            blip_handles[key] = made
        else
            failures = failures + 1
        end
    end

    for _, p in ipairs(catalog) do
        local e = p.entrance
        if type(e) == "table" and type(e.x) == "number" and type(e.y) == "number" and type(e.z) == "number" then
            local owned = state.owned[p.id] == true
            local style = if owned then map_style_owned else map_style_sale
            local label = if owned then p.name .. " - Tua" else p.name .. " - " .. fmt_money(p.price)
            place_blip(p.id, { x = e.x, y = e.y, z = e.z }, style, label)
        end
    end

    for _, spot in ipairs(VISIT_SPOTS) do
        place_blip("visit:" .. spot.id, { x = spot.x, y = spot.y, z = 0.0 }, map_style_visit, "Visita: " .. spot.name .. " (" .. spot.kind .. ")")
    end

    markers_dirty = false
    if failures > 0 then
        markers_retry_at = ticks + 300
        if not map_warned then
            map_warned = true
            vise.log("spectre_estates: marker mappa non creati (" .. tostring(failures) .. ")")
        end
    else
        map_warned = false
        markers_retry_at = 0
    end
end

-- ----- Phone app "Estates" (VISE 0.9.0 PhoneApp) -----

local PHONE_TITLE = "Estates"
local PHONE_ICON_PATH = "examples/ui_kit_examples/icon_pin.png"
local PHONE_PALETTES = {
    { sky = { 0.94, 0.58, 0.36 }, ground = { 0.10, 0.08, 0.13 }, building = { 0.16, 0.13, 0.20 }, accent = { 1.0, 0.86, 0.52 } },
    { sky = { 0.26, 0.43, 0.70 }, ground = { 0.06, 0.08, 0.14 }, building = { 0.11, 0.13, 0.22 }, accent = { 0.64, 0.84, 1.0 } },
    { sky = { 0.20, 0.52, 0.53 }, ground = { 0.05, 0.10, 0.12 }, building = { 0.10, 0.16, 0.19 }, accent = { 0.56, 0.90, 0.80 } },
    { sky = { 0.50, 0.34, 0.64 }, ground = { 0.09, 0.06, 0.14 }, building = { 0.14, 0.10, 0.21 }, accent = { 0.86, 0.76, 1.0 } },
}

local function phone_hash(text: string): number
    local h = 7
    for i = 1, #text do
        h = (h * 31 + string.byte(text, i)) % 1000003
    end
    return h
end

local function phone_entries(): { any }
    local list: { any } = {}
    for _, p in ipairs(catalog) do
        local e = p.entrance or {}
        list[#list + 1] = {
            key = "prop:" .. tostring(p.id),
            name = tostring(p.name or p.id),
            kind = tostring(p.kind or "apartment"),
            price = tonumber(p.price) or 0,
            coords = { x = tonumber(e.x) or 0.0, y = tonumber(e.y) or 0.0, z = tonumber(e.z) or 0.0 },
            owned = state.owned[p.id] == true,
            custom = p.custom == true,
            registered = true,
            note = if state.owned[p.id] then "Proprieta tua" else "In vendita",
        }
    end
    return list
end

local function phone_sync_index(entries: { any })
    if #entries == 0 then
        phone_index = 1
        phone_selected_key = ""
        return
    end
    if phone_selected_key ~= "" then
        for i, e in ipairs(entries) do
            if e.key == phone_selected_key then
                phone_index = i
                return
            end
        end
    end
    phone_index = clamp(phone_index, 1, #entries)
    phone_selected_key = entries[phone_index].key
end

local function set_phone_overlay(active: boolean)
    if type(vise.gameui) ~= "table" or type(vise.gameui.phone) ~= "table" then
        return
    end
    local fn = vise.gameui.phone.overlay_set
    if type(fn) ~= "function" then
        return
    end
    local label = if active then PHONE_TITLE else nil
    pcall(fn, PHONE_OVERLAY_TOKEN, active, label)
end

local function close_phone_view(reason: string?)
    if not phone_view_open then
        return
    end
    phone_view_open = false
    if phone_app_inst ~= nil then
        phone_app_inst.visible = false
    end
    set_phone_overlay(false)
    if reason and reason ~= "" then
        vise.log("spectre_estates: app Estates chiusa (" .. reason .. ").")
    else
        vise.log("spectre_estates: app Estates chiusa.")
    end
end

local function ensure_phone_app(): any
    if phone_app_inst ~= nil or PhoneApp == nil or type(PhoneApp.create_app) ~= "function" then
        return phone_app_inst
    end
    local ok, inst = pcall(PhoneApp.create_app, {
        id = "spectre_estates_app",
        title = PHONE_TITLE,
        subtitle = "Appartamenti",
        theme = {
            bg = { 0.035, 0.03, 0.045, 0.94 },
            header_bg = { 0.08, 0.065, 0.11, 0.96 },
            accent = { 0.96, 0.78, 0.36, 1.0 },
            row_bg = { 0.12, 0.10, 0.16, 0.90 },
            row_selected = { 0.25, 0.19, 0.10, 0.95 },
            text = { 0.96, 0.94, 0.88, 1.0 },
            muted = { 0.68, 0.66, 0.60, 1.0 },
            danger = { 0.90, 0.40, 0.40, 1.0 },
            border = { 1.0, 1.0, 1.0, 0.16 },
        },
        rows = {},
        on_back = function()
            close_phone_view("back")
        end,
    })
    if ok and type(inst) == "table" then
        phone_app_inst = inst
        phone_app_inst.visible = false
    end
    return phone_app_inst
end

local function open_phone_view(tileId: any)
    if PhoneApp == nil then
        return
    end
    ensure_phone_app()
    phone_view_open = true
    phone_status_msg = ""
    phone_status_ok = false
    phone_status_until = 0
    local entries = phone_entries()
    phone_sync_index(entries)
    if phone_app_inst ~= nil then
        phone_app_inst.visible = true
    end
    set_phone_overlay(true)
    vise.log("spectre_estates: app Estates aperta (tile=" .. tostring(tileId) .. ").")
end

local function ensure_phone_tile()
    if phone_tile_id ~= nil or PhoneApp == nil then
        return
    end
    if ticks < phone_tile_retry_at then
        return
    end
    phone_tile_retry_at = ticks + 300
    local onOpen = function(tileId: any)
        open_phone_view(tileId)
    end
    local id: any = nil
    local err: any = nil
    if GameUI ~= nil and type(GameUI.phone) == "table" and type(GameUI.phone.app) == "function" then
        local ok, resId, resErr = pcall(GameUI.phone.app, {
            id = "spectre_estates",
            label = PHONE_TITLE,
            icon_path = PHONE_ICON_PATH,
            on_open = onOpen,
        })
        if ok then
            id = resId
            err = resErr
        else
            err = resId
        end
    elseif type(PhoneApp.register_home) == "function" then
        local ok, resId, resErr = pcall(PhoneApp.register_home, {
            id = "spectre_estates",
            label = PHONE_TITLE,
            icon_path = PHONE_ICON_PATH,
            on_open = onOpen,
        })
        if ok then
            id = resId
            err = resErr
        else
            err = resId
        end
    end
    if type(id) == "number" then
        phone_tile_id = id
        vise.log("spectre_estates: app telefono registrata (tile=" .. tostring(id) .. ").")
    elseif not phone_tile_warned then
        phone_tile_warned = true
        vise.log("spectre_estates: app telefono non disponibile (" .. tostring(err) .. ").")
    end
end

local function phone_text_width(text: string): number
    if type(vise.ui) == "table" and type(vise.ui.measure_text) == "function" then
        local ok, w = pcall(vise.ui.measure_text, text)
        if ok and type(w) == "number" and w > 0 then
            return w
        end
    end
    return #text * 6.0
end

local function phone_fit_text(text: string, maxW: number): string
    if phone_text_width(text) <= maxW then
        return text
    end
    local out = text
    while #out > 1 and phone_text_width(out .. "...") > maxW do
        out = string.sub(out, 1, #out - 1)
    end
    return out .. "..."
end

local function phone_wrap_text(text: string, maxW: number, maxLines: number): { string }
    local lines: { string } = {}
    local current = ""
    for word in string.gmatch(text, "%S+") do
        local candidate = if current == "" then word else current .. " " .. word
        if phone_text_width(candidate) <= maxW or current == "" then
            current = candidate
        else
            lines[#lines + 1] = current
            current = word
            if #lines >= maxLines then
                break
            end
        end
    end
    if #lines < maxLines and current ~= "" then
        lines[#lines + 1] = current
    end
    if #lines == 0 then
        lines[1] = ""
    end
    lines[#lines] = phone_fit_text(lines[#lines], maxW)
    return lines
end

local function phone_key_pressed(key: string, padKey: string): boolean
    if vise.input.just_pressed(key) then
        return true
    end
    if type(vise.input.pad_just_pressed) == "function" then
        local ok, res = pcall(vise.input.pad_just_pressed, padKey)
        return ok and res == true
    end
    return false
end

local function phone_set_destination(entry: any)
    if not entry then
        return
    end
    local coords = entry.coords or {}
    local x = tonumber(coords.x)
    local y = tonumber(coords.y)
    local z = tonumber(coords.z) or 0.0
    if x == nil or y == nil then
        phone_status_msg = "Coordinate non valide."
        phone_status_ok = false
        phone_status_until = ticks + 300
        return
    end
    local setOk = false
    local errText = ""
    if GameUI ~= nil and type(GameUI.map) == "table" and type(GameUI.map.destination) == "table" and type(GameUI.map.destination.set_coords) == "function" then
        local okCall, res, err = pcall(GameUI.map.destination.set_coords, { x = x, y = y, z = z })
        if okCall and res == true then
            setOk = true
        else
            errText = tostring(if okCall then err else res)
        end
    end
    if not setOk then
        local okCall = pcall(vise.native.call, "HUD::_SET_NEW_WAYPOINT_AT_COORD", "f32,f32,f32,i32->", x, y, z, 0)
        setOk = okCall
        if not okCall then
            errText = "GPS non disponibile"
        end
    end
    if setOk then
        phone_status_msg = "Destinazione impostata: " .. entry.name
        phone_status_ok = true
        vise.log("spectre_estates: destinazione impostata: " .. entry.name)
    else
        phone_status_msg = "Impossibile impostare la destinazione."
        phone_status_ok = false
        vise.log("spectre_estates: destinazione non impostata (" .. tostring(errText) .. ").")
    end
    phone_status_until = ticks + 300
end

local function handle_phone_input()
    local entries = phone_entries()
    if #entries == 0 then
        if phone_key_pressed("BACKSPACE", "B") or phone_key_pressed("ESC", "B") then
            close_phone_view("back")
        end
        return
    end
    phone_sync_index(entries)
    if phone_key_pressed("LEFT", "DPAD_LEFT") then
        phone_index = phone_index - 1
        if phone_index < 1 then
            phone_index = #entries
        end
        phone_selected_key = entries[phone_index].key
        phone_status_msg = ""
    elseif phone_key_pressed("RIGHT", "DPAD_RIGHT") then
        phone_index = phone_index + 1
        if phone_index > #entries then
            phone_index = 1
        end
        phone_selected_key = entries[phone_index].key
        phone_status_msg = ""
    elseif phone_key_pressed("ENTER", "A") then
        phone_set_destination(entries[phone_index])
    elseif phone_key_pressed("BACKSPACE", "B") or phone_key_pressed("ESC", "B") then
        close_phone_view("back")
    end
end

local function phone_draw_photo(entry: any, x: number, y: number, w: number, h: number, total: number)
    if type(entry.photo) == "string" and entry.photo ~= "" and type(vise.ui.draw_image) == "function" then
        local okImg, drawnImg = pcall(vise.ui.draw_image, entry.photo, x, y, w, h, 1.0, 1.0, 1.0, 1.0)
        if okImg and drawnImg then
            return
        end
    end
    local palette = PHONE_PALETTES[(phone_hash(entry.key) % #PHONE_PALETTES) + 1]
    local seed = phone_hash(entry.name .. entry.key)
    local function rnd(n: number): number
        seed = (seed * 37 + 17) % 100003
        return seed % n
    end
    vise.ui.draw_rect(x, y, w, h, palette.sky[1], palette.sky[2], palette.sky[3], 1.0, 6.0)
    vise.ui.draw_rect(x + w * 0.72, y + h * 0.12, w * 0.13, w * 0.13, palette.accent[1], palette.accent[2], palette.accent[3], 0.55, 4.0)
    vise.ui.draw_rect(x, y + h * 0.74, w, h * 0.26, palette.ground[1], palette.ground[2], palette.ground[3], 1.0, 4.0)
    local baseY = y + h * 0.74
    local specs = {
        { 0.07, 0.23, 0.36 },
        { 0.36, 0.29, 0.58 },
        { 0.70, 0.20, 0.44 },
    }
    for i, spec in ipairs(specs) do
        local bx0 = x + w * spec[1] + (rnd(5) - 2) * 1.2
        local bw0 = w * spec[2]
        local bh0 = h * spec[3] + (rnd(7) - 3) * 1.0
        local by0 = baseY - bh0
        vise.ui.draw_rect(bx0, by0, bw0, bh0, palette.building[1], palette.building[2], palette.building[3], 0.98, 2.0)
        vise.ui.draw_rect(bx0, by0, bw0, 2.0, palette.accent[1], palette.accent[2], palette.accent[3], 0.55, 0.0)
        for r = 0, 2 do
            for c = 0, 1 do
                if ((r + c + i + rnd(3)) % 5) ~= 0 then
                    vise.ui.draw_rect(
                        bx0 + bw0 * (0.20 + c * 0.42),
                        by0 + bh0 * (0.14 + r * 0.24),
                        math.max(2.0, bw0 * 0.16),
                        math.max(2.0, bh0 * 0.09),
                        palette.accent[1],
                        palette.accent[2],
                        palette.accent[3],
                        0.78,
                        0.5
                    )
                end
            end
        end
    end
    local tag = if entry.owned then "TUA" else "IN VENDITA"
    vise.ui.draw_rect(x + 6, y + 6, 80, 16, 0.03, 0.03, 0.04, 0.72, 6.0)
    vise.ui.draw_text(x + 11, y + 9, tag, palette.accent[1], palette.accent[2], palette.accent[3], 1.0)
    vise.ui.draw_text(x + w - 90, y + h - 16, "FOTO IN ARRIVO", 1.0, 1.0, 1.0, 0.55)
    vise.ui.draw_rect(x + 4, y + h / 2 - 12, 20, 24, 0.02, 0.02, 0.03, 0.66, 5.0)
    vise.ui.draw_text(x + 11, y + h / 2 - 8, "<", 1.0, 0.96, 0.86, 1.0)
    vise.ui.draw_rect(x + w - 24, y + h / 2 - 12, 20, 24, 0.02, 0.02, 0.03, 0.66, 5.0)
    vise.ui.draw_text(x + w - 17, y + h / 2 - 8, ">", 1.0, 0.96, 0.86, 1.0)
    local counter = tostring(phone_index) .. "/" .. tostring(total)
    vise.ui.draw_text(x + w / 2 - 12, y + h - 16, counter, 0.94, 0.92, 0.86, 0.85)
end

local function draw_phone_body(bx: number, by: number, bw: number, bh: number)
    local entries = phone_entries()
    if #entries == 0 then
        vise.ui.draw_text(bx + 4, by + 10, "Nessun immobile disponibile.", 0.92, 0.90, 0.84, 1.0)
        vise.ui.draw_text(bx + 4, by + 30, "Registra un immobile dal menu INSERT.", 0.64, 0.62, 0.56, 1.0)
        return
    end
    phone_sync_index(entries)
    local entry = entries[phone_index]
    local photoH = math.min(96.0, math.max(72.0, bh * 0.28))
    phone_draw_photo(entry, bx, by, bw, photoH, #entries)
    local y = by + photoH + 8
    local lines = phone_wrap_text(entry.name, bw - 4, 2)
    for i, line in ipairs(lines) do
        vise.ui.draw_text(bx + 2, y + (i - 1) * 15, line, 1.0, 0.96, 0.88, 1.0)
    end
    y = y + #lines * 15 + 2
    local kindText = KIND_LABEL[entry.kind] or tostring(entry.kind)
    vise.ui.draw_text(bx + 2, y, kindText .. "  -  " .. tostring(entry.note), 0.68, 0.66, 0.60, 1.0)
    y = y + 17
    local priceText = "Prezzo: " .. fmt_money(entry.price)
    if entry.owned then
        priceText = "Proprieta tua  -  valore " .. fmt_money(entry.price)
    end
    vise.ui.draw_text(bx + 2, y, priceText, 0.96, 0.82, 0.48, 1.0)
    y = y + 17
    if phone_status_msg ~= "" and ticks <= phone_status_until then
        local msgLines = phone_wrap_text(phone_status_msg, bw - 4, 2)
        local sy = by + bh - 82
        for i, line in ipairs(msgLines) do
            if phone_status_ok then
                vise.ui.draw_text(bx + 2, sy + (i - 1) * 14, line, 0.55, 0.88, 0.62, 1.0)
            else
                vise.ui.draw_text(bx + 2, sy + (i - 1) * 14, line, 0.94, 0.46, 0.46, 1.0)
            end
        end
    end
    local btnY = by + bh - 36
    vise.ui.draw_text(bx + 2, btnY - 16, "SX/DX cambia immobile", 0.54, 0.52, 0.48, 1.0)
    vise.ui.draw_rect(bx + 2, btnY, bw - 4, 32, 0.96, 0.78, 0.36, 1.0, 8.0)
    local label = "IMPOSTA DESTINAZIONE"
    local lw = phone_text_width(label)
    vise.ui.draw_text(bx + math.max(2, (bw - lw) / 2), btnY + 9, label, 0.07, 0.06, 0.05, 1.0)
end

load_state()
rebuild_catalog()

vise.on_tick(function(dt: number)
    if not vise.native.available() then
        return
    end

    ticks = ticks + 1

    if GameUI ~= nil and type(GameUI.update) == "function" then
        pcall(GameUI.update)
    end
    ensure_phone_tile()

    if phone_view_open then
        local phoneStillOpen = true
        if type(vise.gameui) == "table" and type(vise.gameui.phone) == "table" and type(vise.gameui.phone.is_open) == "function" then
            local okOpen, isOpen = pcall(vise.gameui.phone.is_open)
            if okOpen and isOpen == false then
                phoneStillOpen = false
            end
        end
        if phoneStillOpen then
            handle_phone_input()
        else
            close_phone_view("telefono")
        end
    else
    if vise.input.just_pressed(MENU_KEY) then
        menu_open = not menu_open
        confirm = nil
        if menu_open then
            local ped = get_ped()
            if ped then
                update_nearby(ped)
            end
            refresh_cash_cache()
            if nearby_kind == "property" and nearby_id ~= "" then
                tab = 1
                for i, p in ipairs(catalog) do
                    if p.id == nearby_id then
                        prop_index = i
                        break
                    end
                end
            end
            set_status("Menu aperto.")
        else
            set_status("Menu chiuso.")
        end
    end

    if menu_open then
        if confirm then
            if vise.input.just_pressed("ENTER") then
                local action = confirm.action
                local id = confirm.id
                confirm = nil
                local p = find_property(id)
                if not p then
                    set_status("Immobile non trovato.")
                elseif action == "buy" then
                    buy_property(p)
                elseif action == "sell" then
                    sell_property(p)
                elseif action == "delete" then
                    delete_custom_property(id)
                end
            elseif vise.input.just_pressed("BACKSPACE") or vise.input.just_pressed("ESC") then
                confirm = nil
                set_status("Annullato.")
            end
        else
            if vise.input.just_pressed("LEFT") or vise.input.just_pressed("RIGHT") then
                tab = if tab == 1 then 2 else 1
                status = if tab == 1 then "Pagina IMMOBILI." else "Pagina SVILUPPO."
            end

            if tab == 1 then
                if #catalog > 0 then
                    if vise.input.just_pressed("UP") then
                        prop_index = prop_index - 1
                        if prop_index < 1 then
                            prop_index = #catalog
                        end
                    end
                    if vise.input.just_pressed("DOWN") then
                        prop_index = prop_index + 1
                        if prop_index > #catalog then
                            prop_index = 1
                        end
                    end
                end

                if vise.input.just_pressed("ENTER") then
                    local p = selected_property()
                    if not p then
                        set_status("Nessun immobile. Vai in SVILUPPO e creane uno.")
                    elseif state.owned[p.id] then
                        warp_to(p)
                    else
                        confirm = { action = "buy", id = p.id, price = p.price, name = p.name }
                    end
                elseif vise.input.just_pressed("BACKSPACE") then
                    local p = selected_property()
                    if p then
                        if state.owned[p.id] then
                            confirm = { action = "sell", id = p.id, price = p.price, name = p.name }
                        else
                            set_status("Non possiedi questo immobile.")
                        end
                    end
                end
            else
                if vise.input.just_pressed("UP") then
                    dev_index = dev_index - 1
                    if dev_index < 1 then
                        dev_index = #DEV_ACTIONS
                    end
                end
                if vise.input.just_pressed("DOWN") then
                    dev_index = dev_index + 1
                    if dev_index > #DEV_ACTIONS then
                        dev_index = 1
                    end
                end
                if vise.input.just_pressed("ENTER") then
                    run_dev_action(dev_index)
                end
            end
        end

        if ticks % 30 == 0 then
            refresh_cash_cache()
        end
    else
        if ticks % 6 == 0 then
            local ped = get_ped()
            if ped then
                update_nearby(ped)
            end
        end
    end
    end

    if markers_dirty then
        refresh_map_markers()
    elseif markers_retry_at > 0 and ticks >= markers_retry_at then
        markers_retry_at = 0
        markers_dirty = true
        refresh_map_markers()
    end
end)

vise.ui.on_hud(function()
    if not vise.ui.available() then
        return
    end

    if phone_view_open and phone_app_inst ~= nil then
        phone_app_inst.visible = true
        phone_app_inst:draw(function(bx: number, by: number, bw: number, bh: number)
            draw_phone_body(bx, by, bw, bh)
        end)
        return
    end

    if not menu_open then
        if nearby_id ~= "" then
            local acc_r, acc_g, acc_b = 0.96, 0.78, 0.36
            local sub_r, sub_g, sub_b = 0.96, 0.78, 0.36
            if state.owned[nearby_id] then
                sub_r, sub_g, sub_b = 0.55, 0.86, 0.62
            end
            vise.ui.draw_rect(30, 66, 470, 54, 0.035, 0.03, 0.045, 0.90, 8.0)
            vise.ui.draw_rect(30, 66, 3, 54, acc_r, acc_g, acc_b, 1.0, 2.0)
            vise.ui.draw_text(42, 73, nearby_name, 1.0, 0.94, 0.80, 1.0)
            vise.ui.draw_text(42, 94, nearby_sub, sub_r, sub_g, sub_b, 1.0)
        end
        return
    end

    local x, y, w, h = 30, 110, 580, 368
    vise.ui.draw_rect(x, y, w, h, 0.035, 0.03, 0.045, 0.93, 10.0)
    vise.ui.draw_rect(x, y, 4, h, 0.96, 0.78, 0.36, 1.0, 2.0)

    vise.ui.draw_text(x + 16, y + 10, "SPECTRE ESTATES", 1.0, 0.98, 0.92, 1.0)
    vise.ui.draw_text(x + 16, y + 30, "Immobili single-player - INSERT chiude", 0.68, 0.66, 0.60, 1.0)

    local tab1_x = x + 16
    local tab2_x = x + 130
    if tab == 1 then
        vise.ui.draw_text(tab1_x, y + 54, "IMMOBILI", 0.96, 0.78, 0.36, 1.0)
        vise.ui.draw_rect(tab1_x, y + 70, 62, 2, 0.96, 0.78, 0.36, 1.0, 1.0)
        vise.ui.draw_text(tab2_x, y + 54, "SVILUPPO", 0.48, 0.46, 0.42, 1.0)
    else
        vise.ui.draw_text(tab1_x, y + 54, "IMMOBILI", 0.48, 0.46, 0.42, 1.0)
        vise.ui.draw_text(tab2_x, y + 54, "SVILUPPO", 0.96, 0.78, 0.36, 1.0)
        vise.ui.draw_rect(tab2_x, y + 70, 68, 2, 0.96, 0.78, 0.36, 1.0, 1.0)
    end
    vise.ui.draw_rect(x + 16, y + 74, w - 32, 1, 1.0, 1.0, 1.0, 0.12, 0.0)

    local tx = x + 18
    if tab == 1 then
        if #catalog == 0 then
            vise.ui.draw_text(tx, y + 96, "Nessun immobile registrato.", 0.90, 0.88, 0.82, 1.0)
            vise.ui.draw_text(tx, y + 122, "Apri SVILUPPO (DESTRA) e crea il primo con la posizione attuale.", 0.62, 0.60, 0.55, 1.0)
        else
            local visible = 6
            local start = clamp(prop_index - 2, 1, math.max(1, #catalog - visible + 1))
            local last = math.min(#catalog, start + visible - 1)
            for i = start, last do
                local p = catalog[i]
                local row_y = y + 90 + (i - start) * 24
                if i == prop_index then
                    vise.ui.draw_rect(x + 10, row_y - 3, w - 20, 22, 0.96, 0.78, 0.36, 0.16, 5.0)
                end
                local owned = state.owned[p.id] == true
                local text = (if i == prop_index then "> " else "  ")
                    .. p.name
                    .. "   -   "
                    .. (if owned then "PROPRIETA TUA" else fmt_money(p.price))
                local r, g, b, a = 0.92, 0.90, 0.84, 1.0
                if i == prop_index then
                    r, g, b = 1.0, 0.86, 0.50
                elseif owned then
                    r, g, b = 0.55, 0.86, 0.62
                end
                vise.ui.draw_text(tx, row_y, text, r, g, b, a)
            end

            local p = selected_property()
            if p then
                local info_y = y + 248
                local interior_text = if p.interior then "registrato" else "non registrato"
                local spots = if type(p.spots) == "table" then #p.spots else 0
                vise.ui.draw_text(
                    tx,
                    info_y,
                    "Tipo: " .. (KIND_LABEL[p.kind] or p.kind) .. "   |   Interno: " .. interior_text .. "   |   Posti auto: " .. spots,
                    0.70,
                    0.68,
                    0.62,
                    1.0
                )
                local action_text = if state.owned[p.id]
                    then "[INVIO] Vai qui    [BACKSPACE] Vendi"
                    else "[INVIO] Compra"
                vise.ui.draw_text(tx, info_y + 22, action_text, 0.92, 0.90, 0.84, 1.0)
                local funds = "Fondi: Banca " .. (if bank_cache >= 0 then fmt_money(bank_cache) else "n/d")
                    .. "  -  Portafoglio " .. (if wallet_cache >= 0 then fmt_money(wallet_cache) else "n/d")
                vise.ui.draw_text(tx, info_y + 44, funds, 0.62, 0.60, 0.55, 1.0)
            end
        end
    else
        local p = selected_property()
        local selected_text = if p then (p.name .. " (" .. (KIND_LABEL[p.kind] or p.kind) .. ")") else "nessuno"
        vise.ui.draw_text(tx, y + 90, "Selezionato: " .. selected_text, 0.70, 0.68, 0.62, 1.0)
        for i, action in ipairs(DEV_ACTIONS) do
            local row_y = y + 116 + (i - 1) * 24
            if i == dev_index then
                vise.ui.draw_rect(x + 10, row_y - 3, w - 20, 22, 0.96, 0.78, 0.36, 0.16, 5.0)
            end
            local prefix = if i == dev_index then "> " else "  "
            local r, g, b = 0.86, 0.84, 0.78
            if i == dev_index then
                r, g, b = 1.0, 0.86, 0.50
            end
            vise.ui.draw_text(tx, row_y, prefix .. action, r, g, b, 1.0)
        end
    end

    if confirm then
        local bx, by, bw, bh = x + 70, y + 130, w - 140, 128
        vise.ui.draw_rect(bx, by, bw, bh, 0.02, 0.02, 0.028, 0.97, 8.0)
        vise.ui.draw_rect(bx, by, bw, 3, 0.96, 0.78, 0.36, 1.0, 2.0)
        local line1 = ""
        local line2 = ""
        if confirm.action == "buy" then
            line1 = "Confermi l'acquisto di " .. confirm.name .. "?"
            line2 = "Prezzo: " .. fmt_money(confirm.price)
        elseif confirm.action == "sell" then
            line1 = "Confermi la vendita di " .. confirm.name .. "?"
            line2 = "Rimborso: " .. fmt_money(confirm.price)
        else
            line1 = "Eliminare " .. confirm.name .. "?"
            line2 = "L'operazione non si puo annullare."
        end
        vise.ui.draw_text(bx + 18, by + 18, line1, 1.0, 0.94, 0.80, 1.0)
        vise.ui.draw_text(bx + 18, by + 44, line2, 0.78, 0.76, 0.70, 1.0)
        vise.ui.draw_text(bx + 18, by + 84, "[INVIO] Conferma    [BACKSPACE] Annulla", 0.96, 0.78, 0.36, 1.0)
    end

    vise.ui.draw_text(
        tx,
        y + h - 50,
        "SX/DX pagina  -  SU/GIU seleziona  -  INVIO conferma  -  BACKSPACE annulla/vendi",
        0.52,
        0.50,
        0.46,
        1.0
    )
    vise.ui.draw_text(tx, y + h - 26, status, 0.96, 0.78, 0.36, 1.0)
end)

vise.on_unload(function(reason: string)
    phone_view_open = false
    if phone_app_inst ~= nil then
        phone_app_inst.visible = false
    end
    if reason ~= "shutdown" and GameUI ~= nil and type(GameUI.close_all) == "function" then
        pcall(GameUI.close_all)
    end
    local rawPhone = nil
    if type(vise.gameui) == "table" and type(vise.gameui.phone) == "table" then
        rawPhone = vise.gameui.phone
    end
    if phone_tile_id ~= nil then
        if rawPhone and type(rawPhone.app_remove) == "function" then
            pcall(rawPhone.app_remove, phone_tile_id)
        elseif GameUI ~= nil and type(GameUI.phone) == "table" and type(GameUI.phone.remove) == "function" then
            pcall(GameUI.phone.remove, "app", phone_tile_id)
        end
    end
    if rawPhone and type(rawPhone.overlay_set) == "function" then
        pcall(rawPhone.overlay_set, PHONE_OVERLAY_TOKEN, false, nil)
    end
    blip_handles = {}
    vise.log("spectre_estates: unloaded (" .. tostring(reason) .. ").")
end)

vise.log("spectre_estates: v0.16 loaded (immobili=" .. tostring(#catalog) .. ", modelli=" .. tostring(#state.models) .. ", visite=" .. tostring(#VISIT_SPOTS) .. ", app=" .. tostring(PhoneApp ~= nil) .. ", owned=" .. tostring(next(state.owned) ~= nil) .. ")")
