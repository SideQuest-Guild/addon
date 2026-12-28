-- .luacheckrc
std = "lua51"
max_line_length = false
self = false
unused_args = false -- WoW event handler signatures are fixed; many args are unused by design

-- The addon files are a mix of real Blizzard API globals (read-only) and a
-- few globals the addon itself defines and mutates across files.
globals = {
    "SideQuestDB", "SideQuest", "SideQuestJSON", "SideQuestBase64",
    "SLASH_SIDEQUEST1", "SideQuest_OnAddonCompartmentClick",
    -- set by SideQuest Companion's own SideQuest_Inbox addon (Inbox.lua); tests set it too
    "SideQuestCompanionInbox",
    -- set by SideQuest Companion's SideQuest_Inbox/PullRecap.lua after a boss pull; tests set it too
    "SideQuestCompanionPullRecap",
}

-- Blizzard-owned tables: the addon may only set its own keys. Assigning the global itself (even `X = X or {}`)
-- taints it for every Blizzard read: a tainted SlashCmdList got macros' /tm SetRaidTarget forbidden with
-- SideQuest blamed. New keys need listing here.
local writable = { read_only = false }

read_globals = {
    SlashCmdList = { fields = { SIDEQUEST = writable } },
    StaticPopupDialogs = { fields = { SIDEQUEST_CALENDAR_PENDING = writable, SIDEQUEST_UPDATE_READY = writable } },
    "UISpecialFrames",
    -- WoW client API used by the addon
    "UnitGroupRolesAssigned", "LOCALIZED_CLASS_NAMES_MALE", "C_TooltipInfo", "ITEM_CLASSES_ALLOWED",
    "CreateFrame", "UIParent", "GetServerTime", "GetTime", "GetNormalizedRealmName", "date",
    "PlaySoundFile", "StopSound",
    "UnitName", "UnitGUID", "UnitClass", "UnitLevel", "UnitRace", "UnitExists", "UnitIsPlayer", "IsInRaid", "IsInGroup",
    "GetNumGroupMembers", "IsInInstance", "GetInstanceInfo", "LoggingCombat", "GetCVar", "SetCVar",
    "GetNumLootItems", "GetLootSlotLink", "GetLootSourceInfo", "GiveMasterLoot",
    "GetTradePlayerItemLink", "GetTradeTargetItemLink",
    "RANDOM_ROLL_RESULT", "GetCurrentRegion",
    "UnitIsConnected", "CanInspect", "NotifyInspect", "InspectFrame", "GetMasterLootCandidate", "C_Traits", "C_ClassTalents",
    "GetLootMethod", "GetLootSlotType", "LootSlot", "GetLootRollItemInfo", "GetLootRollItemLink", "RollOnLoot", "RandomRoll",
    "LOOT_SLOT_ITEM", "LOOT_SLOT_MONEY", "LOOT_SLOT_CURRENCY",
    "ConvertToRaid", "InviteUnit", "GetGuildInfo",
    "C_GuildInfo", "C_ChatInfo", "C_Item", "C_Timer", "Enum", "C_Calendar", "C_DateAndTime",
    -- Forever's chat/party calls (it has no InviteUnit/ChatFrame_SendTell/ConvertToRaid/IsRaidLeader globals)
    "C_PartyInfo", "ChatFrameUtil", "UnitIsGroupLeader", "UnitIsGroupAssistant", "GetInventoryItemID",
    -- Forever client identity (no realms, First-Surname)
    "RegionalUniqueNamesEnabled", "WOW_PROJECT_ID", "WOW_PROJECT_CAMELOT", "C_NameUtil", "Constants",
    "issecretvalue", "DEFAULT_CHAT_FRAME",
    "StaticPopup_Show", "StaticPopup_Hide", "StaticPopup_Visible",
    -- v2: roster, professions, bank, prep, group placement
    "GetNumGuildMembers", "GetGuildRosterInfo", "GetGuildRosterLastOnline",
    "IsInGuild", "GuildControlGetNumRanks", "GuildControlGetRankName", "CanGuildInvite",
    "C_TradeSkillUI", "GetProfessions", "GetProfessionInfo",
    "GetNumGuildTradeSkill", "GetGuildTradeSkillInfo", "QueryGuildRecipes",
    -- recruitment drives: guild event log (invite/join/quit/remove) + mailbox payouts
    "GetNumGuildEvents", "GetGuildEventInfo", "QueryGuildEventLog",
    "SendMail", "SetSendMailMoney", "GetSendMailMoney", "ClearSendMail", "GetMoney",
    "C_GuildBank", "GetCurrentGuildBankTab", "QueryGuildBankLog",
    "GetNumGuildBankTransactions", "GetGuildBankTransaction",
    "GetNumGuildBankMoneyTransactions", "GetGuildBankMoneyTransaction", "MAX_GUILDBANK_TABS",
    "C_PvP", "GetNumBattlefieldScores", "GetBattlefieldWinner", "RequestBattlefieldScoreData", "UnitFactionGroup",
    "InCombatLockdown", "SendChatMessage", "ChatFrame_SendTell",
    "C_UnitAuras", "UnitBuff", "GetInventoryItemDurability", "C_DurabilityInfo",
    "SetRaidSubgroup", "SwapRaidSubgroup", "GetItemInfo", "IsRaidLeader", "IsPartyLeader", "GameTooltip",
    "C_Texture", "NineSliceUtil", "CreateColor", "ColorMixin",
    "C_Reputation", "TooltipDataProcessor", "hooksecurefunc", "ChatEdit_InsertLink",
    "GetCurrentKeyBoardFocus", "IsModifiedClick", "HandleModifiedItemClick", "MenuUtil",
    -- directory: professions/character/cooldowns/stock
    "C_SkillInfo", "C_SpecializationInfo", "C_Spell", "C_SpellBook", "C_QuestLog",
    "C_Container", "GetAverageItemLevel",
    -- minimap button (LibDBIcon-1.0 through LibStub)
    "LibStub", "LE_PARTY_CATEGORY_INSTANCE",
    -- options panel (Settings API)
    "Settings", "SettingsPanel", "MinimalSliderWithSteppersMixin",
    -- optional third-party price hints (Market.SuggestPrice), never required
    "Auctionator", "TSM_API",
    -- update notice (Updates.lua)
    "C_AddOns", "GetAddOnMetadata", "ReloadUI",
    -- debug log (ADDON_ACTION_BLOCKED/FORBIDDEN, Debug console view)
    "debugstack",
    -- UI/PlaneTheme.lua: swallows a theme repaint's errors the way the client's own event dispatch would
    "geterrorhandler",
    -- UI/PlaneTheme.lua: the optional ../ellesmere-plane/SideQuestPlane addon's public API, never required
    "SideQuestPlane",
}

