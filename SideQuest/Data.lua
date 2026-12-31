-- SideQuest/Data.lua
-- Static tables the directory collectors read: professions, craft cooldowns, attunements and tracked
-- reputations. See docs/directory.md. Skill line/faction/quest IDs are the stable values used across
-- every WoW version since Classic; entries specific to Forever's own content (its raids, its reputation
-- gates) are marked unconfirmed below because Forever launches after this was written.

SideQuest = SideQuest or {}
SideQuest.Data = SideQuest.Data or {}
local Data = SideQuest.Data

-- name: English profession name (also the directory wire value). skill_line: the skill line ID used by
-- C_SkillInfo/GetProfessionInfo. primary: true for the two-slot crafting/gathering professions, false for
-- the "secondary" skills everyone can have alongside them.
Data.PROFESSIONS = {
    { name = "Alchemy", skill_line = 171, primary = true },
    { name = "Blacksmithing", skill_line = 164, primary = true },
    { name = "Enchanting", skill_line = 333, primary = true },
    { name = "Engineering", skill_line = 202, primary = true },
    { name = "Herbalism", skill_line = 182, primary = true },
    { name = "Leatherworking", skill_line = 165, primary = true },
    { name = "Mining", skill_line = 186, primary = true },
    { name = "Tailoring", skill_line = 197, primary = true },
    { name = "Skinning", skill_line = 393, primary = true },
    { name = "Cooking", skill_line = 185, primary = false },
    { name = "First Aid", skill_line = 129, primary = false },
    { name = "Fishing", skill_line = 356, primary = false },
}

-- key: the directory's `cd.cooldowns[].key`. profession: which prof section it is read for context only.
-- spell_ids/item_id: how `Character.lua` checks the character knows it and reads its cooldown.
-- length_seconds: documentation only (the real cooldown comes from the API at read time).
-- [UNCONFIRMED] Forever's own tuning of these classic cooldowns (length, whether they survived at all)
-- has not been checked; a wrong spell ID just means this cooldown never shows for anyone.
Data.COOLDOWNS = {
    transmute = {
        label = "Transmute Arcanite",
        profession = "Alchemy",
        spell_ids = { 17187 }, -- Transmute: Arcanite (classic value)
        length_seconds = 172800, -- 2 days (classic value)
    },
}

-- key: `char.attunements[]` entry. raid: display label. quest_ids: any one being flagged completed counts.
-- Forever's Barrow Deeps and Hyjal Summit have no attunement chain (per the contract); only Onyxia does.
Data.ATTUNEMENTS = {
    onyxia = {
        label = "Drakefire Amulet",
        raid = "Onyxia's Lair",
        -- [UNCONFIRMED] classic quest ID for the Alliance chain's final quest ("Drakefire Amulet");
        -- Forever may use a different ID for the same quest. A wrong ID just leaves this step empty.
        quest_ids = { 6502 },
    },
}

-- faction_id: tracked in `char.reputations[]`. [UNCONFIRMED] Forever's own key reputations (whatever
-- gates Barrow Deeps/Hyjal Summit recipes or attunements) are not yet known; Argent Dawn is the one
-- classic reputation the contract's own example uses (faction_id 529) and is kept as a placeholder.
Data.REPUTATIONS = {
    { faction_id = 529, label = "Argent Dawn" },
}

-- Encounter ID -> its name in RAID_DROPS. The game often names the fight, not
-- the boss ("Priestess of the Eclipse" is Anara Chillwind).
Data.RAID_ENCOUNTERS = {
    [3483] = "Well of Sorrow", [3484] = "Amethrax", [3485] = "Ravus and Darlissa", [3486] = "Elder Tangleclaw",
    [3487] = "Del'lynar Songwood", [3488] = "Umbrinoth", [3489] = "Khalith the Dreadspinner",
    [3490] = "Sonya Darkhallow", [3491] = "Deepscar Matriarch",
    [3337] = "Bandalar", [3338] = "Old Gloomlurker", [3339] = "Time-Lost Battalion", [3340] = "Sylvestris Dusksong",
    [3341] = "Anara Chillwind", [3342] = "Elder Minderel", [3343] = "Tracker Stillwind", [3344] = "Ancient of Decay",
    [3345] = "Gharalis the Abyssal", [3346] = "Kathris the Haunted", [3347] = "Council of Thorns",
    [3348] = "Nythus the Dreambound", [3349] = "The Wild King",
}

