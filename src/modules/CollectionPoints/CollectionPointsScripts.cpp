/*
 * CollectionPoints - first-kill points for dungeon and raid bosses.
 *
 * Boss lists are configured in the world database (collection_points_instance / collection_points_boss);
 * progress and the account balance live in characters.collection_points_* and auth.account_shop_points.
 * The whole feature is off until CollectionPoints.Enable = 1 in the config.
 */

#include "ScriptMgr.h"
#include "Chat.h"
#include "ChatCommand.h"
#include "ChatPackets.h"
#include "Config.h"
#include "Creature.h"
#include "DB2Stores.h"
#include "DatabaseEnv.h"
#include "Group.h"
#include "InstanceResetSchedule.h"
#include "Item.h"
#include "ItemTemplate.h"
#include "Log.h"
#include "Map.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "RBAC.h"
#include "StringFormat.h"
#include "World.h"
#include "WorldSession.h"

#include <ctime>
#include <map>
#include <set>
#include <sstream>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <vector>

using namespace Trinity::ChatCommands;

namespace
{
enum CollectionKind : uint8
{
    KIND_DUNGEON = 0,
    KIND_RAID    = 1
};

struct CollectionInstance
{
    std::string Key;
    std::string Name;
    uint8 Kind = KIND_DUNGEON;
    uint8 ResetInterval = 0;      // MapDifficultyResetInterval: 0 permanent, 1 daily, 2 weekly, 3 three days, 4 five days
    bool ClearBonus = true;
    int32 Ordering = 0;
};

struct CollectionBoss
{
    uint32 Entry = 0;
    std::string InstanceKey;
    std::string Name;
    bool RequiredForClear = true;
};

struct CollectionSettings
{
    bool Enabled = false;
    uint32 DungeonBossPoints = 1;
    uint32 RaidBossPoints = 5;
    uint32 DungeonClearBonus = 1;
    uint32 RaidClearBonus = 5;
    bool Announce = true;
    int32 ResetWeekDay = 2;
    int32 ResetHour = 8;
    uint32 TaxiNodeRewardPoints = 1;       // points per discovered faction flight point (per account, shared by all characters)
    uint32 ProfessionItemPoints = 1;       // points per submitted profession item (per account, once per item)
};

struct ProfessionDef
{
    std::string Key;
    std::string Name;
    int32 Ordering = 0;
    uint32 ClearBonus = 0;    // extra account points once every item of the profession is collected
};

struct ProfessionItem
{
    std::string ProfessionKey;
    uint8 Kind = 0;           // 0 = gather, 1 = craft
    uint32 ItemId = 0;
    uint32 ItemLevel = 0;
    int32 Ordering = 0;
};

struct StoryChain
{
    std::string Key;
    std::string Name;
    uint8 Faction = 2;          // 0 = Alliance, 1 = Horde, 2 = Both
    uint8 MinLevel = 1;
    uint8 MaxLevel = 60;
    uint8 Steps = 0;
    uint32 RewardPoints = 10;
    uint32 StartQuestID = 0;
    std::string StartNpc;
    std::string StartMap;
    int32 Ordering = 0;
    bool Enabled = true;
    std::vector<uint32> Quests;
    std::set<uint32> Finals;
};

struct RareCreature
{
    uint32 Entry = 0;
    std::string Name;
    uint16 MapId = 0;
    uint8 MinLevel = 0;
    uint8 MaxLevel = 0;
    uint8 Classification = 0;
    uint32 DisplayId = 0;
    uint32 Points = 1;
};

struct AccountQuestState
{
    std::set<uint32> Completed;
    std::set<uint32> Active;
};

class CollectionPointsMgr
{
public:
    static CollectionPointsMgr& Instance()
    {
        static CollectionPointsMgr instance;
        return instance;
    }

    void LoadSettings()
    {
        _settings.Enabled = sConfigMgr->GetBoolDefault("CollectionPoints.Enable", false);
        _settings.DungeonBossPoints = uint32(std::max(0, sConfigMgr->GetIntDefault("CollectionPoints.DungeonBossPoints", 1)));
        _settings.RaidBossPoints = uint32(std::max(0, sConfigMgr->GetIntDefault("CollectionPoints.RaidBossPoints", 5)));
        _settings.DungeonClearBonus = uint32(std::max(0, sConfigMgr->GetIntDefault("CollectionPoints.DungeonClearBonus", 1)));
        _settings.RaidClearBonus = uint32(std::max(0, sConfigMgr->GetIntDefault("CollectionPoints.RaidClearBonus", 5)));
        _settings.Announce = sConfigMgr->GetBoolDefault("CollectionPoints.Announce", true);
        _settings.ResetWeekDay = sConfigMgr->GetIntDefault("ResetSchedule.WeekDay", 2);
        _settings.ResetHour = sConfigMgr->GetIntDefault("ResetSchedule.Hour", 8);
        _settings.TaxiNodeRewardPoints = uint32(std::max(0, sConfigMgr->GetIntDefault("CollectionPoints.TaxiNodeRewardPoints", 1)));
        _settings.ProfessionItemPoints = uint32(std::max(0, sConfigMgr->GetIntDefault("CollectionPoints.ProfessionItemPoints", 1)));
    }

