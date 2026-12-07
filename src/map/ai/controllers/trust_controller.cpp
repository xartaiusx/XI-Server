/*
===========================================================================

  Copyright (c) 2018 Darkstar Dev Teams

  This program is free software: you can redistribute it and/or modify
  it under the terms of the GNU General Public License as published by
  the Free Software Foundation, either version 3 of the License, or
  (at your option) any later version.

  This program is distributed in the hope that it will be useful,
  but WITHOUT ANY WARRANTY; without even the implied warranty of
  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
  GNU General Public License for more details.

  You should have received a copy of the GNU General Public License
  along with this program.  If not, see http://www.gnu.org/licenses/

===========================================================================
*/

#include "trust_controller.h"

#include "ability.h"
#include "action/action.h"
#include "ai/helpers/gambits_container.h"
#include "ai/helpers/targetfind.h"
#include "ai/states/magic_state.h"
#include "ai/states/range_state.h"
#include "common/settings.h"
#include "data/enums/mob_mod.h"
#include "enmity_container.h"
#include "entities/char_entity.h"
#include "entities/trust_entity.h"
#include "items/item_weapon.h"
#include "mob_spell_container.h"
#include "modifier.h"
#include "notoriety_container.h"
#include "packets/basic.h"
#include "player_controller.h"
#include "recast_container.h"
#include "spell.h"
#include "status_effect_container.h"
#include "utils/battleutils.h"
#include "utils/charutils.h"
#include "utils/trust_job_development.h"
#include "utils/trustutils.h"
#include "utils/zoneutils.h"
#include "zone.h"

#include <algorithm>
#include <array>
#include <cctype>
#include <limits>
#include <string>
#include <unordered_set>
#include <vector>

