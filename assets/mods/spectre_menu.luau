-- Spectre Menu v3: single-player menu in the GTA VI UI kit look (LarpCity / VODKA).
-- Loaded by VISE from <runner>\scripts\spectre_menu.luau.
-- HOME or LB + RB + D-pad giu opens/closes; the UI kit drives keyboard and controller navigation.
-- Native calls run only inside vise.on_tick; the UI kit draws its screens from the same tick.

local UI = require("ui_kit")
local MENU_KEY = "HOME"
local MENU_PAD_COMBO = { "LB", "RB", "DPAD_DOWN" }
-- Gameplay control hashes disabled while the menu owns the input. The UI kit's own
-- block passes the wrong boolean for GTA VI's 3-cell PAD::DISABLE_CONTROL_ACTION ABI,
-- so the menu applies the block itself with disable = true (and keeps it until the
-- closing button is released).
local MENU_BLOCKED_ACTIONS = {
    0x4CF871D0, -- phone
    0x0F39B3D4, -- radar mode
    0x972F8D1E, -- character wheel
    0xE8342FF2, -- multiplayer info
    0x580C4473, -- HUD special
    0xF1301666, -- vehicle headlight
    0xAC4BD4F1, -- wheel menu
    0xD9D0E1C0, -- jump
    0x8FFC75D6, -- sprint
    0xCEFD9220, -- enter vehicle
    0x07CE1E61, -- attack
    0xF84FA74F, -- aim
    0xB2F377E8, -- melee
    0xE30CD707, -- reload
    0xDE794E3E, -- cover
    0xDB096B85, -- duck
    0x06052D11, -- dive
    0x7DCA9C75, -- talk
    0xB73BCA77, -- context
    0xF19BE385, -- context secondary
    0x9469BE68, -- draw weapon
    0xCEE12B50, -- special ability
    0xD0842EDF, -- next weapon
    0xF78D7337, -- previous weapon
    0x7F8D09B8, -- next camera
    0x9959A6F0, -- look behind
    0xF8982F00, -- lock-on
    0xF63A17F9, 0x26A18F47, 0x09A92B8B, -- lock-on options
    0xF6BB7378, 0x424BD2D2, -- interact
    0xFEFAB9B4, -- vehicle exit
    0x63A0D258, -- horn
    0x65D24C98, -- handbrake
    0x22E0F7E7, 0x9785CE13, -- radio
    0x889A626F, -- vehicle weapon
    0x4D8FB4C1, 0xFDA83190, -- move
}
do
    local extra_names = {
        "INPUT_LOOK_LR", "INPUT_LOOK_UD", "INPUT_LOOK_UP_ONLY", "INPUT_LOOK_DOWN_ONLY",
        "INPUT_LOOK_LEFT_ONLY", "INPUT_LOOK_RIGHT_ONLY", "INPUT_ATTACK", "INPUT_AIM",
        "INPUT_MELEE_ATTACK_LIGHT", "INPUT_MELEE_ATTACK_HEAVY",
        "INPUT_MOVE_LR", "INPUT_MOVE_UD", "INPUT_MOVE_UP_ONLY", "INPUT_MOVE_DOWN_ONLY",
        "INPUT_MOVE_LEFT_ONLY", "INPUT_MOVE_RIGHT_ONLY", "INPUT_SPRINT", "INPUT_JUMP",
        "INPUT_DUCK", "INPUT_ENTER", "INPUT_RELOAD", "INPUT_PHONE", "INPUT_COVER", "INPUT_DIVE",
        "INPUT_TALK", "INPUT_CONTEXT", "INPUT_CONTEXT_SECONDARY", "INPUT_SELECT_WEAPON",
        "INPUT_DRAW_WEAPON", "INPUT_VEH_MOVE_LR", "INPUT_VEH_MOVE_UD", "INPUT_VEH_ACCELERATE",
        "INPUT_VEH_BRAKE", "INPUT_VEH_HORN", "INPUT_VEH_HANDBRAKE", "INPUT_VEH_EXIT",
        "INPUT_VEH_ATTACK", "INPUT_VEH_AIM", "INPUT_VEH_NEXT_RADIO", "INPUT_VEH_PREV_RADIO",
        "INPUT_FRONTEND_PAUSE", "INPUT_FRONTEND_PAUSE_ALTERNATE",
    }
    for _, name in ipairs(extra_names) do
        MENU_BLOCKED_ACTIONS[#MENU_BLOCKED_ACTIONS + 1] = vise.joaat(name)
    end
end
local MENU_BUTTON_ACTIONS = { "up", "down", "left", "right", "accept", "back", "alt", "extra", "tab_left", "tab_right" }
-- The UI kit reads controller/keyboard menu navigation through these GAME_MENU,
-- SCRIPT_PAD and FRONTEND action hashes; enable them again after the gameplay block
-- so the pad stays in charge of the menu.
local MENU_ALLOWED_ACTIONS = {
    0x911CB09E, 0x0DC15ADD, 0x6319DB71, -- up
    0x4403F97F, 0xB1DA5574, 0x05CA7C52, -- down
    0xAD7FCC5B, 0x1AF81D9E, 0xA65EBAB4, -- left
    0x65F9EC5B, 0x82A9B758, 0xDEB34313, -- right
    0x43DBF61F, 0x37933367, 0xC7B5340A, -- accept
    0x308588E6, 0x22A3B800, 0x156F7119, -- back
    0xFBD7B3E6, 0xA4DB0458, 0x6DB8C62F, -- alt
    0xD596CFB0, 0x771D6E13, 0x7C0162C0, -- extra
    0xCBD5B26E, 0xE624C062, 0xE885EF16, -- tab_left
    0x110AD1D2, 0x91E9231C, 0x17BEC168, -- tab_right
}
local CASH_CAP = 999999999
local WALLET = 0x96F2DE61 -- PATHSET_PLAYER_CURRENCY
local BANK = 0x545AA73A -- PATHSET_PLAYER_CURRENCY_BANK
local STASH = 0xA1768710 -- PATHSET_PLAYER_CURRENCY_STASH
local SPAWN_MODEL = "0xBF0A70C52349C98F" -- vise-validate: model-hash (verified four-door sedan, VISE 0.5.0 cookbook)
local MODEL_KEEP_S = 3.0
local MODEL_TIMEOUT_S = 5.0
local TRACKER_SLOT = 0x8C570222 -- tracker slot
local TRACKER_ITEMS = { 0x8BC8BE8D, 0x3A402C7E, 0xBCD8A25F, 0x6CFDDD3E, 0x2147F71C }
local TRACKER_CLEANUP_TIMES = { 0.10, 0.45, 1.60, 5.00 }
local FOG_MAP = 0x36548962 -- fog layer read from the running game (GTA VI 1.0.2.1)
local REVEAL_STEP = 25.0
local REVEAL_X0 = -10500.0
local REVEAL_X1 = 3800.0
local REVEAL_Y0 = -8700.0
local REVEAL_Y1 = 9600.0
local REVEAL_PER_TICK = 800
local REVEAL_COLS = math.floor((REVEAL_X1 - REVEAL_X0) / REVEAL_STEP + 0.5) + 1
local REVEAL_ROWS = math.floor((REVEAL_Y1 - REVEAL_Y0) / REVEAL_STEP + 0.5) + 1
local REVEAL_TOTAL = REVEAL_COLS * REVEAL_ROWS

local WEATHER = {
    { label = "Extra Sunny", key = "EXTRASUNNY" },
    { label = "Clear", key = "CLEAR" },
    { label = "Clouds", key = "CLOUDS" },
    { label = "Overcast", key = "OVERCAST" },
    { label = "Rain", key = "RAIN" },
    { label = "Thunder", key = "THUNDER" },
    { label = "Foggy", key = "FOGGY" },
    { label = "Blizzard", key = "BLIZZARD" },
    { label = "Dynamic", key = nil },
}

-- Vehicle catalogue (model hashes from GTA VI 1.0.2.1 runtime data; photos from GTA Wiki, for identification).
local CAR_VISIBLE_ROWS = 6
local CAR_CATEGORIES = {
    {
        label = "SUPERCAR",
        cars = {
            { name = "Cheetah Classic", make = "Grotti", hash = "0xA7F6AF9F0637077C", img = "spectre_cars/cheetah2.jpg" }, -- vise-validate: model-hash
            { name = "Emerus", make = "Progen", hash = "0x9132B1FA6B156C7C", img = "spectre_cars/emerus.jpg" }, -- vise-validate: model-hash
            { name = "Furia", make = "Piccia", hash = "0x53A3F4AE497E0C3B", img = "spectre_cars/furia.jpg" }, -- vise-validate: model-hash
            { name = "Infernus Classic", make = "Pegassi", hash = "0x541613F9417C82BA", img = "spectre_cars/infernus2.jpg" }, -- vise-validate: model-hash
            { name = "Itali RSX", make = "Grotti", hash = "0xFC18EF4CCE88602D", img = "spectre_cars/italirsx.jpg" }, -- vise-validate: model-hash
            { name = "Tempesta", make = "Pegassi", hash = "0xC5DFEB180225A12A", img = "spectre_cars/tempesta.jpg" }, -- vise-validate: model-hash
            { name = "Thrax", make = "Truffade", hash = "0x98616824B640027A", img = "spectre_cars/thrax.jpg" }, -- vise-validate: model-hash
            { name = "Vitello", make = "Pegassi", hash = "0xB6D4DCD1E5ACCBE0", img = "spectre_cars/vitello.jpg" }, -- vise-validate: model-hash
            { name = "Zorrusso", make = "Granforma", hash = "0xE2DB600C92AC9F01", img = "spectre_cars/zorrusso.jpg" }, -- vise-validate: model-hash
        },
    },
    {
        label = "SPORTIVE",
        cars = {
            { name = "Banshee", make = "Bravado", hash = "0x4892BE1F9E76DE37", img = "spectre_cars/banshee.jpg" }, -- vise-validate: model-hash
            { name = "Carbonizzare", make = "Grotti", hash = "0xAB50F48174204E80", img = "spectre_cars/carbonizzare.jpg" }, -- vise-validate: model-hash
            { name = "Comet Retro Custom", make = "Pfister", hash = "0xD13C87879EDBAE35", img = "spectre_cars/cometretro.jpg" }, -- vise-validate: model-hash
            { name = "Comet S2 Cabrio", make = "Pfister", hash = "0xF061C09618DF81F2", img = "spectre_cars/comet7.jpg" }, -- vise-validate: model-hash
            { name = "Coquette", make = "Invetero", hash = "0xEAAF21F38026627D", img = "spectre_cars/coquette.jpg" }, -- vise-validate: model-hash
            { name = "Coquette D10", make = "Invetero", hash = "0x96F79E5E3405B7E9", img = "spectre_cars/coquette4.jpg" }, -- vise-validate: model-hash
            { name = "Growler", make = "Pfister", hash = "0x45F41128D3E3CCE2", img = "spectre_cars/growler.jpg" }, -- vise-validate: model-hash
            { name = "Kit Car", make = "Reynolds", hash = "0x4D7D198C1208432D", img = "spectre_cars/wymankitcar.jpg" }, -- vise-validate: model-hash
            { name = "Mamba GT", make = "Declasse", hash = "0x7BC49229355A3150", img = "spectre_cars/mambagt.jpg" }, -- vise-validate: model-hash
            { name = "Neon", make = "Pfister", hash = "0xE37CF089BDAFE9F0", img = "spectre_cars/neon.jpg" }, -- vise-validate: model-hash
            { name = "Schafter V12", make = "Benefactor", hash = "0x503D4B6178ED53FF", img = "spectre_cars/schafter3.jpg" }, -- vise-validate: model-hash
            { name = "Sentinel Classic", make = "Ubermacht", hash = "0x4956E53AFB9AE09A", img = "spectre_cars/sentinelclassic2.jpg" }, -- vise-validate: model-hash
            { name = "Sultan", make = "Emperor", hash = "0x17E47FD641C94862", img = "spectre_cars/sultan.jpg" }, -- vise-validate: model-hash
        },
    },
    {
        label = "MUSCLE",
        cars = {
            { name = "Bobcat 500", make = "Declasse", hash = "0xB9B9435DF4F32CE5", img = "spectre_cars/declasse500.jpg" }, -- vise-validate: model-hash
            { name = "Buccaneer", make = "Albany", hash = "0x5E9E7A5F19DC7A1A", img = "spectre_cars/buccaneer.jpg" }, -- vise-validate: model-hash
            { name = "Chino", make = "Dundreary", hash = "0x6B51DDE796318472", img = "spectre_cars/chino.jpg" }, -- vise-validate: model-hash
            { name = "Coquette Classic", make = "Invetero", hash = "0xD71B36A1BD18A62C", img = "spectre_cars/coquette2.jpg" }, -- vise-validate: model-hash
            { name = "Devanity", make = "Albany", hash = "0xE0E74980BEB45423", img = "spectre_cars/devanity.jpg" }, -- vise-validate: model-hash
            { name = "Dominator", make = "Vapid", hash = "0x01A1AE9AB2380F78", img = "spectre_cars/dominator.jpg" }, -- vise-validate: model-hash
            { name = "65 Dominator", make = "Vapid", hash = "0x5C47104599AA0B25", img = "spectre_cars/dominatorclassic.jpg" }, -- vise-validate: model-hash
            { name = "Dominator ASP", make = "Vapid", hash = "0xC9B18CF6B7CCF553", img = "spectre_cars/dominator7.jpg" }, -- vise-validate: model-hash
            { name = "Dominator GT", make = "Vapid", hash = "0x72D7BF7ED381CA0C", img = "spectre_cars/dominator9.jpg" }, -- vise-validate: model-hash
            { name = "Ganado", make = "Vapid", hash = "0x65A46D35B8A9CFAD", img = "spectre_cars/ganado.jpg" }, -- vise-validate: model-hash
            { name = "Gauntlet Classic Custom", make = "Bravado", hash = "0x89A0FB6C8537830E", img = "spectre_cars/gauntlet5.jpg" }, -- vise-validate: model-hash
            { name = "Gauntlet Hellfire", make = "Bravado", hash = "0x1E4C5B339626C217", img = "spectre_cars/gauntlet4.jpg" }, -- vise-validate: model-hash
            { name = "Hermes", make = "Albany", hash = "0xD15B07BA93B816BD", img = "spectre_cars/hermes.jpg" }, -- vise-validate: model-hash
            { name = "Manana", make = "Albany", hash = "0x3FF96578A9E94CCE", img = "spectre_cars/manana.jpg" }, -- vise-validate: model-hash
            { name = "Phoenix", make = "Imponte", hash = "0x7D409A35DAD5745B", img = "spectre_cars/phoenix.jpg" }, -- vise-validate: model-hash
            { name = "Picador", make = "Declasse", hash = "0x0BF60E4074345147", img = "spectre_cars/picador.jpg" }, -- vise-validate: model-hash
            { name = "Slamvan", make = "Vapid", hash = "0xC5101D817A676095", img = "spectre_cars/slamvan.jpg" }, -- vise-validate: model-hash
            { name = "Stallion", make = "Classique", hash = "0x48AE8B3AD2BCF538", img = "spectre_cars/stallion.jpg" }, -- vise-validate: model-hash
            { name = "55 Stanier", make = "Vapid", hash = "0xE5735C4129014981", img = "spectre_cars/stanier55.jpg" }, -- vise-validate: model-hash
            { name = "Tulip", make = "Declasse", hash = "0x3D45E1E69EC09232", img = "spectre_cars/tulip.jpg" }, -- vise-validate: model-hash
            { name = "Tulip M-100", make = "Declasse", hash = "0x606B327520962239", img = "spectre_cars/tulip2.jpg" }, -- vise-validate: model-hash
            { name = "Vamos", make = "Declasse", hash = "0x4D2A4F546914F0A4", img = "spectre_cars/vamos.jpg" }, -- vise-validate: model-hash
            { name = "Vigero ZX Convertible", make = "Declasse", hash = "0x30034415462A23E1", img = "spectre_cars/vigero3.jpg" }, -- vise-validate: model-hash
            { name = "Yosemite", make = "Declasse", hash = "0x3A3B70BC9FAEDEE9", img = "spectre_cars/yosemite.jpg" }, -- vise-validate: model-hash
        },
    },
    {
        label = "COUPE",
        cars = {
            { name = "8F Drafter", make = "Obey", hash = "0x23C17EE8ED35894A", img = "spectre_cars/drafter.jpg" }, -- vise-validate: model-hash
            { name = "Akane", make = "Declasse", hash = "0x81C17FD1616D25F4", img = "spectre_cars/akane.jpg" }, -- vise-validate: model-hash
            { name = "Apoc", make = "Ubermacht", hash = "0x460AE9E4BC7992D1", img = "spectre_cars/zion2.jpg" }, -- vise-validate: model-hash
            { name = "Arcturus", make = "Dundreary", hash = "0x6CA96923A869BA29", img = "spectre_cars/arcturus.jpg" }, -- vise-validate: model-hash
            { name = "Blista Compact", make = "Dinka", hash = "0x2C2AED8CDC208C27", img = "spectre_cars/blista2.jpg" }, -- vise-validate: model-hash
            { name = "Cypher", make = "Ubermacht", hash = "0x321B763D05866BAD", img = "spectre_cars/cypher.jpg" }, -- vise-validate: model-hash
            { name = "Elegy Retro Custom", make = "Annis", hash = "0xD3A19CECE719C563", img = "spectre_cars/elegy.jpg" }, -- vise-validate: model-hash
            { name = "FR36", make = "Fathom", hash = "0xD8AD81C94214C243", img = "spectre_cars/fr36.jpg" }, -- vise-validate: model-hash
            { name = "Futo", make = "Karin", hash = "0x4C4015FEB328AF2C", img = "spectre_cars/futo.jpg" }, -- vise-validate: model-hash
            { name = "Hustler", make = "Vapid", hash = "0x2F81C06CC0A606B0", img = "spectre_cars/hustler.jpg" }, -- vise-validate: model-hash
            { name = "Lasso", make = "Willard", hash = "0xEBFC100021CE01E2", img = "spectre_cars/lasso.jpg" }, -- vise-validate: model-hash
            { name = "Paragon", make = "Ascot", hash = "0xD97CB42A0C5CC67D", img = "spectre_cars/paragon.jpg" }, -- vise-validate: model-hash
            { name = "Penumbra", make = "Maibatsu", hash = "0xF213540D1A44A7F7", img = "spectre_cars/penumbra.jpg" }, -- vise-validate: model-hash
            { name = "Penumbra FF", make = "Maibatsu", hash = "0xAB82B7E169E2278E", img = "spectre_cars/penumbraff.jpg" }, -- vise-validate: model-hash
            { name = "Ruiner", make = "Imponte", hash = "0xFD7543F31248CA3A", img = "spectre_cars/ruiner.jpg" }, -- vise-validate: model-hash
            { name = "Schutzen", make = "Benefactor", hash = "0x2334AD44ED971FF4", img = "spectre_cars/schutzen.jpg" }, -- vise-validate: model-hash
            { name = "Vectre", make = "Emperor", hash = "0xCAD62DB35E82D608", img = "spectre_cars/vectre.jpg" }, -- vise-validate: model-hash
            { name = "Windsor Drop", make = "Buckingham", hash = "0xE35F4C932B2E9C3F", img = "spectre_cars/windsor2.jpg" }, -- vise-validate: model-hash
        },
    },
    {
        label = "BERLINE",
        cars = {
            { name = "Animus", make = "Obey", hash = "0xDA58F0E6EFC40711", img = "spectre_cars/animus.jpg" }, -- vise-validate: model-hash
            { name = "Asterope GZ", make = "Karin", hash = "0x3E06C57806FDECD2", img = "spectre_cars/asterope2.jpg" }, -- vise-validate: model-hash
            { name = "Bogan", make = "Bravado", hash = "0xF2AE22B4FF884488", img = "spectre_cars/bogan.jpg" }, -- vise-validate: model-hash
            { name = "Buffalo", make = "Bravado", hash = "0x4A107770FE63D53A", img = "spectre_cars/buffalo.jpg" }, -- vise-validate: model-hash
            { name = "Buffalo STX", make = "Bravado", hash = "0x006FB8715D528CAE", img = "spectre_cars/buffalo6.jpg" }, -- vise-validate: model-hash
            { name = "Chavos XS", make = "Dinka", hash = "0x08B52B6B0C6D8F2C", img = "spectre_cars/chavosxs.jpg" }, -- vise-validate: model-hash
            { name = "Emperor", make = "Albany", hash = "0x8DB3B5E206EACA67", img = "spectre_cars/emperor.jpg" }, -- vise-validate: model-hash
            { name = "Feroci", make = "Karin", hash = "0x096412BE222F408B", img = "spectre_cars/feroci.jpg" }, -- vise-validate: model-hash
            { name = "Greta", make = "BF", hash = "0x1A57DBC37E9F7092", img = "spectre_cars/greta.jpg" }, -- vise-validate: model-hash
            { name = "Grouse", make = "Willard", hash = "0xD9B8ECE077B55D68", img = "spectre_cars/grouse.jpg" }, -- vise-validate: model-hash
            { name = "20 Impaler", make = "Declasse", hash = "0xD955DFF62D34D472", img = "spectre_cars/meritlx.jpg" }, -- vise-validate: model-hash
            { name = "80 Impaler", make = "Declasse", hash = "0x263BED25BE0A4AFA", img = "spectre_cars/impaler6.jpg" }, -- vise-validate: model-hash
            { name = "Impaler SZ", make = "Declasse", hash = "0xA8F68CE7E46E0D83", img = "spectre_cars/impaler5.jpg" }, -- vise-validate: model-hash
            { name = "Intruder", make = "Karin", hash = "0xF859BABFBA9680C7", img = "spectre_cars/intruder.jpg" }, -- vise-validate: model-hash
            { name = "Jugular", make = "Ocelot", hash = "0x910B1F8191B0BE04", img = "spectre_cars/jugular.jpg" }, -- vise-validate: model-hash
            { name = "Lowline", make = "Vapid", hash = "0xE72C86983FEF4C16", img = "spectre_cars/lowline.jpg" }, -- vise-validate: model-hash
            { name = "Parkland", make = "Declasse", hash = "0xB0BE6E84D970FC62", img = "spectre_cars/parkland.jpg" }, -- vise-validate: model-hash
            { name = "PMP 700", make = "Schyster", hash = "0x3907B800D6180FB1", img = "spectre_cars/pmp700.jpg" }, -- vise-validate: model-hash
            { name = "Primo", make = "Albany", hash = "0x334A71C4C0F2E29E", img = "spectre_cars/primo.jpg" }, -- vise-validate: model-hash
            { name = "Raiden", make = "Coil", hash = "0xF2126B1FE8E6E83C", img = "spectre_cars/raiden.jpg" }, -- vise-validate: model-hash
            { name = "Schafter S", make = "Benefactor", hash = "0xFC18BB001EEEAB2F", img = "spectre_cars/schafters.jpg" }, -- vise-validate: model-hash
            { name = "Stanier", make = "Vapid", hash = "0x72373068D9E0599E", img = "spectre_cars/stanier.jpg" }, -- vise-validate: model-hash
            { name = "Stanier G2", make = "Vapid", hash = "0xBF0A70C52349C98F", img = "spectre_cars/stanierg2.jpg" }, -- vise-validate: model-hash
            { name = "Sugoi", make = "Dinka", hash = "0x370BE17E0B6B7ED5", img = "spectre_cars/sugoi.jpg" }, -- vise-validate: model-hash
            { name = "Sungrazer", make = "Sirius", hash = "0x4491DD0C59FF2889", img = "spectre_cars/sungrazer.jpg" }, -- vise-validate: model-hash
            { name = "Tailgater S", make = "Obey", hash = "0x973E6181F0D879DD", img = "spectre_cars/tailgater2.jpg" }, -- vise-validate: model-hash
            { name = "V-STR", make = "Albany", hash = "0xFD47A5EC186F2E11", img = "spectre_cars/vstr.jpg" }, -- vise-validate: model-hash
            { name = "Woodland", make = "Schyster", hash = "0x78BDE0055076A5DE", img = "spectre_cars/woodland.jpg" }, -- vise-validate: model-hash
            { name = "Transient", make = "Willard", hash = "0xB30F87FE30CA5AC0", img = "spectre_cars/willard.jpg" }, -- vise-validate: model-hash
        },
    },
    {
        label = "SUV",
        cars = {
            { name = "Aleutian", make = "Vapid", hash = "0x96CED66C211414ED", img = "spectre_cars/aleutian.jpg" }, -- vise-validate: model-hash
            { name = "Allander", make = "Karin", hash = "0xF6A2671DB763F034", img = "spectre_cars/allander.jpg" }, -- vise-validate: model-hash
            { name = "Astron", make = "Pfister", hash = "0x233129AD7F008CCF", img = "spectre_cars/astron.jpg" }, -- vise-validate: model-hash
            { name = "Baller", make = "Gallivanter", hash = "0xAC66DA55BED1EB5F", img = "spectre_cars/baller2.jpg" }, -- vise-validate: model-hash
            { name = "Baller ST-D", make = "Gallivanter", hash = "0x40992EE4E6B8203D", img = "spectre_cars/baller8.jpg" }, -- vise-validate: model-hash
            { name = "Cavalcade XL", make = "Albany", hash = "0xE10EC77986103679", img = "spectre_cars/cavalcade3.jpg" }, -- vise-validate: model-hash
            { name = "Crawler", make = "Canis", hash = "0xAEBBE86DFF3FAC68", img = "spectre_cars/crawler.jpg" }, -- vise-validate: model-hash
            { name = "Dorado", make = "Bravado", hash = "0x109C27150483CB0F", img = "spectre_cars/dorado.jpg" }, -- vise-validate: model-hash
            { name = "Dubsta", make = "Benefactor", hash = "0x2E0B7176D1978A5C", img = "spectre_cars/dubsta.jpg" }, -- vise-validate: model-hash
            { name = "Granger", make = "Declasse", hash = "0x1226EFAFEE3CCE80", img = "spectre_cars/granger.jpg" }, -- vise-validate: model-hash
            { name = "Granger 3600LX", make = "Declasse", hash = "0xEAA63C6E490A96D5", img = "spectre_cars/granger3600lx.jpg" }, -- vise-validate: model-hash
            { name = "Gresley XT", make = "Bravado", hash = "0x879E06ECBD2569E2", img = "spectre_cars/gresleyxt.jpg" }, -- vise-validate: model-hash
            { name = "Hellion", make = "Annis", hash = "0xFDF0D712CD97F52C", img = "spectre_cars/hellion.jpg" }, -- vise-validate: model-hash
            { name = "Jubilee", make = "Buckingham", hash = "0xDFEDAFE6AF0544CA", img = "spectre_cars/jubilee.jpg" }, -- vise-validate: model-hash
            { name = "Kamacho", make = "Canis", hash = "0x42DC813EB4C33611", img = "spectre_cars/kamacho.jpg" }, -- vise-validate: model-hash
            { name = "Landstalker XL", make = "Dundreary", hash = "0x0969E976D376E60B", img = "spectre_cars/landstalker2.jpg" }, -- vise-validate: model-hash
            { name = "Mesa", make = "Canis", hash = "0xBFB1B6CF400D352A", img = "spectre_cars/mesa.jpg" }, -- vise-validate: model-hash
            { name = "Montagne", make = "Vapid", hash = "0xAB8A9425D879B1C4", img = "spectre_cars/montagne.jpg" }, -- vise-validate: model-hash
            { name = "Montagne XL", make = "Vapid", hash = "0xA50F1E0137DD851F", img = "spectre_cars/montagnexl.jpg" }, -- vise-validate: model-hash
            { name = "Rebla GTS", make = "Ubermacht", hash = "0x98DF87F7F6F8963D", img = "spectre_cars/reblagts.jpg" }, -- vise-validate: model-hash
            { name = "Toros", make = "Pegassi", hash = "0xA01897A6CC17886A", img = "spectre_cars/toros.jpg" }, -- vise-validate: model-hash
            { name = "XLS", make = "Benefactor", hash = "0x4BAA0F622BBAB2AD", img = "spectre_cars/xls.jpg" }, -- vise-validate: model-hash
        },
    },
    {
        label = "PICKUP",
        cars = {
            { name = "Bison", make = "Bravado", hash = "0x81BDC927EE9C8D03", img = "spectre_cars/bison.jpg" }, -- vise-validate: model-hash
            { name = "Bison 900", make = "Bravado", hash = "0x9F29DF31FB88898F", img = "spectre_cars/bison900.jpg" }, -- vise-validate: model-hash
            { name = "Bison 1800", make = "Bravado", hash = "0x090032E09079F6FE", img = "spectre_cars/bison1800.jpg" }, -- vise-validate: model-hash
            { name = "Bison 3800", make = "Bravado", hash = "0x8F3AF4A6D6096AE5", img = "spectre_cars/bison3800.jpg" }, -- vise-validate: model-hash
            { name = "Bobcat XL", make = "Declasse", hash = "0x5003005B5D442414", img = "spectre_cars/bobcatxl.jpg" }, -- vise-validate: model-hash
            { name = "Caracara 4x4", make = "Vapid", hash = "0x72FF33CB56CBAFCB", img = "spectre_cars/caracara4x4.jpg" }, -- vise-validate: model-hash
            { name = "Contender", make = "Karin", hash = "0xDEAC79748CD8CB2C", img = "spectre_cars/contender.jpg" }, -- vise-validate: model-hash
            { name = "Montagne Pickup", make = "Vapid", hash = "0xF8725D4D916C3935", img = "spectre_cars/montagnepu.jpg" }, -- vise-validate: model-hash
            { name = "Rancher", make = "Declasse", hash = "0xFDC2384703533C75", img = "spectre_cars/rancher.jpg" }, -- vise-validate: model-hash
            { name = "Rebel", make = "Karin", hash = "0xE6D023B848F1A02C", img = "spectre_cars/rebel.jpg" }, -- vise-validate: model-hash
            { name = "Reclaimer", make = "Vapid", hash = "0x2C53994D504CB073", img = "spectre_cars/reclaimer.jpg" }, -- vise-validate: model-hash
            { name = "70 Reclaimer", make = "Vapid", hash = "0x272CFEA2B47C0A26", img = "spectre_cars/reclaimerclassic.jpg" }, -- vise-validate: model-hash
            { name = "Riata", make = "Vapid", hash = "0x1798B68C10F9C5D6", img = "spectre_cars/riata.jpg" }, -- vise-validate: model-hash
            { name = "Sandking XL", make = "Vapid", hash = "0x5414B212485DF7C9", img = "spectre_cars/sandking_4dr.jpg" }, -- vise-validate: model-hash
            { name = "Sandking XT", make = "Vapid", hash = "0x0BC314DB3E5FF14F", img = "spectre_cars/sandkingxt.jpg" }, -- vise-validate: model-hash
            { name = "Walton", make = "Declasse", hash = "0xB74B3DC9EF39491E", img = "spectre_cars/walton.jpg" }, -- vise-validate: model-hash
            { name = "Yosemite 1500", make = "Declasse", hash = "0x896C98E9E590C2EB", img = "spectre_cars/yosemite1500.jpg" }, -- vise-validate: model-hash
        },
    },
    {
        label = "FUORISTRADA",
        cars = {
            { name = "Bandito", make = "BF", hash = "0xAE4C6DB4025AB2FE", img = "spectre_cars/bandito.jpg" }, -- vise-validate: model-hash
            { name = "Blast", make = "Mer-Can", hash = "0xFDA9BEA1D416F987", img = "spectre_cars/blast.jpg" }, -- vise-validate: model-hash
            { name = "Dominator Buggy", make = "Vapid", hash = "0x10B562DEC1E138AA", img = "spectre_cars/dominatorbuggy.jpg" }, -- vise-validate: model-hash
            { name = "Injection", make = "BF", hash = "0xE1548070616D0EAA", img = "spectre_cars/bfinjection4.jpg" }, -- vise-validate: model-hash
            { name = "Marshall", make = "Vapid", hash = "0x218ED6596DF2B209", img = "spectre_cars/marshall.jpg" }, -- vise-validate: model-hash
            { name = "Outlaw", make = "Mer-Can", hash = "0x047F7E807B407545", img = "spectre_cars/outlaw.jpg" }, -- vise-validate: model-hash
            { name = "Swamp Blaster", make = "Bravado", hash = "0x1064EA864C37F874", img = "spectre_cars/swamp.jpg" }, -- vise-validate: model-hash
            { name = "Wastelander", make = "HVY", hash = "0x37BBC46694970469", img = "spectre_cars/wastelander.jpg" }, -- vise-validate: model-hash
        },
    },
    {
        label = "VAN",
        cars = {
            { name = "Boxville", make = "Brute", hash = "0xEFBDE46D13A6E565", img = "spectre_cars/boxville.jpg" }, -- vise-validate: model-hash
            { name = "Burrito", make = "Declasse", hash = "0x6D2E53BDC0867BE1", img = "spectre_cars/burrito.jpg" }, -- vise-validate: model-hash
            { name = "Rumpo", make = "Vapid", hash = "0xF1F7FF01F23FE089", img = "spectre_cars/rumpo.jpg" }, -- vise-validate: model-hash
            { name = "Shifter", make = "Vapid", hash = "0x72B512241F9BB986", img = "spectre_cars/shifter.jpg" }, -- vise-validate: model-hash
            { name = "Shuttle", make = "Vapid", hash = "0xC38702A78B32861B", img = "spectre_cars/shuttle.jpg" }, -- vise-validate: model-hash
            { name = "Sojourn", make = "Bravado", hash = "0xAFB9906D03F76A66", img = "spectre_cars/minivan.jpg" }, -- vise-validate: model-hash
            { name = "Speedo", make = "Vapid", hash = "0xFBE64412FD712CE6", img = "spectre_cars/speedo.jpg" }, -- vise-validate: model-hash
            { name = "Spritz", make = "Benefactor", hash = "0xCECE28CC3ED61D3E", img = "spectre_cars/spritz.jpg" }, -- vise-validate: model-hash
            { name = "Vivanite", make = "Karin", hash = "0xBCAF15C845737BDD", img = "spectre_cars/vivanite.jpg" }, -- vise-validate: model-hash
            { name = "Youga Classic", make = "Bravado", hash = "0x9694FFEC76339500", img = "spectre_cars/youga2.jpg" }, -- vise-validate: model-hash
            { name = "Youga XL", make = "Bravado", hash = "0x96E180FBD7265F71", img = "spectre_cars/yougaxl.jpg" }, -- vise-validate: model-hash
        },
    },
    {
        label = "MOTO & BICI",
        cars = {
            { name = "Alvino V1", make = "Principe", hash = "0x303FCE14BF767611" }, { name = "Aphid", make = "Bravado", hash = "0x64C00B97DCD65192" },
            { name = "Avarus", make = "LCC", hash = "0x94A0AD092C470C9D" }, { name = "BMX", make = "Tuff", hash = "0x70D54E4D43616BCB" },
            { name = "Carbon RS", make = "Nagasaki", hash = "0x736D06980A834213" }, { name = "Cliffhanger (1972)", make = "Western", hash = "0x0664E3ECEF2012C2" },
            { name = "Cruiser", make = "Walter", hash = "0xC90B5928E300DA7F" }, { name = "Crusher", make = "Walter", hash = "0x475005FA83394E3E" },
            { name = "Double-T", make = "Dinka", hash = "0xBBE573F0B7DA49A8" }, { name = "FAN-E", make = "", hash = "0x8EA8FC103C513F9A" },
            { name = "Enduro (1972)", make = "Dinka", hash = "0xC63881012176A9D4" }, { name = "Erode", make = "Del Perro", hash = "0x80E3E11FE143AFD4" },
            { name = "Esskey", make = "Principe", hash = "0x87B6C9B709DD0B2F" }, { name = "FCR 1000", make = "Ubermacht", hash = "0xC7F646CD87F9A2F4" },
            { name = "Lectro", make = "Principe", hash = "0x3E6C5CF47EB6609D" }, { name = "Lombike", make = "", hash = "0x51FE21298AB08763" },
            { name = "Manchez", make = "Maibatsu", hash = "0x502184DCCEADEC47" }, { name = "Boomazoom", make = "Maibatsu", hash = "0x3CBD42C50F146E14" },
            { name = "Nightblade", make = "Western", hash = "0xA31EFFE428B7274C" }, { name = "Nimbe", make = "Nagasaki", hash = "0xA4E829B7E368EF47" },
            { name = "Pulsebike", make = "Western", hash = "0x036FE6FD0A3959A0" }, { name = "Ragno", make = "Taci", hash = "0x5CC62112F58B4E42" },
            { name = "Sanchez", make = "Maibatsu", hash = "0x10D323D555AC74DB" }, { name = "Scorcher", make = "Del Perro", hash = "0xB8A9409BD69C586C" },
            { name = "SFB 1000", make = "Nagasaki", hash = "0x074C429DDE950BC5" }, { name = "Sovereign 107", make = "Western", hash = "0x9E726DFFC8D22DEC" },
            { name = "Aerobike", make = "", hash = "0xC6886898E7AAE4AF" }, { name = "Wheelchair", make = "Obey", hash = "0x7F6580222551992E" },
            { name = "Zombie Bobber", make = "Western", hash = "0xABC6A0AF403D7B74" },
        },
    },
    {
        label = "BARCHE",
        cars = {
            { name = "Airgator", make = "", hash = "0x10880FEC5B245C35" }, { name = "Azure", make = "Seashark", hash = "0x56A1339AB42CC155" },
            { name = "500", make = "Blade", hash = "0x0AF5430C4343839E" }, { name = "Bombora", make = "Bombora", hash = "0xC82C4ABAAC7897A2" },
            { name = "Calder", make = "Calder", hash = "0x7929BE798B1D0469" }, { name = "Clarion", make = "Clarion", hash = "0xE8C66FF6F335D9C2" },
            { name = "Cretacean", make = "Rugger", hash = "0xEB823EA1DAEE0460" }, { name = "Dibnah", make = "Calder", hash = "0x253F459366E7DC59" },
            { name = "Como", make = "", hash = "0xCA0D7CD291657C2A" }, { name = "Flatdeck", make = "Hull", hash = "0xC5BD523449A93C6F" },
            { name = "Fortune", make = "Rugger", hash = "0x14B868D41CBF2B96" }, { name = "Hemming (1985)", make = "Rugger", hash = "0x743D62FABE07D567" },
            { name = "Inflatable Flamingo", make = "", hash = "0x3B2B126772B99471" }, { name = "Inflatable Towring", make = "", hash = "0xB65A13C589DAA389" },
            { name = "Kayak", make = "Crest", hash = "0x590417B30B283C70" }, { name = "L35P", make = "", hash = "0x4788466D317AC90C" },
            { name = "Marquis", make = "Calder", hash = "0xBACEFD457E065833" }, { name = "Nepa", make = "Dingus", hash = "0x32C29D59D28ACF7A" },
            { name = "Pontoon", make = "Hulls", hash = "0x786497C08FD081F8" }, { name = "Rhode", make = "Rugger", hash = "0x9B5FFA9D722EF2D7" },
            { name = "Seacab", make = "", hash = "0x00408EADCA42BEF4" }, { name = "Sea Enchantress", make = "Hulls", hash = "0x1D607A69053F1E1D" },
            { name = "Seashark", make = "Seashark", hash = "0x22E9AE3CD4DC5EFF" }, { name = "Sedna", make = "Seashark", hash = "0x5C11A6E01395A464" },
            { name = "Shasa", make = "Calder", hash = "0x59428F74A4FF74E6" }, { name = "L20S", make = "", hash = "0xAF87F68524660D3C" },
            { name = "700 GT", make = "Speeder", hash = "0xEED924E131E0F119" }, { name = "Squalo", make = "Shitzu", hash = "0x1894B0C683E7E218" },
            { name = "Tao", make = "Nagasaki", hash = "0xFA7E8F53297907DC" }, { name = "Torlan", make = "Calder", hash = "0x132AA45AE110FEDB" },
            { name = "Yakuruna", make = "Calder", hash = "0x13BE53D008CE965F" }, { name = "Garda", make = "", hash = "0x12AD0BECCB5DE87C" },
        },
    },
    {
        label = "AEREI & ELICOTTERI",
        cars = {
            { name = "Buzzard", make = "Bottcher", hash = "0x964E35F77D2E6F77" }, { name = "Maverick", make = "Buckingham", hash = "0x7261F9EAA39B720E" },
            { name = "Sea Sparrow", make = "Nagasaki", hash = "0xA71A14DE62ABC578" }, { name = "SuperVolito", make = "Buckingham", hash = "0x1B71D2901009EB57" },
            { name = "Swift", make = "Buckingham", hash = "0x82DB2B6C2C21A79A" }, { name = "Volatus", make = "Buckingham", hash = "0xD1AC77F0E14DBC67" },
            { name = "Streamer 216-C", make = "", hash = "0xA10BB1F7EDA7D841" }, { name = "Dodo", make = "Mammoth", hash = "0xAFBE251620DAF34D" },
            { name = "Duster", make = "Bottcher", hash = "0xA44599A225B944EE" }, { name = "300-H", make = "", hash = "0x01707A893E970344" },
            { name = "DZY 200", make = "", hash = "0xA63BAA8E11CBBCFF" }, { name = "DZY 80", make = "", hash = "0x82626DC593D0A997" },
            { name = "020", make = "", hash = "0x719E595BD68E4625" }, { name = "015A", make = "", hash = "0xC4B9356855245200" },
            { name = "Mallard", make = "Lapwing", hash = "0xF9C61F0E90752BED" }, { name = "Mammatus", make = "Lapwing", hash = "0x67A1CBFE0ADDFD54" },
            { name = "Nimbus", make = "Lapwing", hash = "0xE083106878133705" }, { name = "Shamal", make = "Buckingham", hash = "0xA12D0ADFB58E0BC1" },
            { name = "Cargobob", make = "Buckingham", hash = "0x27169B29EB40B641" }, { name = "Crake", make = "Decker", hash = "0x785D0AEFE4DFABBB" },
            { name = "P-996 LAZER", make = "", hash = "0x6C0088BE0B1440A1" }, { name = "Police Maverick", make = "Buckingham", hash = "0x58FC7079F9A30ABA" },
            { name = "Valkyrie", make = "Buckingham", hash = "0x8BE72B3190F3264E" },
        },
    },
    {
        label = "EMERGENZA & MILITARI",
        cars = {
            { name = "Ambulance", make = "Declasse", hash = "0x3B0670BEA7102573" }, { name = "Ambulance (2)", make = "", hash = "0x4987C27AFC041E6D" },
            { name = "APC", make = "Hauners", hash = "0x3E44C05A19E2EBBD" }, { name = "Brigade", make = "Hauners", hash = "0x813B4B530E463889" },
            { name = "Pumper", make = "MTL", hash = "0x9F174535F0776A5B" }, { name = "Patriot (1992)", make = "Mammoth", hash = "0x4F973E5E23201EB3" },
            { name = "Rhino Tank", make = "", hash = "0x833F7939ECB6A4E3" }, { name = "Ridgway", make = "Hauners", hash = "0x4F0A932DE35A0E73" },
            { name = "Police Riot", make = "Brute", hash = "0x0BB9FDEFC4BDE3DB" }, { name = "Stockade (1999)", make = "", hash = "0xBD6121AD56729DC4" },
        },
    },
    {
        label = "LAVORO & TRASPORTI",
        cars = {
            { name = "Airtug", make = "HVY", hash = "0xF5CCDB992CA0BFD0" }, { name = "Benson (1997)", make = "", hash = "0xB1AABBE379E6C06B" },
            { name = "Biff", make = "Cartwright", hash = "0xDDEF8843112B2F92" }, { name = "Bulldozer", make = "HVY", hash = "0xDB4399E43A1C19DE" },
            { name = "Caddy", make = "Maibatsu", hash = "0x7859CDC26928CE2D" }, { name = "Caddy (1982)", make = "Maibatsu", hash = "0xB961DE72C18EDF77" },
            { name = "CR5013", make = "MTL", hash = "0xF93024C990FA5BEE" }, { name = "B3000 Excavator", make = "Brute", hash = "0xC5D7B9CD1CA9D5DE" },
            { name = "Dump", make = "MTL", hash = "0x14A504B2366C4081" }, { name = "Lifta", make = "HVY", hash = "0x1E24E10BAA8F013A" },
            { name = "Furrow TC 2350", make = "Stanley", hash = "0xEF09B242B682B9A9" }, { name = "Golfer (1932)", make = "Vapid", hash = "0xB59FFDA014CF5C1A" },
            { name = "Guardian TX2", make = "Vapid", hash = "0xA3BA78A119B73731" }, { name = "Hauler", make = "Cartwright", hash = "0xA2D98D0BFF75BABB" },
            { name = "Iota", make = "Maibatsu", hash = "0x585D8E38D55ED8B4" }, { name = "MB2-10", make = "JoBuilt", hash = "0x449A8943A9DA8B26" },
            { name = "Mucker", make = "", hash = "0xF3482F1C2BBA4F6F" }, { name = "Mule", make = "Maibatsu", hash = "0x2E5F37F8732E594F" },
            { name = "Packer", make = "MTL", hash = "0xD9DFB2A33DCC6CD0" }, { name = "Phantom Custom (1981)", make = "JoBuilt", hash = "0xEFA16C1FC306C197" },
            { name = "Ripley", make = "Brute", hash = "0x61E7A0A5901B7F5C" }, { name = "Rubble", make = "JoBuilt", hash = "0xA8E5B3B75595F855" },
            { name = "Sprayer", make = "", hash = "0x87B4C6DC5B0F23AE" }, { name = "Spreader", make = "", hash = "0x93081C85322F5E40" },
            { name = "TH42 Telehandler", make = "HVY", hash = "0xE335F1738A073FEB" }, { name = "D7700", make = "Declasse", hash = "0x81641535832FBD74" },
            { name = "Yankee (1980)", make = "", hash = "0x3F0D910B190DB6FC" }, { name = "Fieldmaster (1999)", make = "", hash = "0x384976E3228FB145" },
            { name = "Airport Bus", make = "", hash = "0xEEBAE6AD3830E800" }, { name = "Bus", make = "", hash = "0x684A6B97B6B0AC27" },
            { name = "Dashound", make = "", hash = "0x49BCB0CD2D5CEE43" }, { name = "Journey (1978)", make = "", hash = "0x21D5061307A28EDC" },
            { name = "Moocher (1983)", make = "Willard", hash = "0x071F190F26C024CC" }, { name = "Rental Bus", make = "Declasse", hash = "0x8FDCF2BD589C7CA0" },
            { name = "Taco Van", make = "Brute", hash = "0x17CBD2686317A450" }, { name = "Trotter (1995)", make = "Willard", hash = "0x2559BA9E0E35B891" },
            { name = "Voyager", make = "", hash = "0x2D3AD15FD56BCBC0" },
        },
    },
    {
        label = "CLASSICHE & OFF-ROAD",
        cars = {
            { name = "Deviant (1972)", make = "Schyster", hash = "0xA6476A758597B199" }, { name = "Transgressor (1967)", make = "", hash = "0x72439F02BA1A9AC3" },
            { name = "Bison (1995)", make = "Bravado", hash = "0x6034E585C058FD02" }, { name = "Street Blazer", make = "Nagasaki", hash = "0xF72D33977C9E3BBB" },
            { name = "Verus", make = "Dinka", hash = "0x4B82320CC5293143" }, { name = "Riata (1970)", make = "Vapid", hash = "0xFD9FB6022CD2E727" },
        },
    },
    {
        label = "POLIZIA & TAXI",
        cars = {
            { name = "Police APC", make = "", hash = "0x3E44C05A19E2EBBD", preset = 0xC1445B20 },
            { name = "Police Bison 1800", make = "Bravado", hash = "0x090032E09079F6FE", preset = 0x272B583F },
            { name = "Police Blast", make = "", hash = "0xFDA9BEA1D416F987", preset = 0x825481B7 },
            { name = "Police Brigade", make = "", hash = "0x813B4B530E463889", preset = 0x86A3B6ED },
            { name = "Police Buffalo", make = "Bravado", hash = "0x006FB8715D528CAE", preset = 0x845C4327 },
            { name = "Police Buffalo Classic", make = "Bravado", hash = "0x4A107770FE63D53A", preset = 0x1FD2CC6C },
            { name = "Police Buzzard", make = "", hash = "0x964E35F77D2E6F77", preset = 0xFB5578D8 },
            { name = "Police Coquette", make = "Invetero", hash = "0x96F79E5E3405B7E9", preset = 0x5E3E0034 },
            { name = "Police Gauntlet", make = "Bravado", hash = "0x1E4C5B339626C217", preset = 0x087D0BC4 },
            { name = "Police Granger", make = "Declasse", hash = "0x1226EFAFEE3CCE80", preset = 0xF6263CCA },
            { name = "Police Landstalker", make = "Dundreary", hash = "0x0969E976D376E60B", preset = 0x82D4A58C },
            { name = "Police Lowline", make = "Vapid", hash = "0xE72C86983FEF4C16", preset = 0x25A217E7 },
            { name = "Police Lurepredator (boat)", make = "", hash = "0x4788466D317AC90C", preset = 0x283E04D0 },
            { name = "Police Montagne", make = "Vapid", hash = "0xAB8A9425D879B1C4", preset = 0xB6213FB3 },
            { name = "Police Riot", make = "Brute", hash = "0x0BB9FDEFC4BDE3DB", preset = 0x0948AC66 },
            { name = "Police Stanier", make = "Vapid", hash = "0xBF0A70C52349C98F", preset = 0x8BDE041C },
            { name = "Valiant Tempesta (Police)", make = "Pegassi", hash = "0xC5DFEB180225A12A", preset = 0xAA5C6802 },
            { name = "Coast Guard Granger 3600LX", make = "Declasse", hash = "0xEAA63C6E490A96D5", preset = 0x09BB8533 },
            { name = "Military Patriot", make = "Mammoth", hash = "0x4F973E5E23201EB3", preset = 0x17F1455E },
            { name = "Taxi Minivan", make = "Bravado", hash = "0xAFB9906D03F76A66", preset = 0x1E3584FF },
            { name = "Taxi Stanier", make = "Vapid", hash = "0xBF0A70C52349C98F", preset = 0x56C55834 },
            { name = "Ambulance (Version 2)", make = "", hash = "0x4987C27AFC041E6D", preset = 0xFA358EC9 },
            { name = "Police Garda", make = "", hash = "0x12AD0BECCB5DE87C", preset = 0xC2198D73 },
            { name = "Police Como", make = "", hash = "0xCA0D7CD291657C2A", preset = 0x157486C9 },
            { name = "Police Rhode", make = "", hash = "0x9B5FFA9D722EF2D7", preset = 0xAD63973A },
            { name = "Lifeguard Verus", make = "Dinka", hash = "0x4B82320CC5293143", preset = 0xD7248959 },
            { name = "Police Verus", make = "Dinka", hash = "0x4B82320CC5293143", preset = 0xB129588A },
        },
    },
    {
        label = "VERSIONI SPECIALI",
        cars = {
            { name = "Coquette (Wrapped)", make = "Invetero", hash = "0x96F79E5E3405B7E9", preset = 0x5D4BA9DE },
            { name = "Tempesta (Wrapped)", make = "Pegassi", hash = "0xC5DFEB180225A12A", preset = 0x015C91B5 },
            { name = "Bus (Version 2)", make = "", hash = "0x684A6B97B6B0AC27", preset = 0x36F0ACD4 },
            { name = "Packer (Version 2)", make = "MTL", hash = "0xD9DFB2A33DCC6CD0", preset = 0xDC734F41 },
            { name = "Scorcher (Version 2)", make = "", hash = "0xB8A9409BD69C586C", preset = 0x07A85E2C },
        },
    },
}

local vise_version = "unknown"
do
    local ok, info = pcall(vise.version)
    if ok and type(info) == "table" and type(info.version) == "string" then
        vise_version = info.version
    end
end

-- VISE 0.5.0 has the known _ADD_CASH wallet bug ($0 / HUD mismatch).
-- Both markers below exist only from VISE 0.9.0 on, which includes every cash fix (0.5.2 / 0.6.2 / 0.7.1).
local cash_supported = false

local function detect_cash_support()
    if cash_supported then
        return
    end
    local ok1, bank = pcall(vise.native.resolve, "VISE::_GET_BANK_BALANCE")
    local ok2, marker = pcall(vise.native.resolve, "VISE::_SET_ENTITY_CAN_BREAK")
    cash_supported = ok1 and ok2 and type(bank) == "string" and type(marker) == "string"
end

local menu_open = false

local god = false
local infinite_ammo = false
local never_wanted = false
local slow_mo = false
local infinite_stamina = false
local infinite_focus = false
local fast_run = false
local invisible = false
local clock_paused = false
local reveal_active = false
local reveal_done = false
local reveal_failed = false
local reveal_row = 0
local reveal_col = 0
local reveal_sent = 0

local applied_god = false
local applied_ammo = false
local applied_wanted = false
local applied_time_scale = 1.0
local applied_stamina = false
local applied_focus = false
local applied_fast_run = false
local applied_invisible = false
local applied_clock_paused = false
local inf_stamina_ped = nil
local focus_timer = 0.0
local STAMINA_CONFIG_INFINITE = 540
local FAST_RUN_RATE = 1.6
local MENU_FREEZE_SCALE = 0.05

local dirty = true
local ticks = 0
local status = "Pronto."
local menu_block_active = false

local wallet_balance = -1
local bank_balance = -1
local stash_balance = -1
local in_vehicle = false
local clock_text = "--:--"
local clock_hour = 12
local weather_label = "Dynamic"
local weather_index = #WEATHER

local spawn_state: { phase: string, waited: number, model: string, loading: string, done: string, preset: number? }? = nil
local tracker_jobs = {}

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

local function balance_text(value: number): string
    if value < 0 then
        return "n/d"
    end
    return fmt_money(value)
end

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

local function get_vehicle(ped)
    local ok, veh = pcall(vise.native.call, "PED::GET_VEHICLE_PED_IS_USING", "h,b->h", ped, false)
    if ok and vise.native.handle_valid(veh) then
        return veh
    end
    return nil
end

-- Publishes in-vehicle state, speed (m/s), gear, RPM and vehicle kind to VISE storage
-- so the launcher telemetry overlay can render a speedometer that adapts to the vehicle.
-- The native profile has no live gear/RPM getter, so both are estimated from the speed,
-- reverse direction and the estimated top speed:
--   car/moto       -> 6-speed gearbox with gear drop on shifts
--   air/boat/jetski -> continuous engine/turbine RPM (no gears)
-- (VEHICLE::_GET_NUM_AVAILABLE_VEHICLE_GEARS is deliberately NOT called: it faults
-- inside the game image and freezes/crashes the game.)
local SPEED_HUD_KEY = "speed_hud"
local SPEED_HUD_INTERVAL = 0.15
local SPEED_HUD_HEARTBEAT = 0.6
-- Seconds the native vehicle info strip (make/model + status rings) stays visible after entering a vehicle.
local SPEED_HUD_VSTRIP_SECONDS = 8.0
local SPEED_HUD_IDLE_RPM = 850.0
local SPEED_HUD_REDLINE_RPM = 7200.0
local SPEED_HUD_MOTO_REDLINE_RPM = 7800.0
local SPEED_HUD_CONTINUOUS = {
    air = { idle = 1400.0, redline = 7200.0 },
    boat = { idle = 900.0, redline = 6400.0 },
    jetski = { idle = 1100.0, redline = 7600.0 },
}

-- Vehicle brand key for the speedometer watermark. Curated cars use the make
-- label from CAR_CATEGORIES; every other model is resolved through the game's
-- 64-bit model key against the vehicle table below.
local BRAND_KEY_ALIASES = {
    benefac = "benefactor",
    ubermach = "ubermacht",
    dundrear = "dundreary",
    gallivan = "gallivanter",
    inverto = "invetero",
}
local function brand_key(name: string): string
    local k = string.lower((name or ""):gsub("[^%w]", ""))
    return BRAND_KEY_ALIASES[k] or k
end
local car_make_by_hash = {}
for _, cat in ipairs(CAR_CATEGORIES) do
    for _, car in ipairs(cat.cars) do
        car_make_by_hash[string.upper(car.hash)] = brand_key(car.make)
    end
end
-- { model name, vehicle make } for the game's vehicle models; non-car entries
-- have no CAR_CATEGORIES record and need this table for their brand.
local VEHICLE_MODEL_MAKES = {
    { "216cstreamer", "" }, { "airbus", "" }, { "airgator", "" }, { "airmule", "" }, { "airtug", "hvy" }, { "akane", "declasse" }, { "aleutian", "vapid" },
    { "allander", "karin" }, { "alvinov1", "principe" }, { "ambulance", "declasse" }, { "ambulance2", "" }, { "animus", "obey" }, { "apc", "" }, { "aphid", "bravado" },
    { "arcturus", "dundrear" }, { "asterope2", "karin" }, { "astron", "pfister" }, { "avarus", "" }, { "azure", "seashark" }, { "baletrailer", "" },
    { "baller2", "gallivan" }, { "Baller8", "gallivan" }, { "bandito", "" }, { "banshee", "bravado" }, { "benson", "" }, { "bfinjection4", "" }, { "biff", "" },
    { "bison", "bravado" }, { "bison1800", "bravado" }, { "bison3800", "bravado" }, { "bison4", "bravado" }, { "bison900", "bravado" }, { "blade500", "" },
    { "blast", "" }, { "blazer4", "nagasaki" }, { "blista2", "dinka" }, { "BMX", "" }, { "bobcatxl", "declasse" }, { "bogan", "bravado" }, { "bombora", "bombora" },
    { "boxville", "brute" }, { "brigade", "" }, { "buccaneer", "albany" }, { "buffalo", "bravado" }, { "buffalo6", "bravado" }, { "bulldozer", "hvy" },
    { "burrito", "declasse" }, { "bus2", "" }, { "bus2_dmg", "" }, { "bus2_frag", "" }, { "buzzard", "" }, { "caddy", "maibatsu" }, { "caddy2", "maibatsu" },
    { "calder", "calder" }, { "caracara4x4", "vapid" }, { "carbonizzare", "grotti" }, { "carbonrs", "nagasaki" }, { "CARGOBOB", "" }, { "cavalcade3", "albany" },
    { "chavosxs", "dinka" }, { "cheetah2", "grotti" }, { "chino", "dundrear" }, { "clarion", "clarion" }, { "cliffhanger", "western" }, { "coach", "" },
    { "coastguard", "" }, { "comet7", "pfister" }, { "cometretro", "pfister" }, { "contender", "karin" }, { "coquette", "inverto" }, { "coquette2", "inverto" },
    { "coquette4", "inverto" }, { "crake", "" }, { "crane", "mtl" }, { "crawler", "canis" }, { "cretacean", "" }, { "cruiser", "" }, { "crusher", "" },
    { "cypher", "ubermach" }, { "declasse500", "declasse" }, { "devanity", "albany" }, { "deviant", "schyster" }, { "DIBNAH", "calder" }, { "digger", "brute" },
    { "dinghy", "" }, { "dodo", "mammoth" }, { "dominator", "vapid" }, { "dominator7", "vapid" }, { "DOMINATOR9", "vapid" }, { "dominatorbuggy", "vapid" },
    { "dominatorclassic", "vapid" }, { "dorado", "bravado" }, { "double", "dinka" }, { "drafter", "obey" }, { "dubsta", "benefac" }, { "dump", "mtl" }, { "duster", "" },
    { "duster2", "" }, { "dzy200", "" }, { "DZY80", "" }, { "eboost", "" }, { "elegy", "annis" }, { "emerus", "" }, { "emperor", "albany" }, { "enduro", "dinka" },
    { "erode", "" }, { "esskey", "principe" }, { "FCR", "ubermach" }, { "feroci", "karin" }, { "firetruk2", "mtl" }, { "flatdeck", "" }, { "forklift", "hvy" },
    { "fortune", "" }, { "fr36", "" }, { "freight", "" }, { "freightcar", "" }, { "freightgrain", "" }, { "freighttrailer", "" }, { "furia", "" },
    { "furrowTC2350", "" }, { "futo", "karin" }, { "ganado", "vapid" }, { "gauntlet4", "bravado" }, { "gauntlet5", "bravado" }, { "golfcarthotrod", "vapid" },
    { "graintrailer", "" }, { "granger", "declasse" }, { "granger3600lx", "declasse" }, { "gresleyxt", "bravado" }, { "greta", "" }, { "grouse", "willard" },
    { "growler", "pfister" }, { "guardiantx2", "vapid" }, { "hauler", "" }, { "hellion", "annis" }, { "hemming", "" }, { "hermes", "albany" }, { "hustler", "vapid" },
    { "impaler5", "declasse" }, { "impaler6", "declasse" }, { "infernus2", "pegassi" }, { "inflatableflamingo", "" }, { "inflatabletowring", "" },
    { "intruder", "karin" }, { "iota", "maibatsu" }, { "italirsx", "grotti" }, { "jet", "" }, { "jet2", "" }, { "journey", "" }, { "jubilee", "buckingham" },
    { "jugular", "" }, { "kamacho", "canis" }, { "kayak", "" }, { "landstalker2", "dundrear" }, { "lasso", "willard" }, { "lazer", "" }, { "lectro", "principe" },
    { "lombike", "" }, { "lowline", "vapid" }, { "lurepredator", "" }, { "mallard", "" }, { "mambagt", "declasse" }, { "mammatus", "" }, { "manana", "albany" },
    { "manchez", "maibatsu" }, { "marquis", "calder" }, { "marshall", "vapid" }, { "maverick", "buckingham" }, { "mb210", "jobuilt" }, { "meritlx", "declasse" },
    { "mesa", "canis" }, { "metromule", "" }, { "metrotrain2", "" }, { "minivan", "bravado" }, { "mobilityscooter", "maibatsu" }, { "montagne", "vapid" },
    { "montagnepu", "vapid" }, { "montagnexl", "vapid" }, { "moocher", "willard" }, { "muckspreader", "" }, { "mule", "maibatsu" }, { "neon", "pfister" },
    { "nepa", "" }, { "nightblade2", "western" }, { "nimbe", "nagasaki" }, { "nimbus", "" }, { "outlaw", "" }, { "packer", "mtl" }, { "paragon", "" },
    { "parkland", "declasse" }, { "patriot3", "mammoth" }, { "penumbra", "maibatsu" }, { "penumbraff", "maibatsu" }, { "phantom3", "jobuilt" }, { "phoenix", "imponte" },
    { "picador", "declasse" }, { "pmp700", "schyster" }, { "polmav", "buckingham" }, { "pontoon", "" }, { "primo", "albany" }, { "pulsebike", "western" },
    { "quadtrailer", "" }, { "ragno", "" }, { "raiden", "" }, { "rancher", "declasse" }, { "rebel", "karin" }, { "reblagts", "ubermach" }, { "reclaimer", "vapid" },
    { "reclaimerclassic", "vapid" }, { "rentalbus", "declasse" }, { "rhino", "" }, { "rhode", "" }, { "riata", "vapid" }, { "riataclassic", "vapid" }, { "ridgway", "" },
    { "riot", "brute" }, { "ripley", "brute" }, { "rubble", "jobuilt" }, { "ruiner", "imponte" }, { "rumpo", "vapid" }, { "sanchez", "maibatsu" },
    { "sandkingxt", "vapid" }, { "sandking_4Dr", "vapid" }, { "schafter3", "benefac" }, { "schafters", "benefac" }, { "schutzen", "benefac" }, { "scorcher", "" },
    { "seacab", "" }, { "seaenchantress", "" }, { "seashark", "seashark" }, { "seasparrow", "nagasaki" }, { "sedna", "seashark" }, { "sentinelclassic2", "ubermach" },
    { "sfb1000", "nagasaki" }, { "shamal", "buckingham" }, { "shasa", "calder" }, { "shifter", "vapid" }, { "shuttle", "vapid" }, { "skivvy", "" },
    { "slamvan", "vapid" }, { "sovereign107", "western" }, { "speeder700gt", "" }, { "speedo", "vapid" }, { "sprayer", "" }, { "spreader", "" }, { "spritz", "benefac" },
    { "squalo", "" }, { "stallion", "" }, { "stanier", "vapid" }, { "stanier55", "vapid" }, { "stanierg2", "vapid" }, { "stockade", "" }, { "sugoi", "dinka" },
    { "sultan", "" }, { "sungrazer", "" }, { "supervolito", "buckingham" }, { "swamp", "bravado" }, { "swift", "buckingham" }, { "taco", "brute" },
    { "tailgater2", "obey" }, { "tankercar", "" }, { "TAO", "nagasaki" }, { "telehandler", "hvy" }, { "tempesta", "pegassi" }, { "thrax", "" },
    { "tiptruck", "declasse" }, { "torlan", "calder" }, { "toros", "pegassi" }, { "towtruck", "" }, { "tractor2", "" }, { "traileradvert", "" },
    { "TRAILERBAGGAGE1", "hvy" }, { "TRAILERBAGGAGE2", "hvy" }, { "trailerboats1", "" }, { "trailerboats2", "" }, { "trailerboats3", "" }, { "trailerboats4", "" },
    { "trailerboats5", "" }, { "trailerbox", "" }, { "trailercar", "" }, { "trailerfood", "" }, { "trailerfuel", "" }, { "trailergenerator", "" },
    { "trailergooseneck", "" }, { "trailerjetfuel", "" }, { "trailerlivestock", "" }, { "trailermotorbike", "" }, { "trailers", "" }, { "trailersmall", "" },
    { "trailersmoker", "" }, { "trailertip", "" }, { "trailerULD1", "" }, { "trailerULD2", "" }, { "trailerwyman", "" }, { "train", "" }, { "traincar2", "" },
    { "transgressor", "" }, { "tribike", "" }, { "trotter", "willard" }, { "tulip", "declasse" }, { "tulip2", "declasse" }, { "valkyrie", "buckingham" },
    { "vamos", "declasse" }, { "vectre", "" }, { "verus", "dinka" }, { "vigero3", "declasse" }, { "vitello", "pegassi" }, { "vivanite", "karin" },
    { "volatus", "buckingham" }, { "voyager", "" }, { "vstr", "albany" }, { "WALTON", "declasse" }, { "wastelander", "hvy" }, { "wheelchair", "obey" },
    { "Willard", "willard" }, { "windsor2", "buckingham" }, { "woodland", "schyster" }, { "wymankitcar", "" }, { "xls", "benefac" }, { "yakuruna", "calder" },
    { "yosemite", "declasse" }, { "yosemite1500", "declasse" }, { "youga2", "bravado" }, { "yougaxl", "bravado" }, { "zion2", "ubermach" }, { "zombieb", "western" },
    { "zorrusso", "" },
}
local vehicle_make_by_hash = nil
local function get_vehicle_brand_key(model_hash: string): string
    if type(model_hash) ~= "string" or model_hash == "" then
        return ""
    end
    local key = string.upper(model_hash)
    if car_make_by_hash[key] then
        return car_make_by_hash[key]
    end
    if not vehicle_make_by_hash then
        vehicle_make_by_hash = {}
        for _, row in ipairs(VEHICLE_MODEL_MAKES) do
            local make = brand_key(row[2])
            local okh, h = pcall(vise.mm3_64, row[1])
            if okh and type(h) == "string" then
                vehicle_make_by_hash[string.upper(h)] = make
            end
            local lower = string.lower(row[1])
            if lower ~= row[1] then
                local okl, hl = pcall(vise.mm3_64, lower)
                if okl and type(hl) == "string" then
                    vehicle_make_by_hash[string.upper(hl)] = make
                end
            end
        end
    end
    return vehicle_make_by_hash[key] or ""
end

local speed_hud_timer = 0.0
local speed_hud_heartbeat = 0.0
local speed_hud_in_car = false
local speed_hud_last_sig = nil
local speed_hud_gear_veh = nil
local speed_hud_gears = 6
local speed_hud_max_mps = 50.0
local speed_hud_kind = "car"
local speed_hud_model = "unknown"
local speed_hud_route = false
local speed_hud_vstrip_left = 0.0
local speed_hud_strip_veh = nil
local SPEED_HUD_GPS_SLOTS = { 0, 1, 2, 3, 4 }
local SPEED_HUD_ODO_KEY = "speed_odo"
local speed_odo_store = nil
local speed_hud_odo_veh = nil
local speed_hud_odo_key = nil
local speed_hud_odo_km = 0.0
local speed_hud_odo_saved = 0.0
local speed_buf_cap = nil
local speed_buf_level = nil
local speed_buf_w1 = nil
local speed_buf_w2 = nil
local speed_buf_w3 = nil
if type(buffer) == "table" and type(buffer.create) == "function" then
    speed_buf_cap = buffer.create(16)
    speed_buf_level = buffer.create(16)
    speed_buf_w1 = buffer.create(16)
    speed_buf_w2 = buffer.create(16)
    speed_buf_w3 = buffer.create(16)
end

local speed_hud_idle_cut = false

local function speed_hud_sig(speed: number, gear: string, rpm: number, kind: string, gps: number, hdg: number, alt: number, fuel: number, eng: number, eng_on: boolean, temp_half: number, clock_text: string, odo: number, boost: number, make: string, route: boolean, vstrip: boolean, cut: boolean): string
    return string.format("%.2f|%s|%.0f|%s|%.0f|%d|%d|%d|%d|%s|%d|%s|%.1f|%d|%s|%s|%s|%s", speed, gear, rpm, kind, gps, hdg, alt, fuel, eng, tostring(eng_on), temp_half, clock_text, odo, boost, make, tostring(route), tostring(vstrip), tostring(cut))
end

local function speed_hud_idle_payload(cut: boolean)
    return { inCar = false, speed = 0, gear = "", rpm = 0, kind = "", gps = -1, hdg = 0, alt = 0, fuel = -1, eng = -1, engOn = false, temp = -99.0, time = "", odo = 0, boost = 0, make = "", route = false, vstrip = false, cut = cut }
end

-- True during cutscenes, scripted dialogues / cinematic camera so the overlay can fade out the HUD.
local function is_cutscene_active(): boolean
    local ok1, cut = pcall(vise.native.call, "ANIMSCENE::_IS_CUTSCENE_PLAYING", "->b")
    if ok1 and cut == true then
        return true
    end
    local ok2, cine = pcall(vise.native.call, "CAMERA::IS_CINEMATIC_CAM_RENDERING", "->b")
    if ok2 and cine == true then
        return true
    end
    local ok3, dialogue = pcall(vise.native.call, "AUDIO::IS_SCRIPTED_CONVERSATION_ONGOING", "->b")
    return ok3 and dialogue == true
end

local function read_heading(veh): number
    local ok, h = pcall(vise.native.call, "ENTITY::GET_ENTITY_HEADING", "h->f32", veh)
    if ok and type(h) == "number" and h == h then
        return math.floor(h + 0.5) % 360
    end
    return 0
end

local function read_altitude(veh): number
    local ok, x, y, z = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", veh, true)
    if ok and type(z) == "number" and z == z then
        return math.floor(z + 0.5)
    end
    return 0
end

local function read_clock_text(): string
    local ok_h, hh = pcall(vise.native.call, "CLOCK::GET_CLOCK_HOURS", "->i32")
    local ok_m, mm = pcall(vise.native.call, "CLOCK::GET_CLOCK_MINUTES", "->i32")
    if ok_h and ok_m and type(hh) == "number" and type(mm) == "number" then
        return string.format("%02d:%02d", math.floor(hh) % 24, math.floor(mm) % 60)
    end
    return ""
end

-- Outside temperature in half-degrees Celsius from the current weather hash (-198 = unavailable).
local function read_temperature_half(): number
    if not speed_buf_w1 then
        return -198
    end
    local ok1 = pcall(vise.native.call, "MISC::GET_CURR_WEATHER_STATE", "buf,buf,buf->", speed_buf_w1, speed_buf_w2, speed_buf_w3)
    if not ok1 then
        return -198
    end
    local ok_r, weather_hash = pcall(buffer.readu32, speed_buf_w1, 0)
    if not ok_r or type(weather_hash) ~= "number" then
        return -198
    end
    local ok2, t = pcall(vise.native.call, "MISC::_GET_WEATHER_TYPE_TEMPERATURE", "u32,b->f32", weather_hash, false)
    if ok2 and type(t) == "number" and t == t and t > -60 and t < 70 then
        return math.floor(t * 2.0 + 0.5)
    end
    return -198
end

local function read_fuel_percent(veh): number
    if not speed_buf_cap then
        return -1
    end
    local ok = pcall(vise.native.call, "VEHICLE::_GET_VEHICLE_PETROL_CAPACITY_AND_LEVEL", "h,buf,buf->", veh, speed_buf_cap, speed_buf_level)
    if not ok then
        return -1
    end
    local ok_c, cap = pcall(buffer.readf32, speed_buf_cap, 0)
    local ok_l, level = pcall(buffer.readf32, speed_buf_level, 0)
    if ok_c and ok_l and type(cap) == "number" and type(level) == "number" and cap > 0.01 and level >= 0 then
        return math.floor(math.clamp(level / cap, 0.0, 1.0) * 100.0 + 0.5)
    end
    return -1
end

local function read_engine_state(veh): (boolean, number)
    local ok_on, on = pcall(vise.native.call, "VEHICLE::GET_IS_VEHICLE_ENGINE_RUNNING", "h->b", veh)
    local running = ok_on and on == true
    local ok_h, hp = pcall(vise.native.call, "VEHICLE::GET_VEHICLE_ENGINE_HEALTH", "h->f32", veh)
    local pct = -1
    if ok_h and type(hp) == "number" and hp == hp then
        local norm = hp
        if norm > 1.5 then
            norm = norm / 1000.0
        end
        pct = math.floor(math.clamp(norm, 0.0, 1.0) * 100.0 + 0.5)
    end
    return running, pct
end

local function read_boost_state(veh): number
    local ok_has, has = pcall(vise.native.call, "VEHICLE::_HAS_NITROUS", "h->b", veh)
    if not ok_has or has ~= true then
        return 0
    end
    local ok_act, active = pcall(vise.native.call, "VEHICLE::IS_NITROUS_ACTIVE", "h->b", veh)
    return if ok_act and active == true then 2 else 1
end

local function get_odo_store(): { [string]: number }
    if type(speed_odo_store) == "table" then
        return speed_odo_store
    end
    speed_odo_store = {}
    if type(vise.storage) == "table" then
        local ok, data = pcall(vise.storage.get, SPEED_HUD_ODO_KEY)
        if ok and type(data) == "table" then
            for k, v in pairs(data) do
                if type(k) == "string" and type(v) == "number" and v == v and v >= 0 then
                    speed_odo_store[k] = v
                end
            end
        end
    end
    return speed_odo_store
end

local function flush_odo_store(force: boolean)
    if type(speed_odo_store) ~= "table" or type(vise.storage) ~= "table" then
        return
    end
    if force or (speed_hud_odo_km - speed_hud_odo_saved >= 0.2) then
        speed_hud_odo_saved = speed_hud_odo_km
        pcall(vise.storage.set, SPEED_HUD_ODO_KEY, speed_odo_store)
    end
end

-- Remaining GPS distance in meters (-1 when no route/waypoint is set).
-- Slot 0 is the player's waypoint route; fall back to other active slots and to
-- the straight-line waypoint distance if the route length is unavailable.
local function get_gps_remaining_m(veh): number
    speed_hud_route = false
    for _, slot in ipairs(SPEED_HUD_GPS_SLOTS) do
        local ok_has, has = pcall(vise.native.call, "PATH::_HAS_ROUTE_IN_GPS_SLOT", "i32->b", slot)
        if ok_has and has == true then
            speed_hud_route = true
            local ok_len, len = pcall(vise.native.call, "PATH::_GET_ROUTE_LENGTH_IN_GPS_SLOT", "i32->f32", slot)
            if ok_len and type(len) == "number" and len == len and len > 0.5 then
                return len
            end
        end
    end
    local ok_wp, active = pcall(vise.native.call, "MAP::IS_WAYPOINT_ACTIVE", "->b")
    if ok_wp and active == true then
        local ok_wc, wx, wy = pcall(vise.native.call, "MAP::_GET_WAYPOINT_COORDS", "->v3")
        local ok_pc, px, py = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", veh, true)
        if ok_wc and ok_pc and type(wx) == "number" and type(px) == "number" and type(wy) == "number" and type(py) == "number" then
            local dx, dy = wx - px, wy - py
            return math.sqrt(dx * dx + dy * dy)
        end
    end
    return -1.0
end

local function is_model_flag(native_name: string, model: string): boolean
    local ok, res = pcall(vise.native.call, native_name, "u64->b", model)
    return ok and res == true
end

local function detect_vehicle_kind(veh): string
    local ok_model, model = pcall(vise.native.call, "ENTITY::GET_ENTITY_MODEL", "h->u64", veh)
    if not ok_model or type(model) ~= "string" or model == "" then
        speed_hud_model = "unknown"
        return "car"
    end
    speed_hud_model = string.upper(model)
    if is_model_flag("VEHICLE::_IS_THIS_MODEL_A_JETSKI", model) then
        return "jetski"
    end
    if is_model_flag("VEHICLE::IS_THIS_MODEL_A_BOAT", model) then
        return "boat"
    end
    if is_model_flag("VEHICLE::IS_THIS_MODEL_A_PLANE", model) or is_model_flag("VEHICLE::IS_THIS_MODEL_A_HELI", model) then
        return "air"
    end
    if is_model_flag("VEHICLE::IS_THIS_MODEL_A_BIKE", model) or is_model_flag("VEHICLE::IS_THIS_MODEL_A_QUADBIKE", model) or is_model_flag("VEHICLE::IS_THIS_MODEL_A_BICYCLE", model) then
        return "moto"
    end
    return "car"
end

local function estimate_gear_rpm(veh, speed: number): (string, number)
    if speed_hud_gear_veh ~= veh then
        speed_hud_gear_veh = veh
        speed_hud_kind = detect_vehicle_kind(veh)
        speed_hud_max_mps = 50.0
        local ok_m, est = pcall(vise.native.call, "VEHICLE::GET_VEHICLE_ESTIMATED_MAX_SPEED", "h->f32", veh)
        if ok_m and type(est) == "number" and est > 5.0 and est < 150.0 then
            speed_hud_max_mps = est
        end
    end
    local continuous = SPEED_HUD_CONTINUOUS[speed_hud_kind]
    if continuous then
        local frac = math.clamp(speed / speed_hud_max_mps, 0.0, 1.0)
        local rpm = continuous.idle + frac * (continuous.redline - continuous.idle)
        return "", math.floor(rpm / 10.0 + 0.5) * 10.0
    end
    local reverse = false
    if speed > 0.3 then
        local ok_f, fx, fy, fz = pcall(vise.native.call, "ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", veh)
        local ok_v, vx, vy, vz = pcall(vise.native.call, "ENTITY::GET_ENTITY_SPEED_VECTOR", "h,b->v3", veh, false)
        if ok_f and ok_v and type(fx) == "number" and type(vx) == "number" then
            reverse = (fx * vx + fy * vy + fz * vz) < -0.15
        end
    end
    local is_moto = speed_hud_kind == "moto"
    local redline = if is_moto then SPEED_HUD_MOTO_REDLINE_RPM else SPEED_HUD_REDLINE_RPM
    if reverse then
        local frac = math.clamp(speed / 12.0, 0.0, 1.0)
        local rpm = SPEED_HUD_IDLE_RPM + frac * 2800.0
        return "R", math.floor(rpm / 10.0 + 0.5) * 10.0
    end
    local gears = speed_hud_gears
    local ratio = math.clamp(speed / speed_hud_max_mps, 0.0, 1.0)
    local band = 0.90 / gears
    local gear = 1
    if ratio > 0.0 then
        gear = math.floor(ratio / band) + 1
        if gear > gears then
            gear = gears
        end
    end
    local lo = (gear - 1) * band
    local hi = if gear == gears then 1.0 else gear * band
    local frac = 0.0
    if hi > lo then
        frac = math.clamp((ratio - lo) / (hi - lo), 0.0, 1.0)
    end
    local step = if is_moto then 450.0 else 380.0
    local base = SPEED_HUD_IDLE_RPM + (gear - 1) * step
    local rpm = base + frac * (redline - base)
    return tostring(gear), math.floor(rpm / 10.0 + 0.5) * 10.0
end

local function tick_speed_hud(dt: number, ped)
    speed_hud_timer += dt
    speed_hud_heartbeat += dt
    if speed_hud_timer < SPEED_HUD_INTERVAL then
        return
    end
    local elapsed = speed_hud_timer
    speed_hud_timer = 0.0
    if type(vise.storage) ~= "table" then
        return
    end
    local veh = nil
    if ped then
        veh = get_vehicle(ped)
    end
    local cut = is_cutscene_active()
    if not veh then
        speed_hud_gear_veh = nil
        speed_hud_strip_veh = nil
        speed_hud_vstrip_left = 0.0
        speed_hud_route = false
        if speed_hud_in_car then
            speed_hud_in_car = false
            speed_hud_last_sig = nil
            speed_hud_heartbeat = 0.0
            speed_hud_idle_cut = cut
            pcall(vise.storage.set, SPEED_HUD_KEY, speed_hud_idle_payload(cut))
            flush_odo_store(true)
        elseif cut ~= speed_hud_idle_cut then
            speed_hud_idle_cut = cut
            pcall(vise.storage.set, SPEED_HUD_KEY, speed_hud_idle_payload(cut))
        end
        return
    end
    if speed_hud_strip_veh ~= veh then
        speed_hud_strip_veh = veh
        speed_hud_vstrip_left = SPEED_HUD_VSTRIP_SECONDS
    elseif speed_hud_vstrip_left > 0.0 then
        speed_hud_vstrip_left = math.max(0.0, speed_hud_vstrip_left - elapsed)
    end
    local speed = 0.0
    local ok, value = pcall(vise.native.call, "ENTITY::GET_ENTITY_SPEED", "h->f32", veh)
    if ok and type(value) == "number" and value == value and value > 0 then
        speed = math.floor(value * 100 + 0.5) / 100
    end
    local gear, rpm = estimate_gear_rpm(veh, speed)
    local gps = get_gps_remaining_m(veh)
    if gps >= 0 then
        gps = math.floor(gps / 10 + 0.5) * 10
    end
    local hdg = read_heading(veh)
    local alt = 0
    if speed_hud_kind == "air" then
        alt = read_altitude(veh)
    end
    -- per-model odometer (km) persisted in VISE storage
    if speed_hud_odo_veh ~= veh or speed_hud_odo_key ~= speed_hud_model then
        if speed_hud_odo_veh ~= nil and speed_hud_odo_key ~= nil then
            flush_odo_store(true)
        end
        speed_hud_odo_veh = veh
        speed_hud_odo_key = speed_hud_model
        local store = get_odo_store()
        speed_hud_odo_km = store[speed_hud_odo_key] or 0.0
        speed_hud_odo_saved = speed_hud_odo_km
    end
    speed_hud_odo_km += speed * elapsed / 1000.0
    local ostore = get_odo_store()
    ostore[speed_hud_odo_key] = speed_hud_odo_km
    if speed_hud_odo_km - speed_hud_odo_saved >= 0.2 then
        flush_odo_store(false)
    end
    local odo = math.floor(speed_hud_odo_km * 10.0 + 0.5) / 10.0
    local fuel = read_fuel_percent(veh)
    local eng_on, eng = read_engine_state(veh)
    local boost = read_boost_state(veh)
    local make = get_vehicle_brand_key(speed_hud_model)
    local route = speed_hud_route
    local vstrip = speed_hud_vstrip_left > 0.0
    local temp_half = -198
    local clock_text = ""
    if speed_hud_kind == "car" then
        temp_half = read_temperature_half()
        clock_text = read_clock_text()
    end
    local sig = speed_hud_sig(speed, gear, rpm, speed_hud_kind, gps, hdg, alt, fuel, eng, eng_on, temp_half, clock_text, odo, boost, make, route, vstrip, cut)
    speed_hud_in_car = true
    if sig ~= speed_hud_last_sig or speed_hud_heartbeat >= SPEED_HUD_HEARTBEAT then
        speed_hud_last_sig = sig
        speed_hud_heartbeat = 0.0
        pcall(vise.storage.set, SPEED_HUD_KEY, {
            inCar = true, speed = speed, gear = gear, rpm = rpm, kind = speed_hud_kind, gps = gps,
            hdg = hdg, alt = alt, fuel = fuel, eng = eng, engOn = eng_on, temp = temp_half / 2.0,
            time = clock_text, odo = odo, boost = boost, make = make, route = route, vstrip = vstrip, cut = cut,
        })
    end
end

local function restore_stamina_ped(ped)
    if ped == nil then
        return
    end
    pcall(vise.native.call, "PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, STAMINA_CONFIG_INFINITE, false)
    pcall(vise.native.call, "PED::_SET_STAMINA_DEPLETION_MULTIPLIER", "h,f32->", ped, 1.0)
    pcall(vise.native.call, "PED::_SET_STAMINA_RECHARGE_MULTIPLIER", "h,f32->", ped, 1.0)
end

local function apply_infinite_stamina(ped)
    if infinite_stamina then
        if inf_stamina_ped ~= nil and inf_stamina_ped ~= ped and vise.native.handle_valid(inf_stamina_ped) then
            restore_stamina_ped(inf_stamina_ped)
        end
        -- Verified 1.0.2.1: PCF_InfiniteStamina (540) + depleted 0x, recharge 10x and a full stamina restore.
        pcall(vise.native.call, "PED::SET_PED_CONFIG_FLAG", "h,i32,b->", ped, STAMINA_CONFIG_INFINITE, true)
        pcall(vise.native.call, "PED::_RESTORE_PED_STAMINA", "h,f32->", ped, 1.0)
        pcall(vise.native.call, "PED::_SET_STAMINA_DEPLETION_MULTIPLIER", "h,f32->", ped, 0.0)
        pcall(vise.native.call, "PED::_SET_STAMINA_RECHARGE_MULTIPLIER", "h,f32->", ped, 10.0)
        inf_stamina_ped = ped
        applied_stamina = true
    elseif applied_stamina or inf_stamina_ped ~= nil then
        local target = inf_stamina_ped
        if target ~= nil and target ~= ped and not vise.native.handle_valid(target) then
            target = nil
        end
        restore_stamina_ped(target or ped)
        inf_stamina_ped = nil
        applied_stamina = false
    end
end

local function apply_infinite_focus(ped)
    if not infinite_focus then
        applied_focus = false
        return
    end
    local ok, enabled = pcall(vise.native.call, "PLAYER::IS_SPECIAL_ABILITY_ENABLED", "h,i32->b", ped, 0)
    if not ok or enabled ~= true then
        applied_focus = false
        return
    end
    local okm, meter = pcall(vise.native.call, "PLAYER::_GET_PLAYER_SPECIAL_ABILITY_METER", "h,i32->f32", ped, 0)
    if okm and type(meter) == "number" and meter >= 99.9 then
        applied_focus = true
        return
    end
    local current = if type(meter) == "number" then meter else 0.0
    -- 1.0.2.1 caps each individual charge delta, so refill in verified 100-point steps.
    for _ = 1, 8 do
        pcall(vise.native.call, "PLAYER::_CHANGE_PED_SPECIAL_ABILITY_METER", "h,i32,f32,b,b->", ped, 0, 100.0, true, false)
        local okc, cur = pcall(vise.native.call, "PLAYER::_GET_PLAYER_SPECIAL_ABILITY_METER", "h,i32->f32", ped, 0)
        if okc and type(cur) == "number" then
            if cur <= current + 0.01 or cur >= 99.9 then
                break
            end
            current = cur
        else
            break
        end
    end
    applied_focus = true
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

    local want_scale = if menu_open then MENU_FREEZE_SCALE elseif slow_mo then 0.25 else 1.0
    if want_scale ~= applied_time_scale then
        local ok = pcall(vise.native.call, "MISC::SET_TIME_SCALE", "f32->", want_scale)
        if ok then
            applied_time_scale = want_scale
        end
    end

    if fast_run or applied_fast_run then
        local ok = pcall(vise.native.call, "PED::SET_PED_MOVE_RATE_OVERRIDE", "h,f32->", ped, fast_run and FAST_RUN_RATE or 1.0)
        if ok then
            applied_fast_run = fast_run
        end
    end

    if invisible or applied_invisible then
        local ok = pcall(vise.native.call, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, not invisible)
        if ok then
            applied_invisible = invisible
        end
    end

    if clock_paused ~= applied_clock_paused then
        local ok = pcall(vise.native.call, "CLOCK::PAUSE_CLOCK", "b->", clock_paused)
        if ok then
            applied_clock_paused = clock_paused
        end
    end

    apply_infinite_stamina(ped)
    apply_infinite_focus(ped)

    dirty = false
end

local function reveal_progress_text(): string
    if reveal_active then
        local pct = math.floor(reveal_sent * 100 / REVEAL_TOTAL)
        return string.format("Rivelazione mappa in corso: %d%%", pct)
    end
    if reveal_done then
        return "Mappa rivelata (apri la mappa)"
    end
    if reveal_failed then
        return "Rivela mappa (riprova)"
    end
    return "Rivela mappa (togli offuscamento)"
end

local function start_reveal_map()
    if not vise.native.available() then
        set_status("Mappa: native non disponibili.")
        return
    end
    if reveal_active then
        set_status(reveal_progress_text() .. ".")
        return
    end
    if reveal_done then
        set_status("Mappa gia rivelata: aprila per vederla.")
        return
    end
    reveal_active = true
    reveal_failed = false
    reveal_row, reveal_col, reveal_sent = 0, 0, 0
    set_status("Rivelazione mappa avviata: attendi qualche secondo...")
end

-- SET_MINIMAP_FOW_REVEAL_COORDINATE ignores hashes missing from the fog manager table.
-- 0x36548962 is the single fog layer read from the running game.
-- Cleared fog is kept in the save; it cannot be restored without re-fogging the whole map.
local function tick_reveal_map()
    if not reveal_active then
        return
    end
    local sent_now = 0
    while reveal_row < REVEAL_ROWS do
        local x = REVEAL_X0 + reveal_col * REVEAL_STEP
        local y = REVEAL_Y0 + reveal_row * REVEAL_STEP
        local ok = pcall(
            vise.native.call,
            "MAP::SET_MINIMAP_FOW_REVEAL_COORDINATE",
            "v3,u32->",
            x,
            y,
            0.0,
            FOG_MAP
        )
        if not ok then
            reveal_active = false
            reveal_failed = true
            set_status("Rivelazione mappa non riuscita (native).")
            return
        end
        reveal_sent += 1
        sent_now += 1
        reveal_col += 1
        if reveal_col >= REVEAL_COLS then
            reveal_col = 0
            reveal_row += 1
        end
        if sent_now >= REVEAL_PER_TICK then
            return
        end
    end
    local ok = pcall(vise.native.call, "MAP::_SET_MINIMAP_FOW_SHOULD_UPDATE", "b,u32->", true, FOG_MAP)
    reveal_active = false
    if ok then
        reveal_done = true
        set_status("Mappa rivelata: aprila per vederla.")
    else
        reveal_failed = true
        set_status("Mappa: aggiornamento finale non riuscito.")
    end
end

local function read_cash(bucket: number): number
    local ok, balance = pcall(vise.native.call, "VISE::_ADD_CASH", "u32,i64->i64", bucket, 0)
    if ok and type(balance) == "number" then
        return balance
    end
    return -1
end

local function read_bank_total(): number
    local ok, balance = pcall(vise.native.call, "VISE::_GET_BANK_BALANCE", "u32->i64", 0)
    if ok and type(balance) == "number" and balance >= 0 then
        return balance
    end
    return read_cash(BANK)
end

local function refresh_balances()
    if not cash_supported then
        wallet_balance, bank_balance, stash_balance = -1, -1, -1
        return
    end
    wallet_balance = read_cash(WALLET)
    bank_balance = read_bank_total()
    stash_balance = read_cash(STASH)
end

local function give_cash(amount: number)
    if not cash_supported then
        set_status("Soldi bloccati: aggiorna VISE per usarli.")
        return
    end
    local current = read_bank_total()
    if current < 0 then
        set_status("Saldo banca non leggibile: riprova tra un attimo.")
        return
    end
    local room = CASH_CAP - current
    if room <= 0 then
        set_status("Banca (BuckMe) gia al massimo (" .. fmt_money(CASH_CAP) .. ").")
        return
    end
    local delta = math.min(amount, room)
    local ok, added = pcall(vise.native.call, "VISE::_ADD_CASH", "u32,i64->i64", BANK, delta)
    if ok and type(added) == "number" and added >= 0 then
        local total = read_bank_total()
        if total < 0 then
            total = current + delta
        end
        bank_balance = total
        set_status("+" .. fmt_money(delta) .. " - Banca (BuckMe): " .. fmt_money(total))
    else
        set_status("Operazione banca non riuscita.")
    end
end

local function apply_weather(idx: number)
    local preset = WEATHER[idx]
    if not preset or preset.key == nil then
        pcall(vise.native.call, "MISC::CLEAR_OVERRIDE_WEATHER", "->")
        pcall(vise.native.call, "MISC::CLEAR_WEATHER_TYPE_PERSIST", "->")
        pcall(vise.native.call, "MISC::_SET_WEATHER_TYPE_FROZEN", "b->", false)
        weather_label = "Dynamic"
        set_status("Meteo: Dynamic")
        return
    end
    local hash = vise.joaat(preset.key)
    local ok = pcall(
        vise.native.call,
        "MISC::SET_WEATHER_TYPE",
        "u32,b,b,b,f32,b,b->",
        hash,
        false,
        false,
        true,
        2.0,
        false,
        false
    )
    weather_label = preset.label
    if ok then
        set_status("Meteo: " .. preset.label)
    else
        set_status("Cambio meteo non riuscito.")
    end
end

local function cycle_weather()
    weather_index = weather_index % #WEATHER + 1
    apply_weather(weather_index)
end

local function advance_clock()
    local ok_h, hours = pcall(vise.native.call, "CLOCK::GET_CLOCK_HOURS", "->i32")
    local ok_m, minutes = pcall(vise.native.call, "CLOCK::GET_CLOCK_MINUTES", "->i32")
    if not ok_h or not ok_m or type(hours) ~= "number" or type(minutes) ~= "number" then
        set_status("Orologio non leggibile.")
        return
    end
    local next_hour = (hours + 1) % 24
    local ok = pcall(vise.native.call, "CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", next_hour, minutes, 0, false)
    if ok then
        clock_text = string.format("%02d:%02d", next_hour, minutes)
        set_status("Orologio: " .. clock_text)
    else
        set_status("Cambio ora non riuscito.")
    end
end

local function read_clock()
    local ok_h, hours = pcall(vise.native.call, "CLOCK::GET_CLOCK_HOURS", "->i32")
    local ok_m, minutes = pcall(vise.native.call, "CLOCK::GET_CLOCK_MINUTES", "->i32")
    if ok_h and ok_m and type(hours) == "number" and type(minutes) == "number" then
        clock_hour = math.floor(hours) % 24
        clock_text = string.format("%02d:%02d", hours, minutes)
    end
end

local function set_clock_hour(hour: number)
    local h = math.floor(math.clamp(hour + 0.5, 0, 23)) % 24
    local ok_m, minutes = pcall(vise.native.call, "CLOCK::GET_CLOCK_MINUTES", "->i32")
    local m = if ok_m and type(minutes) == "number" then math.floor(minutes) % 60 else 0
    local ok = pcall(vise.native.call, "CLOCK::SET_CLOCK_TIME", "i32,i32,i32,b->", h, m, 0, false)
    if ok then
        clock_hour = h
        clock_text = string.format("%02d:%02d", h, m)
        set_status("Orologio: " .. clock_text)
    else
        set_status("Cambio ora non riuscito.")
    end
end

local function teleport_to_waypoint(ped)
    local ok_active, active = pcall(vise.native.call, "MAP::IS_WAYPOINT_ACTIVE", "->b")
    if not ok_active or not active then
        set_status("Nessun waypoint impostato.")
        return
    end

    local ok_pos, x, y, z = pcall(vise.native.call, "MAP::_GET_WAYPOINT_COORDS", "->v3")
    if not ok_pos or (x == 0 and y == 0) then
        set_status("Coordinate waypoint non disponibili.")
        return
    end

    local target_z = if z > 1.0 then z + 1.5 else 35.0
    local entity = ped
    local veh = get_vehicle(ped)
    if veh then
        entity = veh
    end

    local ok_set = pcall(
        vise.native.call,
        "ENTITY::SET_ENTITY_COORDS_NO_OFFSET",
        "h,v3,b,b,b,f32->",
        entity,
        x,
        y,
        target_z,
        false,
        false,
        false,
        0.0
    )
    if ok_set then
        set_status(string.format("Teletrasportato a %.0f, %.0f.", x, y))
    else
        set_status("Teletrasporto non riuscito.")
    end
end

local function repair_vehicle(ped)
    local veh = get_vehicle(ped)
    if not veh then
        set_status("Nessun veicolo in uso.")
        return
    end
    local ok = pcall(vise.native.call, "VEHICLE::SET_VEHICLE_FIXED", "h->", veh)
    for tyre = 0, 5 do
        pcall(vise.native.call, "VEHICLE::SET_VEHICLE_TYRE_FIXED", "h,i32->", veh, tyre)
    end
    pcall(vise.native.call, "VEHICLE::SET_VEHICLE_ENGINE_HEALTH", "h,f32->", veh, 1.0)
    pcall(vise.native.call, "VEHICLE::SET_VEHICLE_BODY_HEALTH", "h,f32->", veh, 1.0)
    pcall(vise.native.call, "VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", veh, true, 0, true)
    if ok then
        set_status("Veicolo riparato.")
    else
        set_status("Riparazione non riuscita.")
    end
end

local function boost_vehicle(ped)
    local veh = get_vehicle(ped)
    if not veh then
        set_status("Nessun veicolo in uso.")
        return
    end
    local ok = pcall(vise.native.call, "VEHICLE::SET_VEHICLE_FORWARD_SPEED", "h,f32,b->", veh, 45.0, false)
    if ok then
        set_status("Boost: +45 m/s.")
    else
        set_status("Boost non riuscito.")
    end
end

local function heal_player(ped)
    local max_hp = 200
    local ok_max, value = pcall(vise.native.call, "PED::GET_PED_MAX_HEALTH", "h->i32", ped)
    if ok_max and type(value) == "number" and value > 0 then
        max_hp = math.floor(value)
    end
    local zero = "0x0000000000000000"
    local ok = pcall(vise.native.call, "ENTITY::SET_ENTITY_HEALTH", "h,i32,u64,u64,b,b->", ped, max_hp, zero, zero, false, false)
    set_status(if ok then "Salute ripristinata." else "Cura non riuscita.")
end

local function clean_vehicle(ped)
    local veh = get_vehicle(ped)
    if not veh then
        set_status("Nessun veicolo in uso.")
        return
    end
    local ok = pcall(vise.native.call, "VEHICLE::SET_VEHICLE_DIRT_LEVEL", "h,f32->", veh, 0.0)
    set_status(if ok then "Veicolo pulito." else "Pulizia non riuscita.")
end

local function straighten_vehicle(ped)
    local veh = get_vehicle(ped)
    if not veh then
        set_status("Nessun veicolo in uso.")
        return
    end
    local ok = pcall(vise.native.call, "VEHICLE::SET_VEHICLE_ON_GROUND_PROPERLY", "h,b,i32,b->b", veh, true, 0, true)
    set_status(if ok then "Veicolo raddrizzato." else "Raddrizzamento non riuscito.")
end

local function refill_nitro(ped)
    local veh = get_vehicle(ped)
    if not veh then
        set_status("Nessun veicolo in uso.")
        return
    end
    local ok_has, has = pcall(vise.native.call, "VEHICLE::_HAS_NITROUS", "h->b", veh)
    if not ok_has or has ~= true then
        set_status("Questo veicolo non ha il nitro.")
        return
    end
    local ok = pcall(vise.native.call, "VEHICLE::_SET_NITROUS_LEVEL", "h,f32->", veh, 1.0)
    set_status(if ok then "Nitro ricaricato." else "Ricarica nitro non riuscita.")
end

local function request_spawn_model(model: string, loading: string, done: string, preset: number?)
    if spawn_state ~= nil then
        set_status("Veicolo gia in arrivo...")
        return
    end
    local ok = pcall(vise.native.call, "STREAMING::REQUEST_MODEL", "u64->", model)
    if not ok then
        set_status("Richiesta modello non riuscita.")
        return
    end
    spawn_state = { phase = "load", waited = 0.0, model = model, loading = loading, done = done, preset = preset }
    set_status(loading)
end

local function request_spawn()
    request_spawn_model(SPAWN_MODEL, "Caricamento berlina...", "Berlina creata davanti a te.")
end

local function release_spawn_model(model: string)
    pcall(vise.native.call, "STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", model)
end

local function remove_vehicle_trackers(veh)
    if not vise.native.handle_valid(veh) then
        return
    end
    local ok_exist, exists = pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", veh)
    if not ok_exist or not exists then
        return
    end
    local ok_slot, slot_item = pcall(
        vise.native.call,
        "VEHICLE::_GET_CURRENT_MOD_ITEM_IN_SLOT_ON_VEHICLE",
        "h,u32->u32",
        veh,
        TRACKER_SLOT
    )
    if ok_slot and type(slot_item) == "number" and slot_item ~= 0 and slot_item ~= TRACKER_SLOT then
        pcall(vise.native.call, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", veh, slot_item)
    end
    for _, item in ipairs(TRACKER_ITEMS) do
        pcall(vise.native.call, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", veh, item)
    end
    pcall(vise.native.call, "VEHICLE::_REMOVE_MOD_ITEM_FROM_VEHICLE", "h,u32->", veh, TRACKER_SLOT)
end

local function find_spawned_vehicle(job)
    local ok_set, itemset = pcall(vise.native.call, "ITEMSETS::CREATE_ITEMSET", "b->i32", true)
    if not ok_set or type(itemset) ~= "number" or itemset == 0 then
        return nil
    end
    local best_veh = nil
    local best_dist = 1000000.0
    local ok_fill, count = pcall(
        vise.native.call,
        "ENTITY::_GET_ENTITIES_NEAR_POINT",
        "v3,f32,i32,i32->i32",
        job.x,
        job.y,
        job.z,
        8.0,
        itemset,
        2
    )
    if ok_fill and type(count) == "number" and count > 0 then
        local ok_size, size = pcall(vise.native.call, "ITEMSETS::GET_ITEMSET_SIZE", "i32->i32", itemset)
        if ok_size and type(size) == "number" and size > 0 then
            for i = 0, size - 1 do
                local ok_item, item = pcall(
                    vise.native.call,
                    "ITEMSETS::GET_INDEXED_ITEM_IN_ITEMSET",
                    "i32,i32->i32",
                    i,
                    itemset
                )
                if ok_item and type(item) == "number" and item ~= 0 then
                    local ok_veh, veh = pcall(
                        vise.native.call,
                        "MISC::_GET_VEHICLE_FROM_INDEXED_ITEM",
                        "i32->h",
                        item
                    )
                    if ok_veh and vise.native.handle_valid(veh) then
                        local ok_model, model = pcall(
                            vise.native.call,
                            "ENTITY::GET_ENTITY_MODEL",
                            "h->u64",
                            veh
                        )
                        if ok_model and type(model) == "string" and string.upper(model) == string.upper(job.model) then
                            local ok_pos, vx, vy, vz = pcall(
                                vise.native.call,
                                "ENTITY::GET_ENTITY_COORDS",
                                "h,b->v3",
                                veh,
                                true
                            )
                            if ok_pos and type(vx) == "number" and type(vy) == "number" and type(vz) == "number" then
                                local dx, dy, dz = vx - job.x, vy - job.y, vz - job.z
                                local dist = dx * dx + dy * dy + dz * dz
                                if dist < best_dist then
                                    best_dist = dist
                                    best_veh = veh
                                end
                            end
                        end
                    end
                end
            end
        end
    end
    pcall(vise.native.call, "ITEMSETS::DESTROY_ITEMSET", "i32->", itemset)
    return best_veh
end

local function tick_tracker_cleanup(dt: number)
    if #tracker_jobs == 0 then
        return
    end
    local remaining = {}
    for _, job in ipairs(tracker_jobs) do
        job.age += dt
        local target = TRACKER_CLEANUP_TIMES[job.step]
        while target ~= nil and job.age >= target do
            if job.veh ~= nil then
                local ok_ex, exists = pcall(vise.native.call, "ENTITY::DOES_ENTITY_EXIST", "h->b", job.veh)
                if not ok_ex or not exists then
                    job.veh = nil
                end
            end
            if job.veh == nil then
                job.veh = find_spawned_vehicle(job)
            end
            if job.veh ~= nil then
                if job.preset ~= nil and not job.preset_done then
                    local ok_preset = pcall(vise.native.call, "VEHICLE::_APPLY_VEHICLE_PRESET_BY_HASH", "h,u32->", job.veh, job.preset)
                    if ok_preset then
                        job.preset_done = true
                    end
                end
                remove_vehicle_trackers(job.veh)
            end
            job.step += 1
            target = TRACKER_CLEANUP_TIMES[job.step]
        end
        if job.step <= #TRACKER_CLEANUP_TIMES then
            table.insert(remaining, job)
        end
    end
    tracker_jobs = remaining
end

local function tick_spawn(ped, dt: number)
    local state = spawn_state
    if state == nil then
        return
    end
    state.waited += dt
    if state.phase == "made" then
        if state.waited > MODEL_KEEP_S then
            release_spawn_model(state.model)
            spawn_state = nil
        end
        return
    end
    if state.waited > MODEL_TIMEOUT_S then
        local model = state.model
        spawn_state = nil
        release_spawn_model(model)
        set_status("Modello non caricato in tempo.")
        return
    end
    local ok_loaded, loaded = pcall(vise.native.call, "STREAMING::HAS_MODEL_LOADED", "u64->b", state.model)
    if not ok_loaded or not loaded then
        return
    end
    local ok_pos, x, y, z = pcall(vise.native.call, "ENTITY::GET_ENTITY_COORDS", "h,b->v3", ped, true)
    local ok_fv, fx, fy = pcall(vise.native.call, "ENTITY::GET_ENTITY_FORWARD_VECTOR", "h->v3", ped)
    if not ok_pos or not ok_fv then
        return
    end
    local spawn_x = x + fx * 6.0
    local spawn_y = y + fy * 6.0
    local spawn_z = z + 0.5
    local ok_make, taken = pcall(
        vise.native.call,
        "VISE::_CREATE_VEHICLE",
        "u64,v3,f32->i32",
        state.model,
        spawn_x,
        spawn_y,
        spawn_z,
        math.atan2(-fx, fy)
    )
    if ok_make and taken == 1 then
        spawn_state = {
            phase = "made",
            waited = 0.0,
            model = state.model,
            loading = state.loading,
            done = state.done,
            preset = state.preset,
        }
        table.insert(tracker_jobs, {
            x = spawn_x,
            y = spawn_y,
            z = spawn_z,
            model = state.model,
            age = 0.0,
            step = 1,
            veh = nil,
            preset = state.preset,
            preset_done = false,
        })
        set_status(state.done)
    elseif ok_make and taken == 0 then
        return -- creation queue busy, retry next tick
    else
        local model = state.model
        spawn_state = nil
        release_spawn_model(model)
        set_status(if ok_make then "Veicolo rifiutato dal gioco." else "Creazione veicolo non riuscita.")
    end
end

-- ===== GTA VI UI kit screen =====

local status_rows = {}
local wallet_row, bank_row, stash_row
local vehicle_row, reveal_row, time_row

local function status_row()
    local row = UI.info("Stato", status, { id = "status" })
    status_rows[#status_rows + 1] = row
    return row
end

local function refresh_dynamic_rows()
    if wallet_row then wallet_row.text = balance_text(wallet_balance) end
    if bank_row then bank_row.text = balance_text(bank_balance) end
    if stash_row then stash_row.text = balance_text(stash_balance) end
    if vehicle_row then vehicle_row.text = if in_vehicle then "in uso" else "nessuno" end
    if reveal_row then reveal_row.label = reveal_progress_text() end
    for _, row in ipairs(status_rows) do
        row.text = status
    end
end

local function vehicle_label(car): string
    local make = car.make or ""
    local name = car.name or ""
    if make == "" then
        return name
    end
    local lower_name = string.lower(name)
    local lower_make = string.lower(make)
    if string.sub(lower_name, 1, #lower_make) == lower_make then
        return name
    end
    return make .. " " .. name
end

local function spawn_car(car)
    local label = vehicle_label(car)
    request_spawn_model(car.hash, "Caricamento " .. label .. "...", "Veicolo creato: " .. label .. ".", car.preset)
end

local category_menus = {}
for ci, category in ipairs(CAR_CATEGORIES) do
    local rows = {}
    for _, car in ipairs(category.cars) do
        local chosen = car
        rows[#rows + 1] = UI.action(vehicle_label(chosen), function()
            spawn_car(chosen)
        end, { desc = "Spawn davanti al personaggio" })
    end
    category_menus[ci] = UI.menu(category.label, rows, { footer = "SPECTRE - " .. #category.cars .. " veicoli" })
end

local weather_options = {}
for _, preset in ipairs(WEATHER) do
    weather_options[#weather_options + 1] = preset.label
end

local page_ref = nil
local open_category_menu = nil

local function quick_heal()
    local ped = get_ped()
    if ped then
        heal_player(ped)
    else
        set_status("Giocatore non disponibile.")
    end
end

local function toggle_row(label, value, on_change, desc)
    return UI.toggle(label, value, on_change, { desc = desc })
end

wallet_row = UI.info("Portafoglio", balance_text(wallet_balance), { id = "wallet" })
bank_row = UI.info("Banca (BuckMe)", balance_text(bank_balance), { id = "bank" })
stash_row = UI.info("Cassa", balance_text(stash_balance), { id = "stash" })

local player_tab = {
    UI.action("Comandi rapidi", nil, { detail = { title = "COMANDI", body =
        "Apri: **HOME** oppure {LB} + {RB} + {DPAD_DOWN}.\n\n" ..
        "Muovi: {DPAD} / frecce\nSeleziona: {A} / Invio\nCambia scheda: {LB} / {RB}\nChiudi: {B} / Backspace\nCura rapida: {Y} / F"
    } }),
    UI.header("PROTEZIONE"),
    toggle_row("God mode", god, function(on)
        god = on
        dirty = true
        set_status("God mode " .. (if on then "ON" else "OFF"))
    end, "Il personaggio non subisce danni."),
    toggle_row("Munizioni infinite", infinite_ammo, function(on)
        infinite_ammo = on
        dirty = true
        set_status("Munizioni infinite " .. (if on then "ON" else "OFF"))
    end, "Non consumi colpi con le armi."),
    toggle_row("Mai ricercato", never_wanted, function(on)
        never_wanted = on
        dirty = true
        set_status("Mai ricercato " .. (if on then "ON" else "OFF"))
    end, "Azzera e blocca il livello di ricerca."),
    UI.action("Salute al massimo", function()
        quick_heal()
    end, { desc = "Riporta la salute al valore massimo." }),
    UI.header("MOVIMENTO"),
    toggle_row("Stamina infinita", infinite_stamina, function(on)
        infinite_stamina = on
        dirty = true
        set_status("Stamina infinita " .. (if on then "ON" else "OFF"))
    end, "Non ti stanchi mai."),
    toggle_row("Concentrazione infinita", infinite_focus, function(on)
        infinite_focus = on
        focus_timer = 0.0
        dirty = true
        set_status("Concentrazione infinita " .. (if on then "ON" else "OFF"))
    end, "Mantiene piena l'abilita speciale."),
    toggle_row("Corsa rapida", fast_run, function(on)
        fast_run = on
        dirty = true
        set_status("Corsa rapida " .. (if on then "ON" else "OFF"))
    end, "Velocita di movimento a piedi a 1.6x."),
    toggle_row("Invisibilita", invisible, function(on)
        invisible = on
        dirty = true
        set_status("Invisibilita " .. (if on then "ON" else "OFF"))
    end, "Rende il personaggio invisibile finche e attivo."),
    UI.header("TEMPO"),
    toggle_row("Tempo rallentato", slow_mo, function(on)
        slow_mo = on
        dirty = true
        set_status("Tempo rallentato " .. (if on then "ON" else "OFF"))
    end, "Rallenta il gioco a 0.25x."),
    status_row(),
}

local money_tab = {
    UI.header("SALDI"),
    wallet_row,
    bank_row,
    stash_row,
    UI.header("RICARICA"),
    UI.action("+ $10.000", function() give_cash(10000) end, { desc = "Accredita $10.000 sulla banca." }),
    UI.action("+ $100.000", function() give_cash(100000) end, { desc = "Accredita $100.000 sulla banca." }),
    UI.action("+ $1.000.000", function() give_cash(1000000) end, { desc = "Accredita $1.000.000 sulla banca." }),
    status_row(),
}

vehicle_row = UI.info("Veicolo", if in_vehicle then "in uso" else "nessuno", { id = "vehicle" })
local vehicle_tab = {
    UI.header("RIPARAZIONE"),
    UI.action("Ripara veicolo", function()
        local ped = get_ped()
        if ped then repair_vehicle(ped) else set_status("Giocatore non disponibile.") end
    end, { desc = "Ripara carrozzeria, motore e pneumatici." }),
    UI.action("Pulisci veicolo", function()
        local ped = get_ped()
        if ped then clean_vehicle(ped) else set_status("Giocatore non disponibile.") end
    end, { desc = "Azzera lo sporco e riporta la vernice pulita." }),
    UI.action("Raddrizza veicolo", function()
        local ped = get_ped()
        if ped then straighten_vehicle(ped) else set_status("Giocatore non disponibile.") end
    end, { desc = "Rimette il veicolo dritto sulle ruote." }),
    UI.header("POTENZA"),
    UI.action("Boost (+45 m/s)", function()
        local ped = get_ped()
        if ped then boost_vehicle(ped) else set_status("Giocatore non disponibile.") end
    end, { desc = "Scatto immediato in avanti." }),
    UI.action("Nitro pieno", function()
        local ped = get_ped()
        if ped then refill_nitro(ped) else set_status("Giocatore non disponibile.") end
    end, { desc = "Ricarica al massimo il nitro, se il veicolo ce l'ha." }),
    UI.action("Crea berlina davanti", function()
        request_spawn()
    end, { desc = "Fa comparire una berlina davanti a te." }),
    vehicle_row,
    status_row(),
}

time_row = UI.slider("Ora del giorno", { id = "clock_hour", min = 0, max = 23, step = 1, value = clock_hour }, function(value)
    set_clock_hour(value)
end)

local weather_choice = UI.choice("Meteo", weather_options, weather_index, function(_text, idx)
    weather_index = idx
    apply_weather(idx)
end, { desc = "Scegli il meteo con sinistra/destra." })

reveal_row = UI.action(reveal_progress_text(), function()
    start_reveal_map()
end, { id = "reveal", desc = "Toglie l'offuscamento dalla mappa." })

local world_tab = {
    UI.header("AMBIENTE"),
    weather_choice,
    time_row,
    toggle_row("Blocca orologio", clock_paused, function(on)
        clock_paused = on
        dirty = true
        set_status("Orologio " .. (if on then "bloccato" else "sbloccato"))
    end, "Congela l'orario del gioco."),
    UI.header("VIAGGI"),
    reveal_row,
    UI.action("Teletrasporto al waypoint", function()
        local ped = get_ped()
        if ped then teleport_to_waypoint(ped) else set_status("Giocatore non disponibile.") end
    end, { desc = "Ti porta al waypoint impostato sulla mappa." }),
    status_row(),
}

local auto_tab = {
    UI.header("AUTO"),
}
for ci, category in ipairs(CAR_CATEGORIES) do
    if ci == 10 then
        auto_tab[#auto_tab + 1] = UI.header("ALTRI VEICOLI")
    end
    local menu_for_category = category_menus[ci]
    auto_tab[#auto_tab + 1] = UI.action(category.label, function()
        if menu_for_category ~= nil then
            open_category_menu = menu_for_category
            menu_for_category:open()
        end
    end, { desc = #category.cars .. " veicoli - apri la lista" })
end
auto_tab[#auto_tab + 1] = UI.header("INFORMAZIONI")
auto_tab[#auto_tab + 1] = UI.info("Apertura", "HOME / LB + RB + D-pad giu")
auto_tab[#auto_tab + 1] = status_row()

page_ref = UI.page({
    title = "Spectre",
    tabs = {
        { name = "Giocatore", rows = player_tab },
        { name = "Soldi", rows = money_tab },
        { name = "Veicolo", rows = vehicle_tab },
        { name = "Mondo", rows = world_tab },
        { name = "Auto", rows = auto_tab },
    },
    hints = { { "extra", "Cura rapida" } },
    on_open = function()
        read_clock()
        refresh_balances()
        local ped = get_ped()
        in_vehicle = ped ~= nil and get_vehicle(ped) ~= nil
        if time_row ~= nil then
            time_row.value = clock_hour
        end
        refresh_dynamic_rows()
    end,
    on_key = function(_p, action)
        if action == "extra" then
            quick_heal()
            refresh_dynamic_rows()
        end
    end,
})

local function find_rows(id: string)
    local found = {}
    for _, tab in ipairs(page_ref.tabs) do
        local list = tab.list
        if list ~= nil then
            for _, row in ipairs(list.rows) do
                if row.id == id then
                    found[#found + 1] = row
                end
            end
        end
    end
    return found
end

wallet_row = find_rows("wallet")[1]
bank_row = find_rows("bank")[1]
stash_row = find_rows("stash")[1]
vehicle_row = find_rows("vehicle")[1]
reveal_row = find_rows("reveal")[1]
time_row = find_rows("clock_hour")[1]
status_rows = find_rows("status")

local function toggle_menu()
    if page_ref == nil then
        return
    end
    if UI.is_open(page_ref) then
        UI.close_all()
    else
        page_ref:open()
    end
end

UI.open_with(toggle_menu, { key = MENU_KEY, pad = MENU_PAD_COMBO })

vise.on_tick(function(dt: number)
    -- The world is slowed to 5% while the menu is open; keep the UI on real-time
    -- steps so focus animation and held-direction repeat stay responsive.
    UI.tick(math.max(dt, 1 / 60))
    if not vise.native.available() then
        return
    end

    detect_cash_support()
    tick_reveal_map()

    local was_open = menu_open
    menu_open = page_ref ~= nil and UI.is_open(page_ref)
    if open_category_menu ~= nil and not UI.is_open(open_category_menu) then
        open_category_menu = nil
    end
    local held_menu_button = false
    for _, action in ipairs(MENU_BUTTON_ACTIONS) do
        if UI.input.held(action) then
            held_menu_button = true
            break
        end
    end
    if menu_open then
        menu_block_active = true
    elseif menu_block_active and not held_menu_button then
        menu_block_active = false
    end
    if menu_block_active then
        for _, hash in ipairs(MENU_BLOCKED_ACTIONS) do
            pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, hash, true)
        end
        for _, hash in ipairs(MENU_ALLOWED_ACTIONS) do
            pcall(vise.native.call, "PAD::ENABLE_CONTROL_ACTION", "i32,u32,b->", 0, hash, true)
        end
    end
    if menu_open and open_category_menu == nil and page_ref ~= nil then
        local list = page_ref:list()
        local row = list and list:current()
        local kind = if row ~= nil then row.kind else ""
        if kind == "action" then
            if UI.input.pressed("left") then
                page_ref:set_tab(page_ref.tab - 1)
                UI.input.consume("left")
            elseif UI.input.pressed("right") then
                page_ref:set_tab(page_ref.tab + 1)
                UI.input.consume("right")
            end
        end
    end
    if menu_open ~= was_open then
        dirty = true
    end
    if menu_open and not was_open then
        read_clock()
        refresh_balances()
    end

    local ped = get_ped()

    tick_speed_hud(dt, ped)

    if not ped then
        return
    end

    ticks = ticks + 1
    if menu_open then
        in_vehicle = get_vehicle(ped) ~= nil
        if ticks % 30 == 0 then
            read_clock()
            if time_row ~= nil then
                time_row.value = clock_hour
            end
        end
        if ticks % 60 == 0 then
            refresh_balances()
        end
        refresh_dynamic_rows()
    end
    if dirty or ticks % 30 == 0 then
        apply_now(ped)
    end
    if infinite_focus then
        focus_timer += dt
        if focus_timer >= 0.25 then
            focus_timer = 0.0
            apply_infinite_focus(ped)
        end
    else
        focus_timer = 0.0
    end
    tick_spawn(ped, dt)
    tick_tracker_cleanup(dt)
end)

vise.on_unload(function(reason: string)
    menu_open = false
    if page_ref ~= nil then
        pcall(UI.close_all)
    end
    speed_hud_in_car = false
    speed_hud_last_sig = nil
    speed_hud_gear_veh = nil
    if type(vise.storage) == "table" then
        if type(speed_odo_store) == "table" and speed_hud_odo_key ~= nil then
            pcall(vise.storage.set, SPEED_HUD_ODO_KEY, speed_odo_store)
        end
        pcall(vise.storage.set, SPEED_HUD_KEY, speed_hud_idle_payload(false))
    end
    if reason == "shutdown" then
        vise.log("spectre_menu: shutdown.")
        return
    end
    if vise.native.available() then
        local ped = get_ped()
        if ped then
            if god or applied_god then
                pcall(vise.native.call, "ENTITY::SET_ENTITY_INVINCIBLE", "h,b->", ped, false)
            end
            if infinite_ammo or applied_ammo then
                pcall(vise.native.call, "WEAPON::_SET_PED_INFINITE_AMMO_ALL", "h,b->", ped, false)
                pcall(vise.native.call, "WEAPON::_SET_PED_INFINITE_AMMO_CLIP", "h,b->", ped, false)
            end
            if never_wanted or applied_wanted then
                pcall(vise.native.call, "PLAYER::SET_POLICE_IGNORE_PLAYER", "h,b->", ped, false)
            end
            if fast_run or applied_fast_run then
                pcall(vise.native.call, "PED::SET_PED_MOVE_RATE_OVERRIDE", "h,f32->", ped, 1.0)
            end
            if invisible or applied_invisible then
                pcall(vise.native.call, "ENTITY::SET_ENTITY_VISIBLE", "h,b->", ped, true)
            end
        end
        if clock_paused or applied_clock_paused then
            pcall(vise.native.call, "CLOCK::PAUSE_CLOCK", "b->", false)
        end
        if infinite_stamina or applied_stamina then
            local sp = inf_stamina_ped
            if sp ~= nil and sp ~= ped and not vise.native.handle_valid(sp) then
                sp = nil
            end
            restore_stamina_ped(sp or ped)
        end
        if slow_mo or applied_time_scale ~= 1.0 then
            pcall(vise.native.call, "MISC::SET_TIME_SCALE", "f32->", 1.0)
        end
        if spawn_state ~= nil then
            release_spawn_model(spawn_state.model)
        end
        pcall(vise.native.call, "MISC::CLEAR_OVERRIDE_WEATHER", "->")
        pcall(vise.native.call, "MISC::CLEAR_WEATHER_TYPE_PERSIST", "->")
        pcall(vise.native.call, "MISC::_SET_WEATHER_TYPE_FROZEN", "b->", false)
    end
    god, infinite_ammo, never_wanted, slow_mo, infinite_stamina, infinite_focus = false, false, false, false, false, false
    fast_run, invisible, clock_paused = false, false, false
    reveal_active = false
    applied_god, applied_ammo, applied_wanted, applied_stamina, applied_focus = false, false, false, false, false
    applied_time_scale = 1.0
    applied_fast_run, applied_invisible, applied_clock_paused = false, false, false
    inf_stamina_ped = nil
    focus_timer = 0.0
    spawn_state = nil
    vise.log("spectre_menu: unloaded (" .. tostring(reason) .. "); effects restored.")
end)

vise.log("spectre_menu: v3 loaded (VISE " .. vise_version .. ", natives=" .. tostring(vise.native.available()) .. ")")
