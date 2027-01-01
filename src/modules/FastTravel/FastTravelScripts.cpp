/*
 * FastTravel - world map flight point teleport.
 *
 * Players see only the taxi nodes their character has discovered (characters.taximask).
 * Every teleport costs the same flat fee (1 gold); the fee does not depend on distance and
 * the destination may be the nearest node too. Communication with the client add-on uses
 * the "FTP" add-on prefix.
 */

#include "ScriptMgr.h"
#include "Chat.h"
#include "ChatPackets.h"
#include "Config.h"
#include "DB2Stores.h"
#include "Log.h"
#include "Map.h"
#include "ObjectMgr.h"
#include "Player.h"
#include "StringFormat.h"
#include "TaxiPathGraph.h"
#include "WorldSession.h"

#include <chrono>
#include <string>
#include <unordered_map>
#include <vector>

namespace
{
constexpr char const* ADDON_PREFIX = "FTP";

bool IsEnabled()
{
    return sConfigMgr->GetBoolDefault("FastTravel.Enable", false);
}

std::string NodeName(TaxiNodesEntry const* node, Player const* player)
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

// Flat teleport fee for every fast travel, regardless of distance or current continent (1 gold).
constexpr uint32 FLAT_TELEPORT_FEE = 10000; // 1 gold

uint32 GetNearestNode(Player const* player)
{
    return sObjectMgr->GetNearestTaxiNode(player->GetPositionX(), player->GetPositionY(), player->GetPositionZ(),
        player->GetMapId(), player->GetTeam());
}

std::string CurrentLocationName(Player const* player)
{
    if (player->GetSession()->GetSessionDbcLocale() == LOCALE_zhCN)
        return "当前位置";
    return "Current Location";
}


void SendAddonLine(Player* player, std::string const& line)
{
    WorldPackets::Chat::Chat packet;
    packet.Initialize(CHAT_MSG_WHISPER, LANG_ADDON, player, player, line, 0, "", DEFAULT_LOCALE, ADDON_PREFIX);
    player->GetSession()->SendPacket(packet.Write());
}

class FastTravelMgr
{
public:
    static FastTravelMgr& Instance()
    {
        static FastTravelMgr instance;
        return instance;
    }

    void HandleMessage(Player* player, std::string const& text)
    {
        if (!IsEnabled() || !player || !player->GetSession() || player->GetSession()->IsBot())
            return;
        if (text.size() < 2 || text[1] != '|')
            return;

        if (text[0] == 'Q')
            HandleQuery(player, text.substr(2, 16));
        else if (text[0] == 'T')
            HandleTeleport(player, text.substr(2));
    }

private:
    void HandleQuery(Player* player, std::string const& seq)
    {
        if (seq.empty() || seq.find_first_not_of("0123456789abcdef") != std::string::npos)
            return;

        std::string prefix = "H|" + seq + "|";
        uint32 origin = GetNearestNode(player);
        TaxiNodesEntry const* originNode = sTaxiNodesStore.LookupEntry(origin);
        std::string originName = origin ? NodeName(originNode, player) : CurrentLocationName(player);
        SendAddonLine(player, prefix + std::to_string(origin) + "|" + originName);

        bool instanceBlocked = !origin && sConfigMgr->GetBoolDefault("FastTravel.BlockInInstance", true) &&
            (player->GetMap()->IsDungeon() || player->GetMap()->IsRaid() || player->GetMap()->IsBattlegroundOrArena());

        if (!instanceBlocked)
        {
            for (TaxiNodesEntry const* node : sTaxiNodesStore)
            {
                if (!node || !node->IsPartOfTaxiNetwork())
                    continue;
                if (!player->m_taxi.IsTaximaskNodeKnown(node->ID))
                    continue;

                SendAddonLine(player, Trinity::StringFormat("U|{}|{}|{}|{}|{}", seq, node->ID, FLAT_TELEPORT_FEE,
                    NodeName(node, player), node->ContinentID));
            }
        }

        SendAddonLine(player, "E|" + seq);
    }