namespace
{

enum TRUST_MOVEMENT_TYPE : int8
{
    // NOTE: If you need to add special movement types, add descending into the minus values.
    //     : All of the positive values are taken for the ranged movement range.
    // NOTE: You can use any positive value as a distance, and it will act as MID_RANGE or LONG_RANGE, but with the value you've provided.
    //     : For example:
    //     :     mob:setMobMod(xi.mobMod.TRUST_DISTANCE, 20)
    //     : Will set the combat distance the trust tries to stick to to 20'
    // NOTE: If a Trust doesn't immediately sprint to a certain distance at the start of battle, it's probably NO_MOVE or MELEE.
    NO_MOVE    = -1, // Will stand still providing they're within casting distance of their master and target when the fight starts. Otherwise will reposition to be within 9.0' of both
    NON_COMBAT = -2, // Will follow the master if first trust in party and will follow the trust in front if lower in the list.
    MELEE      = 0,  // Default: will continually reposition to stay within melee range of the target
    MID_RANGE  = 6,  // Will path at the start of battle to 6' away from the target, and try to stay at that distance
    LONG_RANGE = 12, // Will path at the start of battle to 12' away from the target, and try to stay at that distance
};

constexpr float DefensiveEngageDistance       = 40.0f;
constexpr auto  RecentDefensiveActionWindow   = 3s;
constexpr float CasterRestFollowBreakDistance = 12.0f;
constexpr auto  TrustRestModeVar              = "MochiTrustRestMode";
constexpr auto  TrustRestStartReasonVar       = "MochiTrustRestStartReason";
constexpr auto  TrustRestStopReasonVar        = "MochiTrustRestStopReason";
constexpr auto  TrustRestBlockReasonVar       = "MochiTrustRestBlockReason";
constexpr auto  TrustFocusTargetTargIdVar     = "MochiTrustFocusTargetTargId";
constexpr auto  TrustFocusReasonVar           = "MochiTrustFocusReason";
constexpr auto  TrustRoleEnmityActionVar      = "MochiTrustRoleEnmityAction";
constexpr auto  TrustRoleEnmityTargetVar      = "MochiTrustRoleEnmityTargetTargId";

enum class TrustRestMode : uint8
{
    None        = 0,
    OutOfCombat = 1,
    Combat      = 2,
};

enum class TrustRestStartReason : uint8
{
    None     = 0,
    LowMp    = 1,
    LowHp    = 2,
    LowMpHp  = 3,
    CombatMp = 4,
};

enum class TrustRestStopReason : uint8
{
    None          = 0,
    Engaged       = 1,
    FollowBreak   = 2,
    RecoveryFloor = 3,
    FullyHealed   = 4,
    CombatUnsafe  = 5,
};

enum class TrustRestBlockReason : uint8
{
    None                = 0,
    NotNeeded           = 1,
    CombatMpAboveStart  = 2,
    CombatRestDisabled  = 3,
    PersonalThreat      = 4,
    ImmediateMpRecovery = 5,
    PartyNeedsCaster    = 6,
    RecentDamage        = 7,
    FollowingPath       = 8,
    TooFarFromMaster    = 9,
    CannotRest          = 10,
    CannotChangeState   = 11,
    OutOfCombatCooldown = 12,
};

enum class TrustFocusReason : uint8
{
    None          = 0,
    MasterTarget  = 1,
    Defensive     = 2,
    CurrentTarget = 3,
    OwnerAction   = 4,
    PartyAction   = 5,
};

enum class TrustRoleEnmityAction : uint8
{
    None       = 0,
    TankAssist = 1,
    Shed       = 2,
};

struct TrustFocusResult
{
    CMobEntity*      PMob           = nullptr;
    TrustFocusReason reason         = TrustFocusReason::None;
    bool             sleepProtected = false;
};

template <typename F>
void ForTrustDefendedGroup(CCharEntity* PMaster, F&& func)
{
    if (!PMaster)
    {
        return;
    }

    std::unordered_set<uint32> seen;
    auto                       visit = [&](CBattleEntity* PEntity)
    {
        if (PEntity && seen.insert(PEntity->id).second)
        {
            func(PEntity);
        }
    };

    PMaster->ForAlliance([&](CBattleEntity* PMember)
                         {
                             visit(PMember);

                             if (auto* PCharMember = dynamic_cast<CCharEntity*>(PMember))
                             {
                                 for (auto* PTrust : PCharMember->PTrusts)
                                 {
                                     visit(PTrust);
                                 }
                             }
                         });

    // Mochirii's Trust auto-alliance is virtual at the packet layer, so keep
    // the master's active Trust vector in the defended set even when there is
    // no real CAlliance row backing the extra Trust parties.
    for (auto* PTrust : PMaster->PTrusts)
    {
        visit(PTrust);
    }
}

auto MobThreatensEntity(CMobEntity* PMob, CBattleEntity* PEntity) -> bool
{
    if (!PMob || !PEntity || !PMob->PEnmityContainer || !PMob->isAlive() || PMob->allegiance == PEntity->allegiance)
    {
        return false;
    }

    const auto* enmityList = PMob->PEnmityContainer->GetEnmityList();
    if (!enmityList)
    {
        return false;
    }

    const auto enmityObject = enmityList->find(PEntity->id);
    if (enmityObject == enmityList->end())
    {
        return false;
    }

    const auto& entry = enmityObject->second;
    return entry.active && entry.PEnmityOwner && ((entry.CE + entry.VE) > 0 || PMob->battleTarget() == PEntity->entityId());
}

auto MobThreatensTrustParty(CMobEntity* PMob, CCharEntity* PMaster) -> bool
{
    if (!trustutils::IsTwillsFullAllianceActive(PMaster))
    {
        return false;
    }

    bool threatens = false;
    ForTrustDefendedGroup(PMaster, [&](CBattleEntity* PEntity)
                          {
                              if (!threatens && MobThreatensEntity(PMob, PEntity))
                              {
                                  threatens = true;
                              }
                          });

    return threatens;
}

auto DefensiveThreatDistance(CMobEntity* PMob, CCharEntity* PMaster) -> float
{
    auto closestDistance = std::numeric_limits<float>::max();

    ForTrustDefendedGroup(PMaster, [&](CBattleEntity* PEntity)
                          {
                              if (MobThreatensEntity(PMob, PEntity))
                              {
                                  closestDistance = std::min(closestDistance, distance(PEntity->loc.p, PMob->loc.p));
                              }
                          });

    return closestDistance;
}

auto GetDefensiveTargetFrom(CBattleEntity* PDefendedEntity, CCharEntity* PMaster) -> CMobEntity*
{
    if (!PDefendedEntity || !PMaster || !PDefendedEntity->PNotorietyContainer || !PDefendedEntity->PNotorietyContainer->hasEnmity())
    {
        return nullptr;
    }

    for (auto* PEntity : *PDefendedEntity->PNotorietyContainer)
    {
        auto* PMob = dynamic_cast<CMobEntity*>(PEntity);
        if (!PMob || !MobThreatensTrustParty(PMob, PMaster) || PMob->PAI->IsUntargetable())
        {
            continue;
        }

        if (distance(PDefendedEntity->loc.p, PMob->loc.p) > DefensiveEngageDistance &&
            distance(PMaster->loc.p, PMob->loc.p) > DefensiveEngageDistance)
        {
            continue;
        }

        return PMob;
    }

    return nullptr;
}

auto GetDefensiveTargetByScanningZone(CCharEntity* PMaster) -> CMobEntity*
{
    if (!PMaster || !PMaster->loc.zone)
    {
        return nullptr;
    }

    CMobEntity* PBestTarget  = nullptr;
    auto        bestDistance = std::numeric_limits<float>::max();

    PMaster->loc.zone->ForEachMob([&](CMobEntity* PMob)
                                  {
                                      if (!PMob || !PMob->isAlive() || !PMob->PEnmityContainer || PMob->PAI->IsUntargetable())
                                      {
                                          return;
                                      }

                                      if (!MobThreatensTrustParty(PMob, PMaster))
                                      {
                                          return;
                                      }

                                      const auto threatDistance = DefensiveThreatDistance(PMob, PMaster);
                                      if (threatDistance > DefensiveEngageDistance || threatDistance >= bestDistance)
                                      {
                                          return;
                                      }

                                      PBestTarget  = PMob;
                                      bestDistance = threatDistance;
                                  });

    return PBestTarget;
}

auto GetTrustDefensiveTarget(CCharEntity* PMaster) -> CMobEntity*
{
    if (!PMaster ||
        !trustutils::IsTwillsFullAllianceActive(PMaster) ||
        !settings::get<bool>("main.ENABLE_TRUST_DEFENSIVE_MODE"))
    {
        return nullptr;
    }

    if (auto* PMob = dynamic_cast<CMobEntity*>(PMaster->GetBattleTarget()); MobThreatensTrustParty(PMob, PMaster))
    {
        return PMob;
    }

    CMobEntity* PTarget = nullptr;
    ForTrustDefendedGroup(PMaster, [&](CBattleEntity* PEntity)
                          {
                              if (PTarget == nullptr)
                              {
                                  PTarget = GetDefensiveTargetFrom(PEntity, PMaster);
                              }
                          });

    if (PTarget == nullptr)
    {
        PTarget = GetDefensiveTargetByScanningZone(PMaster);
    }

    return PTarget;
}

auto IsValidTrustFocusTarget(CMobEntity* PMob, CCharEntity* PMaster) -> bool
{
    return PMob && PMaster && PMob->isAlive() && PMob->allegiance != PMaster->allegiance && !PMob->PAI->IsUntargetable();
}

bool HasOrdinaryTrustCombatAccess(CCharEntity* PMaster)
{
    return PMaster && !PMaster->PTrusts.empty() && !PMaster->isCharmed &&
           trustutils::CanUseTwillsTrustGameplay(PMaster);
}

bool CanUseOrdinaryTrustCombat(CCharEntity* PMaster, const CTrustEntity* PTrust)
{
    return HasOrdinaryTrustCombatAccess(PMaster) &&
           (PMaster->isAlive() || (settings::get<bool>("main.ENABLE_TRUST_DEFENSIVE_MODE") && trustdevelopment::IsEnabled(PTrust)));
}

bool IsOrdinaryTrustEnemy(CMobEntity* PMob, CCharEntity* PMaster)
{
    return IsValidTrustFocusTarget(PMob, PMaster) && PMob->loc.zone == PMaster->loc.zone &&
           PMob->PInstance == PMaster->PInstance && PMob->PBattlefield == PMaster->PBattlefield &&
           PMob->getBattleID() == PMaster->getBattleID() &&
           PMob->StatusEffectContainer->GetConfrontationEffect() == PMaster->StatusEffectContainer->GetConfrontationEffect() &&
           distance(PMaster->loc.p, PMob->loc.p) <= DefensiveEngageDistance && PMaster->IsMobOwner(PMob);
}

bool IsOrdinaryTrustPartyMember(CBattleEntity* member, CCharEntity* owner)
{
    if (!member || !member->isAlive() || member->loc.zone != owner->loc.zone ||
        member->PInstance != owner->PInstance || member->PBattlefield != owner->PBattlefield ||
        member->getBattleID() != owner->getBattleID())
    {
        return false;
    }
    if (member == owner)
    {
        return true;
    }
    auto* trust = dynamic_cast<CTrustEntity*>(member);
    return trust && trust->PMaster == owner && std::ranges::contains(owner->PTrusts, trust);
}

bool ThreatensOrdinaryTrustParty(CMobEntity* PMob, CCharEntity* PMaster)
{
    return (PMaster->isAlive() && MobThreatensEntity(PMob, PMaster)) ||
           std::ranges::any_of(PMaster->PTrusts, [&](auto* trust)
                               {
                                   return IsOrdinaryTrustPartyMember(trust, PMaster) && MobThreatensEntity(PMob, trust);
                               });
}

auto ResolveOrdinaryTrustFocus(CCharEntity* PMaster, CTrustEntity* PTrust) -> TrustFocusResult
{
    auto*      controller = static_cast<CPlayerController*>(PMaster->PAI->GetController());
    const bool ownerAlive = PMaster->isAlive();
    auto*      target     = ownerAlive ? controller->ordinaryTrustActionTarget.resolve<CMobEntity>() : nullptr;
    auto&      attackers  = controller->ordinaryTrustAttackers;
    const auto now        = timer::now();
    std::erase_if(attackers, [&](const CPlayerController::OrdinaryTrustAttack& action)
                  {
                      auto* mob = action.attacker.resolve<CMobEntity>();
                      if (!IsOrdinaryTrustEnemy(mob, PMaster))
                      {
                          return true;
                      }
                      // A real collateral hit can leave no enmity entry for its victim.
                      const bool recentHit = now - action.resolvedAt <= RecentDefensiveActionWindow &&
                                             IsOrdinaryTrustPartyMember(action.victim.resolve<CBattleEntity>(), PMaster);
                      return !recentHit && !ThreatensOrdinaryTrustParty(mob, PMaster);
                  });

    TrustFocusResult protectedFocus;
    if (!IsOrdinaryTrustEnemy(target, PMaster))
    {
        controller->ordinaryTrustActionTarget.clean();
    }
    else if (settings::get<bool>("main.ENABLE_TRUST_SHARED_TARGETING") && PTrust->CanSeeTarget(target))
    {
        if (!trustcombat::IsSleepProtected(PTrust, target))
        {
            return { target, TrustFocusReason::OwnerAction };
        }
        protectedFocus = { target, TrustFocusReason::OwnerAction, true };
    }

    if (settings::get<bool>("main.ENABLE_TRUST_DEFENSIVE_MODE"))
    {
        for (auto it = attackers.rbegin(); it != attackers.rend(); ++it)
        {
            auto* mob = it->attacker.resolve<CMobEntity>();
            if (mob && PTrust->CanSeeTarget(mob))
            {
                if (!trustcombat::IsSleepProtected(PTrust, mob))
                {
                    return { mob, TrustFocusReason::Defensive };
                }
                if (!protectedFocus.PMob)
                {
                    protectedFocus = { mob, TrustFocusReason::Defensive, true };
                }
            }
        }
    }

    auto& partyTarget = controller->ordinaryTrustPartyActionTarget;
    auto* partyEnemy  = ownerAlive ? partyTarget.resolve<CMobEntity>() : nullptr;
    if (!IsOrdinaryTrustEnemy(partyEnemy, PMaster))
    {
        partyTarget.clean();
    }
    else if (settings::get<bool>("main.ENABLE_TRUST_SHARED_TARGETING") && PTrust->CanSeeTarget(partyEnemy) &&
             !trustcombat::IsSleepProtected(PTrust, partyEnemy))
    {
        return { partyEnemy, TrustFocusReason::PartyAction };
    }

    return protectedFocus;
}

bool IsDefendingWhileOwnerKO(CTrustEntity* PTrust)
{
    auto* PMaster = dynamic_cast<CCharEntity*>(PTrust->PMaster);
    if (!CanUseOrdinaryTrustCombat(PMaster, PTrust) || !IsOrdinaryTrustPartyMember(PTrust, PMaster))
    {
        return false;
    }

    const auto focus = ResolveOrdinaryTrustFocus(PMaster, PTrust);
    return focus.reason == TrustFocusReason::Defensive && focus.PMob && !focus.sleepProtected &&
           PTrust->battleTarget() == focus.PMob->entityId();
}

auto TrustProfileKey(CBattleEntity* PEntity) -> std::string
{
    std::string key;
    if (!PEntity)
    {
        return key;
    }

    for (const auto ch : PEntity->getName())
    {
        if (std::isalnum(static_cast<unsigned char>(ch)))
        {
            key += static_cast<char>(std::tolower(static_cast<unsigned char>(ch)));
        }
    }

    return key;
}

auto IsTankTrust(CBattleEntity* PEntity) -> bool
{
    if (!PEntity)
    {
        return false;
    }

    const auto key = TrustProfileKey(PEntity);
    return key == "valaineral" ||
           key == "august" ||
           key == "amchuchu" ||
           key == "trion" ||
           key == "curilla" ||
           key == "aaev" ||
           key == "rughadjeen" ||
           key == "gessho" ||
           key == "mnejing";
}

auto IsDefendedGroupMember(CCharEntity* PMaster, CBattleEntity* PTarget) -> bool
{
    bool found = false;
    ForTrustDefendedGroup(PMaster, [&](CBattleEntity* PEntity)
                          {
                              if (PEntity == PTarget)
                              {
                                  found = true;
                              }
                          });

    return found;
}

auto FindTankTrust(CCharEntity* PMaster, CMobEntity* PMob) -> CTrustEntity*
{
    uint16 tankTargId = 0;
    ForTrustDefendedGroup(PMaster, [&](CBattleEntity* PEntity)
                          {
                              if (tankTargId != 0 || !PEntity || PEntity->objtype != TYPE_TRUST || !PEntity->isAlive() || !IsTankTrust(PEntity))
                              {
                                  return;
                              }

                              if (PMob && distance(PEntity->loc.p, PMob->loc.p) > DefensiveEngageDistance)
                              {
                                  return;
                              }

                              tankTargId = PEntity->targid;
                          });

    if (tankTargId == 0)
    {
        return nullptr;
    }

    return dynamic_cast<CTrustEntity*>(PMaster->GetEntity(tankTargId, TYPE_TRUST));
}

void SetTrustFocusVars(CTrustEntity* PTrust, const TrustFocusResult& focus)
{
    if (!PTrust)
    {
        return;
    }

    PTrust->SetLocalVar(TrustFocusTargetTargIdVar, focus.PMob ? focus.PMob->targid : 0);
    PTrust->SetLocalVar(TrustFocusReasonVar, static_cast<uint16>(focus.reason));
}

auto ResolveTrustFocusTarget(CCharEntity* PMaster, CTrustEntity* PTrust) -> TrustFocusResult
{
    if (!PMaster || !PTrust || !trustutils::IsTwillsFullAllianceActive(PMaster))
    {
        return {};
    }

    const bool sharedTargeting = settings::get<bool>("main.ENABLE_TRUST_SHARED_TARGETING");

    if (sharedTargeting && PMaster->PAI->IsEngaged())
    {
        if (auto* PMob = dynamic_cast<CMobEntity*>(PMaster->GetBattleTarget()); IsValidTrustFocusTarget(PMob, PMaster))
        {
            return { PMob, TrustFocusReason::MasterTarget };
        }
    }

    if (auto* PDefensiveTarget = GetTrustDefensiveTarget(PMaster); IsValidTrustFocusTarget(PDefensiveTarget, PMaster))
    {
        return { PDefensiveTarget, TrustFocusReason::Defensive };
    }

    if (sharedTargeting)
    {
        return {};
    }

    if (auto* PCurrentTarget = dynamic_cast<CMobEntity*>(PTrust->GetBattleTarget()); IsValidTrustFocusTarget(PCurrentTarget, PMaster))
    {
        return { PCurrentTarget, TrustFocusReason::CurrentTarget };
    }

    return {};
}

auto IsBacklineMagicTrust(CTrustEntity* PTrust) -> bool
{
    if (!PTrust || PTrust->GetMaxMP() <= 0)
    {
        return false;
    }

    switch (PTrust->GetMJob())
    {
        case xi::Job::WHM:
        case xi::Job::BLM:
        case xi::Job::RDM:
        case xi::Job::BRD:
        case xi::Job::SMN:
        case xi::Job::BLU:
        case xi::Job::SCH:
        case xi::Job::GEO:
            break;
        default:
            return false;
    }

    return PTrust->getMobMod(xi::MobMod::TrustDistance) != TRUST_MOVEMENT_TYPE::MELEE;
}

auto IsTrustResting(CTrustEntity* PTrust) -> bool
{
    return PTrust && PTrust->GetLocalVar(TrustRestModeVar) != static_cast<uint16>(TrustRestMode::None);
}

auto IsHealerCasterTrust(CTrustEntity* PTrust) -> bool
{
    if (!PTrust)
    {
        return false;
    }

    return PTrust->GetMJob() == xi::Job::WHM ||
           PTrust->GetMJob() == xi::Job::SCH ||
           PTrust->GetSJob() == xi::Job::WHM;
}

auto IsSupportCasterTrust(CTrustEntity* PTrust) -> bool
{
    if (!PTrust)
    {
        return false;
    }

    switch (PTrust->GetMJob())
    {
        case xi::Job::RDM:
        case xi::Job::BRD:
        case xi::Job::SMN:
        case xi::Job::GEO:
            return true;
        default:
            return PTrust->GetSJob() == xi::Job::SCH;
    }
}

auto ResolveTrustCombatDistance(CTrustEntity* PTrust, int16 configuredDistance) -> int16
{
    // Mochirii already exposes per-Trust positioning through MOBMOD_TRUST_DISTANCE
    // and xi.trust.movementType. Keep that setting authoritative instead of inferring
    // combat range from broad job families.
    (void)PTrust;
    return configuredDistance;
}

void SetTrustRoleEnmityVars(CTrustEntity* PTrust, TrustRoleEnmityAction action, CBattleEntity* PTarget)
{
    if (!PTrust)
    {
        return;
    }

    PTrust->SetLocalVar(TrustRoleEnmityActionVar, static_cast<uint16>(action));
    PTrust->SetLocalVar(TrustRoleEnmityTargetVar, PTarget ? PTarget->targid : 0);
}

void ApplyTrustRoleEnmity(CTrustEntity* PTrust, CCharEntity* PMaster, CMobEntity* PMob)
{
    if (!PTrust || !PMaster || !PMob || !PMob->PEnmityContainer ||
        !trustutils::IsTwillsFullAllianceActive(PMaster) ||
        !settings::get<bool>("main.ENABLE_TRUST_ROLE_ENMITY"))
    {
        return;
    }

    SetTrustRoleEnmityVars(PTrust, TrustRoleEnmityAction::None, nullptr);

    auto* PHighest = PMob->PEnmityContainer->GetHighestEnmity();
    if (!PHighest || !IsDefendedGroupMember(PMaster, PHighest))
    {
        return;
    }

    if (IsTankTrust(PTrust))
    {
        if (PHighest != PTrust)
        {
            PMob->PEnmityContainer->UpdateEnmity(
                PTrust,
                settings::get<int32>("main.TRUST_TANK_ENMITY_ASSIST_CE"),
                settings::get<int32>("main.TRUST_TANK_ENMITY_ASSIST_VE"),
                false,
                false,
                false);
            SetTrustRoleEnmityVars(PTrust, TrustRoleEnmityAction::TankAssist, PHighest);
        }

        return;
    }

    if (PHighest == PTrust)
    {
        auto* PTank = FindTankTrust(PMaster, PMob);
        PMob->PEnmityContainer->LowerEnmityByPercent(
            PTrust,
            settings::get<uint8>("main.TRUST_NON_TANK_ENMITY_SHED_PERCENT"),
            PTank != PTrust ? PTank : nullptr);
        SetTrustRoleEnmityVars(PTrust, TrustRoleEnmityAction::Shed, PTank);
    }
}

auto GetCasterCombatRestStopMpp(CTrustEntity* PTrust) -> uint8
{
    if (IsHealerCasterTrust(PTrust))
    {
        return settings::get<uint8>("main.TRUST_CASTER_COMBAT_REST_HEALER_STOP_MPP");
    }

    if (IsSupportCasterTrust(PTrust))
    {
        return settings::get<uint8>("main.TRUST_CASTER_COMBAT_REST_SUPPORT_STOP_MPP");
    }

    return settings::get<uint8>("main.TRUST_CASTER_COMBAT_REST_NUKER_STOP_MPP");
}

auto TrustHasImmediateMpRecovery(CTrustEntity* PTrust) -> bool
{
    if (!PTrust)
    {
        return false;
    }

    if (PTrust->StatusEffectContainer->HasStatusEffect({
            xi::StatusEffect::Refresh,
            xi::StatusEffect::Ballad,
            xi::StatusEffect::GeoRefresh,
            xi::StatusEffect::EvokersRoll,
            xi::StatusEffect::SublimationComplete,
            xi::StatusEffect::AutoRefresh,
        }))
    {
        return true;
    }

    return PTrust->getMod(xi::Mod::REFRESH) > PTrust->getMod(xi::Mod::REFRESH_DOWN);
}

auto TrustPartyNeedsCasterNow(CTrustEntity* PTrust, CCharEntity* PMaster, uint8 hppFloor) -> bool
{
    if (!PTrust || !PMaster)
    {
        return true;
    }

    auto needsCaster = [hppFloor](CBattleEntity* PEntity) -> bool
    {
        return !PEntity || PEntity->isDead() || PEntity->GetHPP() <= hppFloor;
    };

    bool needs = false;
    ForTrustDefendedGroup(PMaster, [&](CBattleEntity* PEntity)
                          {
                              if (!needs && needsCaster(PEntity))
                              {
                                  needs = true;
                              }
                          });

    return needs;
}

auto TrustHasPersonalThreat(CTrustEntity* PTrust) -> bool
{
    if (!PTrust)
    {
        return true;
    }

    if (auto* PMob = dynamic_cast<CMobEntity*>(PTrust->GetBattleTarget()); MobThreatensEntity(PMob, PTrust))
    {
        return true;
    }

    if (!PTrust->PNotorietyContainer || !PTrust->PNotorietyContainer->hasEnmity())
    {
        return false;
    }

    for (auto* PEntity : *PTrust->PNotorietyContainer)
    {
        auto* PMob = dynamic_cast<CMobEntity*>(PEntity);
        if (!PMob || !MobThreatensEntity(PMob, PTrust) || PMob->PAI->IsUntargetable())
        {
            continue;
        }

        if (distance(PTrust->loc.p, PMob->loc.p) <= DefensiveEngageDistance)
        {
            return true;
        }
    }

    return false;
}

void ApplyTrustLogicalRestTick(CTrustEntity* PTrust, timer::time_point tick, timer::time_point& lastHealTickTime, std::size_t& numHealingTicks, const std::vector<std::chrono::seconds>& tickDelays)
{
    if (!PTrust || tickDelays.empty())
    {
        return;
    }

    const auto tickDelay = tickDelays.at(std::min(numHealingTicks, tickDelays.size() - 1U));
    if (tick - lastHealTickTime <= tickDelay)
    {
        return;
    }

    if (PTrust->health.hp == PTrust->health.maxhp && PTrust->health.mp == PTrust->health.maxmp)
    {
        return;
    }

    const auto recoverHP = std::max<uint32>(1U, static_cast<uint32>(PTrust->health.maxhp * 0.05));
    const auto recoverMP = std::max<uint32>(1U, static_cast<uint32>(PTrust->health.maxmp * 0.05));
    PTrust->addHP(recoverHP);
    PTrust->addMP(recoverMP);
    PTrust->updatemask |= UPDATE_HP;
    lastHealTickTime = tick;
    numHealingTicks  = std::clamp(numHealingTicks + 1, static_cast<std::size_t>(0U), tickDelays.size() - 1U);
}

void SetTrustRestBlockReason(CTrustEntity* PTrust, TrustRestBlockReason blockReason)
{
    if (!PTrust)
    {
        return;
    }

    PTrust->SetLocalVar(TrustRestBlockReasonVar, static_cast<uint16>(blockReason));
}

void SetTrustResting(CTrustEntity* PTrust, bool enabled, TrustRestStartReason startReason = TrustRestStartReason::None, TrustRestStopReason stopReason = TrustRestStopReason::None, TrustRestMode mode = TrustRestMode::None)
{
    if (!PTrust)
    {
        return;
    }

    if (enabled)
    {
        if (IsTrustResting(PTrust) || PTrust->StatusEffectContainer->HasPreventActionEffect())
        {
            return;
        }

        PTrust->SetLocalVar(TrustRestModeVar, static_cast<uint16>(mode));
        PTrust->SetLocalVar(TrustRestStartReasonVar, static_cast<uint16>(startReason));
        PTrust->SetLocalVar(TrustRestStopReasonVar, static_cast<uint16>(TrustRestStopReason::None));
        SetTrustRestBlockReason(PTrust, TrustRestBlockReason::None);

        if (PTrust->PAI->IsEngaged())
        {
            PTrust->PAI->Internal_Disengage();
        }

        PTrust->PAI->PathFind->Clear();
    }
    else
    {
        if (!IsTrustResting(PTrust))
        {
            return;
        }

        PTrust->SetLocalVar(TrustRestStopReasonVar, static_cast<uint16>(stopReason));
        PTrust->SetLocalVar(TrustRestModeVar, static_cast<uint16>(TrustRestMode::None));
    }
}

} // namespace

