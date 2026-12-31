/*
 * This file is part of the TrinityCore Project. See AUTHORS file for Copyright information
 *
 * This program is free software; you can redistribute it and/or modify it
 * under the terms of the GNU General Public License as published by the
 * Free Software Foundation; either version 2 of the License, or (at your
 * option) any later version.
 *
 * This program is distributed in the hope that it will be useful, but WITHOUT
 * ANY WARRANTY; without even the implied warranty of MERCHANTABILITY or
 * FITNESS FOR A PARTICULAR PURPOSE. See the GNU General Public License for
 * more details.
 *
 * You should have received a copy of the GNU General Public License along
 * with this program. If not, see <http://www.gnu.org/licenses/>.
 */

#include "ItemEnchantmentMgr.h"
#include "Containers.h"
#include "DatabaseEnv.h"
#include "DB2Stores.h"
#include "ItemBonusMgr.h"
#include "ItemTemplate.h"
#include "Log.h"
#include "ObjectMgr.h"
#include "Timer.h"
#include "World.h"
#include <algorithm>
#include <cmath>
#include <list>
#include <vector>

namespace
{
    struct RandomBonusListIds
    {
        std::vector<int32> BonusListIDs;
        std::vector<double> Chances;
    };

    std::unordered_map<uint32, RandomBonusListIds> _storage;

    // Random-suffix pools: green items pick a suffix from the pools from item_template_addon / item_random_bonus_list_template and then
    // apply its scaled copy; non-set rare / epic gear rolls directly from the scaled copies. The three sets of scaled copies share the
    // same 52 suffixes at 100% base shares in the hotfix rows (see random-suffix-optimize-20261231.sql); the server scales their stat
    // shares in memory at startup from RandomSuffix.*Strength before hotfix_data is hashed and the ItemBonus store is indexed, so the
    // client receives the same scaled values the server applies. Bonus list ids: green 52001+, blue 50001+, purple 51001+.
    constexpr uint16 GREEN_SCALED_LIST_BASE = 52000;
    constexpr uint16 BLUE_SCALED_LIST_BASE = 50000;
    constexpr uint16 PURPLE_SCALED_LIST_BASE = 51000;
    constexpr uint16 SCALED_LIST_RANGE = 1000;

    enum class SuffixCategory : uint8
    {
        Physical,
        Caster,
        Hybrid,
        Neutral
    };

    enum class StatProfile : uint8
    {
        Physical,
        Caster,
        Hybrid,
        Neutral
    };

    struct CategoryWeights
    {
        double Physical = 0.0;
        double Caster = 0.0;
        double Hybrid = 0.0;
        double Neutral = 0.0;
    };

    std::unordered_map<uint32, SuffixCategory> _suffixCategories;
    std::unordered_map<uint32, int32> _suffixIds;                       // bonus list id -> suffix id (ItemBonus type 5 value 0)
    std::unordered_map<int32, int32> _greenListBySuffix;                // suffix id -> green scaled bonus list id
    RandomBonusListIds _scaledPools[3];     // 0 = green, 1 = blue, 2 = purple

    bool IsCasterItemStat(int32 stat)
    {
        switch (stat)
        {
            case ITEM_MOD_INTELLECT:
            case ITEM_MOD_SPIRIT:
            case ITEM_MOD_SPELL_HEALING_DONE:
            case ITEM_MOD_SPELL_DAMAGE_DONE:
            case ITEM_MOD_MANA_REGENERATION:
            case ITEM_MOD_SPELL_POWER:
                return true;
            default:
                break;
        }

        // Classic 1.60: damage done by a spell school (holy .. arcane), 83 is physical-school damage
        return stat >= 84 && stat <= 89;
    }

    bool IsPhysicalItemStat(int32 stat)
    {
        switch (stat)
        {
            case ITEM_MOD_AGILITY:
            case ITEM_MOD_STRENGTH:
            case ITEM_MOD_ATTACK_POWER:
            case ITEM_MOD_DEFENSE_SKILL_RATING:
                return true;
            default:
                return false;
        }
    }

