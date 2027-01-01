/*
 * ItemEnhance - enhancement scrolls used on gear.
 *
 * Right-click a scroll (item 450001 green / 450002 blue, defined in world.item_enhance_scroll)
 * and click a weapon or armour piece: the item gets 1-3 random stat bonus lists from
 * world.item_enhance_pool for the scroll tier. Stat amounts scale with the item's level and
 * quality through GetRandomPropertyPoints (the rule the old random suffixes used), so no
 * extra balancing values are stored per item.
 *
 * The enhancement only changes the item's ItemBonusKey bonus list ids (the same mechanism
 * random suffixes used); existing enhancement bonus lists are stripped before the new roll,
 * all other bonus lists and every enchantment slot stay untouched. Each item can be enhanced
 * at most ItemEnhance.MaxEnhanceCount times (0 = none), tracked per item guid in
 * characters.character_item_enhance.
 */

#include "ScriptMgr.h"
#include "Chat.h"
#include "Config.h"
#include "Creature.h"
#include "DB2Stores.h"
#include "DatabaseEnv.h"
#include "Item.h"
#include "ItemBonusMgr.h"
#include "ItemEnchantmentMgr.h"
#include "ItemTemplate.h"
#include "Log.h"
#include "Loot.h"
#include "Map.h"
#include "ObjectAccessor.h"
#include "Player.h"
#include "Random.h"
#include "SharedDefines.h"
#include "Spell.h"
#include "StringFormat.h"
#include "Unit.h"
#include "World.h"
#include "WorldSession.h"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <map>
#include <string>
#include <unordered_map>
#include <unordered_set>
#include <utility>
#include <vector>