bool trustcombat::IsSleepProtected(CBattleEntity* actor, CBattleEntity* target)
{
    if (!actor || actor->objtype != TYPE_TRUST || !target || target->objtype != TYPE_MOB ||
        actor->allegiance == target->allegiance || !target->StatusEffectContainer->IsAsleep())
    {
        return false;
    }

    auto* owner = dynamic_cast<CCharEntity*>(actor->PMaster);
    return owner && trustutils::CanUseTwillsTrustGameplay(owner) &&
           target->StatusEffectContainer->IsOrdinaryTrustSleepProtected(owner->serial());
}

bool trustcombat::IsValaineralBanishgaTarget(CBattleEntity* actor, CBattleEntity* target)
{
    auto* owner = actor ? dynamic_cast<CCharEntity*>(actor->PMaster) : nullptr;
    auto* mob   = dynamic_cast<CMobEntity*>(target);
    return IsOrdinaryTrustEnemy(mob, owner) && !mob->IsNameHidden() && !mob->StatusEffectContainer->IsAsleep() &&
           ThreatensOrdinaryTrustParty(mob, owner);
}

bool trustcombat::CanUseValaineralBanishga(CBattleEntity* actor, CBattleEntity* primary)
{
    auto* spell = spell::GetSpell(SpellID::Banishga);
    if (!spell)
    {
        return false;
    }

    auto* trust = dynamic_cast<CTrustEntity*>(actor);
    auto* owner = trust ? dynamic_cast<CCharEntity*>(trust->PMaster) : nullptr;
    if (!trust || trust->trustID() != static_cast<uint16>(SpellID::Valaineral) || !trustdevelopment::IsEnabled(trust) ||
        !CanUseOrdinaryTrustCombat(owner, trust) || trust->GetBattleTarget() != primary ||
        spell->getAOE() != SPELLAOE_RADIAL || !IsValaineralBanishgaTarget(trust, primary) ||
        primary->m_EcoSystem != xi::Ecosystem::Undead || !trust->CanSeeTarget(primary) ||
        !trust->CanUseSpell(spell) || !battleutils::CanAffordSpell(trust, spell, 0, battleutils::SpellCostCheck::Guaranteed))
    {
        return false;
    }

    // Native splash includes nearby unclaimed mobs. Reject the entire cast
    // if its current recipients include an unsafe bystander.
    CTargetFind finder(trust);
    const auto  flags = spell->getValidTarget();
    if (!finder.getValidTarget(primary, flags))
    {
        return false;
    }
    finder.findWithinArea(primary, AOE_RADIUS::TARGET, spell->getRadius(), FINDFLAGS_NONE, flags);
    if (finder.m_targets.empty() || finder.m_targets.front() != primary)
    {
        return false;
    }

    bool hasAdditionalUndead = false;
    for (auto* recipient : finder.m_targets)
    {
        if (!IsValaineralBanishgaTarget(trust, recipient))
        {
            return false;
        }
        hasAdditionalUndead |= recipient != primary && recipient->m_EcoSystem == xi::Ecosystem::Undead;
    }
    return hasAdditionalUndead;
}