    SuffixCategory ClassifySuffix(uint32 bonusListId)
    {
        auto itr = _suffixCategories.find(bonusListId);
        if (itr != _suffixCategories.end())
            return itr->second;

        bool physical = false;
        bool caster = false;
        for (ItemBonusEntry const* bonus : ItemBonusMgr::GetItemBonuses(bonusListId))
        {
            if (bonus->Type != ITEM_BONUS_STAT)
                continue;
            int32 stat = bonus->Value[0];
            if (IsPhysicalItemStat(stat))
                physical = true;
            if (IsCasterItemStat(stat))
                caster = true;
        }

        SuffixCategory category = physical && caster ? SuffixCategory::Hybrid : physical ? SuffixCategory::Physical : caster ? SuffixCategory::Caster : SuffixCategory::Neutral;
        _suffixCategories[bonusListId] = category;
        return category;
    }

    int32 GetSuffixId(uint32 bonusListId)
    {
        auto itr = _suffixIds.find(bonusListId);
        if (itr != _suffixIds.end())
            return itr->second;

        int32 suffixId = -1;
        for (ItemBonusEntry const* bonus : ItemBonusMgr::GetItemBonuses(bonusListId))
            if (bonus->Type == ITEM_BONUS_SUFFIX)
            {
                suffixId = bonus->Value[0];
                break;
            }

        _suffixIds[bonusListId] = suffixId;
        return suffixId;
    }

    StatProfile GetItemStatProfile(ItemTemplate const* itemProto)
    {
        bool physical = false;
        bool caster = false;
        for (uint32 i = 0; i < MAX_ITEM_PROTO_STATS; ++i)
        {
            int32 stat = itemProto->GetStatModifierBonusStat(i);
            if (stat < 0 || itemProto->GetStatPercentEditor(i) <= 0)
                continue;
            if (IsPhysicalItemStat(stat))
                physical = true;
            if (IsCasterItemStat(stat))
                caster = true;
        }

        if (physical && caster)
            return StatProfile::Hybrid;
        if (physical)
            return StatProfile::Physical;
        if (caster)
            return StatProfile::Caster;
        return StatProfile::Neutral;
    }

    CategoryWeights GetSuffixCategoryWeights(StatProfile profile, ItemTemplate const* itemProto)
    {
        switch (profile)
        {
            case StatProfile::Physical:
                return { 1.0, 0.0, 0.0, 1.0 };
            case StatProfile::Caster:
                return { 0.0, 1.0, 0.0, 1.0 };
            case StatProfile::Hybrid:
                return { 0.40, 0.40, 0.15, 0.05 };
            case StatProfile::Neutral:
                break;
        }

        // Items without stats of their own (most green random-suffix templates): lean by armor / weapon type instead of class,
        // because classic gear is shared between classes (rogue / feral druid agility leather, paladin plate, shaman mail...).
        if (itemProto->GetClass() == ITEM_CLASS_ARMOR)
        {
            switch (itemProto->GetSubClass())
            {
                case ITEM_SUBCLASS_ARMOR_CLOTH:
                    return { 0.08, 0.82, 0.00, 0.10 };
                case ITEM_SUBCLASS_ARMOR_LEATHER:
                case ITEM_SUBCLASS_ARMOR_MAIL:
                case ITEM_SUBCLASS_ARMOR_PLATE:
                    return { 0.45, 0.42, 0.03, 0.10 };
                case ITEM_SUBCLASS_ARMOR_SHIELD:
                    return { 0.55, 0.38, 0.00, 0.07 };
                default:
                    return { 0.45, 0.45, 0.02, 0.08 };
            }
        }

        if (itemProto->GetClass() == ITEM_CLASS_WEAPON)
        {
            switch (itemProto->GetSubClass())
            {
                case ITEM_SUBCLASS_WEAPON_DAGGER:
                    return { 0.42, 0.48, 0.05, 0.05 };
                case ITEM_SUBCLASS_WEAPON_STAFF:
                    return { 0.20, 0.70, 0.05, 0.05 };
                case ITEM_SUBCLASS_WEAPON_WAND:
                    return { 0.03, 0.92, 0.00, 0.05 };
                case ITEM_SUBCLASS_WEAPON_BOW:
                case ITEM_SUBCLASS_WEAPON_GUN:
                case ITEM_SUBCLASS_WEAPON_CROSSBOW:
                    return { 0.90, 0.05, 0.00, 0.05 };
                case ITEM_SUBCLASS_WEAPON_AXE:
                case ITEM_SUBCLASS_WEAPON_MACE:
                case ITEM_SUBCLASS_WEAPON_SWORD:
                case ITEM_SUBCLASS_WEAPON_FIST_WEAPON:
                    return { 0.62, 0.30, 0.03, 0.05 };
                case ITEM_SUBCLASS_WEAPON_AXE2:
                case ITEM_SUBCLASS_WEAPON_MACE2:
                case ITEM_SUBCLASS_WEAPON_POLEARM:
                case ITEM_SUBCLASS_WEAPON_SWORD2:
                    return { 0.70, 0.23, 0.02, 0.05 };
                case ITEM_SUBCLASS_WEAPON_THROWN:
                    return { 0.55, 0.40, 0.00, 0.05 };
                default:
                    return { 0.50, 0.43, 0.02, 0.05 };
            }
        }

        return { 0.50, 0.45, 0.00, 0.05 };
    }