    void EnsureTables()
    {
        CharacterDatabase.DirectPExecute(
            "CREATE TABLE IF NOT EXISTS `collection_points_boss` ("
            "`AccountID` INT UNSIGNED NOT NULL,"
            "`CreatureEntry` INT UNSIGNED NOT NULL,"
            "`PeriodKey` INT UNSIGNED NOT NULL DEFAULT 0,"
            "`Points` INT UNSIGNED NOT NULL DEFAULT 0,"
            "`ClaimedAt` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,"
            "PRIMARY KEY (`AccountID`,`CreatureEntry`,`PeriodKey`)"
            ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        CharacterDatabase.DirectPExecute(
            "CREATE TABLE IF NOT EXISTS `collection_points_clear` ("
            "`AccountID` INT UNSIGNED NOT NULL,"
            "`InstanceKey` VARCHAR(64) NOT NULL,"
            "`PeriodKey` INT UNSIGNED NOT NULL DEFAULT 0,"
            "`Points` INT UNSIGNED NOT NULL DEFAULT 0,"
            "`ClaimedAt` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,"
            "PRIMARY KEY (`AccountID`,`InstanceKey`,`PeriodKey`)"
            ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        CharacterDatabase.DirectPExecute(
            "CREATE TABLE IF NOT EXISTS `collection_points_taxi_account` ("
            "`AccountID` INT UNSIGNED NOT NULL,"
            "`TaxiNodeID` INT UNSIGNED NOT NULL,"
            "`Points` INT UNSIGNED NOT NULL DEFAULT 0,"
            "`ClaimedAt` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,"
            "PRIMARY KEY (`AccountID`,`TaxiNodeID`)"
            ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        WorldDatabase.DirectPExecute(
            "CREATE TABLE IF NOT EXISTS `collection_points_story` ("
            "`ChainKey` VARCHAR(32) NOT NULL,"
            "`Name` VARCHAR(64) NOT NULL,"
            "`Faction` TINYINT UNSIGNED NOT NULL DEFAULT 2,"
            "`MinLevel` TINYINT UNSIGNED NOT NULL DEFAULT 1,"
            "`MaxLevel` TINYINT UNSIGNED NOT NULL DEFAULT 60,"
            "`Steps` TINYINT UNSIGNED NOT NULL DEFAULT 0,"
            "`RewardPoints` INT UNSIGNED NOT NULL DEFAULT 10,"
            "`StartQuestID` INT UNSIGNED NOT NULL DEFAULT 0,"
            "`StartNpc` VARCHAR(128) NOT NULL DEFAULT '',"
            "`StartMap` VARCHAR(64) NOT NULL DEFAULT '',"
            "`Ordering` INT NOT NULL DEFAULT 0,"
            "`Enabled` TINYINT UNSIGNED NOT NULL DEFAULT 1,"
            "PRIMARY KEY (`ChainKey`)"
            ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        WorldDatabase.DirectPExecute(
            "CREATE TABLE IF NOT EXISTS `collection_points_story_quest` ("
            "`ChainKey` VARCHAR(32) NOT NULL,"
            "`QuestID` INT UNSIGNED NOT NULL,"
            "`IsFinal` TINYINT UNSIGNED NOT NULL DEFAULT 0,"
            "PRIMARY KEY (`ChainKey`,`QuestID`)"
            ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        CharacterDatabase.DirectPExecute(
            "CREATE TABLE IF NOT EXISTS `collection_points_story` ("
            "`AccountID` INT UNSIGNED NOT NULL,"
            "`ChainKey` VARCHAR(32) NOT NULL,"
            "`Points` INT UNSIGNED NOT NULL DEFAULT 0,"
            "`ClaimedAt` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,"
            "PRIMARY KEY (`AccountID`,`ChainKey`)"
            ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        WorldDatabase.DirectPExecute(
            "CREATE TABLE IF NOT EXISTS `collection_points_profession` ("
            "`ProfessionKey` VARCHAR(32) NOT NULL,"
            "`Name` VARCHAR(64) NOT NULL,"
            "`Ordering` INT NOT NULL DEFAULT 0,"
            "`Enabled` TINYINT UNSIGNED NOT NULL DEFAULT 1,"
            "`ClearBonus` INT UNSIGNED NOT NULL DEFAULT 0,"
            "PRIMARY KEY (`ProfessionKey`)"
            ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        WorldDatabase.DirectPExecute(
            "CREATE TABLE IF NOT EXISTS `collection_points_profession_item` ("
            "`ProfessionKey` VARCHAR(32) NOT NULL,"
            "`Kind` TINYINT UNSIGNED NOT NULL DEFAULT 0,"
            "`ItemID` INT UNSIGNED NOT NULL,"
            "`ItemLevel` SMALLINT UNSIGNED NOT NULL DEFAULT 0,"
            "`Ordering` INT NOT NULL DEFAULT 0,"
            "`Enabled` TINYINT UNSIGNED NOT NULL DEFAULT 1,"
            "PRIMARY KEY (`ProfessionKey`,`Kind`,`ItemID`),"
            "KEY `idx_item` (`ItemID`)"
            ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        CharacterDatabase.DirectPExecute(
            "CREATE TABLE IF NOT EXISTS `collection_points_profession` ("
            "`AccountID` INT UNSIGNED NOT NULL,"
            "`ItemID` INT UNSIGNED NOT NULL,"
            "`Points` INT UNSIGNED NOT NULL DEFAULT 1,"
            "`ClaimedAt` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,"
            "PRIMARY KEY (`AccountID`,`ItemID`)"
            ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        CharacterDatabase.DirectPExecute(
            "CREATE TABLE IF NOT EXISTS `collection_points_profession_clear` ("
            "`AccountID` INT UNSIGNED NOT NULL,"
            "`ProfessionKey` VARCHAR(32) NOT NULL,"
            "`Points` INT UNSIGNED NOT NULL DEFAULT 0,"
            "`ClaimedAt` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,"
            "PRIMARY KEY (`AccountID`,`ProfessionKey`)"
            ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        WorldDatabase.DirectPExecute(
            "CREATE TABLE IF NOT EXISTS `collection_points_rare` ("
            "`CreatureEntry` INT UNSIGNED NOT NULL,"
            "`Name` VARCHAR(128) NOT NULL,"
            "`MapId` SMALLINT UNSIGNED NOT NULL DEFAULT 0,"
            "`MinLevel` TINYINT UNSIGNED NOT NULL DEFAULT 0,"
            "`MaxLevel` TINYINT UNSIGNED NOT NULL DEFAULT 0,"
            "`Classification` TINYINT UNSIGNED NOT NULL DEFAULT 0,"
            "`DisplayId` INT UNSIGNED NOT NULL DEFAULT 0,"
            "`Points` INT UNSIGNED NOT NULL DEFAULT 1,"
            "`Ordering` INT UNSIGNED NOT NULL DEFAULT 0,"
            "`Enabled` TINYINT UNSIGNED NOT NULL DEFAULT 1,"
            "PRIMARY KEY (`CreatureEntry`),"
            "KEY `idx_group` (`MapId`,`MinLevel`,`Ordering`)"
            ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
        CharacterDatabase.DirectPExecute(
            "CREATE TABLE IF NOT EXISTS `collection_points_rare` ("
            "`AccountID` INT UNSIGNED NOT NULL,"
            "`CreatureEntry` INT UNSIGNED NOT NULL,"
            "`Points` INT UNSIGNED NOT NULL DEFAULT 1,"
            "`ClaimedAt` TIMESTAMP NOT NULL DEFAULT CURRENT_TIMESTAMP,"
            "PRIMARY KEY (`AccountID`,`CreatureEntry`)"
            ") ENGINE=InnoDB DEFAULT CHARSET=utf8mb4");
    }

    void LoadTables()
    {
        _instances.clear();
        _instanceOrder.clear();
        _bosses.clear();
        _bossByEntry.clear();
        _stories.clear();
        _storyOrder.clear();
        _professions.clear();
        _professionOrder.clear();
        _professionItems.clear();
        _professionItemIds.clear();
        _rares.clear();
        _rareByEntry.clear();

        if (QueryResult result = WorldDatabase.Query(
            "SELECT InstanceKey, Name, Kind, ResetInterval, ClearBonus, Ordering FROM collection_points_instance WHERE Enabled = 1 ORDER BY Ordering, InstanceKey"))
        {
            do
            {
                Field* fields = result->Fetch();
                CollectionInstance inst;
                inst.Key = fields[0].GetString();
                inst.Name = Sanitize(fields[1].GetString());
                inst.Kind = fields[2].GetUInt8();
                inst.ResetInterval = fields[3].GetUInt8();
                inst.ClearBonus = fields[4].GetUInt8() != 0;
                inst.Ordering = fields[5].GetInt32();
                if (inst.Key.empty() || _instances.count(inst.Key))
                    continue;
                _instances.emplace(inst.Key, inst);
                _instanceOrder.push_back(inst.Key);
            } while (result->NextRow());
        }

        if (QueryResult result = WorldDatabase.Query(
            "SELECT CreatureEntry, InstanceKey, Name, RequiredForClear FROM collection_points_boss WHERE Enabled = 1"))
        {
            do
            {
                Field* fields = result->Fetch();
                CollectionBoss boss;
                boss.Entry = fields[0].GetUInt32();
                boss.InstanceKey = fields[1].GetString();
                boss.Name = Sanitize(fields[2].GetString());
                boss.RequiredForClear = fields[3].GetUInt8() != 0;
                if (!boss.Entry || !_instances.count(boss.InstanceKey))
                {
                    TC_LOG_ERROR("module.collectionpoints", "collection_points_boss {} references an unknown instance '{}'", boss.Entry, boss.InstanceKey);
                    continue;
                }
                if (_bossByEntry.count(boss.Entry))
                {
                    TC_LOG_ERROR("module.collectionpoints", "collection_points_boss {} is listed more than once", boss.Entry);
                    continue;
                }
                _bosses.push_back(boss);
                _bossByEntry.emplace(boss.Entry, boss);
            } while (result->NextRow());
        }

        if (QueryResult result = WorldDatabase.Query(
            "SELECT ChainKey, Name, Faction, MinLevel, MaxLevel, Steps, RewardPoints, StartQuestID, StartNpc, StartMap, Ordering FROM collection_points_story WHERE Enabled = 1 ORDER BY Ordering, ChainKey"))
        {
            do
            {
                Field* fields = result->Fetch();
                StoryChain chain;
                chain.Key = fields[0].GetString();
                chain.Name = Sanitize(fields[1].GetString());
                chain.Faction = fields[2].GetUInt8();
                chain.MinLevel = fields[3].GetUInt8();
                chain.MaxLevel = fields[4].GetUInt8();
                chain.Steps = fields[5].GetUInt8();
                chain.RewardPoints = fields[6].GetUInt32();
                chain.StartQuestID = fields[7].GetUInt32();
                chain.StartNpc = Sanitize(fields[8].GetString());
                chain.StartMap = Sanitize(fields[9].GetString());
                chain.Ordering = fields[10].GetInt32();
                if (chain.Key.empty() || _stories.count(chain.Key))
                    continue;
                _stories.emplace(chain.Key, chain);
                _storyOrder.push_back(chain.Key);
            } while (result->NextRow());
        }

        if (QueryResult result = WorldDatabase.Query("SELECT ChainKey, QuestID, IsFinal FROM collection_points_story_quest"))
        {
            do
            {
                Field* fields = result->Fetch();
                std::string key = fields[0].GetString();
                uint32 questId = fields[1].GetUInt32();
                bool isFinal = fields[2].GetUInt8() != 0;
                auto itr = _stories.find(key);
                if (itr == _stories.end())
                    continue;
                itr->second.Quests.push_back(questId);
                if (isFinal)
                    itr->second.Finals.insert(questId);
            } while (result->NextRow());
        }

        if (QueryResult result = WorldDatabase.Query(
            "SELECT ProfessionKey, Name, Ordering, ClearBonus FROM collection_points_profession WHERE Enabled = 1 ORDER BY Ordering, ProfessionKey"))
        {
            do
            {
                Field* fields = result->Fetch();
                ProfessionDef def;
                def.Key = fields[0].GetString();
                def.Name = Sanitize(fields[1].GetString());
                def.Ordering = fields[2].GetInt32();
                def.ClearBonus = fields[3].GetUInt32();
                if (def.Key.empty() || _professions.count(def.Key))
                    continue;
                _professions.emplace(def.Key, def);
                _professionOrder.push_back(def.Key);
            } while (result->NextRow());
        }

        if (QueryResult result = WorldDatabase.Query(
            "SELECT i.ProfessionKey, i.Kind, i.ItemID, i.ItemLevel, i.Ordering "
            "FROM collection_points_profession_item i "
            "JOIN collection_points_profession p ON p.ProfessionKey = i.ProfessionKey AND p.Enabled = 1 "
            "WHERE i.Enabled = 1 ORDER BY i.ProfessionKey, i.Kind, i.ItemLevel, i.Ordering, i.ItemID"))
        {
            do
            {
                Field* fields = result->Fetch();
                ProfessionItem item;
                item.ProfessionKey = fields[0].GetString();
                item.Kind = fields[1].GetUInt8() ? 1 : 0;
                item.ItemId = fields[2].GetUInt32();
                item.ItemLevel = fields[3].GetUInt32();
                item.Ordering = fields[4].GetInt32();
                if (!item.ItemId || !_professions.count(item.ProfessionKey))
                    continue;
                _professionItems[item.ProfessionKey].push_back(item);
                _professionItemIds.insert(item.ItemId);
            } while (result->NextRow());
        }

        if (QueryResult result = WorldDatabase.Query(
            "SELECT CreatureEntry, Name, MapId, MinLevel, MaxLevel, Classification, DisplayId, Points "
            "FROM collection_points_rare WHERE Enabled = 1 ORDER BY Ordering, CreatureEntry"))
        {
            do
            {
                Field* fields = result->Fetch();
                RareCreature rare;
                rare.Entry = fields[0].GetUInt32();
                rare.Name = Sanitize(fields[1].GetString());
                rare.MapId = fields[2].GetUInt16();
                rare.MinLevel = fields[3].GetUInt8();
                rare.MaxLevel = fields[4].GetUInt8();
                rare.Classification = fields[5].GetUInt8();
                rare.DisplayId = fields[6].GetUInt32();
                rare.Points = fields[7].GetUInt32();
                if (!rare.Entry || _rareByEntry.count(rare.Entry))
                    continue;
                if (rare.Name.empty())
                    rare.Name = "Creature " + std::to_string(rare.Entry);
                _rares.push_back(rare);
                _rareByEntry.emplace(rare.Entry, rare);
            } while (result->NextRow());
        }

        TC_LOG_INFO("module.collectionpoints", "Loaded {} collection point instances, {} bosses, {} story chains, {} profession items and {} rare creatures (enabled={})",
            _instances.size(), _bosses.size(), _stories.size(), _professionItemIds.size(), _rares.size(), _settings.Enabled);
    }

    CollectionSettings const& Settings() const { return _settings; }

    uint32 BossPoints(CollectionInstance const& inst) const
    {
        return inst.Kind == KIND_RAID ? _settings.RaidBossPoints : _settings.DungeonBossPoints;
    }

    uint32 ClearPoints(CollectionInstance const& inst) const
    {
        return inst.Kind == KIND_RAID ? _settings.RaidClearBonus : _settings.DungeonClearBonus;
    }

    uint32 GetBalance(uint32 accountId) const
    {
        if (QueryResult result = LoginDatabase.PQuery("SELECT Points FROM account_shop_points WHERE AccountID = {}", accountId))
            return (*result)[0].GetUInt32();
        return 0;
    }

    void AddBalance(uint32 accountId, uint32 points) const
    {
        if (!points)
            return;
        LoginDatabase.DirectPExecute(
            "INSERT INTO account_shop_points (AccountID, Points) VALUES ({0}, {1}) "
            "ON DUPLICATE KEY UPDATE Points = Points + {1}", accountId, points);
    }

    bool HasProfessionClear(uint32 accountId, std::string const& key) const
    {
        return CharacterDatabase.PQuery(
            "SELECT 1 FROM `collection_points_profession_clear` WHERE `AccountID` = {} AND `ProfessionKey` = '{}'",
            accountId, key) != nullptr;
    }

    bool IsProfessionComplete(uint32 accountId, std::string const& key) const
    {
        auto const itemItr = _professionItems.find(key);
        if (itemItr == _professionItems.end() || itemItr->second.empty())
            return false;

        std::set<uint32> needed;
        for (ProfessionItem const& item : itemItr->second)
            needed.insert(item.ItemId);

        std::set<uint32> collected;
        if (QueryResult result = CharacterDatabase.PQuery(
            "SELECT `ItemID` FROM `collection_points_profession` WHERE `AccountID` = {}", accountId))
        {
            do
                collected.insert((*result)[0].GetUInt32());
            while (result->NextRow());
        }

        for (uint32 itemId : needed)
            if (!collected.count(itemId))
                return false;
        return true;
    }

    // Awards the full-collection bonus once per account and profession.
    void GrantPendingProfessionClears(Player* player, uint32 accountId, std::vector<std::string>* newlyCleared = nullptr)
    {
        if (!_settings.Enabled || !accountId)
            return;

        for (std::string const& key : _professionOrder)
        {
            ProfessionDef const& def = _professions.at(key);
            if (!def.ClearBonus || HasProfessionClear(accountId, def.Key))
                continue;
            if (!IsProfessionComplete(accountId, def.Key))
                continue;

            CharacterDatabase.DirectPExecute(
                "INSERT IGNORE INTO `collection_points_profession_clear` (`AccountID`,`ProfessionKey`,`Points`) VALUES ({}, '{}', {})",
                accountId, def.Key, def.ClearBonus);
            AddBalance(accountId, def.ClearBonus);
            if (newlyCleared)
                newlyCleared->push_back(def.Key);
            if (player && player->GetSession())
                ChatHandler(player->GetSession()).SendSysMessage(
                    Trinity::StringFormat("专业「{}」全部收集完成，额外获得 {} 积分！", def.Name, def.ClearBonus));
            TC_LOG_INFO("module.collectionpoints", "account {} cleared profession {} (+{} bonus points)",
                accountId, def.Key, def.ClearBonus);
        }
    }

    uint32 GetEarnedTotal(uint32 accountId) const
    {
        if (QueryResult result = CharacterDatabase.PQuery(
            "SELECT COALESCE((SELECT SUM(Points) FROM collection_points_boss WHERE AccountID = {0}), 0) + "
            "COALESCE((SELECT SUM(Points) FROM collection_points_clear WHERE AccountID = {0}), 0)", accountId))
            return (*result)[0].GetUInt32();
        return 0;
    }

    void OnCreatureKill(Player* killer, Creature* killed)
    {
        if (!_settings.Enabled || !killer || !killed)
            return;

        auto bossItr = _bossByEntry.find(killed->GetEntry());
        if (bossItr == _bossByEntry.end())
        {
            GrantRareKill(killer, killed);
            return;
        }

        Map* map = killed->GetMap();
        if (!map)
            return;

        CollectionBoss const& boss = bossItr->second;
        CollectionInstance const& inst = _instances.at(boss.InstanceKey);
        uint32 const periodKey = GetPeriodKey(inst, std::time(nullptr));

        // every real player in the same instance gets credit; bots are skipped
        for (MapReference const& ref : map->GetPlayers())
        {
            Player* player = ref.GetSource();
            if (!player || !player->GetSession() || player->GetSession()->IsBot())
                continue;
            uint32 accountId = player->GetSession()->GetAccountId();
            if (!accountId)
                continue;
            GrantBossKill(accountId, player, boss, inst, periodKey);
        }
    }

    // Bounty Hunter: first kill of a wild rare / rare-elite creature awards points once per account.
    void GrantRareCredit(Player* player, RareCreature const& rare)
    {
        if (!player || !player->GetSession() || player->GetSession()->IsBot())
            return;
        uint32 accountId = player->GetSession()->GetAccountId();
        if (!accountId)
            return;
        if (CharacterDatabase.PQuery(
            "SELECT 1 FROM collection_points_rare WHERE AccountID = {} AND CreatureEntry = {}", accountId, rare.Entry) != nullptr)
            return;

        CharacterDatabase.DirectPExecute(
            "INSERT IGNORE INTO `collection_points_rare` (`AccountID`,`CreatureEntry`,`Points`) VALUES ({}, {}, {})",
            accountId, rare.Entry, rare.Points);
        AddBalance(accountId, rare.Points);
        if (_settings.Announce)
            ChatHandler(player->GetSession()).SendSysMessage(
                Trinity::StringFormat("首次击杀稀有怪「{}」，获得 {} 积分！", rare.Name, rare.Points));
        TC_LOG_INFO("module.collectionpoints", "account {} killed rare creature {} ({}) (+{} points)",
            accountId, rare.Entry, rare.Name, rare.Points);
    }

    // Only the killing player and his party members get credit; unrelated players on the same map do not.
    // When a bot lands the killing blow, its real group members still receive credit.
    void GrantRareKill(Player* killer, Creature* killed)
    {
        if (!killer || !killed)
            return;
        auto itr = _rareByEntry.find(killed->GetEntry());
        if (itr == _rareByEntry.end())
            return;

        RareCreature const& rare = itr->second;
        if (Group* group = killer->GetGroup())
        {
            for (GroupReference const& ref : group->GetMembers())
                GrantRareCredit(ref.GetSource(), rare);
        }
        else
            GrantRareCredit(killer, rare);
    }

    static bool IsTaxiNodeInMask(uint32 nodeId, TaxiMask const& mask)
    {
        if (nodeId == 0 || (nodeId - 1) / (sizeof(TaxiMask::value_type) * 8) >= mask.size())
            return false;
        uint32 field = uint32((nodeId - 1) / (sizeof(TaxiMask::value_type) * 8));
        TaxiMask::value_type submask = TaxiMask::value_type(1 << ((nodeId - 1) % (sizeof(TaxiMask::value_type) * 8)));
        return (mask[field] & submask) != 0;
    }

    static bool IsFactionTaxiNode(uint32 nodeId, Team team)
    {
        TaxiNodesEntry const* node = sTaxiNodesStore.LookupEntry(nodeId);
        if (!node || !node->IsPartOfTaxiNetwork())
            return false;
        return IsTaxiNodeInMask(nodeId, team == ALLIANCE ? sAllianceTaxiNodesMask : sHordeTaxiNodesMask);
    }

    static std::string TaxiNodeName(TaxiNodesEntry const* node, Player const* player)
    {
        if (node)
        {
            char const* name = node->Name[player->GetSession()->GetSessionDbcLocale()];
            if (!name)
                name = node->Name[DEFAULT_LOCALE];
            if (name && *name)
            {
                std::string result = name;
                for (char& c : result)
                    if (c == '|')
                        c = '/';
                return result;
            }
        }
        return "Flight Point";
    }

    static std::set<uint32> TaxiNodesFromMask(std::string const& mask)
    {
        std::set<uint32> nodes;
        if (mask.empty())
            return nodes;

        std::istringstream stream(mask);
        std::string token;
        uint32 index = 0;
        while (stream >> token && index < 32)
        {
            uint32 value = 0;
            try { value = uint32(std::stoul(token)); }
            catch (...) { value = 0; }
            for (uint32 bit = 0; bit < 8; ++bit)
                if (value & (1u << bit))
                    nodes.insert(index * 8 + bit + 1);
            ++index;
        }
        return nodes;
    }

    bool HasAccountTaxiUnlock(uint32 accountId, uint32 nodeId) const
    {
        return CharacterDatabase.PQuery(
            "SELECT 1 FROM `collection_points_taxi_account` WHERE `AccountID` = {} AND `TaxiNodeID` = {}", accountId, nodeId) != nullptr;
    }

    // Account-shared flight point unlock: inserts the account row and awards points once per account per node.
    // Returns true if the node was newly unlocked for the account.
    bool UnlockAccountTaxiNode(uint32 accountId, uint32 nodeId, uint32& awardedPoints)
    {
        if (HasAccountTaxiUnlock(accountId, nodeId))
            return false;

        uint32 const points = _settings.TaxiNodeRewardPoints;
        CharacterDatabase.DirectPExecute(
            "INSERT IGNORE INTO `collection_points_taxi_account` (`AccountID`,`TaxiNodeID`,`Points`) VALUES ({},{},{})",
            accountId, nodeId, points);
        if (points)
        {
            AddBalance(accountId, points);
            awardedPoints += points;
        }
        return true;
    }

    void GrantTaxiReward(Player* player, uint32 nodeId)
    {
        if (!_settings.Enabled || !player || !player->GetSession() || player->GetSession()->IsBot())
            return;
        if (!IsFactionTaxiNode(nodeId, player->GetTeam()) || !player->m_taxi.IsTaximaskNodeKnown(nodeId))
            return;

        uint32 accountId = player->GetSession()->GetAccountId();
        if (!accountId)
            return;

        uint32 awardedPoints = 0;
        if (!UnlockAccountTaxiNode(accountId, nodeId, awardedPoints))
            return;

        std::string name = TaxiNodeName(sTaxiNodesStore.LookupEntry(nodeId), player);
        if (_settings.TaxiNodeRewardPoints)
            ChatHandler(player->GetSession()).SendSysMessage(
                Trinity::StringFormat("已解锁飞行点「{}」，账号获得 {} 积分！", name, _settings.TaxiNodeRewardPoints));
        else
            ChatHandler(player->GetSession()).SendSysMessage(
                Trinity::StringFormat("已解锁飞行点「{}」（账号共享）！", name));
        TC_LOG_INFO("module.collectionpoints", "account {} discovered taxi node {} ({}) and received {} points",
            accountId, nodeId, name, _settings.TaxiNodeRewardPoints);
    }

    // Synchronises the account's flight points onto this character and awards points for any newly unlocked node.
    // The unlocked set is the union of the account table and every character's taximask on the account, so a node
    // unlocked by one character is immediately usable (fast travel / flight masters) by all existing and future characters.
    void SyncAccountTaxi(Player* player)
    {
        if (!_settings.Enabled || !player || !player->GetSession() || player->GetSession()->IsBot())
            return;

        uint32 accountId = player->GetSession()->GetAccountId();
        if (!accountId)
            return;

        std::set<uint32> unlocked;
        if (QueryResult result = CharacterDatabase.PQuery(
            "SELECT `TaxiNodeID` FROM `collection_points_taxi_account` WHERE `AccountID` = {}", accountId))
        {
            do
                unlocked.insert((*result)[0].GetUInt32());
            while (result->NextRow());
        }
        if (QueryResult result = CharacterDatabase.PQuery(
            "SELECT `taximask` FROM `characters` WHERE `account` = {}", accountId))
        {
            do
            {
                std::set<uint32> const nodes = TaxiNodesFromMask((*result)[0].GetString());
                unlocked.insert(nodes.begin(), nodes.end());
            } while (result->NextRow());
        }
        for (TaxiNodesEntry const* node : sTaxiNodesStore)
            if (node && node->IsPartOfTaxiNetwork() && player->m_taxi.IsTaximaskNodeKnown(node->ID))
                unlocked.insert(node->ID);

        uint32 newNodes = 0;
        uint32 newPoints = 0;
        for (uint32 nodeId : unlocked)
        {
            TaxiNodesEntry const* node = sTaxiNodesStore.LookupEntry(nodeId);
            if (!node || !IsFactionTaxiNode(nodeId, player->GetTeam()))
                continue;

            if (UnlockAccountTaxiNode(accountId, nodeId, newPoints))
                ++newNodes;
            player->m_taxi.SetTaximaskNode(nodeId);
        }

        if (newNodes && newPoints)
        {
            ChatHandler(player->GetSession()).SendSysMessage(
                Trinity::StringFormat("账号共享飞行点：同步 {} 个飞行点，获得 {} 积分！", newNodes, newPoints));
            TC_LOG_INFO("module.collectionpoints", "account {} synced {} taxi nodes ({} new, +{} points) on character {}",
                accountId, unlocked.size(), newNodes, newPoints, player->GetName());
        }
        else if (newNodes)
        {
            TC_LOG_INFO("module.collectionpoints", "account {} synced {} taxi nodes ({} new) on character {}",
                accountId, unlocked.size(), newNodes, player->GetName());
        }
    }

    AccountQuestState GetAccountQuestState(uint32 accountId) const
    {
        AccountQuestState state;
        if (!accountId)
            return state;

        std::vector<uint32> guids;
        if (QueryResult result = CharacterDatabase.PQuery("SELECT guid FROM characters WHERE account = {}", accountId))
        {
            do
                guids.push_back((*result)[0].GetUInt32());
            while (result->NextRow());
        }
        if (guids.empty())
            return state;

        std::string list;
        for (uint32 guid : guids)
        {
            if (!list.empty())
                list += ",";
            list += std::to_string(guid);
        }

        if (QueryResult result = CharacterDatabase.Query(("SELECT quest FROM character_queststatus_rewarded WHERE guid IN (" + list + ")").c_str()))
        {
            do
                state.Completed.insert((*result)[0].GetUInt32());
            while (result->NextRow());
        }
        if (QueryResult result = CharacterDatabase.Query(("SELECT quest FROM character_queststatus WHERE guid IN (" + list + ") AND status IN (1,3)").c_str()))
        {
            do
            {
                uint32 questId = (*result)[0].GetUInt32();
                if (!state.Completed.count(questId))
                    state.Active.insert(questId);
            } while (result->NextRow());
        }
        return state;
    }

    static bool IsStoryCompleted(StoryChain const& chain, AccountQuestState const& state)
    {
        for (uint32 finalQuest : chain.Finals)
            if (state.Completed.count(finalQuest))
                return true;
        return false;
    }

    static bool IsStoryActive(StoryChain const& chain, AccountQuestState const& state)
    {
        for (uint32 questId : chain.Quests)
            if (state.Active.count(questId) || state.Completed.count(questId))
                return true;
        return false;
    }

    bool HasStoryClaim(uint32 accountId, std::string const& key) const
    {
        return CharacterDatabase.PQuery(
            "SELECT 1 FROM collection_points_story WHERE AccountID = {} AND ChainKey = '{}'", accountId, key) != nullptr;
    }

    void GrantPendingStoryRewards(Player* player)
    {
        if (!_settings.Enabled || !player || !player->GetSession() || _stories.empty())
            return;
        uint32 accountId = player->GetSession()->GetAccountId();
        if (!accountId)
            return;

        AccountQuestState state = GetAccountQuestState(accountId);
        for (std::string const& key : _storyOrder)
        {
            StoryChain const& chain = _stories.at(key);
            if (!IsStoryCompleted(chain, state))
                continue;
            if (HasStoryClaim(accountId, chain.Key))
                continue;

            CharacterDatabase.DirectPExecute(
                "INSERT IGNORE INTO collection_points_story (AccountID, ChainKey, Points) VALUES ({}, '{}', {})",
                accountId, chain.Key, chain.RewardPoints);
            AddBalance(accountId, chain.RewardPoints);

            ChatHandler(player->GetSession()).SendSysMessage(
                Trinity::StringFormat("完成经典剧情「{}」，获得 {} 积分！", chain.Name, chain.RewardPoints));

            TC_LOG_INFO("module.collectionpoints", "account {} completed story chain {} ({}) (+{} points)",
                accountId, chain.Key, chain.Name, chain.RewardPoints);
        }
    }

    static std::string QuestTitle(uint32 questId, Player* player)
    {
        Quest const* quest = sObjectMgr->GetQuestTemplate(questId);
        if (!quest)
            return "";
        std::string title = quest->GetLogTitle();
        if (!player || !player->GetSession())
            return title;
        LocaleConstant locale = player->GetSession()->GetSessionDbLocaleIndex();
        if (locale != LOCALE_enUS)
        {
            if (QuestTemplateLocale const* localeData = sObjectMgr->GetQuestLocale(questId))
                ObjectMgr::GetLocaleString(localeData->LogTitle, locale, title);
        }
        for (char& c : title)
            if (c == '|' || c == '\r' || c == '\n')
                c = ' ';
        return title;
    }

    void HandleAddonQuery(Player* player, std::string const& seq)
    {
        if (!player || !player->GetSession())
            return;

        uint32 accountId = player->GetSession()->GetAccountId();
        if (!_settings.Enabled)
        {
            SendAddonLine(player, "X|" + seq + "|disabled");
            return;
        }

        SyncAccountTaxi(player);
        GrantPendingStoryRewards(player);
        GrantPendingProfessionClears(player, accountId);

        uint32 balance = GetBalance(accountId);
        uint32 earnedTotal = 0;
        if (QueryResult result = CharacterDatabase.PQuery(
            "SELECT COALESCE((SELECT SUM(Points) FROM collection_points_boss WHERE AccountID = {0}), 0) + "
            "COALESCE((SELECT SUM(Points) FROM collection_points_clear WHERE AccountID = {0}), 0)", accountId))
            earnedTotal = (*result)[0].GetUInt32();

        SendAddonLine(player, "T|" + seq + "|" + std::to_string(balance) + "|" + std::to_string(earnedTotal));

        std::set<uint64> credits;
        if (QueryResult result = CharacterDatabase.PQuery("SELECT CreatureEntry, PeriodKey FROM collection_points_boss WHERE AccountID = {}", accountId))
        {
            do
            {
                uint32 entry = (*result)[0].GetUInt32();
                uint32 pk = (*result)[1].GetUInt32();
                credits.insert((uint64(entry) << 32) | pk);
            } while (result->NextRow());
        }
        std::set<std::string> clears;
        if (QueryResult result = CharacterDatabase.PQuery("SELECT InstanceKey, PeriodKey FROM collection_points_clear WHERE AccountID = {}", accountId))
        {
            do
            {
                clears.insert((*result)[0].GetString() + "#" + std::to_string((*result)[1].GetUInt32()));
            } while (result->NextRow());
        }

        time_t const now = std::time(nullptr);
        for (std::string const& key : _instanceOrder)
        {
            CollectionInstance const& inst = _instances.at(key);
            uint32 const periodKey = GetPeriodKey(inst, now);
            bool const clearEarned = clears.count(inst.Key + "#" + std::to_string(periodKey)) != 0;
            SendAddonLine(player, "I|" + seq + "|" + inst.Key + "|" + inst.Name + "|" + std::to_string(inst.Kind) + "|"
                + std::to_string(ClearPoints(inst)) + "|" + (clearEarned ? "1" : "0"));
            for (CollectionBoss const& boss : _bosses)
            {
                if (boss.InstanceKey != inst.Key)
                    continue;
                bool const earned = credits.count((uint64(boss.Entry) << 32) | periodKey) != 0;
                SendAddonLine(player, "B|" + seq + "|" + inst.Key + "|" + boss.Name + "|" + std::to_string(boss.Entry)
                    + "|" + std::to_string(BossPoints(inst)) + "|" + (earned ? "1" : "0"));
            }
        }
        // Per-character faction flight point achievements, grouped by continent on the client.
        for (TaxiNodesEntry const* node : sTaxiNodesStore)
        {
            if (!node || !IsFactionTaxiNode(node->ID, player->GetTeam()))
                continue;
            bool const earned = player->m_taxi.IsTaximaskNodeKnown(node->ID);
            SendAddonLine(player, "P|" + seq + "|" + std::to_string(node->ID) + "|" + std::to_string(node->ContinentID)
                + "|" + TaxiNodeName(node, player) + "|" + (earned ? "1" : "0") + "|" + std::to_string(_settings.TaxiNodeRewardPoints));
        }
        // Account-shared classic story chain achievements.
        AccountQuestState storyState = GetAccountQuestState(accountId);
        for (std::string const& key : _storyOrder)
        {
            StoryChain const& chain = _stories.at(key);
            uint8 status = 0;
            if (IsStoryCompleted(chain, storyState))
                status = 2;
            else if (IsStoryActive(chain, storyState))
                status = 1;
            bool const claimed = HasStoryClaim(accountId, chain.Key);
            SendAddonLine(player, "S|" + seq + "|" + chain.Key + "|" + chain.Name + "|" + QuestTitle(chain.StartQuestID, player)
                + "|" + chain.StartNpc + "|" + chain.StartMap
                + "|" + std::to_string(chain.MinLevel)
                + "|" + std::to_string(chain.MaxLevel) + "|" + std::to_string(chain.Faction) + "|" + std::to_string(chain.Steps)
                + "|" + std::to_string(status) + "|" + std::to_string(chain.RewardPoints) + "|" + (claimed ? "1" : "0"));
        }
        // Profession master achievements: profession definitions and items (earned is account shared).
        std::set<uint32> professionCollected;
        if (QueryResult result = CharacterDatabase.PQuery(
            "SELECT ItemID FROM collection_points_profession WHERE AccountID = {}", accountId))
        {
            do
                professionCollected.insert((*result)[0].GetUInt32());
            while (result->NextRow());
        }
        // Item counts in bags / bank (equipment is not consumed by a submission).
        std::unordered_map<uint32, uint32> professionBagCounts;
        if (!_professionItemIds.empty())
        {
            player->ForEachItem(ItemSearchLocation::Inventory,
                [&](Item* invItem)
                {
                    if (invItem && _professionItemIds.count(invItem->GetEntry()))
                        professionBagCounts[invItem->GetEntry()] += invItem->GetCount();
                    return ItemSearchCallbackResult::Continue;
                });
        }
        for (std::string const& key : _professionOrder)
        {
            ProfessionDef const& def = _professions.at(key);
            bool const clearEarned = HasProfessionClear(accountId, def.Key);
            SendAddonLine(player, "J|" + seq + "|" + def.Key + "|" + def.Name + "|" + std::to_string(def.Ordering)
                + "|" + std::to_string(_settings.ProfessionItemPoints) + "|" + std::to_string(def.ClearBonus)
                + "|" + (clearEarned ? "1" : "0"));
            auto const itemItr = _professionItems.find(key);
            if (itemItr == _professionItems.end())
                continue;
            for (ProfessionItem const& item : itemItr->second)
            {
                std::string itemName;
                if (ItemTemplate const* proto = sObjectMgr->GetItemTemplate(item.ItemId))
                {
                    itemName = proto->GetName(player->GetSession()->GetSessionDbcLocale());
                    if (itemName.empty())
                        itemName = proto->GetDefaultLocaleName();
                }
                if (itemName.empty())
                    itemName = "Item " + std::to_string(item.ItemId);
                itemName = Sanitize(itemName);
                bool const collected = professionCollected.count(item.ItemId) != 0;
                auto const bagCountItr = professionBagCounts.find(item.ItemId);
                bool const canCollect = !collected && bagCountItr != professionBagCounts.end() && bagCountItr->second > 0;
                SendAddonLine(player, "G|" + seq + "|" + item.ProfessionKey + "|" + std::to_string(item.Kind) + "|"
                    + std::to_string(item.ItemId) + "|" + std::to_string(item.ItemLevel) + "|"
                    + (collected ? "1" : "0") + "|" + (canCollect ? "1" : "0") + "|" + itemName);
            }
        }
        // Bounty Hunter: wild rare / rare-elite creatures, grouped by continent x level band on the client.
        std::set<uint32> rareClaimed;
        if (QueryResult result = CharacterDatabase.PQuery(
            "SELECT CreatureEntry FROM collection_points_rare WHERE AccountID = {}", accountId))
        {
            do
                rareClaimed.insert((*result)[0].GetUInt32());
            while (result->NextRow());
        }
        LocaleConstant const locale = player->GetSession()->GetSessionDbcLocale();
        for (RareCreature const& rare : _rares)
        {
            std::string mapName;
            if (MapEntry const* mapEntry = sMapStore.LookupEntry(rare.MapId))
            {
                char const* name = mapEntry->MapName[locale];
                if (!name || !*name)
                    name = mapEntry->MapName[DEFAULT_LOCALE];
                if (name && *name)
                    mapName = Sanitize(name);
            }
            if (mapName.empty())
                mapName = "Map " + std::to_string(rare.MapId);
            SendAddonLine(player, "R|" + seq + "|" + std::to_string(rare.MapId) + "|" + mapName + "|"
                + std::to_string(rare.Entry) + "|" + rare.Name + "|" + std::to_string(rare.MinLevel)
                + "|" + std::to_string(rare.MaxLevel) + "|" + std::to_string(rare.Points)
                + "|" + (rareClaimed.count(rare.Entry) ? "1" : "0") + "|" + std::to_string(rare.DisplayId)
                + "|" + std::to_string(rare.Classification));
        }
        SendAddonLine(player, "E|" + seq);
    }

    void HandleCollectItem(Player* player, std::string const& seq, uint32 itemId)
    {
        if (!player || !player->GetSession() || player->GetSession()->IsBot())
            return;

        uint32 accountId = player->GetSession()->GetAccountId();
        auto const fail = [&](std::string const& message)
        {
            if (!message.empty())
                ChatHandler(player->GetSession()).SendSysMessage(message);
            SendAddonLine(player, "V|" + seq + "|" + std::to_string(itemId) + "|0");
        };

        if (!_settings.Enabled)
        {
            fail("");
            return;
        }
        if (!_professionItemIds.count(itemId))
        {
            fail("");
            return;
        }
        if (QueryResult result = CharacterDatabase.PQuery(
            "SELECT 1 FROM collection_points_profession WHERE AccountID = {} AND ItemID = {}", accountId, itemId))
        {
            fail("该物品已经收集过了。");
            return;
        }

        std::string itemName;
        if (ItemTemplate const* proto = sObjectMgr->GetItemTemplate(itemId))
        {
            itemName = proto->GetName(player->GetSession()->GetSessionDbcLocale());
            if (itemName.empty())
                itemName = proto->GetDefaultLocaleName();
        }
        if (itemName.empty())
            itemName = "Item " + std::to_string(itemId);

        // Only bags and bank are consumed: never the copy the character is wearing.
        Item* ownedItem = nullptr;
        player->ForEachItem(ItemSearchLocation::Inventory,
            [&](Item* invItem)
            {
                if (!ownedItem && invItem && invItem->GetEntry() == itemId && !invItem->IsInTrade())
                    ownedItem = invItem;
                return ownedItem ? ItemSearchCallbackResult::Stop : ItemSearchCallbackResult::Continue;
            });
        if (!ownedItem)
        {
            fail(Trinity::StringFormat("背包中没有「{}」，无法提交。", itemName));
            return;
        }

        if (ownedItem->GetCount() <= 1)
            player->DestroyItem(ownedItem->GetBagSlot(), ownedItem->GetSlot(), true);
        else
        {
            ownedItem->SetCount(ownedItem->GetCount() - 1);
            ownedItem->SetState(ITEM_CHANGED, player);
            if (player->IsInWorld())
                ownedItem->SendUpdateToPlayer(player);
        }
        uint32 const points = _settings.ProfessionItemPoints;
        CharacterDatabase.DirectPExecute(
            "INSERT IGNORE INTO collection_points_profession (AccountID, ItemID, Points) VALUES ({}, {}, {})",
            accountId, itemId, points);
        if (points)
            AddBalance(accountId, points);

        ChatHandler(player->GetSession()).SendSysMessage(
            Trinity::StringFormat("已提交「{}」，获得 {} 积分！", itemName, points));

        std::vector<std::string> newlyCleared;
        GrantPendingProfessionClears(player, accountId, &newlyCleared);
        for (std::string const& clearedKey : newlyCleared)
        {
            auto const defItr = _professions.find(clearedKey);
            if (defItr != _professions.end())
                SendAddonLine(player, "W|" + seq + "|" + clearedKey + "|" + std::to_string(defItr->second.ClearBonus));
        }
        TC_LOG_INFO("module.collectionpoints", "account {} submitted profession item {} ({}) (+{} points)",
            accountId, itemId, itemName, points);

        SendAddonLine(player, "V|" + seq + "|" + std::to_string(itemId) + "|1|"
            + std::to_string(GetBalance(accountId)) + "|" + std::to_string(GetEarnedTotal(accountId)));
    }

    void PrintPlayerList(ChatHandler* handler, Player* player) const
    {
        if (!_settings.Enabled)
        {
            handler->SendSysMessage("积分系统当前未开启。");
            return;
        }
        uint32 accountId = player->GetSession()->GetAccountId();
        uint32 balance = GetBalance(accountId);
        uint32 earnedTotal = 0;
        if (QueryResult result = CharacterDatabase.PQuery(
            "SELECT COALESCE((SELECT SUM(Points) FROM collection_points_boss WHERE AccountID = {0}), 0) + "
            "COALESCE((SELECT SUM(Points) FROM collection_points_clear WHERE AccountID = {0}), 0)", accountId))
            earnedTotal = (*result)[0].GetUInt32();
        handler->SendSysMessage(Trinity::StringFormat("积分余额：{}，已通过击杀首领获得：{} 积分", balance, earnedTotal));

        std::set<uint64> credits;
        if (QueryResult result = CharacterDatabase.PQuery("SELECT CreatureEntry, PeriodKey FROM collection_points_boss WHERE AccountID = {}", accountId))
        {
            do
                credits.insert((uint64((*result)[0].GetUInt32()) << 32) | (*result)[1].GetUInt32());
            while (result->NextRow());
        }
        time_t const now = std::time(nullptr);
        for (std::string const& key : _instanceOrder)
        {
            CollectionInstance const& inst = _instances.at(key);
            uint32 const periodKey = GetPeriodKey(inst, now);
            uint32 done = 0, total = 0;
            for (CollectionBoss const& boss : _bosses)
            {
                if (boss.InstanceKey != inst.Key)
                    continue;
                ++total;
                if (credits.count((uint64(boss.Entry) << 32) | periodKey))
                    ++done;
            }
            handler->SendSysMessage(Trinity::StringFormat("{}：{}/{} 已领取", inst.Name, done, total));
        }
    }

private:
    static std::string Sanitize(std::string name)
    {
        for (char& c : name)
            if (c == '|' || c == '\r' || c == '\n')
                c = ' ';
        return name;
    }

    uint32 GetPeriodKey(CollectionInstance const& inst, time_t now) const
    {
        if (!inst.ResetInterval)
            return 0;

        std::tm dateTime{};
#ifdef _WIN32
        localtime_s(&dateTime, &now);
#else
        localtime_r(&now, &dateTime);
#endif
        auto reset = InstanceResetSchedule::GetResetTime(inst.ResetInterval, dateTime, _settings.ResetHour, _settings.ResetWeekDay, false);
        if (!reset)
            return uint32(now / 86400);
        return uint32(*reset);
    }

    bool HasBossCredit(uint32 accountId, uint32 entry, uint32 periodKey) const
    {
        return CharacterDatabase.PQuery(
            "SELECT 1 FROM collection_points_boss WHERE AccountID = {} AND CreatureEntry = {} AND PeriodKey = {}", accountId, entry, periodKey) != nullptr;
    }

    bool HasClearCredit(uint32 accountId, std::string const& instanceKey, uint32 periodKey) const
    {
        return CharacterDatabase.PQuery(
            "SELECT 1 FROM collection_points_clear WHERE AccountID = {} AND InstanceKey = '{}' AND PeriodKey = {}", accountId, instanceKey, periodKey) != nullptr;
    }

    void GrantBossKill(uint32 accountId, Player* player, CollectionBoss const& boss, CollectionInstance const& inst, uint32 periodKey)
    {
        if (HasBossCredit(accountId, boss.Entry, periodKey))
            return;

        uint32 const points = BossPoints(inst);
        CharacterDatabase.DirectPExecute(
            "INSERT INTO collection_points_boss (AccountID, CreatureEntry, PeriodKey, Points) VALUES ({}, {}, {}, {})",
            accountId, boss.Entry, periodKey, points);
        AddBalance(accountId, points);

        if (_settings.Announce && player && player->GetSession())
            ChatHandler(player->GetSession()).SendSysMessage(Trinity::StringFormat("首次击杀 {}，获得 {} 积分！", boss.Name, points));

        TC_LOG_INFO("module.collectionpoints", "account {} credited for boss {} ({}) in {} (+{} points)",
            accountId, boss.Entry, boss.Name, inst.Key, points);

        if (!inst.ClearBonus)
            return;

        bool hasRequired = false;
        for (CollectionBoss const& required : _bosses)
        {
            if (required.InstanceKey != inst.Key || !required.RequiredForClear)
                continue;
            hasRequired = true;
            if (!HasBossCredit(accountId, required.Entry, periodKey))
                return;
        }
        if (!hasRequired || HasClearCredit(accountId, inst.Key, periodKey))
            return;

        uint32 const clearPoints = ClearPoints(inst);
        CharacterDatabase.DirectPExecute(
            "INSERT INTO collection_points_clear (AccountID, InstanceKey, PeriodKey, Points) VALUES ({}, '{}', {}, {})",
            accountId, inst.Key, periodKey, clearPoints);
        AddBalance(accountId, clearPoints);

        if (_settings.Announce && player && player->GetSession())
            ChatHandler(player->GetSession()).SendSysMessage(Trinity::StringFormat("全部首领已击败，完成 {} 全通，额外获得 {} 积分！", inst.Name, clearPoints));

        TC_LOG_INFO("module.collectionpoints", "account {} cleared {} (+{} points)", accountId, inst.Key, clearPoints);
    }

    static void SendAddonLine(Player* player, std::string const& line)
    {
        WorldPackets::Chat::Chat packet;
        packet.Initialize(CHAT_MSG_WHISPER, LANG_ADDON, player, player, line, 0, "", DEFAULT_LOCALE, "CPS");
        player->GetSession()->SendPacket(packet.Write());
    }

    CollectionSettings _settings;
    std::map<std::string, CollectionInstance> _instances;
    std::vector<std::string> _instanceOrder;
    std::vector<CollectionBoss> _bosses;
    std::unordered_map<uint32, CollectionBoss> _bossByEntry;
    std::map<std::string, StoryChain> _stories;
    std::vector<std::string> _storyOrder;
    std::map<std::string, ProfessionDef> _professions;
    std::vector<std::string> _professionOrder;
    std::unordered_map<std::string, std::vector<ProfessionItem>> _professionItems;
    std::unordered_set<uint32> _professionItemIds;
    std::vector<RareCreature> _rares;
    std::unordered_map<uint32, RareCreature> _rareByEntry;
};

class collection_points_world : public WorldScript
{
public:
    collection_points_world() : WorldScript("collection_points_world") { }

    void OnConfigLoad(bool /*reload*/) override
    {
        CollectionPointsMgr::Instance().LoadSettings();
    }

    void OnStartup() override
    {
        CollectionPointsMgr::Instance().LoadSettings();
        CollectionPointsMgr::Instance().EnsureTables();
        CollectionPointsMgr::Instance().LoadTables();
    }
};

// Deaths are reported through AllCreatureScript::OnCreatureJustDied instead of PlayerScript::OnCreatureKill:
// PlayerScript::OnCreatureKill only fires when the killing blow came from the player itself, so a pet, guardian
// or totem kill would never credit the boss. OnCreatureJustDied fires for every creature death; the boss entry
// is checked first so non-boss deaths cost one hash lookup and return.
class collection_points_creature : public AllCreatureScript
{
public:
    collection_points_creature() : AllCreatureScript("collection_points_creature") { }

    void OnCreatureJustDied(Creature* creature, Unit* killer) override
    {
        if (!creature || !killer)
            return;
        Player* killerPlayer = killer->GetCharmerOrOwnerPlayerOrPlayerItself();
        if (!killerPlayer)
            return;
        CollectionPointsMgr::Instance().OnCreatureKill(killerPlayer, creature);
    }
};

class collection_points_player : public PlayerScript
{
public:
    collection_points_player() : PlayerScript("collection_points_player") { }

    void OnDiscoverTaxi(Player* player, uint32 taxiNodeId) override
    {
        CollectionPointsMgr::Instance().GrantTaxiReward(player, taxiNodeId);
    }

    void OnLogin(Player* player, bool /*isReconnect*/) override
    {
        CollectionPointsMgr::Instance().SyncAccountTaxi(player);
        CollectionPointsMgr::Instance().GrantPendingStoryRewards(player);
        if (player && player->GetSession())
            CollectionPointsMgr::Instance().GrantPendingProfessionClears(player, player->GetSession()->GetAccountId());
    }

    void OnQuestStatusChange(Player* player, uint32 /*questId*/) override
    {
        CollectionPointsMgr::Instance().GrantPendingStoryRewards(player);
    }

    void OnAddonMessageSent(Player* player, uint32 /*type*/, std::string const& prefix, std::string const& text, Player* /*receiver*/) override
    {
        Handle(player, prefix, text);
    }

    void OnAddonMessageSent(Player* player, uint32 /*type*/, std::string const& prefix, std::string const& text, Group* /*group*/) override
    {
        Handle(player, prefix, text);
    }

private:
    static void Handle(Player* player, std::string const& prefix, std::string const& text)
    {
        if (prefix != "CPS" || !player || !player->GetSession() || player->GetSession()->IsBot())
            return;
        if (text.size() < 2 || text[1] != '|')
            return;
        if (text[0] == 'Q')
        {
            // "Q|<seq>"
            std::string seq = text.substr(2, 16);
            if (seq.empty() || seq.find_first_not_of("0123456789abcdef") != std::string::npos)
                return;
            CollectionPointsMgr::Instance().HandleAddonQuery(player, seq);
            return;
        }
        if (text[0] == 'C')
        {
            // "C|<seq>|<itemId>"
            std::string rest = text.substr(2);
            std::size_t sep = rest.find('|');
            if (sep == std::string::npos || sep == 0 || sep > 16)
                return;
            std::string seq = rest.substr(0, sep);
            if (seq.find_first_not_of("0123456789abcdef") != std::string::npos)
                return;
            uint32 itemId = 0;
            try { itemId = uint32(std::stoul(rest.substr(sep + 1))); }
            catch (...) { return; }
            CollectionPointsMgr::Instance().HandleCollectItem(player, seq, itemId);
        }
    }
};

class collection_points_commandscript : public CommandScript
{
public:
    collection_points_commandscript() : CommandScript("collection_points_commandscript") { }

    std::span<ChatCommandBuilder const> GetCommands() const override
    {
        static ChatCommandTable table =
        {
            { "list",   HandleListCommand,   rbac::RBAC_PERM_JOIN_NORMAL_BG, Console::No },
            { "reload", HandleReloadCommand, rbac::RBAC_PERM_COMMAND_GM,     Console::Yes },
            { "status", HandleStatusCommand, rbac::RBAC_PERM_COMMAND_GM,     Console::Yes },
        };
        static ChatCommandTable root =
        {
            { "collection", table },
        };
        return root;
    }

    static bool HandleListCommand(ChatHandler* handler)
    {
        Player* player = handler->GetPlayer();
        if (!player)
            return false;
        CollectionPointsMgr::Instance().PrintPlayerList(handler, player);
        return true;
    }

    static bool HandleReloadCommand(ChatHandler* handler)
    {
        CollectionPointsMgr::Instance().LoadSettings();
        CollectionPointsMgr::Instance().LoadTables();
        handler->SendSysMessage("Collection points settings and boss tables reloaded.");
        return true;
    }

    static bool HandleStatusCommand(ChatHandler* handler)
    {
        auto const& settings = CollectionPointsMgr::Instance().Settings();
        handler->SendSysMessage(Trinity::StringFormat("CollectionPoints: enabled={}, dungeon boss={}, raid boss={}, dungeon clear={}, raid clear={}",
            settings.Enabled ? 1 : 0, settings.DungeonBossPoints, settings.RaidBossPoints, settings.DungeonClearBonus, settings.RaidClearBonus));
        return true;
    }
};
}

void AddSC_collection_points()
{
    new collection_points_world();
    new collection_points_creature();
    new collection_points_player();
    new collection_points_commandscript();
}