auto trustcombat::SleepApplication(CBattleEntity* actor, CBattleEntity* target) -> uint64
{
    if (!actor || actor->objtype != TYPE_PC || !target || target->objtype != TYPE_MOB || actor->allegiance == target->allegiance)
    {
        return 0;
    }
    return target->StatusEffectContainer->OrdinaryTrustSleepApplication();
}

void trustcombat::RecordResolvedAction(CBattleEntity* actor, CBattleEntity* primaryTarget, const action_t& action, uint64 sleepApplication)
{
    if (!actor || (actor->objtype != TYPE_PC && actor->objtype != TYPE_TRUST && actor->objtype != TYPE_MOB) ||
        action.actorId != actor->id || action.targets.empty())
    {
        return;
    }

    if (actor->objtype == TYPE_PC || actor->objtype == TYPE_TRUST)
    {
        auto* trust = actor->objtype == TYPE_TRUST ? static_cast<CTrustEntity*>(actor) : nullptr;
        auto* owner = trust ? dynamic_cast<CCharEntity*>(trust->PMaster) : static_cast<CCharEntity*>(actor);
        auto* enemy = primaryTarget && primaryTarget->objtype == TYPE_MOB ? static_cast<CMobEntity*>(primaryTarget) : nullptr;
        if (!HasOrdinaryTrustCombatAccess(owner) || owner->isDead() || !IsOrdinaryTrustEnemy(enemy, owner) ||
            actor->allegiance == enemy->allegiance ||
            !std::ranges::any_of(action.targets, [&](const auto& target)
                                 {
                                     return target.actorId == enemy->id && !target.results.empty();
                                 }))
        {
            return;
        }

        auto* controller = static_cast<CPlayerController*>(owner->PAI->GetController());
        if (trust)
        {
            // A delayed or routine Trust action must not take focus from the owner's last action.
            if (settings::get<bool>("main.ENABLE_TRUST_SHARED_TARGETING") &&
                std::ranges::contains(owner->PTrusts, trust) && trust->isAlive() && !trust->isCharmed &&
                trust->loc.zone == owner->loc.zone && trust->PInstance == owner->PInstance &&
                trust->PBattlefield == owner->PBattlefield && trust->getBattleID() == owner->getBattleID() &&
                !IsOrdinaryTrustEnemy(controller->ordinaryTrustActionTarget.resolve<CMobEntity>(), owner) &&
                !IsSleepProtected(trust, enemy))
            {
                controller->ordinaryTrustPartyActionTarget = enemy->entityId();
            }
            return;
        }

        controller->ordinaryTrustActionTarget = enemy->entityId();
        controller->ordinaryTrustPartyActionTarget.clean();
        if (sleepApplication != 0)
        {
            enemy->StatusEffectContainer->ReleaseOrdinaryTrustSleepProtection(owner->serial(), sleepApplication);
        }
        return;
    }

    if (!settings::get<bool>("main.ENABLE_TRUST_DEFENSIVE_MODE"))
    {
        return;
    }

    auto* attacker = static_cast<CMobEntity*>(actor);
    for (const auto& target : action.targets)
    {
        if (target.results.empty())
        {
            continue;
        }
        auto* victim = primaryTarget && primaryTarget->id == target.actorId
                           ? primaryTarget
                           : dynamic_cast<CBattleEntity*>(zoneutils::GetEntity(target.actorId));
        if (!victim || victim->allegiance == attacker->allegiance)
        {
            continue;
        }

        auto* owner = dynamic_cast<CCharEntity*>(victim);
        if (auto* trust = dynamic_cast<CTrustEntity*>(victim))
        {
            owner = dynamic_cast<CCharEntity*>(trust->PMaster);
        }
        if (!HasOrdinaryTrustCombatAccess(owner) || !IsOrdinaryTrustPartyMember(victim, owner) ||
            (owner->isDead() && !trustdevelopment::IsEnabled(dynamic_cast<CTrustEntity*>(victim))) ||
            !IsOrdinaryTrustEnemy(attacker, owner))
        {
            continue;
        }

        auto*      controller = static_cast<CPlayerController*>(owner->PAI->GetController());
        auto&      attackers  = controller->ordinaryTrustAttackers;
        const auto id         = attacker->entityId();
        const auto victimId   = victim->entityId();
        std::erase_if(attackers, [&](const CPlayerController::OrdinaryTrustAttack& previous)
                      {
                          return previous.attacker == id && previous.victim == victimId;
                      });
        attackers.push_back({ id, victimId, timer::now() });
    }
}

CTrustController::CTrustController(CCharEntity* PChar, CTrustEntity* PTrust)
: CMobController(PTrust)
, m_GambitsContainer(std::make_unique<gambits::CGambitsContainer>(PTrust))
, m_failedRepositionAttempts(0)
, m_InTransit(false)
{
}

CTrustController::~CTrustController()
{
    if (POwner->PAI)
    {
        if (POwner->PAI->IsEngaged())
        {
            POwner->PAI->Internal_Disengage();
        }
        POwner->PAI->PathFind.reset();
    }

    POwner->allegiance = xi::Allegiance::Player;
    POwner->status     = xi::Status::Disappear;
}

void CTrustController::Despawn()
{
    POwner->PMaster   = nullptr;
    POwner->animation = xi::Animation::Despawn;
    CMobController::Despawn();
}

auto CTrustController::Tick(timer::time_point tick) -> Task<void>
{
    TracyZoneScoped;
    TracyZoneString(POwner->getName());

    m_Tick = tick;

    auto* PTrust = static_cast<CTrustEntity*>(POwner);

    if (!PTrust->PMaster || PTrust->isDead())
    {
        co_return;
    }

    if (PTrust->PMaster->isCharmed)
    {
        this->Despawn();
        co_return;
    }

    if (PTrust->PMaster->isDead())
    {
        if (TryRecoveryTick(tick))
        {
            co_return;
        }

        auto* PMaster = static_cast<CCharEntity*>(PTrust->PMaster);
        if (CanUseOrdinaryTrustCombat(PMaster, PTrust))
        {
            if (POwner->PAI->IsEngaged())
            {
                co_await DoCombatTick(tick);
            }
            else
            {
                const auto focus = ResolveOrdinaryTrustFocus(PMaster, PTrust);
                SetTrustFocusVars(PTrust, focus);
                if (focus.PMob && !focus.sleepProtected && POwner->PAI->CanChangeState())
                {
                    POwner->PAI->Internal_Engage(focus.PMob->entityId());
                }
            }
        }
        else if (POwner->PAI->IsEngaged())
        {
            POwner->PAI->Internal_Disengage();
            POwner->PAI->PathFind->Clear();
            SetTrustFocusVars(PTrust, {});
        }
        co_return;
    }
    // A developed Iroha can revive Valaineral without abandoning a live fight.
    if ((!POwner->PAI->IsEngaged() || PTrust->trustID() == 1018) && TryRecoveryTick(tick))
    {
        co_return;
    }

    // Baseline healers use only an installed Raise gambit for an authorized
    // retained corpse. Never run hostile/TP gambits while idle.
    if (!trustdevelopment::IsEnabled(PTrust) && !POwner->PAI->IsEngaged() && m_GambitsContainer->HasRaiseRecoveryTarget())
    {
        co_await m_GambitsContainer->Tick(tick, true);
        if (POwner->PAI->IsCurrentState<CMagicState>())
        {
            co_return;
        }
    }

    const bool nonCombatFollowTrust = PTrust->getMobMod(xi::MobMod::TrustDistance) == TRUST_MOVEMENT_TYPE::NON_COMBAT;

    const bool ordinaryFocus = nonCombatFollowTrust && CanUseOrdinaryTrustCombat(static_cast<CCharEntity*>(PTrust->PMaster), PTrust) &&
                               ResolveOrdinaryTrustFocus(static_cast<CCharEntity*>(PTrust->PMaster), PTrust).PMob;
    if (nonCombatFollowTrust && (PTrust->PMaster->PAI->IsEngaged() || ordinaryFocus))
    {
        co_await DoNonCombatTick(tick);
    }
    else if (POwner->PAI->IsEngaged())
    {
        co_await DoCombatTick(tick);
    }
    else if (!POwner->isDead())
    {
        co_await DoRoamTick(tick);
    }

    co_return;
}