    double GetCategoryWeight(CategoryWeights const& weights, SuffixCategory category)
    {
        switch (category)
        {
            case SuffixCategory::Physical: return weights.Physical;
            case SuffixCategory::Caster:   return weights.Caster;
            case SuffixCategory::Hybrid:   return weights.Hybrid;
            case SuffixCategory::Neutral:  return weights.Neutral;
        }
        return 0.0;
    }

    ItemRandomBonusListId SelectSuffixFromPool(RandomBonusListIds const& pool, ItemTemplate const* itemProto)
    {
        if (pool.BonusListIDs.empty())
            return 0;

        // RandomSuffix.Weighted = 0: the original random pool behaviour (no stat-profile filtering, no category weights).
        if (!sWorld->getBoolConfig(CONFIG_RANDOM_SUFFIX_WEIGHTED))
        {
            std::vector<int32> plainIds = pool.BonusListIDs;
            std::vector<double> plainChances = pool.Chances;
            return *Trinity::Containers::SelectRandomWeightedContainerElement(plainIds, std::span(plainChances));
        }

        StatProfile profile = GetItemStatProfile(itemProto);
        CategoryWeights weights = GetSuffixCategoryWeights(profile, itemProto);

        std::vector<int32> candidates;
        std::vector<double> chances;
        candidates.reserve(pool.BonusListIDs.size());
        chances.reserve(pool.Chances.size());
        for (std::size_t i = 0; i < pool.BonusListIDs.size(); ++i)
        {
            double weight = GetCategoryWeight(weights, ClassifySuffix(pool.BonusListIDs[i]));
            if (weight <= 0.0)
                continue;
            candidates.push_back(pool.BonusListIDs[i]);
            chances.push_back(pool.Chances[i] * weight);
        }

        if (candidates.empty())
            return 0;

        return *Trinity::Containers::SelectRandomWeightedContainerElement(candidates, std::span(chances));
    }
}

// RandomSuffix.GreenStrength / BlueStrength / PurpleStrength: scale the stat shares of the three hotfix-backed suffix sets in memory
// before sDB2Manager.LoadHotfixData hashes the records and ItemBonusMgr::Load indexes them, so the client receives the same values the
// server applies. The hotfix rows in the database stay at 100% base shares (random-suffix-optimize-20261231.sql).
void ApplyRandomSuffixStrengthConfig()
{
    float factors[3] =
    {
        sWorld->getFloatConfig(CONFIG_RANDOM_SUFFIX_GREEN_STRENGTH),
        sWorld->getFloatConfig(CONFIG_RANDOM_SUFFIX_BLUE_STRENGTH),
        sWorld->getFloatConfig(CONFIG_RANDOM_SUFFIX_PURPLE_STRENGTH)
    };
    uint16 bases[3] = { GREEN_SCALED_LIST_BASE, BLUE_SCALED_LIST_BASE, PURPLE_SCALED_LIST_BASE };

    uint32 scaledRows = 0;
    for (ItemBonusEntry const* constEntry : sItemBonusStore)
    {
        ItemBonusEntry* entry = const_cast<ItemBonusEntry*>(constEntry);
        if (entry->Type != ITEM_BONUS_STAT)
            continue;

        int32 tier = -1;
        for (uint32 i = 0; i < 3; ++i)
            if (entry->ParentItemBonusListID > bases[i] && entry->ParentItemBonusListID < bases[i] + SCALED_LIST_RANGE)
            {
                tier = int32(i);
                break;
            }

        if (tier < 0)
            continue;

        entry->Value[1] = std::max<int32>(1, int32(std::lround(double(entry->Value[1]) * double(factors[tier]))));
        ++scaledRows;
    }

    TC_LOG_INFO("server.loading", ">> Applied random suffix strengths: green {:.2f}, blue {:.2f}, purple {:.2f} ({} stat rows)", factors[0], factors[1], factors[2], scaledRows);
}