-- The WoW client has no `os` or `io` library (only the `date`/`time` globals): using them errors in game.
files["SideQuest/"] = { not_globals = { "os", "io" } }

-- Third-party libraries, kept exactly as their authors ship them.
exclude_files = {
    "SideQuest/Libs/LibStub/",
    "SideQuest/Libs/CallbackHandler-1.0/",
    "SideQuest/Libs/LibDataBroker-1.1/",
    "SideQuest/Libs/LibDBIcon-1.0/",
    "SideQuest/Libs/LibDeflate/",
}

-- Test files additionally define/read the WoW API stub and its control table.
files["tests/wowstub.lua"] = {
    globals = {
        "WowStub", "GetServerTime", "GetTime", "UnitName", "UnitGUID", "UnitClass", "UnitLevel", "UnitRace",
        "UnitExists", "UnitIsPlayer",
        "UnitIsConnected", "CanInspect", "NotifyInspect", "GetMasterLootCandidate", "C_Traits", "C_ClassTalents",
        "os", "date", "time",
        "IsInRaid", "IsInGroup", "GetNumGroupMembers", "GetNormalizedRealmName",
        "issecretvalue", "C_GuildInfo", "GetGuildInfo", "IsInInstance",
        "GetInstanceInfo", "GetNumLootItems", "GetLootSlotLink", "GetLootSourceInfo", "GiveMasterLoot",
        "GetLootSlotType", "LootSlot", "GetLootRollItemInfo", "GetLootRollItemLink", "RollOnLoot", "RandomRoll",
        "LOOT_SLOT_ITEM", "LOOT_SLOT_MONEY", "LOOT_SLOT_CURRENCY",
        "LoggingCombat", "GetCVar", "SetCVar",
        "C_Item", "ConvertToRaid", "InviteUnit", "Enum", "C_ChatInfo",
        "C_Timer", "CreateFrame", "UIParent", "DEFAULT_CHAT_FRAME",
        "GetCurrentKeyBoardFocus", "IsModifiedClick", "HandleModifiedItemClick", "IsAltKeyDown", "IsShiftKeyDown",
        "IsControlKeyDown", "hooksecurefunc",
        "GetNumGuildMembers", "GetGuildRosterInfo", "GetGuildRosterLastOnline", "C_TradeSkillUI",
        "IsInGuild", "GuildControlGetNumRanks", "GuildControlGetRankName", "CanGuildInvite",
        "GetProfessions", "GetProfessionInfo", "GetNumGuildTradeSkill", "GetGuildTradeSkillInfo",
        "QueryGuildRecipes", "GetAverageItemLevel",
        "GetNumGuildEvents", "GetGuildEventInfo", "QueryGuildEventLog",
        "SendMail", "SetSendMailMoney", "GetSendMailMoney", "ClearSendMail", "GetMoney",
        "C_SkillInfo", "C_SpecializationInfo", "C_Spell", "C_SpellBook", "C_QuestLog", "C_Reputation",
        "C_Container", "Minimap", "GetCursorPosition", "C_Calendar", "C_DateAndTime",
        "C_GuildBank", "GetCurrentGuildBankTab", "QueryGuildBankLog",
        "GetNumGuildBankTransactions", "GetGuildBankTransaction",
        "GetNumGuildBankMoneyTransactions", "GetGuildBankMoneyTransaction",
        "InCombatLockdown", "SendChatMessage",
        "C_PvP", "GetNumBattlefieldScores", "GetBattlefieldWinner", "RequestBattlefieldScoreData", "UnitFactionGroup",
        "C_UnitAuras", "UnitBuff", "GetInventoryItemDurability", "C_DurabilityInfo",
        "SetRaidSubgroup", "SwapRaidSubgroup", "GetItemInfo",
        "C_Texture", "NineSliceUtil", "CreateColor", "ColorMixin",
        "strmatch", "securecallfunction", "Settings", "SettingsPanel",
        "StaticPopupDialogs", "StaticPopup_Show", "StaticPopup_Hide", "StaticPopup_Visible",
        "ChatFrame_SendTell", "WOW_PROJECT_CAMELOT", "WOW_PROJECT_ID", "RegionalUniqueNamesEnabled",
        "Constants", "C_NameUtil", "C_PartyInfo", "ChatFrameUtil", "UnitIsGroupLeader", "UnitIsGroupAssistant", "GetInventoryItemID",
        "TooltipDataProcessor", "C_AddOns", "ReloadUI", "debugstack", "SlashCmdList", "UISpecialFrames",
    },
}