auto CTrustController::TryRecoveryTick(timer::time_point tick) -> bool
{
    auto* trust  = static_cast<CTrustEntity*>(POwner);
    auto* master = dynamic_cast<CCharEntity*>(trust->PMaster);
    if (!trustdevelopment::IsEnabled(trust) || !master || trust->isDead() ||
        !POwner->PAI->CanChangeState() || tick < m_LastRecoveryTime + 3s ||
        !CanCastSpells(IgnoreRecastsAndCosts::No))
    {
        return false;
    }
    m_LastRecoveryTime = tick;

    // Bounded to this master's PC and attached Trusts, never a zone scan or an
    // unrestricted gambit tick (which could select a hostile TP action first).
    const auto tryTarget = [&](CBattleEntity* recipient) -> bool
    {
        if (!recipient || !recipient->isDead() || recipient->loc.zone != trust->loc.zone ||
            recipient->PInstance != trust->PInstance || recipient->getBattleID() != trust->getBattleID())
        {
            return false;
        }
        if (auto* corpse = dynamic_cast<CTrustEntity*>(recipient))
        {
            if (!corpse->CanReceiveRaise() || corpse->HasPendingRaise())
            {
                return false;
            }
        }
        else if (recipient != master || master->m_hasRaise != 0)
        {
            return false;
        }

        static constexpr std::array raiseSpells{ SpellID::Arise, SpellID::Raise_III, SpellID::Raise_II, SpellID::Raise };
        for (const auto spellId : raiseSpells)
        {
            auto* PSpell = spell::GetSpell(spellId);
            if (PSpell && trust->CanUseSpell(PSpell) && battleutils::CanAffordSpell(trust, PSpell, PSpell->getFlag()) &&
                distance(trust->loc.p, recipient->loc.p) <= PSpell->getRange() + trust->modelHitboxSize + recipient->modelHitboxSize &&
                Cast(recipient->entityId(), spellId))
            {
                return true;
            }
        }
        return false;
    };
    if (tryTarget(master))
    {
        return true;
    }
    for (auto* recipient : master->PTrusts)
    {
        if (tryTarget(recipient))
        {
            return true;
        }
    }
    return false;
}

auto CTrustController::DoCombatTick(timer::time_point tick) -> Task<void>
{
    TracyZoneScoped;

    CTrustEntity* PTrust             = static_cast<CTrustEntity*>(POwner);
    CCharEntity*  PMaster            = static_cast<CCharEntity*>(POwner->PMaster);
    const bool    fullAllianceActive = trustutils::IsTwillsFullAllianceActive(PMaster);
    const bool    ordinaryCombat     = CanUseOrdinaryTrustCombat(PMaster, PTrust);
    setTarget(POwner->GetBattleTarget());
    auto* PTarget = target().resolve<CBattleEntity>();

    if (fullAllianceActive || ordinaryCombat)
    {
        const auto focus = fullAllianceActive ? ResolveTrustFocusTarget(PMaster, PTrust) : ResolveOrdinaryTrustFocus(PMaster, PTrust);
        SetTrustFocusVars(PTrust, focus);
        auto* PFocusMob = focus.PMob;

        if (focus.sleepProtected)
        {
            PTrust->PAI->Internal_Disengage();
            PTrust->PAI->PathFind->Clear();
            co_await m_GambitsContainer->Tick(tick, false, true);
            co_return;
        }

        if (PFocusMob)
        {
            if (PTrust->battleTarget() != PFocusMob->entityId())
            {
                PTrust->PAI->Internal_ChangeTarget(PFocusMob->entityId());
            }

            setTarget(PFocusMob);
            PTarget = target().resolve<CBattleEntity>();
        }
        else
        {
            PTrust->PAI->Internal_Disengage();
            m_CombatEndTime = m_Tick;
            co_return;
        }

        const auto roleEnmityDelay = std::chrono::seconds(settings::get<uint8>("main.TRUST_ROLE_ENMITY_TICK_SECONDS"));
        if (fullAllianceActive && m_Tick - m_LastRoleEnmityTime > roleEnmityDelay)
        {
            ApplyTrustRoleEnmity(PTrust, PMaster, PFocusMob);
            m_LastRoleEnmityTime = m_Tick;
        }
    }
    else
    {
        SetTrustFocusVars(PTrust, {});
        CMobEntity* PMob = dynamic_cast<CMobEntity*>(PMaster->GetBattleTarget());

        if (!PMaster->PAI->IsEngaged())
        {
            PTrust->PAI->Internal_Disengage();
            m_CombatEndTime = m_Tick;
        }

        if (PMaster && PMob && PTrust->battleTarget() != PMaster->battleTarget())
        {
            auto  masterID   = PMaster->id;
            auto* enmityList = PMob->PEnmityContainer->GetEnmityList();
            bool  hasEnmity  = false;

            if (auto it = enmityList->find(masterID); it != enmityList->end())
            {
                const EnmityObject_t& entry = it->second;
                // Keep the upstream active, positive-enmity gate for retail parties.
                if (entry.active && (entry.CE + entry.VE) > 0)
                {
                    hasEnmity = true;
                }
            }

            if (hasEnmity)
            {
                PTrust->PAI->Internal_ChangeTarget(PMaster->battleTarget());
            }
        }
    }

    // If busy, don't run around!
    if (PTrust->PAI->IsCurrentState<CMagicState>() || PTrust->PAI->IsCurrentState<CRangeState>())
    {
        co_return;
    }

    if (PTarget)
    {
        if (PTrust->PAI->CanFollowPath() && PTrust->GetSpeed() > 0)
        {
            float currentDistanceToTarget = distance(PTrust->loc.p, PTarget->loc.p);
            float currentDistanceToMaster = distance(PTrust->loc.p, PMaster->loc.p);

            if (!ordinaryCombat && !PMaster->PAI->IsEngaged() && currentDistanceToTarget > WarpDistance)
            {
                PTrust->PAI->PathFind->WarpTo(PTarget->loc.p);
            }

            PTrust->PAI->PathFind->LookAt(PTarget->loc.p);

            const int16 movementDistance = ResolveTrustCombatDistance(PTrust, PTrust->getMobMod(xi::MobMod::TrustDistance));

            switch (movementDistance)
            {
                case TRUST_MOVEMENT_TYPE::NO_MOVE:
                {
                    if (currentDistanceToMaster > CastingDistance)
                    {
                        PathOutToDistance(PTarget, 9.0f);
                    }
                    else if (currentDistanceToTarget > CastingDistance)
                    {
                        PathOutToDistance(PTarget, 9.0f);
                    }
                    break;
                }
                case TRUST_MOVEMENT_TYPE::NON_COMBAT:
                {
                    // Non-combat followers should not use target-distance positioning.
                    break;
                }
                case TRUST_MOVEMENT_TYPE::MELEE:
                {
                    std::unique_ptr<CBasicPacket> err;
                    if (!PTrust->CanAttack(PTarget, err) && PTrust->GetSpeed() > 0)
                    {
                        if (currentDistanceToTarget > RoamDistance)
                        {
                            if (currentDistanceToTarget < RoamDistance * 3.0f &&
                                PTrust->PAI->PathFind->PathAround(PTarget->loc.p, RoamDistance, PATHFLAG_RUN))
                            {
                                PTrust->PAI->PathFind->FollowPath(m_Tick);
                            }
                            else if (PTrust->GetSpeed() > 0)
                            {
                                PTrust->PAI->PathFind->StepTo(PTarget->loc.p, true);
                            }
                        }
                    }
                    break;
                }
                case TRUST_MOVEMENT_TYPE::MID_RANGE:
                    [[fallthrough]];
                case TRUST_MOVEMENT_TYPE::LONG_RANGE:
                    [[fallthrough]];
                default: // Using the positive-non-zero movementDistance mobMod value
                {
                    PathOutToDistance(PTarget, static_cast<float>(movementDistance));
                    break;
                }
            }

            if (!PTrust->PAI->PathFind->IsFollowingPath())
            {
                Declump(PMaster, PTarget);
            }
        }

        if (!m_InTransit)
        {
            PTrust->PAI->PathFind->FollowPath(m_Tick);
        }

        co_await m_GambitsContainer->Tick(tick);

        PTrust->PAI->EventHandler.triggerListener("COMBAT_TICK", PTrust, PMaster, PTarget);
    }

    co_return;
}