-- Encounter order and unique drops from the website softres raid_loot.json.
-- A shared drop must never supply evidence of a kill.
Data.RAID_DROPS = {
    ["Barrow Deeps"] = {
        { name = "Deepscar Matriarch", items = {
            279493, 278555, 278611, 278657, 18204, 278607, 278615, 278616, 278656, 278666,
        } },
        { name = "Khalith the Dreadspinner", items = {
            278664, 278934, 278936, 278938, 278939, 278942, 279496, 278659, 278660, 278935,
        } },
        { name = "Elder Tangleclaw", items = {
            278668, 278669, 278958, 278960, 278962, 278963, 279497, 278947, 278959, 278961,
        } },
        { name = "Well of Sorrow", items = {
            278932, 278661, 278928, 278929, 278930, 278931, 278933, 279495, 278667, 278927,
        } },
        { name = "Amethrax", items = {
            278914, 278918, 278920, 278921, 278614, 278658, 278662, 278919, 279494, 278663,
        } },
        { name = "Del'lynar Songwood", items = {
            279499, 278665, 278671, 278937, 278940, 278941, 278943, 278945, 278971, 278975,
        } },
        { name = "Ravus and Darlissa", items = {
            279498, 278556, 278670, 278916, 278964, 278965, 278966, 278967, 278968, 278969, 279034, 279035,
            279036,
        } },
        { name = "Sonya Darkhallow", items = {
            279503, 278944, 278976, 278977, 278978, 278979, 278980, 278981, 279037, 279038, 279039, 269027,
            276786, 278987, 278957,
        } },
        { name = "Umbrinoth", items = {
            278613, 278655, 278913, 278924, 278925, 278946, 278951, 278956, 278970, 278988, 278678, 278985,
            278608, 278917, 278922, 278923, 278926, 278986, 278990, 280573, 278973, 278989,
        } },
        { name = "Unassigned", items = {
            278915, 278948, 278972, 278974,
        } },
        { name = "Trash", items = {
            278992, 279511, 279512, 278991,
        } },
    },
    ["Hyjal Summit"] = {
        { name = "Bandalar", items = {
            278496, 278202, 278203, 278204, 278205, 278206, 278207, 278208, 278209, 278210, 278211, 278212,
            278509, 278519, 18202, 278213, 278214, 278215, 278513,
        } },
        { name = "Ancient of Decay", items = {
            278251, 279485, 278217, 278236, 278237, 278238, 278239, 278240, 278247, 278248, 278250, 278253,
            278270, 278271, 278511, 279484, 279486, 278497, 278216, 272403,
        } },
        { name = "Time-Lost Battalion", items = {
            278264, 278266, 278267, 278269, 278526, 278218, 278254, 278255, 278256, 278257, 278258, 278259,
            278260, 278263, 278268, 279489, 278498, 278520, 278539,
        } },
        { name = "Sylvestris Dusksong", items = {
            278278, 18203, 278219, 278220, 278272, 278273, 278274, 278275, 278277, 278280, 278294, 278295,
            278296, 278297, 278546, 278298, 278537, 278547, 278499,
        } },
        { name = "Old Gloomlurker", items = {
            278226, 278227, 278413, 278414, 278416, 278417, 278418, 278419, 278420, 278421, 278422, 278424,
            278425, 278426, 278514, 278503, 278508, 278510,
        } },
        { name = "Gharalis the Abyssal", items = {
            278504, 278228, 278428, 278430, 278431, 278432, 278433, 278434, 278435, 278436, 278438, 278439,
            278440, 278442, 279491, 280206, 278545, 279492,
        } },
        { name = "Kathris the Haunted", items = {
            278449, 278450, 278463, 279028, 279029, 279030, 278229, 278453, 278505, 278445, 278474,
        } },
        { name = "Elder Minderel", items = {
            278312, 278480, 278314, 278315, 278316, 278317, 278318, 278319, 278320, 278542, 278501, 278222,
            278313, 278541, 278223, 278321, 278322, 278323, 278544,
        } },
        { name = "Anara Chillwind", items = {
            278500, 278221, 278299, 278301, 278302, 278303, 278304, 278305, 278306, 278309, 278300, 278307,
            278308, 278310, 278311, 278524, 278538, 278540, 279487,
        } },
        { name = "Tracker Stillwind", items = {
            278224, 278451, 279040, 279041, 279042, 278389, 278390, 278412, 278502, 278410, 278393, 16665,
        } },
        { name = "Council of Thorns", items = {
            278455, 278506, 278443, 278456, 279488, 279490, 278392, 278407, 278409, 278446, 278447, 278454,
            278457, 278458, 278459, 278460, 278522, 278411,
        } },
        { name = "The Wild King", items = {
            279024, 279025, 279026, 280213, 278488, 278477, 278481, 278486, 278487, 278495, 279482, 280205,
            280208, 280209, 280210, 280211, 280212, 291869, 278427, 278478, 280207, 280603,
        } },
        { name = "Nythus the Dreambound", items = {
            278394, 278395, 278405, 278429, 278461, 278464, 278473, 278475, 278507, 278444, 278448, 278476,
            266151, 278441, 278452, 278408,
        } },
        { name = "Trash", items = {
            279514, 279515, 279516, 279517, 279518, 279513,
        } },
    },
    ["Onyxia's Lair"] = {
        { name = "Onyxia", items = {
            17064, 17068, 17075, 17966, 18423, 18705, 21108, 228166, 278548, 278549, 278550, 278551,
            278552, 278553, 279031, 279032, 279033, 279047, 17078, 18205, 18813, 228162, 228165, 17067,
        } },
    },
}

return Data