namespace
{
struct EnhanceScroll
{
    uint8 Tier = 0;
    uint8 MinAttrs = 1;
    uint8 MaxAttrs = 3;
};

struct EnhancePoolEntry
{
    int32 BonusListID = 0;
    int32 StatType = 0;
    int32 Share = 0;
    uint32 Weight = 1;
};

enum class StatCategory : uint8
{
    Physical,
    Caster,
    Neutral,
    Resistance
};

enum class ItemProfile : uint8
{
    Physical,
    Caster,
    Hybrid
};

bool IsPhysicalStat(int32 stat)
{
    switch (stat)
    {
        case ITEM_MOD_AGILITY:
        case ITEM_MOD_STRENGTH:
        case ITEM_MOD_ATTACK_POWER:
        case ITEM_MOD_RANGED_ATTACK_POWER:
        case ITEM_MOD_DEFENSE_SKILL_RATING:
        case ITEM_MOD_DODGE_RATING:
        case ITEM_MOD_PARRY_RATING:
        case ITEM_MOD_BLOCK_RATING:
        case ITEM_MOD_HIT_MELEE_RATING:
        case ITEM_MOD_HIT_RANGED_RATING:
        case ITEM_MOD_CRIT_MELEE_RATING:
        case ITEM_MOD_CRIT_RANGED_RATING:
        case ITEM_MOD_HIT_RATING:
        case ITEM_MOD_CRIT_RATING:
            return true;
        default:
            return false;
    }
}

bool IsCasterStat(int32 stat)
{
    switch (stat)
    {
        case ITEM_MOD_INTELLECT:
        case ITEM_MOD_SPIRIT:
        case ITEM_MOD_SPELL_HEALING_DONE:
        case ITEM_MOD_SPELL_DAMAGE_DONE:
        case ITEM_MOD_MANA_REGENERATION:
        case ITEM_MOD_SPELL_POWER:
        case ITEM_MOD_HIT_SPELL_RATING:
        case ITEM_MOD_CRIT_SPELL_RATING:
            return true;
        default:
            break;
    }

    // Classic 1.60: damage done by a spell school (holy .. arcane), ITEM_MOD_CLASSIC_*_DAMAGE_DONE
    return stat >= 84 && stat <= 89;
}

bool IsResistanceStat(int32 stat)
{
    return stat >= ITEM_MOD_FIRE_RESISTANCE && stat <= ITEM_MOD_ARCANE_RESISTANCE;
}

StatCategory ClassifyStat(int32 stat)
{
    if (IsResistanceStat(stat))
        return StatCategory::Resistance;
    if (IsPhysicalStat(stat))
        return StatCategory::Physical;
    if (IsCasterStat(stat))
        return StatCategory::Caster;
    return StatCategory::Neutral;
}

// Which side of gear this piece belongs to. Its own positive stats win (a +int/spirit cloth chest is caster
// gear even if another armor type was assumed); gear without stats leans by armor type / weapon type.
ItemProfile GetItemProfile(ItemTemplate const* proto)
{
    bool physical = false;
    bool caster = false;
    for (uint32 i = 0; i < MAX_ITEM_PROTO_STATS; ++i)
    {
        int32 stat = proto->GetStatModifierBonusStat(i);
        if (stat < 0 || proto->GetStatPercentEditor(i) <= 0)
            continue;
        if (IsPhysicalStat(stat))
            physical = true;
        if (IsCasterStat(stat))
            caster = true;
    }

    if (physical && caster)
        return ItemProfile::Hybrid;
    if (physical)
        return ItemProfile::Physical;
    if (caster)
        return ItemProfile::Caster;

    if (proto->GetClass() == ITEM_CLASS_ARMOR)
    {
        switch (proto->GetSubClass())
        {
            case ITEM_SUBCLASS_ARMOR_CLOTH:
                return ItemProfile::Caster;
            default:
                return ItemProfile::Physical;
        }
    }

    if (proto->GetClass() == ITEM_CLASS_WEAPON)
    {
        switch (proto->GetSubClass())
        {
            case ITEM_SUBCLASS_WEAPON_STAFF:
            case ITEM_SUBCLASS_WEAPON_WAND:
                return ItemProfile::Caster;
            default:
                return ItemProfile::Physical;
        }
    }

    return ItemProfile::Hybrid;
}

// Weight multiplier for a stat category on a given item profile (absolute weights, never divided:
// entries from the pool carry their own Weight, default 1, and are multiplied by this).
uint32 ProfileCategoryWeight(ItemProfile profile, StatCategory category)
{
    switch (profile)
    {
        case ItemProfile::Physical:
            switch (category)
            {
                case StatCategory::Physical:   return 100;
                case StatCategory::Neutral:    return 45;
                case StatCategory::Resistance: return 2;
                case StatCategory::Caster:     return 0;
            }
            break;
        case ItemProfile::Caster:
            switch (category)
            {
                case StatCategory::Caster:     return 100;
                case StatCategory::Neutral:    return 45;
                case StatCategory::Resistance: return 2;
                case StatCategory::Physical:   return 0;
            }
            break;
        case ItemProfile::Hybrid:
            switch (category)
            {
                case StatCategory::Physical:   return 50;
                case StatCategory::Caster:     return 50;
                case StatCategory::Neutral:    return 30;
                case StatCategory::Resistance: return 2;
            }
            break;
    }
    return 0;
}

std::unordered_map<uint32, EnhanceScroll> _scrolls;      // scroll item entry -> tier / attr count
std::vector<EnhancePoolEntry> _pools[2][3];             // [tier: 0 优秀 / 1 精良][quality: 0 绿 / 1 蓝 / 2 紫]
std::unordered_set<int32> _enhanceBonusLists;            // every pool/adjust bonus list id (stripped on re-roll)
std::unordered_map<uint64, int32> _adjustedBonusLists;    // (statType << 32) | adjusted share -> bonus list id

struct BossDropInfo
{
    uint8 Kind = 0;     // collection_points_instance.Kind: 0 dungeon, 1 raid
    uint8 Level = 0;    // highest boss level of the instance
};
std::unordered_map<uint32, BossDropInfo> _bossDropInfo;  // creature entry -> instance info
uint32 _scrollItemByTier[2] = { 0, 0 };                  // tier 0 = green scroll item, tier 1 = blue

struct PendingScrollConsume
{
    ObjectGuid Player;
    uint32 Entry = 0;
};
std::vector<PendingScrollConsume> _pendingConsumes;

bool IsEnabled()
{
    return sConfigMgr->GetBoolDefault("ItemEnhance.Enable", false);
}

uint32 GetMaxEnhanceCount()
{
    int32 const configured = sConfigMgr->GetIntDefault("ItemEnhance.MaxEnhanceCount", 0);
    return uint32(std::clamp(configured, 0, 65535));
}

float GetWorldDropChance()
{
    return std::clamp(sConfigMgr->GetFloatDefault("ItemEnhance.WorldDropChance", 1.0f), 0.0f, 100.0f);
}

float GetDungeonBlueChance()
{
    return std::clamp(sConfigMgr->GetFloatDefault("ItemEnhance.DungeonBlueChance", 50.0f), 0.0f, 100.0f);
}

void LoadEnhanceData()
{
    _scrolls.clear();
    for (auto& byQuality : _pools)
        for (auto& pool : byQuality)
            pool.clear();
    _enhanceBonusLists.clear();
    _adjustedBonusLists.clear();
    _bossDropInfo.clear();
    _scrollItemByTier[0] = _scrollItemByTier[1] = 0;

    if (QueryResult result = WorldDatabase.PQuery("SELECT ItemID, Tier, MinAttrs, MaxAttrs FROM item_enhance_scroll WHERE Enabled = 1"))
    {
        do
        {
            Field* fields = result->Fetch();
            uint32 const itemId = fields[0].GetUInt32();
            EnhanceScroll scroll;
            scroll.Tier = std::min<uint8>(fields[1].GetUInt8(), 1);
            scroll.MinAttrs = std::clamp<uint8>(fields[2].GetUInt8(), 0, 3);
            scroll.MaxAttrs = std::clamp<uint8>(fields[3].GetUInt8(), scroll.MinAttrs, 3);
            if (scroll.MaxAttrs == 0)
            {
                TC_LOG_ERROR("sql.sql", "ItemEnhance: scroll item {} has MaxAttrs 0, skipped", itemId);
                continue;
            }
            _scrolls[itemId] = scroll;
            if (!_scrollItemByTier[scroll.Tier])
                _scrollItemByTier[scroll.Tier] = itemId;
        } while (result->NextRow());
    }

    if (QueryResult result = WorldDatabase.PQuery("SELECT Tier, Quality, BonusListID, Weight FROM item_enhance_pool WHERE Enabled = 1"))
    {
        do
        {
            Field* fields = result->Fetch();
            uint8 const tier = std::min<uint8>(fields[0].GetUInt8(), 1);
            uint8 const quality = std::min<uint8>(fields[1].GetUInt8(), 2);
            int32 const bonusListId = fields[2].GetInt32();

            std::span<ItemBonusEntry const*> const entries = ItemBonusMgr::GetItemBonuses(uint32(bonusListId));
            if (entries.empty())
            {
                TC_LOG_ERROR("sql.sql", "ItemEnhance: pool bonus list {} has no item_bonus rows, skipped", bonusListId);
                continue;
            }

            EnhancePoolEntry entry;
            entry.BonusListID = bonusListId;
            entry.Weight = std::max<uint32>(1, fields[3].GetUInt32());
            for (ItemBonusEntry const* bonus : entries)
                if (bonus->Type == ITEM_BONUS_STAT && bonus->Value[0] > 0)
                {
                    entry.StatType = bonus->Value[0];
                    entry.Share = bonus->Value[1];
                    break;
                }

            _pools[tier][quality].push_back(entry);
            _enhanceBonusLists.insert(bonusListId);
        } while (result->NextRow());
    }

    if (QueryResult result = WorldDatabase.PQuery("SELECT BonusListID, StatType, Share FROM item_enhance_adjust WHERE Enabled = 1"))
    {
        do
        {
            Field* fields = result->Fetch();
            int32 const bonusListId = fields[0].GetInt32();
            int32 const statType = fields[1].GetInt32();
            uint32 const share = fields[2].GetUInt32();
            _adjustedBonusLists[(uint64(uint32(statType)) << 32) | share] = bonusListId;
            _enhanceBonusLists.insert(bonusListId);
        } while (result->NextRow());
    }

    // Boss table and per-instance boss level for the drop rules (collection_points_* tables, same as the boss achievement module).
    {
        struct InstanceInfo { uint8 Kind = 0; uint8 Level = 0; };
        std::map<std::string, InstanceInfo> instances;
        std::vector<std::pair<uint32, std::string>> bossEntries;
        if (QueryResult result = WorldDatabase.PQuery(
            "SELECT b.CreatureEntry, b.InstanceKey, i.Kind, COALESCE(l.level_max, 0) "
            "FROM collection_points_boss b "
            "JOIN collection_points_instance i ON i.InstanceKey = b.InstanceKey "
            "LEFT JOIN creature_classic_level l ON l.entry = b.CreatureEntry "
            "WHERE b.Enabled = 1 AND i.Enabled = 1"))
        {
            do
            {
                Field* fields = result->Fetch();
                uint32 const entry = fields[0].GetUInt32();
                std::string const key = fields[1].GetString();
                uint8 const kind = fields[2].GetUInt8();
                uint8 const level = fields[3].GetUInt8();
                InstanceInfo& info = instances[key];
                info.Kind = std::max<uint8>(info.Kind, kind);
                info.Level = std::max<uint8>(info.Level, level);
                bossEntries.emplace_back(entry, key);
            } while (result->NextRow());

            for (auto const& [entry, key] : bossEntries)
            {
                InstanceInfo const& info = instances[key];
                _bossDropInfo[entry] = BossDropInfo{ info.Kind, info.Level };
            }
        }
    }

    uint32 poolTotal = 0;
    for (auto const& byQuality : _pools)
        for (auto const& pool : byQuality)
            poolTotal += uint32(pool.size());
    TC_LOG_INFO("server.loading", ">> Loaded {} ItemEnhance scrolls, {} bonus pool entries (green/blue/purple x superior/pristine), {} adjust shares, {} boss drop entries",
        _scrolls.size(), poolTotal, _adjustedBonusLists.size(), _bossDropInfo.size());
}

uint32 LoadEnhanceCount(ObjectGuid itemGuid)
{
    if (QueryResult result = CharacterDatabase.PQuery("SELECT enhance_count FROM character_item_enhance WHERE itemGuid = {}", itemGuid.GetCounter()))
        return (*result)[0].GetUInt16();
    return 0;
}

void SaveEnhanceCount(ObjectGuid itemGuid, uint32 count)
{
    CharacterDatabase.PExecute("REPLACE INTO character_item_enhance (itemGuid, enhance_count) VALUES ({}, {})", itemGuid.GetCounter(), count);
}

char const* StatName(int32 stat)
{
    switch (stat)
    {
        case 3:  return "敏捷";
        case 4:  return "力量";
        case 5:  return "智力";
        case 6:  return "精神";
        case 7:  return "耐力";
        case 12: return "防御技能";
        case 13: return "闪避等级";
        case 14: return "招架等级";
        case 15: return "格挡等级";
        case 16: return "近战命中";
        case 17: return "远程命中";
        case 18: return "法术命中";
        case 19: return "近战暴击";
        case 20: return "远程暴击";
        case 21: return "法术暴击";
        case 31: return "命中等级";
        case 32: return "暴击等级";
        case 38: return "攻击强度";
        case 39: return "远程攻击强度";
        case 41: return "法术治疗";
        case 42: return "法术伤害";
        case 43: return "法力回复";
        case 45: return "法术强度";
        case 46: return "生命回复";
        case 51: return "火焰抗性";
        case 52: return "冰霜抗性";
        case 53: return "神圣抗性";
        case 54: return "暗影抗性";
        case 55: return "自然抗性";
        case 56: return "奥术抗性";
        default: break;
    }

    if (stat >= 83 && stat <= 89)
    {
        static char const* const schoolNames[7] = { "物理伤害", "神圣伤害", "火焰伤害", "自然伤害", "冰霜伤害", "暗影伤害", "奥术伤害" };
        return schoolNames[stat - 83];
    }

    return nullptr;
}

class ItemEnhancePlayerScript : public PlayerScript
{
public:
    ItemEnhancePlayerScript() : PlayerScript("ItemEnhancePlayerScript") { }