auto CTrustController::DoNonCombatTick(const timer::time_point tick) -> Task<void>
{
    TracyZoneScoped;

    auto* PTrust  = static_cast<CTrustEntity*>(POwner);
    auto* PMaster = static_cast<CCharEntity*>(POwner->PMaster);

    if (!PMaster)
    {
        co_return;
    }

    // Keep COMBAT_TICK target valid for listeners/gambits.
    const bool fullAllianceActive = trustutils::IsTwillsFullAllianceActive(PMaster);
    const bool ordinaryCombat     = CanUseOrdinaryTrustCombat(PMaster, PTrust);
    bool       sleepProtected     = false;
    if (fullAllianceActive || ordinaryCombat)
    {
        const auto focus = fullAllianceActive ? ResolveTrustFocusTarget(PMaster, PTrust) : ResolveOrdinaryTrustFocus(PMaster, PTrust);
        SetTrustFocusVars(PTrust, focus);
        sleepProtected = focus.sleepProtected;
        setTarget(focus.PMob ? static_cast<CBattleEntity*>(focus.PMob) : (ordinaryCombat ? nullptr : PMaster->GetBattleTarget()));
    }
    else
    {
        SetTrustFocusVars(PTrust, {});
        setTarget(PMaster->GetBattleTarget());
    }
    auto* PTarget = target().resolve<CBattleEntity>();

    // Non-combat trust follow order:
    // - first trust follows master
    // - others follow the trust directly in front of them
    uint8 currentPartyPos = GetPartyPosition();

    CBattleEntity* PFollowTarget = PMaster;
    if (currentPartyPos > 0 && static_cast<size_t>(currentPartyPos - 1) < PMaster->PTrusts.size())
    {
        if (auto* PLeadTrust = PMaster->PTrusts.at(currentPartyPos - 1); PLeadTrust && PLeadTrust != PTrust)
        {
            PFollowTarget = PLeadTrust;
        }
    }

    // First trust keeps a bit more space from master.
    constexpr float FirstTrustFollowDistance = 3.0f; // tune as needed
    const float     desiredFollowDistance    = (currentPartyPos == 0) ? FirstTrustFollowDistance : trustutils::GetTrustFollowDistance(currentPartyPos);

    float currentDistance = distance(PTrust->loc.p, PFollowTarget->loc.p);

    // Simple declump so non-combat trusts don't stack on each other.
    for (auto* POtherTrust : PMaster->PTrusts)
    {
        if (POtherTrust != PTrust &&
            distance(POtherTrust->loc.p, PTrust->loc.p) < 1.0f &&
            !PTrust->PAI->PathFind->IsFollowingPath())
        {
            // Sidestep the trust we are stacked on, with odd/even party slots taking opposite sides.
            const float amount  = (currentPartyPos % 2) ? 1.0f : -1.0f;
            const auto  new_pos = sidestepPosition(PTrust->loc.p, POtherTrust->loc.p, amount);

            if (PTrust->PAI->PathFind->ValidPosition(new_pos) &&
                PTrust->PAI->PathFind->PathTo(new_pos, PATHFLAG_RUN))
            {
                PTrust->PAI->PathFind->FollowPath(m_Tick);
            }
            break;
        }
    }

    if (currentDistance > WarpDistance)
    {
        PTrust->PAI->PathFind->WarpTo(PFollowTarget->loc.p);
    }
    else if (currentDistance > desiredFollowDistance)
    {
        if (currentDistance < desiredFollowDistance * 3.0f &&
            PTrust->PAI->PathFind->PathAround(PFollowTarget->loc.p, desiredFollowDistance, PATHFLAG_RUN))
        {
            PTrust->PAI->PathFind->FollowPath(m_Tick);
        }
        else if (PTrust->GetSpeed() > 0)
        {
            PTrust->PAI->PathFind->StepTo(PFollowTarget->loc.p, true);
        }
    }

    if (PTrust->PAI->PathFind->IsFollowingPath())
    {
        PTrust->PAI->PathFind->FollowPath(m_Tick);
    }

    // Keep gambits active in combat, but only while stationary.
    if ((PMaster->PAI->IsEngaged() || (ordinaryCombat && PTarget)) && !PTrust->PAI->PathFind->IsFollowingPath())
    {
        co_await m_GambitsContainer->Tick(tick, false, sleepProtected);
        if (!sleepProtected)
        {
            PTrust->PAI->EventHandler.triggerListener("COMBAT_TICK", PTrust, PMaster, PTarget);
        }
    }

    co_return;
}