    void Reply(Player* player, std::string const& code, std::string const& message)
    {
        std::string safe = message;
        for (char& c : safe)
            if (c == '|')
                c = '/';
        SendAddonLine(player, "R|" + code + "|" + safe);
    }

    void HandleTeleport(Player* player, std::string const& data)
    {
        uint32 nodeId = 0;
        try
        {
            nodeId = std::stoul(data);
        }
        catch (...)
        {
            Reply(player, "2", "Invalid destination.");
            return;
        }

        if (player->IsBeingTeleported() || player->IsInFlight() || !player->IsAlive() ||
            (sConfigMgr->GetBoolDefault("FastTravel.BlockWhenBusy", true) && player->IsInCombat()) ||
            (sConfigMgr->GetBoolDefault("FastTravel.BlockInInstance", true) &&
                (player->GetMap()->IsDungeon() || player->GetMap()->IsRaid() || player->GetMap()->IsBattlegroundOrArena())))
        {
            Reply(player, "4", "You cannot fast travel right now.");
            return;
        }

        auto now = std::chrono::steady_clock::now();
        auto last = _lastTeleport.find(player->GetGUID());
        int32 cooldown = std::max(0, sConfigMgr->GetIntDefault("FastTravel.CooldownSec", 3));
        if (last != _lastTeleport.end() && std::chrono::duration_cast<std::chrono::seconds>(now - last->second).count() < cooldown)
        {
            Reply(player, "6", "Please wait before travelling again.");
            return;
        }

        TaxiNodesEntry const* node = sTaxiNodesStore.LookupEntry(nodeId);
        if (!node || !node->IsPartOfTaxiNetwork() || !player->m_taxi.IsTaximaskNodeKnown(nodeId))
        {
            Reply(player, "2", "This flight point is not discovered.");
            return;
        }

        uint32 origin = GetNearestNode(player);
        uint32 const cost = FLAT_TELEPORT_FEE;

        if (!player->HasEnoughMoney(uint64(cost)))
        {
            Reply(player, "5", Trinity::StringFormat("Not enough gold (need {}).", cost));
            return;
        }

        if (cost)
            player->ModifyMoney(-int32(cost));
        _lastTeleport[player->GetGUID()] = now;

        bool ok = player->TeleportTo(node->ContinentID, node->Pos.X, node->Pos.Y, node->Pos.Z, node->Facing);
        if (!ok)
        {
            if (cost)
                player->ModifyMoney(int32(cost));
            _lastTeleport.erase(player->GetGUID());
            Reply(player, "4", "Teleport failed.");
            return;
        }

        Reply(player, "0", NodeName(node, player));
        if (cost)
            ChatHandler(player->GetSession()).SendSysMessage(
                Trinity::StringFormat("Fast travel to {} (cost {}).", NodeName(node, player), cost));
        else
            ChatHandler(player->GetSession()).SendSysMessage(
                Trinity::StringFormat("Fast travel to {} (free).", NodeName(node, player)));

        TC_LOG_INFO("module.fasttravel", "account {} fast travelled from node {} to {} (cost {} copper)",
            player->GetSession()->GetAccountId(), origin, nodeId, cost);
    }

    std::unordered_map<ObjectGuid, std::chrono::steady_clock::time_point> _lastTeleport;
};

class fast_travel_player : public PlayerScript
{
public:
    fast_travel_player() : PlayerScript("fast_travel_player") { }

    void OnAddonMessageSent(Player* player, uint32 /*type*/, std::string const& prefix, std::string const& text, Player* /*receiver*/) override
    {
        if (prefix == ADDON_PREFIX)
            FastTravelMgr::Instance().HandleMessage(player, text);
    }

    void OnAddonMessageSent(Player* player, uint32 /*type*/, std::string const& prefix, std::string const& text, Group* /*group*/) override
    {
        if (prefix == ADDON_PREFIX)
            FastTravelMgr::Instance().HandleMessage(player, text);
    }
};
}

void AddSC_fast_travel()
{
    new fast_travel_player();
}