    bool OnItemUse(Player* player, Item* item, SpellCastTargets const& targets, ObjectGuid /*castId*/) override
    {
        if (!player || !item || !IsEnabled())
            return false;

        auto const scrollItr = _scrolls.find(item->GetEntry());
        if (scrollItr == _scrolls.end())
            return false;

        auto const fail = [player](std::string const& message)
        {
            ChatHandler handler(player->GetSession());
            handler.SendSysMessage(message);
        };

        EnhanceScroll const& scroll = scrollItr->second;
        Item* target = targets.GetItemTarget();
        if (!target || target == item || target->GetOwner() != player)
        {
            fail("请选择一件要强化的装备。");
            return true;
        }

        ItemTemplate const* proto = target->GetTemplate();
        if (!proto || (!proto->IsArmor() && !proto->IsWeapon()) ||
            proto->GetInventoryType() == INVTYPE_NON_EQUIP || proto->GetInventoryType() == INVTYPE_BAG ||
            proto->GetInventoryType() == INVTYPE_TABARD || proto->GetInventoryType() == INVTYPE_AMMO ||
            proto->GetInventoryType() == INVTYPE_THROWN || proto->GetInventoryType() == INVTYPE_QUIVER)
        {
            fail("该物品无法强化，只能强化武器和护甲。");
            return true;
        }

        // The enhancement stats scale through GetRandomPropertyPoints, which has no points for white
        // (common) and lower quality gear; refuse instead of creating a zero-effect enhancement.
        uint32 const itemLevel = uint32(target->GetItemLevel(player));
        float const propertyPoints = GetRandomPropertyPoints(itemLevel, target->GetQuality(), proto->GetInventoryType(), proto->GetSubClass());
        if (propertyPoints <= 0.0f)
        {
            fail("该装备无法强化（仅限绿色及更高品质的装备）。");
            return true;
        }

        uint32 const maxCount = GetMaxEnhanceCount();
        uint32 const count = LoadEnhanceCount(target->GetGUID());
        if (count >= maxCount)
        {
            fail(Trinity::StringFormat("该装备的强化次数已达上限（{}/{}）。", count, maxCount));
            return true;
        }

        // The stat share also carries the old random-suffix quality strength (green 100%, blue 50%, purple 25%):
        // each gear quality has its own bonus-list set per scroll tier.
        uint8 qualityIndex;
        switch (target->GetQuality())
        {
            case ITEM_QUALITY_UNCOMMON: qualityIndex = 0; break;
            case ITEM_QUALITY_RARE:     qualityIndex = 1; break;
            case ITEM_QUALITY_EPIC:
            case ITEM_QUALITY_LEGENDARY:
            case ITEM_QUALITY_ARTIFACT:
            case ITEM_QUALITY_HEIRLOOM: qualityIndex = 2; break;
            default:                    qualityIndex = 0; break;
        }

        std::vector<EnhancePoolEntry> const& allPool = _pools[scroll.Tier][qualityIndex];
        if (allPool.empty())
        {
            fail("强化配置为空，请联系管理员。");
            return true;
        }

        // Roll only stats that fit the item: physical gear never gets caster stats and caster gear never gets
        // physical stats (hybrid gear gets both), and resistances are down-weighted.
        // A few items carry a negative base value on a stat (e.g. "+stamina, -spirit"); adding a bonus list for
        // such a stat only partially cancels the negative base and shows up as "-0", so that stat is skipped.
        ItemProfile const profile = GetItemProfile(proto);

        struct WeightedEntry
        {
            EnhancePoolEntry const* Entry;
            uint32 Weight;
        };
        std::vector<WeightedEntry> pool;
        pool.reserve(allPool.size());
        for (EnhancePoolEntry const& entry : allPool)
        {
            bool negativeBase = false;
            for (uint32 i = 0; i < MAX_ITEM_PROTO_STATS; ++i)
            {
                if (proto->GetStatModifierBonusStat(i) == entry.StatType && proto->GetStatPercentEditor(i) < 0)
                {
                    negativeBase = true;
                    break;
                }
            }
            if (negativeBase)
                continue;

            uint32 const multiplier = ProfileCategoryWeight(profile, ClassifyStat(entry.StatType));
            if (!multiplier)
                continue;

            // Weight was previously divided by 100 here, which collapsed every category (physical,
            // neutral, resistance) to the same weight when pool entries default to 1. Keep the
            // multiplier as the absolute weight.
            uint64 const weighted = uint64(entry.Weight) * multiplier;
            pool.push_back(WeightedEntry{ &entry, uint32(std::max<uint64>(1, weighted)) });
        }

        if (pool.empty())
        {
            fail("该装备没有可用的强化属性。");
            return true;
        }

        uint32 const minAttrs = std::max<uint8>(1, scroll.MinAttrs);
        uint32 const maxAttrs = std::min<uint8>(scroll.MaxAttrs, uint8(std::min<std::size_t>(pool.size(), 3)));
        if (maxAttrs < minAttrs)
        {
            fail("强化配置错误，请联系管理员。");
            return true;
        }

        uint32 const attrCount = urand(minAttrs, maxAttrs);

        // Roll attrCount independent picks with replacement: the same stat can be rolled more than once
        // (two rolls of Agility add up, listed as two bonus lists). Each roll is weighted by its effective
        // weight; resistance has no per-roll cap, only its low weight (2) keeps it rare.
        std::vector<WeightedEntry> const candidates = pool;
        std::vector<int32> chosen;
        chosen.reserve(attrCount);
        std::vector<int32> chosenStats;
        chosenStats.reserve(attrCount);
        for (uint32 i = 0; i < attrCount; ++i)
        {
            uint64 totalWeight = 0;
            for (WeightedEntry const& candidate : candidates)
                totalWeight += candidate.Weight;
            if (totalWeight == 0)
                break;

            uint64 const roll = urand(1, uint32(std::min<uint64>(totalWeight, UINT32_MAX)));
            uint64 sum = 0;
            std::size_t index = 0;
            for (; index < candidates.size(); ++index)
            {
                sum += candidates[index].Weight;
                if (roll <= sum)
                    break;
            }
            if (index >= candidates.size())
                index = candidates.size() - 1;

            EnhancePoolEntry const* picked = candidates[index].Entry;
            int32 bonusListId = picked->BonusListID;
            // Enhancement stats always round up (ceil), never round to nearest: pick the adjusted share whose
            // raw value is in [ceil(base share * points / 10000), +0.5), so the client tooltip and the server
            // both show/apply the ceiling value (and low item-level gear still gets at least +1).
            if (picked->Share > 0 && propertyPoints > 0.0f)
            {
                uint64 const points = std::max<uint64>(1, uint64(std::llround(double(propertyPoints))));
                uint64 const desired = std::max<uint64>(1, (uint64(picked->Share) * points + 9999) / 10000);
                uint32 const adjustedShare = uint32(std::max<uint64>(1, (desired * 10000 + points - 1) / points));
                auto const adjustItr = _adjustedBonusLists.find((uint64(uint32(picked->StatType)) << 32) | adjustedShare);
                if (adjustItr != _adjustedBonusLists.end())
                    bonusListId = adjustItr->second;
            }
            chosen.push_back(bonusListId);
            chosenStats.push_back(picked->StatType);
        }

        // Keep the item's original bonus lists, drop every old enhancement list and append the new ones.
        std::vector<int32> bonusListIDs;
        bonusListIDs.reserve(target->GetBonusListIDs().size() + chosen.size());
        for (int32 bonusListId : target->GetBonusListIDs())
            if (!_enhanceBonusLists.contains(bonusListId))
                bonusListIDs.push_back(bonusListId);
        for (int32 bonusListId : chosen)
            bonusListIDs.push_back(bonusListId);

        target->ClearBonuses();
        target->SetBonuses(std::move(bonusListIDs));
        target->SetState(ITEM_CHANGED, player);
        if (target->IsEquipped())
            player->RefreshEquippedItemMods(target);

        uint32 const newCount = count + 1;
        SaveEnhanceCount(target->GetGUID(), newCount);

        // Consume the scroll after this hook returns: destroying the item the core is still using
        // inside OnItemUse is unsafe, so the actual removal runs on the next world tick.
        _pendingConsumes.push_back(PendingScrollConsume{ player->GetGUID(), item->GetEntry() });

        // Aggregate duplicate stats for the chat line: stat name + rolled value (scaled the same way as
        // Item::GetItemStatValue).
        std::string stats;
        for (std::size_t i = 0; i < chosen.size(); ++i)
        {
            int32 const statType = chosenStats[i];
            char const* stat = StatName(statType);
            bool seenBefore = false;
            uint32 occurrences = 0;
            for (std::size_t j = 0; j < chosen.size(); ++j)
                if (chosenStats[j] == statType)
                {
                    if (j < i)
                        seenBefore = true;
                    ++occurrences;
                }
            if (seenBefore)
                continue;

            if (!stats.empty())
                stats += "、";
            stats += (stat ? stat : "未知属性");
            if (occurrences > 1)
                stats += Trinity::StringFormat("×{}", occurrences);
        }

        fail(Trinity::StringFormat("强化成功（{}/{}）：{} 获得了 {} 条属性：{}。", newCount, maxCount, target->GetTemplate()->GetDefaultLocaleName(), attrCount, stats));
        TC_LOG_INFO("module.itemenhance", "account {} enhanced item {} (guid {}) with item {} (roll {}/{}, attrs: {}, previous count {})",
            player->GetSession()->GetAccountId(), target->GetEntry(), target->GetGUID().GetCounter(), item->GetEntry(),
            newCount, maxCount, stats, count);
        return true;
    }
};

class ItemEnhanceWorldScript : public WorldScript
{
public:
    ItemEnhanceWorldScript() : WorldScript("ItemEnhanceWorldScript") { }