void LoadItemRandomBonusListTemplates()
{
    uint32 oldMSTime = getMSTime();

    _storage.clear();
    _suffixCategories.clear();
    _suffixIds.clear();
    _greenListBySuffix.clear();
    for (RandomBonusListIds& pool : _scaledPools)
        pool = RandomBonusListIds();

    //                                               0   1            2
    QueryResult result = WorldDatabase.Query("SELECT Id, BonusListID, Chance FROM item_random_bonus_list_template");

    if (result)
    {
        uint32 count = 0;

        do
        {
            Field* fields = result->Fetch();

            uint32 id = fields[0].GetUInt32();
            uint32 bonusListId = fields[1].GetUInt32();
            float chance = fields[2].GetFloat();

            if (ItemBonusMgr::GetItemBonuses(bonusListId).empty())
            {
                TC_LOG_ERROR("sql.sql", "Bonus list {} used in `item_random_bonus_list_template` by id {} doesn't have exist in ItemBonus.db2", bonusListId, id);
                continue;
            }

            if (chance < 0.000001f || chance > 100.0f)
            {
                TC_LOG_ERROR("sql.sql", "Bonus list {} used in `item_random_bonus_list_template` by id {} has invalid chance {}", bonusListId, id, chance);
                continue;
            }

            RandomBonusListIds& ids = _storage[id];
            ids.BonusListIDs.push_back(bonusListId);
            ids.Chances.push_back(chance);

            ++count;
        } while (result->NextRow());

        TC_LOG_INFO("server.loading", ">> Loaded {} Random item bonus list definitions in {} ms", count, GetMSTimeDiffToNow(oldMSTime));
    }
    else
        TC_LOG_INFO("server.loading", ">> Loaded 0 Random item bonus list definitions. DB table `item_random_bonus_list_template` is empty.");

    // scaled suffix pools for green / blue / purple gear (equal chance per suffix, weights are applied at selection). The green
    // pools are reached through the item's original tree pool, which only decides which suffixes the item may roll.
    uint32 scaledCount = 0;
    uint16 scaledBases[3] = { GREEN_SCALED_LIST_BASE, BLUE_SCALED_LIST_BASE, PURPLE_SCALED_LIST_BASE };
    for (uint16 offset = 1; offset < SCALED_LIST_RANGE; ++offset)
    {
        for (uint32 tier = 0; tier < 3; ++tier)
        {
            uint32 listId = scaledBases[tier] + offset;
            if (ItemBonusMgr::GetItemBonuses(listId).empty())
                continue;

            _scaledPools[tier].BonusListIDs.push_back(listId);
            _scaledPools[tier].Chances.push_back(1.0);
            if (tier == 0)
            {
                int32 suffixId = GetSuffixId(listId);
                if (suffixId >= 0)
                    _greenListBySuffix[suffixId] = listId;
            }
            ++scaledCount;
        }
    }

    TC_LOG_INFO("server.loading", ">> Loaded {} scaled random suffix lists (green {}, blue {}, purple {})", scaledCount,
        _scaledPools[0].BonusListIDs.size(), _scaledPools[1].BonusListIDs.size(), _scaledPools[2].BonusListIDs.size());
}