auto CTrustController::DoRoamTick(timer::time_point tick) -> Task<void>
{
    TracyZoneScoped;

    auto*      PTrust               = static_cast<CTrustEntity*>(POwner);
    auto*      PMaster              = static_cast<CCharEntity*>(POwner->PMaster);
    const auto masterLastAttackTime = static_cast<CPlayerController*>(PMaster->PAI->GetController())->getLastAttackTime();
    const bool masterMeleeSwing     = masterLastAttackTime > timer::now() - 1s;

    const bool fullAllianceActive    = trustutils::IsTwillsFullAllianceActive(PMaster);
    const bool ordinaryCombat        = CanUseOrdinaryTrustCombat(PMaster, PTrust);
    auto       focus                 = fullAllianceActive ? ResolveTrustFocusTarget(PMaster, PTrust)
                                       : ordinaryCombat   ? ResolveOrdinaryTrustFocus(PMaster, PTrust)
                                                          : TrustFocusResult{};
    bool       trustEngageCondition  = ordinaryCombat && focus.PMob;
    auto*      PDefensiveTarget      = focus.reason == TrustFocusReason::Defensive ? focus.PMob : nullptr;
    auto       trustEngageTarget     = focus.PMob ? focus.PMob->entityId() : PMaster->battleTarget();
    bool       casterResting         = settings::get<bool>("main.ENABLE_TRUST_CASTER_RESTING") && IsBacklineMagicTrust(PTrust);
    bool       trustCurrentlyResting = casterResting && IsTrustResting(PTrust);

    SetTrustFocusVars(PTrust, focus);
    setTarget(focus.PMob ? static_cast<CBattleEntity*>(focus.PMob) : (ordinaryCombat ? nullptr : PMaster->GetBattleTarget()));
    auto* PTarget = target().resolve<CBattleEntity>();

    if (PDefensiveTarget)
    {
        trustEngageCondition = true;
    }

    // NOTE: charvars are now cached, this is essentially a localvar read now.
    switch (fullAllianceActive ? charutils::GetCharVar(PMaster, "TrustEngageType") : 0)
    {
        case 1: // Master engages a monster, no melee swing required
        {
            trustEngageCondition = trustEngageCondition || PMaster->GetBattleTarget();
            break;
        }
        case 0: // Nothing set
            [[fallthrough]];
        default: // Something invalid set
        {
            // Default retail behavior: Master engages a monster and executes a melee swing
            trustEngageCondition = trustEngageCondition || (PMaster->GetBattleTarget() && masterMeleeSwing);
            break;
        }
    }

    const bool partyInCombat = PMaster->PAI->IsEngaged() || PDefensiveTarget != nullptr;
    const auto restCooldown  = std::chrono::seconds(settings::get<uint8>("main.TRUST_CASTER_REST_COOLDOWN"));
    const bool wantsCombatRest =
        fullAllianceActive &&
        casterResting &&
        settings::get<bool>("main.ENABLE_TRUST_CASTER_COMBAT_RESTING") &&
        partyInCombat &&
        POwner->GetMPP() <= settings::get<uint8>("main.TRUST_CASTER_COMBAT_REST_MPP_START") &&
        distance(POwner->loc.p, PMaster->loc.p) <= CasterRestFollowBreakDistance &&
        m_Tick - POwner->LastAttacked > restCooldown &&
        !TrustHasPersonalThreat(PTrust) &&
        !TrustHasImmediateMpRecovery(PTrust) &&
        !TrustPartyNeedsCasterNow(PTrust, PMaster, settings::get<uint8>("main.TRUST_CASTER_COMBAT_REST_PARTY_HPP_MIN"));

    constexpr uint16 modelID_Cornelia = 3119; // Cornielia does not have an Attack Schedule so do not engage.

    if (focus.sleepProtected)
    {
        co_await m_GambitsContainer->Tick(tick, false, true);
        if (!POwner->PAI->CanChangeState())
        {
            co_return;
        }
    }

    if (!focus.sleepProtected && !trustCurrentlyResting && !wantsCombatRest &&
        (PMaster->PAI->IsEngaged() || PDefensiveTarget || (ordinaryCombat && focus.PMob)) &&
        (!(fullAllianceActive || ordinaryCombat) || focus.PMob) &&
        trustEngageCondition && trustEngageTarget.isSet() && POwner->GetModelId() != modelID_Cornelia)
    {
        POwner->PAI->Internal_Engage(trustEngageTarget);
    }

    const uint8          currentPartyPos = GetPartyPosition();
    const CBattleEntity* PFollowTarget   = (GetPartyPosition() > 0) ? static_cast<CBattleEntity*>(PMaster->PTrusts.at(currentPartyPos - 1)) : POwner->PMaster;
    const float          currentDistance = distance(POwner->loc.p, PFollowTarget->loc.p);

    // Formation following thresholds (in yalms)
    // First trust follows master more closely than other trusts follow each other
    const bool isFirstTrust = (currentPartyPos == 0);

    const float declumpDistance = isFirstTrust ? 1.0f : 1.5f; // Too close, need to move away
    const float followTarget    = isFirstTrust ? 1.5f : trustutils::GetTrustFollowDistance(currentPartyPos);
    const float followMax       = followTarget + 0.5f; // Maximum follow distance before moving closer

    if (casterResting && IsTrustResting(PTrust))
    {
        SetTrustRestBlockReason(PTrust, TrustRestBlockReason::None);

        const auto restStopMpp       = settings::get<uint8>("main.TRUST_CASTER_REST_MPP_STOP");
        const auto restStopHpp       = settings::get<uint8>("main.TRUST_CASTER_REST_HPP_STOP");
        const auto combatRestStopMpp = GetCasterCombatRestStopMpp(PTrust);
        const auto masterDistance    = distance(POwner->loc.p, PMaster->loc.p);
        const auto followGrace       = std::chrono::seconds(settings::get<uint8>("main.TRUST_CASTER_REST_FOLLOW_GRACE_SECONDS"));
        const bool followGraceActive = m_Tick - m_CasterRestStartTime < followGrace;
        const bool currentlyInCombat = PMaster->PAI->IsEngaged() || PDefensiveTarget != nullptr;
        const auto currentRestMode   = static_cast<TrustRestMode>(PTrust->GetLocalVar(TrustRestModeVar));
        const bool combatRestUnsafe =
            currentRestMode == TrustRestMode::Combat &&
            (!fullAllianceActive ||
             !settings::get<bool>("main.ENABLE_TRUST_CASTER_COMBAT_RESTING") ||
             TrustHasPersonalThreat(PTrust) ||
             TrustHasImmediateMpRecovery(PTrust) ||
             TrustPartyNeedsCasterNow(PTrust, PMaster, settings::get<uint8>("main.TRUST_CASTER_COMBAT_REST_PARTY_HPP_MIN")));
        const bool reachedRestFloor = currentlyInCombat ? POwner->GetMPP() >= combatRestStopMpp : (POwner->GetMPP() >= restStopMpp && POwner->GetHPP() >= restStopHpp);

        TrustRestStopReason stopReason = TrustRestStopReason::None;
        if (combatRestUnsafe)
        {
            stopReason = TrustRestStopReason::CombatUnsafe;
        }
        else if (POwner->PAI->IsEngaged())
        {
            stopReason = TrustRestStopReason::Engaged;
        }
        else if (masterDistance > CasterRestFollowBreakDistance && !followGraceActive)
        {
            stopReason = TrustRestStopReason::FollowBreak;
        }
        else if (reachedRestFloor)
        {
            stopReason = TrustRestStopReason::RecoveryFloor;
        }

        if (stopReason != TrustRestStopReason::None)
        {
            SetTrustResting(PTrust, false, TrustRestStartReason::None, stopReason);
            m_NumHealingTicks = 0;
        }
        else
        {
            ApplyTrustLogicalRestTick(PTrust, m_Tick, m_LastHealTickTime, m_NumHealingTicks, m_tickDelays);
            PTrust->PAI->EventHandler.triggerListener("COMBAT_TICK", PTrust, PMaster, PTarget);
            co_return;
        }
    }

    // Handle formation movement based on distance thresholds
    if (currentDistance < declumpDistance)
    {
        // Too close to follow target - push away to maintain formation spacing
        position_t awayFromTarget = PFollowTarget->loc.p;
        awayFromTarget.rotation   = worldAngle(PFollowTarget->loc.p, POwner->loc.p);
        const auto spacedPos      = nearPosition(awayFromTarget, followTarget + 0.5f, 0.0f);

        if (POwner->PAI->PathFind->ValidPosition(spacedPos) &&
            POwner->PAI->PathFind->PathTo(spacedPos, PATHFLAG_RUN))
        {
            POwner->PAI->PathFind->FollowPath(m_Tick);
        }
    }
    else if (currentDistance > followMax)
    {
        // Too far from follow target - move closer to maintain formation
        if (currentDistance > WarpDistance)
        {
            // Warp if extremely too far
            POwner->PAI->PathFind->WarpTo(PFollowTarget->loc.p);
        }
        else
        {
            // Path or step closer to follow target
            if (currentDistance < RoamDistance * 3.0f && POwner->PAI->PathFind->PathAround(PFollowTarget->loc.p, followTarget, PATHFLAG_RUN))
            {
                POwner->PAI->PathFind->FollowPath(m_Tick);
            }
            else if (POwner->GetSpeed() > 0)
            {
                POwner->PAI->PathFind->StepTo(PFollowTarget->loc.p, true);
            }
        }
    }
    else
    {
        // In formation range - stop pathfinding to prevent circling
        if (POwner->PAI->PathFind->IsFollowingPath())
        {
            POwner->PAI->PathFind->Clear();
        }
    }

    if (casterResting)
    {
        const auto restStartMpp       = settings::get<uint8>("main.TRUST_CASTER_REST_MPP_START");
        const auto restStartHpp       = settings::get<uint8>("main.TRUST_CASTER_REST_HPP_START");
        const auto combatRestStartMpp = settings::get<uint8>("main.TRUST_CASTER_COMBAT_REST_MPP_START");
        const auto partyHppFloor      = settings::get<uint8>("main.TRUST_CASTER_COMBAT_REST_PARTY_HPP_MIN");
        const auto masterDistance     = distance(POwner->loc.p, PMaster->loc.p);
        const bool currentlyInCombat  = PMaster->PAI->IsEngaged() || PDefensiveTarget != nullptr;
        const bool wantsOutOfCombatMp = POwner->GetMPP() <= restStartMpp;
        const bool wantsOutOfCombatHp = POwner->GetHPP() <= restStartHpp;
        const bool hasPersonalThreat  = fullAllianceActive && TrustHasPersonalThreat(PTrust);
        const bool hasImmediateMpTool = fullAllianceActive && TrustHasImmediateMpRecovery(PTrust);
        const bool partyNeedsCaster   = fullAllianceActive && TrustPartyNeedsCasterNow(PTrust, PMaster, partyHppFloor);
        const bool recentDamageClear  = m_Tick - POwner->LastAttacked > restCooldown;
        const bool canRest            = POwner->CanRest();
        const bool canChangeState     = POwner->PAI->CanChangeState();
        const bool isFollowingPath    = POwner->PAI->PathFind->IsFollowingPath();
        const bool canStartOutOfCombatRest =
            !currentlyInCombat &&
            m_Tick - m_CombatEndTime > restCooldown &&
            (wantsOutOfCombatMp || wantsOutOfCombatHp);
        const bool canStartCombatRest =
            fullAllianceActive &&
            currentlyInCombat &&
            settings::get<bool>("main.ENABLE_TRUST_CASTER_COMBAT_RESTING") &&
            POwner->GetMPP() <= combatRestStartMpp &&
            !hasPersonalThreat &&
            !hasImmediateMpTool &&
            !partyNeedsCaster;
        const bool readyToRest =
            canRest && canChangeState && !isFollowingPath && masterDistance <= CasterRestFollowBreakDistance && recentDamageClear;
        const bool wantsAnyRest = currentlyInCombat ? POwner->GetMPP() <= combatRestStartMpp : (wantsOutOfCombatMp || wantsOutOfCombatHp);

        TrustRestBlockReason blockReason = TrustRestBlockReason::None;
        if (!wantsAnyRest)
        {
            blockReason = TrustRestBlockReason::NotNeeded;
        }
        else if (!canRest)
        {
            blockReason = TrustRestBlockReason::CannotRest;
        }
        else if (!canChangeState)
        {
            blockReason = TrustRestBlockReason::CannotChangeState;
        }
        else if (isFollowingPath)
        {
            blockReason = TrustRestBlockReason::FollowingPath;
        }
        else if (masterDistance > CasterRestFollowBreakDistance)
        {
            blockReason = TrustRestBlockReason::TooFarFromMaster;
        }
        else if (!recentDamageClear)
        {
            blockReason = TrustRestBlockReason::RecentDamage;
        }
        else if (currentlyInCombat &&
                 (!fullAllianceActive || !settings::get<bool>("main.ENABLE_TRUST_CASTER_COMBAT_RESTING")))
        {
            blockReason = TrustRestBlockReason::CombatRestDisabled;
        }
        else if (currentlyInCombat && POwner->GetMPP() > combatRestStartMpp)
        {
            blockReason = TrustRestBlockReason::CombatMpAboveStart;
        }
        else if (currentlyInCombat && hasPersonalThreat)
        {
            blockReason = TrustRestBlockReason::PersonalThreat;
        }
        else if (currentlyInCombat && hasImmediateMpTool)
        {
            blockReason = TrustRestBlockReason::ImmediateMpRecovery;
        }
        else if (currentlyInCombat && partyNeedsCaster)
        {
            blockReason = TrustRestBlockReason::PartyNeedsCaster;
        }
        else if (!currentlyInCombat && !canStartOutOfCombatRest)
        {
            blockReason = TrustRestBlockReason::OutOfCombatCooldown;
        }

        SetTrustRestBlockReason(PTrust, blockReason);

        if ((!POwner->PAI->IsEngaged() || canStartCombatRest) &&
            readyToRest &&
            (canStartOutOfCombatRest || canStartCombatRest))
        {
            const auto startReason = canStartCombatRest ? TrustRestStartReason::CombatMp : (wantsOutOfCombatMp && wantsOutOfCombatHp ? TrustRestStartReason::LowMpHp : wantsOutOfCombatMp ? TrustRestStartReason::LowMp
                                                                                                                                                                                          : TrustRestStartReason::LowHp);
            const auto restMode    = canStartCombatRest ? TrustRestMode::Combat : TrustRestMode::OutOfCombat;
            SetTrustResting(PTrust, true, startReason, TrustRestStopReason::None, restMode);
            m_CasterRestStartTime = m_Tick;
            m_LastHealTickTime    = m_Tick;
            m_NumHealingTicks     = 0;
            PTrust->PAI->EventHandler.triggerListener("COMBAT_TICK", PTrust, PMaster, PTarget);
        }

        co_return;
    }

    if (POwner->CanRest() && m_Tick - POwner->LastAttacked > m_tickDelays.at(0) && m_Tick - m_CombatEndTime > m_tickDelays.at(0) &&
        m_Tick - m_LastHealTickTime > m_tickDelays.at(m_NumHealingTicks))
    {
        if (POwner->health.hp != POwner->health.maxhp || POwner->health.mp != POwner->health.maxmp)
        {
            // recover 5% HP & MP
            const uint32 recoverHP = static_cast<uint32>(POwner->health.maxhp * 0.05);
            const uint32 recoverMP = static_cast<uint32>(POwner->health.maxmp * 0.05);
            POwner->addHP(recoverHP);
            POwner->addMP(recoverMP);
            m_LastHealTickTime = m_Tick;
            POwner->updatemask |= UPDATE_HP;
            m_NumHealingTicks = std::clamp(m_NumHealingTicks + 1, static_cast<std::size_t>(0U), m_tickDelays.size() - 1U);
        }
    }

    co_return;
}

void CTrustController::Declump(const CCharEntity* PMaster, const CBattleEntity* PTarget) const
{
    TracyZoneScoped;

    const uint8 currentPartyPos = GetPartyPosition();
    for (const auto* POtherTrust : PMaster->PTrusts)
    {
        if (POtherTrust == POwner || POtherTrust->PAI->PathFind->IsFollowingPath() || distance(POtherTrust->loc.p, POwner->loc.p) >= 1.5f)
        {
            continue;
        }

        // Sidestep relative to the shared target so trusts spread around the enemy rather than away from each other.
        const float moveAmount = xirand::GetRandomNumber(0.0f, 1.5f) * ((currentPartyPos % 2) ? 1.0f : -1.0f);
        const auto  newPos     = sidestepPosition(POwner->loc.p, PTarget->loc.p, moveAmount);

        if (POwner->PAI->PathFind->ValidPosition(newPos))
        {
            POwner->PAI->PathFind->PathTo(newPos, PATHFLAG_RUN);
        }
        break;
    }
}