    void OnStartup() override
    {
        LoadEnhanceData();
    }

    void OnUpdate(uint32 /*diff*/) override
    {
        if (_pendingConsumes.empty())
            return;

        std::vector<PendingScrollConsume> pending;
        pending.swap(_pendingConsumes);
        for (PendingScrollConsume const& consume : pending)
        {
            if (Player* player = ObjectAccessor::FindConnectedPlayer(consume.Player))
                player->DestroyItemCount(consume.Entry, 1, true);
        }
    }
};
}

class ItemEnhanceCreatureScript : public AllCreatureScript
{
public:
    ItemEnhanceCreatureScript() : AllCreatureScript("ItemEnhanceCreatureScript") { }

    void OnCreatureJustDied(Creature* creature, Unit* killer) override
    {
        // Only drop enhancement scrolls while the feature is enabled and items can actually be enhanced.
        if (!creature || !killer || !IsEnabled() || GetMaxEnhanceCount() == 0)
            return;

        Player* killerPlayer = killer->GetCharmerOrOwnerPlayerOrPlayerItself();
        if (!killerPlayer)
            return;

        if (creature->IsCritter() || creature->IsPet() || creature->IsTotem())
            return;

        Map* map = creature->GetMap();
        if (!map)
            return;

        uint32 greenCount = 0;
        uint32 blueCount = 0;

        auto const bossItr = _bossDropInfo.find(creature->GetEntry());
        bool const isBoss = bossItr != _bossDropInfo.end() || creature->IsDungeonBoss();
        if (isBoss && map->IsDungeon())
        {
            bool const isRaid = map->IsRaid() || (bossItr != _bossDropInfo.end() && bossItr->second.Kind == 1);
            if (isRaid)
            {
                blueCount = 5;                          // raid bosses: 5 blue, no green
            }
            else
            {
                uint32 level = bossItr != _bossDropInfo.end() ? bossItr->second.Level : 0;
                if (!level)
                    level = creature->GetLevel();

                if (level >= 60)
                    blueCount = 1;                      // level 60 dungeon: 1 blue, no green
                else if (level >= 30)
                {
                    greenCount = 1;                     // level 30+: 1 green + 1 blue
                    blueCount = 1;
                }
                else if (level >= 20)
                {
                    greenCount = 1;                     // level 20-29: 1 green + chance for 1 blue
                    if (roll_chance(GetDungeonBlueChance()))
                        blueCount = 1;
                }
                else
                    greenCount = 1;                     // below level 20: 1 green
            }
        }
        else if (map->IsWorldMap())
        {
            // Only real rare spawns (Rare / RareElite, e.g. Broken Tooth, Rocklance, Rathorian) and
            // world bosses drop a scroll for sure; ordinary elites (classification Elite) follow the
            // normal 1% roll like every other open-world creature.
            CreatureClassifications const classification = creature->GetCreatureClassification();
            bool const rare = classification == CreatureClassifications::RareElite ||
                classification == CreatureClassifications::Rare ||
                creature->isWorldBoss();
            if (rare || roll_chance(GetWorldDropChance()))
                greenCount = 1;
        }
        else
            return;

        if (!greenCount && !blueCount)
        {
            if (isBoss)
                TC_LOG_INFO("module.itemenhance", "dungeon boss {} (entry {}) killed by player {} (guid {}): no scroll drop (raid {}, level {}, maxCount {})",
                    creature->GetName(), creature->GetEntry(), killerPlayer->GetName(), killerPlayer->GetGUID().GetCounter(),
                    (map->IsRaid() || (bossItr != _bossDropInfo.end() && bossItr->second.Kind == 1)) ? 1 : 0,
                    bossItr != _bossDropInfo.end() ? bossItr->second.Level : creature->GetLevel(), GetMaxEnhanceCount());
            return;
        }

        Loot* loot = creature->GetLootForPlayer(killerPlayer);
        if (!loot)
            loot = creature->GetAnyLoot();
        if (!loot)
        {
            TC_LOG_WARN("module.itemenhance", "creature {} (entry {}) killed by player {} (guid {}): no corpse loot available for {} green / {} blue scrolls",
                creature->GetName(), creature->GetEntry(), killerPlayer->GetName(), killerPlayer->GetGUID().GetCounter(), greenCount, blueCount);
            return;
        }

        if (greenCount && _scrollItemByTier[0])
            loot->AddExtraLootItem(_scrollItemByTier[0], greenCount);
        if (blueCount && _scrollItemByTier[1])
            loot->AddExtraLootItem(_scrollItemByTier[1], blueCount);

        TC_LOG_INFO("module.itemenhance", "creature {} (entry {}) killed by player {} (guid {}): added {} green / {} blue enhancement scrolls to corpse loot (maxCount {})",
            creature->GetName(), creature->GetEntry(), killerPlayer->GetName(), killerPlayer->GetGUID().GetCounter(), greenCount, blueCount, GetMaxEnhanceCount());
    }
};

void AddSC_item_enhance()
{
    new ItemEnhancePlayerScript();
    new ItemEnhanceWorldScript();
    new ItemEnhanceCreatureScript();
}
