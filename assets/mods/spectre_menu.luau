-- Spectre Menu v2: expanded single-player menu for LarpCity / VODKA (VISE).
-- Loaded by VISE from <runner>\scripts\spectre_menu.luau.
-- HOME opens/closes. LEFT/RIGHT change page. Hotkeys are listed in the panel.
-- Native calls run only inside vise.on_tick. UI runs only in vise.ui.on_hud.

local MENU_KEY = "HOME"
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

local PAGES = { "PLAYER", "SOLDI", "VEICOLO", "MONDO", "AUTO" }
local AUTO_PAGE = #PAGES
local MENU_BLOCKED_ACTIONS = {}
do
    local action_names = {
        "INPUT_LOOK_LR", "INPUT_LOOK_UD", "INPUT_LOOK_UP_ONLY", "INPUT_LOOK_DOWN_ONLY",
        "INPUT_LOOK_LEFT_ONLY", "INPUT_LOOK_RIGHT_ONLY", "INPUT_ATTACK", "INPUT_AIM",
        "INPUT_MELEE_ATTACK_LIGHT", "INPUT_MELEE_ATTACK_HEAVY",
        "INPUT_MOVE_LR", "INPUT_MOVE_UD", "INPUT_MOVE_UP_ONLY", "INPUT_MOVE_DOWN_ONLY",
        "INPUT_MOVE_LEFT_ONLY", "INPUT_MOVE_RIGHT_ONLY", "INPUT_SPRINT", "INPUT_JUMP",
        "INPUT_DUCK", "INPUT_ENTER", "INPUT_RELOAD",
        "INPUT_VEH_MOVE_LR", "INPUT_VEH_MOVE_UD", "INPUT_VEH_ACCELERATE", "INPUT_VEH_BRAKE",
    }
    for _, name in ipairs(action_names) do
        MENU_BLOCKED_ACTIONS[#MENU_BLOCKED_ACTIONS + 1] = vise.joaat(name)
    end
end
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
local page = 1
local selected_row = 1
local car_category = 1
local car_index = 1
local car_scroll = 0
local pending_tab = 0
local pending_row = 0
local pending_row_page = 0
local pending_cat = 0
local pending_car = 0
local pending_spawn = false
local car_font: number? = nil

local god = false
local infinite_ammo = false
local never_wanted = false
local slow_mo = false
local infinite_stamina = false
local infinite_focus = false
local reveal_active = false
local reveal_done = false
local reveal_failed = false
local reveal_row = 0
local reveal_col = 0
local reveal_sent = 0

local applied_god = false
local applied_ammo = false
local applied_wanted = false
local applied_slowmo = false
local applied_stamina = false
local applied_focus = false
local inf_stamina_ped = nil
local focus_timer = 0.0
local STAMINA_CONFIG_INFINITE = 540

local dirty = true
local ticks = 0
local status = "Pronto."

local wallet_balance = -1
local bank_balance = -1
local stash_balance = -1
local in_vehicle = false
local clock_text = "--:--"
local weather_label = "Dynamic"
local weather_index = #WEATHER

local spawn_state: { phase: string, waited: number, model: string, loading: string, done: string }? = nil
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

    if slow_mo or applied_slowmo then
        local ok = pcall(vise.native.call, "MISC::SET_TIME_SCALE", "f32->", slow_mo and 0.25 or 1.0)
        if ok then
            applied_slowmo = slow_mo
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
        clock_text = string.format("%02d:%02d", hours, minutes)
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

local function request_spawn_model(model: string, loading: string, done: string)
    if spawn_state ~= nil then
        set_status("Veicolo gia in arrivo...")
        return
    end
    local ok = pcall(vise.native.call, "STREAMING::REQUEST_MODEL", "u64->", model)
    if not ok then
        set_status("Richiesta modello non riuscita.")
        return
    end
    spawn_state = { phase = "load", waited = 0.0, model = model, loading = loading, done = done }
    set_status(loading)
end

local function request_spawn()
    request_spawn_model(SPAWN_MODEL, "Caricamento berlina...", "Berlina creata davanti a te.")
end

local function release_spawn_model(model: string)
    pcall(vise.native.call, "STREAMING::SET_MODEL_AS_NO_LONGER_NEEDED", "u64->", model)
end

local function get_current_car()
    local category = CAR_CATEGORIES[car_category]
    if not category then
        return nil, 0
    end
    local total = #category.cars
    if total <= 0 then
        return nil, 0
    end
    local index = car_index
    if index < 1 then
        index = 1
    elseif index > total then
        index = total
    end
    return category.cars[index], total
end

local function spawn_selected_car()
    local car = get_current_car()
    if not car then
        set_status("Nessuna auto selezionata.")
        return
    end
    request_spawn_model(car.hash, "Caricamento " .. car.name .. "...", "Veicolo creato: " .. car.name .. ".")
end

local function clamp_car_scroll()
    local _, total = get_current_car()
    if total <= 0 then
        car_scroll = 0
        return
    end
    if car_index < 1 then
        car_index = 1
    elseif car_index > total then
        car_index = total
    end
    local max_scroll = total - CAR_VISIBLE_ROWS
    if max_scroll < 0 then
        max_scroll = 0
    end
    if car_scroll > max_scroll then
        car_scroll = max_scroll
    end
    if car_index <= car_scroll then
        car_scroll = car_index - 1
    elseif car_index > car_scroll + CAR_VISIBLE_ROWS then
        car_scroll = car_index - CAR_VISIBLE_ROWS
    end
    if car_scroll < 0 then
        car_scroll = 0
    end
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
        }
        table.insert(tracker_jobs, {
            x = spawn_x,
            y = spawn_y,
            z = spawn_z,
            model = state.model,
            age = 0.0,
            step = 1,
            veh = nil,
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

local function row_count_for_page(p: number): number
    if p == 1 then
        return 6
    elseif p == 2 then
        return 3
    elseif p == 3 then
        return 3
    elseif p == 4 then
        return 4
    end
    return 0
end

local function change_page(next_page: number)
    page = next_page
    if page < 1 then
        page = #PAGES
    elseif page > #PAGES then
        page = 1
    end
    if page ~= AUTO_PAGE then
        selected_row = 1
    end
    status = "Pagina: " .. PAGES[page]
end

local function change_category(delta: number)
    car_category += delta
    if car_category < 1 then
        car_category = #CAR_CATEGORIES
    elseif car_category > #CAR_CATEGORIES then
        car_category = 1
    end
    car_index, car_scroll = 1, 0
    status = "Categoria: " .. CAR_CATEGORIES[car_category].label
end

local function get_panel_rect(p: number): (number, number, number, number)
    if p == AUTO_PAGE then
        return 30, 46, 860, 606
    end
    return 30, 110, 560, 360
end

local function auto_category_buttons(): (number, number, number, number, number, number, number, number)
    local x, y, w, h = get_panel_rect(AUTO_PAGE)
    return x + w - 120, y + 92, 40, 24, x + w - 74, y + 92, 40, 24
end

local function auto_spawn_button(): (number, number, number, number)
    local x, y, w, h = get_panel_rect(AUTO_PAGE)
    local px = x + 538
    local list_y = y + 132
    local pw = x + w - 16 - px
    local img_y = list_y + 8
    local img_w = pw - 8
    local img_h = math.floor(img_w / 2)
    local text_y = img_y + img_h + 14
    return px + 12, text_y + 94, pw - 24, 24
end

local AUTO_ROW_H = 48
local AUTO_LIST_W = 504

local function auto_list_layout(): (number, number, number, number)
    local x, y, w, h = get_panel_rect(AUTO_PAGE)
    return x + 16, y + 132, AUTO_LIST_W, AUTO_ROW_H
end

local function move_row(delta: number)
    local count = row_count_for_page(page)
    if count <= 0 then
        return
    end
    selected_row += delta
    if selected_row < 1 then
        selected_row = count
    elseif selected_row > count then
        selected_row = 1
    end
end

local function activate_row(p: number, row: number, ped)
    if p == 1 then
        if row == 1 then
            god = not god
            dirty = true
            set_status("God mode " .. (god and "ON" or "OFF"))
        elseif row == 2 then
            infinite_ammo = not infinite_ammo
            dirty = true
            set_status("Munizioni infinite " .. (infinite_ammo and "ON" or "OFF"))
        elseif row == 3 then
            never_wanted = not never_wanted
            dirty = true
            set_status("Mai ricercato " .. (never_wanted and "ON" or "OFF"))
        elseif row == 4 then
            slow_mo = not slow_mo
            dirty = true
            set_status("Tempo rallentato " .. (slow_mo and "ON" or "OFF"))
        elseif row == 5 then
            infinite_stamina = not infinite_stamina
            dirty = true
            set_status("Stamina infinita " .. (infinite_stamina and "ON" or "OFF"))
        elseif row == 6 then
            infinite_focus = not infinite_focus
            focus_timer = 0.0
            dirty = true
            set_status("Concentrazione infinita " .. (infinite_focus and "ON" or "OFF"))
        end
    elseif p == 2 then
        if row == 1 then
            give_cash(10000)
        elseif row == 2 then
            give_cash(100000)
        elseif row == 3 then
            give_cash(1000000)
        end
    elseif p == 3 then
        if row == 1 then
            if ped then
                repair_vehicle(ped)
            else
                set_status("Giocatore non disponibile.")
            end
        elseif row == 2 then
            if ped then
                boost_vehicle(ped)
            else
                set_status("Giocatore non disponibile.")
            end
        elseif row == 3 then
            request_spawn()
        end
    elseif p == 4 then
        if row == 1 then
            cycle_weather()
        elseif row == 2 then
            advance_clock()
        elseif row == 3 then
            if ped then
                teleport_to_waypoint(ped)
            else
                set_status("Giocatore non disponibile.")
            end
        elseif row == 4 then
            start_reveal_map()
        end
    end
end

vise.on_tick(function(dt: number)
    if not vise.native.available() then
        return
    end

    detect_cash_support()
    tick_reveal_map()

    if car_font == nil and vise.ui.available() and type(vise.ui.load_font) == "function" then
        local ok_font, font = pcall(vise.ui.load_font, "spectre_cars/Roboto-Regular.ttf", 40)
        if ok_font and type(font) == "number" then
            car_font = font
        end
    end

    if vise.input.just_pressed(MENU_KEY) then
        menu_open = not menu_open
        pending_tab, pending_row, pending_row_page = 0, 0, 0
        pending_cat, pending_car, pending_spawn = 0, 0, false
        if menu_open then
            ticks = 0
            refresh_balances()
            read_clock()
        end
        set_status(menu_open and "Menu aperto." or "Menu chiuso.")
    end

    local ped = get_ped()

    tick_speed_hud(dt, ped)

    if menu_open then
        for _, action_hash in ipairs(MENU_BLOCKED_ACTIONS) do
            pcall(vise.native.call, "PAD::DISABLE_CONTROL_ACTION", "i32,u32,b->", 0, action_hash, true)
        end

        if pending_tab > 0 then
            local target = pending_tab
            pending_tab = 0
            change_page(target)
        end
        if pending_cat ~= 0 then
            local delta = pending_cat
            pending_cat = 0
            change_category(delta)
        end
        if pending_car > 0 then
            local idx = pending_car
            pending_car = 0
            if page == AUTO_PAGE then
                car_index = idx
                clamp_car_scroll()
                spawn_selected_car()
            end
        end
        if pending_spawn then
            pending_spawn = false
            if page == AUTO_PAGE then
                spawn_selected_car()
            end
        end
        if pending_row > 0 then
            local r = pending_row
            local p = pending_row_page
            pending_row, pending_row_page = 0, 0
            if page == p and p ~= AUTO_PAGE then
                selected_row = r
                activate_row(p, r, ped)
            end
        end

        if page == AUTO_PAGE then
            if vise.input.just_pressed("LEFT") then
                change_category(-1)
            end
            if vise.input.just_pressed("RIGHT") then
                change_category(1)
            end
            if vise.input.just_pressed("UP") then
                local total = #CAR_CATEGORIES[car_category].cars
                car_index -= 1
                if car_index < 1 then
                    car_index = total
                end
                clamp_car_scroll()
                local car = get_current_car()
                if car then
                    status = car.make .. " " .. car.name .. " (" .. car_index .. "/" .. total .. ")"
                end
            end
            if vise.input.just_pressed("DOWN") then
                local total = #CAR_CATEGORIES[car_category].cars
                car_index += 1
                if car_index > total then
                    car_index = 1
                end
                clamp_car_scroll()
                local car = get_current_car()
                if car then
                    status = car.make .. " " .. car.name .. " (" .. car_index .. "/" .. total .. ")"
                end
            end
            if vise.input.just_pressed("ENTER") or vise.input.just_pressed("RETURN") then
                spawn_selected_car()
            end
        else
            if vise.input.just_pressed("LEFT") then
                change_page(page - 1)
            end
            if vise.input.just_pressed("RIGHT") then
                change_page(page + 1)
            end
            if vise.input.just_pressed("UP") then
                move_row(-1)
            end
            if vise.input.just_pressed("DOWN") then
                move_row(1)
            end
            if vise.input.just_pressed("ENTER") or vise.input.just_pressed("RETURN") then
                activate_row(page, selected_row, ped)
            end
        end
        if vise.input.just_pressed("Q") then
            change_page(page - 1)
        end
        if vise.input.just_pressed("E") then
            change_page(page + 1)
        end
    end

    if not ped then
        return
    end

    ticks = ticks + 1
    if menu_open then
        in_vehicle = get_vehicle(ped) ~= nil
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

    if menu_open then
        if ticks % 30 == 0 then
            read_clock()
        end
        if ticks % 60 == 0 then
            refresh_balances()
        end
    end
end)

vise.ui.on_hud(function()
    if not menu_open or not vise.ui.available() then
        return
    end

    local is_auto = page == AUTO_PAGE
    local x, y, w, h = get_panel_rect(page)
    local tx = x + 16

    local line_h = 16.0
    if type(vise.ui.measure_text) == "function" then
        local ok_m, mw, mh = pcall(vise.ui.measure_text, "Mg")
        if ok_m and type(mh) == "number" and mh > 0 then
            line_h = mh
        end
    end
    local spacing_y = 6.0
    local btn_h = line_h + 8.0

    local win_title = if is_auto then "##spectre_menu_auto" else "##spectre_menu_main"
    local win_w = if is_auto then 536.0 else 560.0
    local win_h = if is_auto then 606.0 else 360.0

    vise.ui.push_color("text", 0.95, 0.93, 1.0, 1.0)
    vise.ui.push_color("button", 0.16, 0.10, 0.24, 0.95)
    vise.ui.push_color("button_hover", 0.45, 0.18, 0.44, 0.98)
    vise.ui.push_color("border", 0.55, 0.22, 0.50, 0.90)
    vise.ui.window(win_title, function()
        vise.ui.push_color("text", 1.0, 1.0, 1.0, 1.0)
        vise.ui.text("SPECTRE MENU")
        vise.ui.pop_color(1)
        vise.ui.push_color("text", 0.78, 0.76, 0.86, 1.0)
        vise.ui.text("Solo single-player - HOME chiude")
        vise.ui.pop_color(1)

        for i = 1, #PAGES do
            if i > 1 then
                vise.ui.same_line()
            end
            if i == page then
                vise.ui.push_color("button", 0.38, 0.16, 0.42, 1.0)
                vise.ui.push_color("text", 1.0, 0.84, 0.35, 1.0)
                if vise.ui.button(PAGES[i]) then
                    pending_tab = i
                end
                vise.ui.pop_color(2)
            else
                if vise.ui.button(PAGES[i]) then
                    pending_tab = i
                end
            end
        end

        local row_count = row_count_for_page(page)
        local selected = selected_row
        if selected < 1 or selected > row_count then
            selected = 1
        end

        if is_auto then
            local category = CAR_CATEGORIES[car_category]
            local total = if category then #category.cars else 0
            if category and total > 0 then
                vise.ui.push_color("text", 0.98, 0.84, 0.36, 1.0)
                vise.ui.text("CATEGORIA: " .. category.label .. "  (" .. car_category .. "/" .. #CAR_CATEGORIES .. ")")
                vise.ui.pop_color(1)
                vise.ui.same_line()
                if vise.ui.button("<") then
                    pending_cat = -1
                end
                vise.ui.same_line()
                if vise.ui.button(">") then
                    pending_cat = 1
                end

                -- Invisible 40px-font buttons give each car row a 48px-tall clickable area;
                -- names, makers and photos are painted on the foreground HUD at the same rows.
                local font_pushed = false
                if car_font ~= nil then
                    local ok_push, pushed = pcall(vise.ui.push_font, car_font)
                    font_pushed = ok_push and pushed == true
                end
                vise.ui.push_color("text", 0.0, 0.0, 0.0, 0.0)
                local row_label = string.rep("M", 32)
                for slot = 1, CAR_VISIBLE_ROWS do
                    local idx = car_scroll + slot
                    if category.cars[idx] then
                        if vise.ui.button(row_label .. "##car_" .. slot) then
                            pending_car = idx
                        end
                    else
                        vise.ui.text(" ")
                    end
                end
                vise.ui.pop_color(1)
                if font_pushed then
                    pcall(vise.ui.pop_font)
                end

                if vise.ui.button("SPAWNA AUTO (INVIO / CLICK)") then
                    pending_spawn = true
                end
            else
                vise.ui.text("Nessuna auto disponibile.")
            end
        elseif page == 1 then
            local labels = {
                "God mode: " .. (god and "ON" or "OFF"),
                "Munizioni infinite: " .. (infinite_ammo and "ON" or "OFF"),
                "Mai ricercato: " .. (never_wanted and "ON" or "OFF"),
                "Tempo rallentato (0.25x): " .. (slow_mo and "ON" or "OFF"),
                "Stamina infinita: " .. (infinite_stamina and "ON" or "OFF"),
                "Concentrazione infinita: " .. (infinite_focus and "ON" or "OFF"),
            }
            for i = 1, #labels do
                local prefix = if i == selected then "> " else "  "
                if vise.ui.button(prefix .. labels[i]) then
                    pending_row = i
                    pending_row_page = page
                end
            end
        elseif page == 2 then
            local labels = { "+ $10.000 (BuckMe)", "+ $100.000 (BuckMe)", "+ $1.000.000 (BuckMe)" }
            for i = 1, #labels do
                local prefix = if i == selected then "> " else "  "
                if vise.ui.button(prefix .. labels[i]) then
                    pending_row = i
                    pending_row_page = page
                end
            end
            vise.ui.push_color("text", 0.72, 0.70, 0.82, 1.0)
            if not cash_supported then
                vise.ui.text("Soldi bloccati: aggiorna VISE per usarli")
                vise.ui.text("La 0.5.0 ha un bug noto sul saldo negativo.")
            else
                vise.ui.text("Portafoglio: " .. balance_text(wallet_balance))
                vise.ui.text("Banca (BuckMe): " .. balance_text(bank_balance))
                vise.ui.text("Cassa: " .. balance_text(stash_balance))
            end
            vise.ui.pop_color(1)
        elseif page == 3 then
            local labels = { "Ripara veicolo", "Boost veicolo (+45 m/s)", "Crea berlina davanti" }
            for i = 1, #labels do
                local prefix = if i == selected then "> " else "  "
                if vise.ui.button(prefix .. labels[i]) then
                    pending_row = i
                    pending_row_page = page
                end
            end
            vise.ui.push_color("text", 0.72, 0.70, 0.82, 1.0)
            vise.ui.text("Veicolo: " .. (in_vehicle and "in uso" or "nessuno"))
            vise.ui.pop_color(1)
        elseif page == 4 then
            local labels = {
                "Cambia meteo (ora: " .. weather_label .. ")",
                "Ora +1 ora (ora: " .. clock_text .. ")",
                "Teletrasporto al waypoint",
                reveal_progress_text(),
            }
            for i = 1, #labels do
                local prefix = if i == selected then "> " else "  "
                if vise.ui.button(prefix .. labels[i]) then
                    pending_row = i
                    pending_row_page = page
                end
            end
        end
    end, {
        x = x,
        y = y,
        w = win_w,
        h = win_h,
        no_title = true,
        no_resize = true,
        no_move = true,
        bg = { 0.03, 0.02, 0.06, 0.92 },
    })
    vise.ui.pop_color(4)

    -- Foreground overlays on top of the ImGui window (photos, names, footer, status).
    vise.ui.draw_rect(x, y, 4, h, 0.95, 0.24, 0.55, 1.0, 2.0)
    if is_auto then
        local category = CAR_CATEGORIES[car_category]
        local total = if category then #category.cars else 0
        if category and total > 0 then
            local selected_index = car_index
            if selected_index < 1 then
                selected_index = 1
            elseif selected_index > total then
                selected_index = total
            end
            local selected = category.cars[selected_index]
            local content_x = x + 12.0
            local content_y = y + 10.0
            local rows_start_y = content_y
                + (line_h + spacing_y)
                + (line_h + spacing_y)
                + (btn_h + spacing_y)
                + (btn_h + spacing_y)
            local row_step = 54.0
            local row_h = 48.0
            for slot = 1, CAR_VISIBLE_ROWS do
                local idx = car_scroll + slot
                local car = category.cars[idx]
                if car then
                    local ry = rows_start_y + (slot - 1) * row_step
                    local is_selected = idx == selected_index
                    if is_selected then
                        vise.ui.draw_rect(content_x, ry, 4, row_h, 0.95, 0.24, 0.55, 1.0, 2.0)
                    end
                    local thumb_x = content_x + 8.0
                    local thumb_y = ry + 3.0
                    vise.ui.draw_rect(thumb_x - 1, thumb_y - 1, 86, 44, 0.02, 0.02, 0.04, 0.95, 4.0)
                    vise.ui.draw_image(car.img, thumb_x, thumb_y, 84, 42, 1.0, 1.0, 1.0, 1.0)
                    if is_selected then
                        vise.ui.draw_text(content_x + 104.0, ry + 7.0, car.name, 1.0, 0.98, 1.0, 1.0)
                    else
                        vise.ui.draw_text(content_x + 104.0, ry + 7.0, car.name, 0.82, 0.80, 0.90, 1.0)
                    end
                    vise.ui.draw_text(content_x + 104.0, ry + 26.0, car.make, 0.62, 0.60, 0.74, 1.0)
                end
            end

            local pvx = x + 540.0
            local pvy = y
            local pvw = x + w - 16.0 - pvx
            local pvh = h
            vise.ui.draw_rect(pvx, pvy, pvw, pvh, 0.05, 0.04, 0.10, 0.90, 8.0)
            vise.ui.draw_rect(pvx, pvy, 4, pvh, 0.95, 0.24, 0.55, 1.0, 2.0)
            if selected then
                local img_x = pvx + 8.0
                local img_y = pvy + 24.0
                local img_w = pvw - 16.0
                local img_h = math.floor(img_w / 2)
                vise.ui.draw_rect(img_x - 1, img_y - 1, img_w + 2, img_h + 2, 0.02, 0.02, 0.04, 1.0, 4.0)
                vise.ui.draw_image(selected.img, img_x, img_y, img_w, img_h, 1.0, 1.0, 1.0, 1.0)
                local text_y = img_y + img_h + 16.0
                vise.ui.draw_text(pvx + 14.0, text_y, selected.name, 1.0, 0.98, 1.0, 1.0)
                vise.ui.draw_text(pvx + 14.0, text_y + 24.0, selected.make, 0.74, 0.70, 0.84, 1.0)
                vise.ui.draw_text(pvx + 14.0, text_y + 50.0, "Categoria: " .. category.label, 0.78, 0.76, 0.86, 1.0)
                vise.ui.draw_text(pvx + 14.0, text_y + 74.0, "Auto " .. selected_index .. " di " .. total, 0.78, 0.76, 0.86, 1.0)
                vise.ui.draw_text(pvx + 14.0, text_y + 112.0, "SU/GIU o mouse: seleziona", 0.70, 0.68, 0.82, 1.0)
                vise.ui.draw_text(pvx + 14.0, text_y + 136.0, "INVIO o click: spawna l'auto", 0.98, 0.84, 0.36, 1.0)
            end
        end
        vise.ui.draw_text(
            tx,
            y + h - 52,
            "Pagina " .. page .. "/" .. #PAGES .. " - SU/GIU/mouse: auto - INVIO/Click: spawna - Q/E: pagina",
            0.60,
            0.58,
            0.68,
            1.0
        )
    else
        vise.ui.draw_text(
            tx,
            y + h - 52,
            "Pagina " .. page .. "/" .. #PAGES .. " - SU/GIU/mouse: riga - INVIO/Click: conferma - SIN/DES: pagina",
            0.60,
            0.58,
            0.68,
            1.0
        )
    end
    vise.ui.draw_text(tx, y + h - 28, status, 0.98, 0.56, 0.84, 1.0)
end)

vise.on_unload(function(reason: string)
    menu_open = false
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
        end
        if infinite_stamina or applied_stamina then
            local sp = inf_stamina_ped
            if sp ~= nil and sp ~= ped and not vise.native.handle_valid(sp) then
                sp = nil
            end
            restore_stamina_ped(sp or ped)
        end
        if slow_mo or applied_slowmo then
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
    reveal_active = false
    applied_god, applied_ammo, applied_wanted, applied_slowmo, applied_stamina, applied_focus = false, false, false, false, false, false
    inf_stamina_ped = nil
    focus_timer = 0.0
    spawn_state = nil
    vise.log("spectre_menu: unloaded (" .. tostring(reason) .. "); effects restored.")
end)

vise.log("spectre_menu: v2 loaded (VISE " .. vise_version .. ", natives=" .. tostring(vise.native.available()) .. ")")