void CTrustController::PathOutToDistance(const CBattleEntity* PTarget, const float amount)
{
    TracyZoneScoped;

    const float currentDistanceToTarget = distance(POwner->loc.p, PTarget->loc.p);
    position_t  target_position         = POwner->loc.p;

    if (GetTopEnmity() == POwner)
    {
        ++m_failedRepositionAttempts;
    }
    else
    {
        m_failedRepositionAttempts = 0;
    }

    // Invalidate position and pick new one (limit: every 3s)
    if ((currentDistanceToTarget < amount - 2.5f || currentDistanceToTarget > amount + 2.5f || !POwner->PAI->PathFind->ValidPosition(POwner->loc.p)) &&
        m_Tick - m_LastRepositionTime > 3s && !m_InTransit)
    {
        std::vector<position_t> positions(5);
        for (auto& position : positions)
        {
            const int        random_angle       = xirand::GetRandomNumber(256);
            const position_t potential_position = {
                PTarget->loc.p.x - (cosf(rotationToRadian(random_angle)) * amount),
                PTarget->loc.p.y,
                PTarget->loc.p.z + (sinf(rotationToRadian(random_angle)) * amount),
                0,
                0,
            };
            position = potential_position;
        }

        bool position_found = false;
        for (auto& potential_position : positions)
        {
            // Validate position
            if (!position_found &&
                POwner->PAI->PathFind->ValidPosition(potential_position) &&
                POwner->CanSeeTarget(potential_position))
            {
                position_found  = true;
                target_position = potential_position;
                m_InTransit     = true;
            }
        }

        m_LastRepositionTime = m_Tick;
    }

    // Get somewhat close to the target destination
    if (distance(POwner->loc.p, target_position) > 2.0f && m_failedRepositionAttempts < 3)
    {
        POwner->PAI->PathFind->PathTo(target_position, PATHFLAG_RUN);
    }
    else
    {
        FaceTarget(PTarget->entityId());
        m_InTransit = false;
    }
}

auto CTrustController::Ability(const EntityId target, uint16 abilityid) -> bool
{
    TracyZoneScoped;

    if (POwner->isDead() || !POwner->PMaster)
    {
        return false;
    }
    auto*      trust     = static_cast<CTrustEntity*>(POwner);
    auto*      PAbility  = ability::GetAbility(abilityid);
    const bool developed = trustdevelopment::IsEnabled(trust);
    if (POwner->PMaster->isDead() &&
        (!IsDefendingWhileOwnerKO(trust) || !PAbility ||
         ((PAbility->getValidTarget() & TARGET_ENEMY) && target != POwner->battleTarget())))
    {
        return false;
    }
    if (developed && (!PAbility || !trustdevelopment::HasMainJobAccess(POwner, PAbility->getJob()) ||
                      trustdevelopment::GetActionJobLevel(POwner, PAbility->getJob()) < PAbility->getLevel()))
    {
        return false;
    }
    const auto recast = developed ? PAbility->getRecastId() : static_cast<Recast>(abilityid);
    if (POwner->PRecastContainer->HasRecast(RECAST_ABILITY, recast, 0s))
    {
        return false;
    }

    if (POwner->PAI->CanChangeState())
    {
        return POwner->PAI->Internal_Ability(target, abilityid);
    }

    return false;
}

auto CTrustController::RangedAttack(const EntityId target) -> bool
{
    TracyZoneScoped;

    if (POwner->isDead() || !POwner->PMaster ||
        (POwner->PMaster->isDead() &&
         (target != POwner->battleTarget() || !IsDefendingWhileOwnerKO(static_cast<CTrustEntity*>(POwner)))))
    {
        return false;
    }

    timer::duration rangedDelay = 10s;
    if (const CItemWeapon* PRange = dynamic_cast<CItemWeapon*>(POwner->m_Weapons[SLOT_RANGED]))
    {
        rangedDelay = std::chrono::milliseconds(PRange->getDelay());
    }

    if (m_Tick - m_LastRangedAttackTime > rangedDelay && !m_InTransit)
    {
        FaceTarget(target);
        if (POwner->PAI->CanChangeState() && POwner->PAI->Internal_RangedAttack(target))
        {
            m_LastRangedAttackTime = m_Tick;
        }
        return true;
    }
    return false;
}

auto CTrustController::Cast(const EntityId target, SpellID spellid) -> bool
{
    TracyZoneScoped;

    if (POwner->isDead() || !POwner->PMaster)
    {
        return false;
    }
    const bool recoverySpell = spellid == SpellID::Raise || spellid == SpellID::Raise_II ||
                               spellid == SpellID::Raise_III || spellid == SpellID::Arise;
    auto*      trust         = static_cast<CTrustEntity*>(POwner);
    if (POwner->PMaster->isDead() &&
        !(recoverySpell ? trustdevelopment::IsEnabled(trust) : IsDefendingWhileOwnerKO(trust)))
    {
        return false;
    }
    FaceTarget(target);

    if (POwner->PRecastContainer->Has(RECAST_MAGIC, static_cast<Recast>(spellid)))
    {
        return false;
    }

    auto* PSpell = spell::GetSpell(spellid);
    if (!PSpell)
    {
        return false;
    }

    const auto castTarget = PSpell->getValidTarget() == TARGET_SELF ? EntityId(POwner) : target;
    const auto PTarget    = castTarget.resolve<CBattleEntity>();

    if (trustcombat::IsSleepProtected(POwner, PTarget))
    {
        return false;
    }

    if (PSpell->canTargetEnemy())
    {
        std::unique_ptr<CBasicPacket> errMsg;
        auto*                         PValidTarget = POwner->IsValidTarget(castTarget, PSpell->getValidTarget(), errMsg);
        auto*                         PMobTarget   = dynamic_cast<CMobEntity*>(PValidTarget);
        auto*                         PMaster      = dynamic_cast<CCharEntity*>(POwner->PMaster);
        auto*                         PCurrentMob  = dynamic_cast<CMobEntity*>(POwner->GetBattleTarget());

        const bool fullAllianceActive   = trustutils::IsTwillsFullAllianceActive(PMaster);
        const bool ordinaryCombat       = CanUseOrdinaryTrustCombat(PMaster, trust);
        const auto focusTargId          = static_cast<uint16>(POwner->GetLocalVar(TrustFocusTargetTargIdVar));
        const bool targetMatchesContext = PMobTarget != nullptr &&
                                          ((PCurrentMob != nullptr && PCurrentMob->id == PMobTarget->id) ||
                                           ((fullAllianceActive || ordinaryCombat) && focusTargId != 0 && focusTargId == PMobTarget->targid) ||
                                           (fullAllianceActive && MobThreatensTrustParty(PMobTarget, PMaster)));

        if (PValidTarget == nullptr || !PValidTarget->isAlive() || PValidTarget->loc.zone != POwner->loc.zone || !targetMatchesContext ||
            (POwner->PMaster->isDead() && castTarget != POwner->battleTarget()))
        {
            trustutils::LogTrustActionSkip(POwner, PTarget, static_cast<uint16>(spellid), "trust_cast_guard", "stale_hostile_magic_target");
            return false;
        }
    }

    const auto PSpellFamily = PSpell->getSpellFamily();
    const bool developed    = trustdevelopment::IsEnabled(trust);
    bool       canCast      = true;

    // clang-format off
    static_cast<CCharEntity*>(POwner->PMaster)->ForPartyWithTrusts(
        [&](const CBattleEntity* PMember)
    {
        if (PMember->objtype == TYPE_TRUST && PMember->PAI->IsCurrentState<CMagicState>())
        {
            const auto MState = static_cast<CMagicState*>(PMember->PAI->GetCurrentState());

            if (MState)
            {
                const auto MSpell       = MState->GetSpell();
                const auto MTarget      = MState->target().resolve();
                const auto MSpellFamily = MSpell->getSpellFamily();
                const auto MSpellID     = MSpell->getID();

                if (PSpell->isBuff())
                {
                    if (PSpellFamily == MSpellFamily && spellid <= MSpellID)
                    {
                        canCast = false;
                    }
                }
                if (PTarget && PTarget == MTarget)
                {
                    if (developed)
                    {
                        if (PMember != POwner && !MState->IsCompleted() &&
                            ((PSpell->isCure() && MSpell->isCure()) || (PSpell->isRaise() && MSpell->isRaise())))
                        {
                            canCast = false;
                        }
                    }
                    else if (PSpell->isCure() && PTarget->GetHPP() > 50)
                    {
                        canCast = false;
                    }
                }
                if (PSpell->isDebuff())
                {
                    if (PSpellFamily == MSpellFamily && spellid <= MSpellID)
                    {
                        canCast = false;
                    }
                }
                if (PSpell->isNa())
                {
                    if (PSpellFamily == MSpellFamily && spellid == MSpellID)
                    {
                        canCast = false;
                    }
                }
            }
        }
    });
    // clang-format on

    if (!canCast)
    {
        return false;
    }

    return CMobController::Cast(castTarget, spellid);
}

auto CTrustController::CastValaineralBanishga(const EntityId target) -> bool
{
    if (!trustcombat::CanUseValaineralBanishga(POwner, target.resolve<CBattleEntity>()) || !Cast(target, SpellID::Banishga))
    {
        return false;
    }

    // Bind protection to the native state of this autonomous cast.
    auto* state = dynamic_cast<CMagicState*>(POwner->PAI->GetCurrentState());
    if (!state || state->GetSpell()->getID() != SpellID::Banishga)
    {
        return false;
    }
    state->RequireValaineralBanishgaSafety();
    return true;
}

auto CTrustController::GetTopEnmity() const -> CBattleEntity*
{
    TracyZoneScoped;

    CBattleEntity* PEntity        = nullptr;
    auto*          PMaster        = dynamic_cast<CCharEntity*>(POwner->PMaster);
    auto*          PTrust         = static_cast<const CTrustEntity*>(POwner);
    const bool     useTrustTarget = trustutils::IsTwillsFullAllianceActive(PMaster) ||
                                    (trustdevelopment::IsEnabled(PTrust) && CanUseOrdinaryTrustCombat(PMaster, PTrust));
    auto*          PTarget        = useTrustTarget ? POwner->GetBattleTarget() : (PMaster ? PMaster->GetBattleTarget() : nullptr);
    if (const auto* PMob = dynamic_cast<CMobEntity*>(PTarget))
    {
        return PMob->PEnmityContainer->GetHighestEnmity();
    }
    return PEntity;
}

auto CTrustController::GetPartyPosition() const -> uint8
{
    TracyZoneScoped;

    const auto& trustList = static_cast<CCharEntity*>(POwner->PMaster)->PTrusts;
    for (std::size_t i = 0; i < trustList.size(); ++i)
    {
        if (trustList.at(i)->id == POwner->id)
        {
            return static_cast<uint8>(i);
        }
    }
    return 0;
}