ItemRandomBonusListId GenerateItemRandomBonusListId(uint32 item_id)
{
    ItemTemplate const* itemProto = sObjectMgr->GetItemTemplate(item_id);
    if (!itemProto)
        return 0;

    // set items (class sets, dungeon sets...) keep their fixed stats and set bonuses
    if (itemProto->GetItemSet() != 0)
        return 0;

    uint32 quality = itemProto->GetQuality();
    if (quality == ITEM_QUALITY_UNCOMMON && itemProto->RandomBonusListTemplateId)
    {
        // green items with their own pool (item_template_addon): roll from it, filtered / weighted by the
        // item's own stats or armor/weapon type, then map the suffix to its green scaled copy.
        auto tab = _storage.find(itemProto->RandomBonusListTemplateId);
        if (tab != _storage.end())
        {
            ItemRandomBonusListId selectedList = SelectSuffixFromPool(tab->second, itemProto);
            if (selectedList)
            {
                int32 suffixId = GetSuffixId(selectedList);
                if (suffixId >= 0)
                    if (auto greenItr = _greenListBySuffix.find(suffixId); greenItr != _greenListBySuffix.end())
                        return uint32(greenItr->second);

                return selectedList;
            }
        }
        // no records for the template or nothing selected: fall through to the shared green scaled pool
    }

    // non-set equipment: green without its own pool (e.g. fixed-stat greens), blue and purple all roll a
    // scaled copy of the random suffix (strength from RandomSuffix.*Strength): green 0, blue 1, purple 2.
    uint32 poolIndex;
    if (quality == ITEM_QUALITY_UNCOMMON)
        poolIndex = 0;
    else if (quality == ITEM_QUALITY_RARE)
        poolIndex = 1;
    else if (quality == ITEM_QUALITY_EPIC)
        poolIndex = 2;
    else
        return 0;

    if (!itemProto->IsArmor() && !itemProto->IsWeapon())
        return 0;

    switch (itemProto->GetInventoryType())
    {
        case INVTYPE_NON_EQUIP:
        case INVTYPE_BAG:
        case INVTYPE_AMMO:
        case INVTYPE_QUIVER:
        case INVTYPE_TABARD:
        case INVTYPE_PROFESSION_TOOL:
        case INVTYPE_PROFESSION_GEAR:
            return 0;
        default:
            break;
    }

    RandomBonusListIds const& scaledPool = _scaledPools[poolIndex];
    if (scaledPool.BonusListIDs.empty())
        return 0;

    return SelectSuffixFromPool(scaledPool, itemProto);
}

float GetRandomPropertyPoints(uint32 itemLevel, uint32 quality, uint32 inventoryType, uint32 /*subClass*/)
{
    uint32 propIndex;

    switch (inventoryType)
    {
        case INVTYPE_HEAD:
        case INVTYPE_BODY:
        case INVTYPE_CHEST:
        case INVTYPE_LEGS:
        case INVTYPE_2HWEAPON:
        case INVTYPE_ROBE:
            propIndex = 0;
            break;
        case INVTYPE_WEAPON:
        case INVTYPE_WEAPONMAINHAND:
        case INVTYPE_WEAPONOFFHAND:
            propIndex = 3;
            break;
        case INVTYPE_SHOULDERS:
        case INVTYPE_WAIST:
        case INVTYPE_FEET:
        case INVTYPE_HANDS:
        case INVTYPE_TRINKET:
            propIndex = 1;
            break;
        case INVTYPE_NECK:
        case INVTYPE_WRISTS:
        case INVTYPE_FINGER:
        case INVTYPE_SHIELD:
        case INVTYPE_CLOAK:
        case INVTYPE_HOLDABLE:
            propIndex = 2;
            break;
        // Classic 1.60: every ranged weapon (bow, gun, crossbow, thrown, wand) takes the fifth column, as the client's tooltip does;
        // retail gives bows, guns and thrown the two-hand column and wands the one-hand one. With the client's RandPropPoints and
        // ItemSparse: Ragefire Wand 7513 (item level 40, rare) +3 Intellect (one-hand column: +4), Mithril Blunderbuss 10508 (41,
        // uncommon) +5 Agility (two-hand column: +17). Found by the Everlake core (GPL); our own code.
        case INVTYPE_RANGED:
        case INVTYPE_THROWN:
        case INVTYPE_RANGEDRIGHT:
        case INVTYPE_RELIC:
            propIndex = 4;
            break;
        default:
            return 0;
    }

    RandPropPointsEntry const* randPropPointsEntry = sRandPropPointsStore.LookupEntry(itemLevel);
    if (!randPropPointsEntry)
        return 0;

    switch (quality)
    {
        case ITEM_QUALITY_UNCOMMON:
            return randPropPointsEntry->GoodF[propIndex];
        case ITEM_QUALITY_RARE:
        case ITEM_QUALITY_HEIRLOOM:
            return randPropPointsEntry->SuperiorF[propIndex];
        case ITEM_QUALITY_EPIC:
        case ITEM_QUALITY_LEGENDARY:
        case ITEM_QUALITY_ARTIFACT:
            return randPropPointsEntry->EpicF[propIndex];
        default:
            break;
    }

    return 0;
}