files["tests/run_tests.lua"] = {
    globals = { "WowStub", "SideQuestDB", "ROOT", "SlashCmdList", "UISpecialFrames", "StaticPopupDialogs" },
}

files["tests/preview/record.lua"] = {
    globals = { "WowStub" },
}

files["tests/test_directory.lua"] = {
    globals = { "WowStub", "GetProfessions" },
}

files["tests/test_ui_directory.lua"] = {
    globals = { "WowStub" },
}

files["tests/test_auctions.lua"] = {
    globals = { "WowStub", "SideQuestDB", "TooltipDataProcessor", "Enum", "UIParent" },
}

files["tests/test_tooltip_offline_crafters.lua"] = {
    globals = { "WowStub", "SideQuestDB", "TooltipDataProcessor", "Enum", "UIParent" },
}

files["tests/test_tooltip_wanted.lua"] = {
    globals = { "WowStub", "SideQuestDB", "TooltipDataProcessor", "Enum", "UIParent" },
}

files["tests/test_crafters_professions_offline.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_pull_recap.lua"] = {
    globals = { "WowStub", "SideQuestDB", "SideQuestCompanionPullRecap" },
}

files["tests/test_guild_item_level_import.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_plane_theme.lua"] = {
    globals = { "WowStub", "SideQuestDB", "MenuUtil" },
}

files["tests/test_guild_battlenet_fallback.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_minimap.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_calendar.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_guild_log.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_herald.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_payouts.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}
files["tests/test_roster.lua"] = {
    globals = { "WowStub", "SideQuestDB", "GetGuildRosterLastOnline" },
}

files["tests/test_recognition.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_ui_join.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_debug.lua"] = {
    globals = { "WowStub", "SideQuestDB", "debugstack" },
}

files["tests/test_recorder.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_ui_console.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_ui_empty_states.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_bank.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_options.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_ui_events.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_recruits.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_recruit_invite.lua"] = {
    globals = { "WowStub" },
}

files["tests/test_ui_guild_rows.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}


files["tests/test_member_export.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}
files["tests/test_identity.lua"] = {
    globals = { "WowStub", "SideQuestDB", "GetNumGuildMembers" },
}

files["tests/test_updates.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_events_sharing.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_pug_roster.lua"] = {
    globals = { "WowStub" },
}

files["tests/test_pug_auto.lua"] = {
    globals = { "WowStub", "LootSlot" },
}

files["tests/test_raid_rules.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_roll_window.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_post_preview.lua"] = {
    globals = { "WowStub", "SideQuestDB", "SideQuestCompanionPullRecap", "GameTooltip", "MenuUtil" },
}

files["tests/test_pug_loot.lua"] = {
    globals = { "WowStub", "SideQuestDB", "MenuUtil", "GetCurrentRegion", "GetTradePlayerItemLink", "GetTradeTargetItemLink", "LE_GAME_ERR_TRADE_COMPLETE" },
}

files["tests/test_loot_sessions.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_loot_history.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_loot_council.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_ui_loot_council.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_recruiting.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_ui_recruiting.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_reserve_chat.lua"] = {
    globals = { "WowStub", "SideQuestDB", "UnitIsGroupLeader", "C_Item" },
}

files["tests/test_loot_reserve.lua"] = {
    globals = { "WowStub", "SideQuestDB", "UnitIsGroupLeader", "C_Item", "C_TooltipInfo", "ITEM_CLASSES_ALLOWED", "RandomRoll" },
}

files["tests/test_softres.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_ui_softres.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}

files["tests/test_combat_logging.lua"] = {
    globals = { "WowStub", "SideQuestDB" },
}
