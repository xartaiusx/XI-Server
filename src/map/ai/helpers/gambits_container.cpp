/*
===========================================================================

  Copyright (c) 2025 LandSandBoat Dev Teams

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

#include "gambits_container.h"

#include "ability.h"
#include "ai/helpers/targetfind.h"
#include "ai/states/ability_state.h"
#include "ai/states/magic_state.h"
#include "ai/states/mobskill_state.h"
#include "ai/states/petskill_state.h"
#include "ai/states/range_state.h"
#include "ai/states/weaponskill_state.h"
#include "common/utils.h"
#include "enmity_container.h"
#include "lua/luautils.h"
#include "notoriety_container.h"
#include "recast_container.h"
#include "spell.h"
#include "utils/battleutils.h"
#include "utils/trust_job_development.h"
#include "utils/trustutils.h"
#include "weapon_skill.h"

#include "ai/controllers/player_controller.h"
#include "ai/controllers/trust_controller.h"

#include "packets/s2c/0x038_schedulor.h"
#include "zone.h"

#include <algorithm>
#include <array>

namespace gambits
{

namespace
{

auto ResolveIrohaEmergencyCure(CTrustEntity* trust, CBattleEntity* target) -> Maybe<SpellID>
{
    if (trust->trustID() != 1018 || !trustdevelopment::IsEnabled(trust))
    {
        return std::nullopt;
    }

    constexpr std::array cures{ SpellID::Cure, SpellID::Cure_II, SpellID::Cure_III, SpellID::Cure_IV, SpellID::Cure_V, SpellID::Cure_VI, SpellID::Full_Cure };
    uint32               ready = 0;
    for (size_t index = 0; index < cures.size(); ++index)
    {
        const auto id = cures[index];
        if (id == SpellID::Full_Cure && trust->GetMPP() < 80)
        {
            continue;
        }

        if (auto* PSpell = spell::GetSpell(id); PSpell && trust->CanUseSpell(PSpell) &&
                                                !trust->PRecastContainer->Has(RECAST_MAGIC, static_cast<Recast>(id)) &&
                                                battleutils::CanAffordSpell(trust, PSpell, 0, battleutils::SpellCostCheck::Guaranteed))
        {
            ready |= 1U << index;
        }
    }

    if (ready == 0)
    {
        return std::nullopt;
    }

    const auto selected = static_cast<SpellID>(luautils::callGlobal<uint16>("xi.spells.healing.selectIrohaEmergencyCure", trust, target, ready));
    for (size_t index = 0; index < cures.size(); ++index)
    {
        if (cures[index] == selected && (ready & (1U << index)) != 0)
        {
            return selected;
        }
    }

    return std::nullopt;
}

auto ResolveIrohaEsuna(CTrustEntity* trust) -> Maybe<SpellID>
{
    auto* master = dynamic_cast<CCharEntity*>(trust->PMaster);
    auto* esuna  = spell::GetSpell(SpellID::Esuna);
    if (!master || trust->trustID() != static_cast<uint16>(SpellID::Iroha_II) || !trustdevelopment::IsEnabled(trust) || !trust->PAI->IsEngaged() ||
        !esuna || esuna->getAOE() != SPELLAOE_RADIAL || esuna->getValidTarget() != TARGET_SELF || !trust->CanUseSpell(esuna) ||
        !battleutils::CanAffordSpell(trust, esuna, 0, battleutils::SpellCostCheck::Guaranteed))
    {
        return std::nullopt;
    }

    const auto effects = luautils::callGlobal<sol::table>("xi.spells.healing.getEsunaCasterEffects", trust);
    if (!effects.valid() || effects.empty())
    {
        return std::nullopt;
    }

    const float                 radius = esuna->getRadius();
    std::vector<CBattleEntity*> reserved;
    bool                        esunaPending = false;
    master->ForPartyWithTrusts([&](CBattleEntity* member)
                               {
                                   if (member == trust || member->objtype != TYPE_TRUST || !member->PAI->IsCurrentState<CMagicState>())
                                   {
                                       return;
                                   }

                                   const auto* state = static_cast<CMagicState*>(member->PAI->GetCurrentState());
                                   if (!state || state->IsCompleted())
                                   {
                                       return;
                                   }

                                   auto* spell = state->GetSpell();
                                   if (spell->isNa())
                                   {
                                       reserved.push_back(state->target().resolve<CBattleEntity>());
                                   }
                                   else if (spell->getID() == SpellID::Esuna && member->loc.zone == trust->loc.zone &&
                                            member->PInstance == trust->PInstance && member->PBattlefield == trust->PBattlefield &&
                                            member->getBattleID() == trust->getBattleID() && distance(trust->loc.p, member->loc.p) <= radius)
                                   {
                                       esunaPending = true;
                                   }
                               });
    if (esunaPending || std::ranges::contains(reserved, trust))
    {
        return std::nullopt;
    }

    CTargetFind preview(trust);
    preview.findWithinArea(trust, AOE_RADIUS::TARGET, radius, FINDFLAGS_NONE, esuna->getValidTarget());
    // With Misery, native Esuna can choose two different ailments. In either
    // stance, only use it when every possible roll helps an unreserved ally.
    const size_t maximumUnshared = effects.size() > 1 && trust->StatusEffectContainer->HasStatusEffect(xi::StatusEffect::AfflatusMisery) ? 1 : 0;
    size_t       unshared        = 0;
    for (const auto& [index, effect] : effects)
    {
        const auto ailment = effect.as<xi::StatusEffect>();
        if (std::ranges::none_of(preview.m_targets, [&](CBattleEntity* member)
                                 {
                                     return member != trust && (member->objtype == TYPE_PC || member->objtype == TYPE_TRUST) &&
                                            !std::ranges::contains(reserved, member) && member->StatusEffectContainer->HasStatusEffect(ailment);
                                 }) &&
            ++unshared > maximumUnshared)
        {
            return std::nullopt;
        }
    }

    return SpellID::Esuna;
}

auto ResolveIrohaCuraga(CTrustEntity* trust, CBattleEntity*& target) -> Maybe<SpellID>
{
    auto* master = dynamic_cast<CCharEntity*>(trust->PMaster);
    if (!master || trust->trustID() != 1018 || !trustdevelopment::IsEnabled(trust))
    {
        return std::nullopt;
    }

    // Count meaningful group wounds against the same 65% recovery floor as
    // ordinary Cure III. The native base floors make tier selection conservative.
    constexpr int32 recoveryPercent  = 65;
    constexpr int32 minimumMissingHP = 150;
    auto            requiredHealing  = [&](CBattleEntity* member) -> int32
    {
        if (!member->isAlive() || member->GetHPP() >= recoveryPercent || member->GetMaxHP() - member->health.hp < minimumMissingHP)
        {
            return 0;
        }

        return static_cast<int32>((static_cast<int64>(member->GetMaxHP()) * recoveryPercent + 99) / 100) - member->health.hp;
    };

    auto inSamePartyContext = [&](CBattleEntity* member)
    {
        return member->isAlive() && member->loc.zone == trust->loc.zone && member->PInstance == trust->PInstance &&
               member->PBattlefield == trust->PBattlefield && member->allegiance == trust->allegiance &&
               member->getBattleID() == trust->getBattleID() && !member->inMogHouse() && !member->IsNameHidden();
    };

    // Match the developed Trust cast guard. Reserve only the primary of
    // another Trust's unfinished Cure, without changing native splash.
    std::vector<CBattleEntity*> reservedCureTargets;
    master->ForPartyWithTrusts([&](CBattleEntity* member)
                               {
                                   if (member == trust || member->objtype != TYPE_TRUST || !member->PAI->IsCurrentState<CMagicState>())
                                   {
                                       return;
                                   }

                                   const auto* state = static_cast<CMagicState*>(member->PAI->GetCurrentState());
                                   if (state && !state->IsCompleted() && state->GetSpell()->isCure())
                                   {
                                       reservedCureTargets.push_back(state->target().resolve<CBattleEntity>());
                                   }
                               });

    int wounded = 0;
    master->ForPartyWithTrusts([&](CBattleEntity* member)
                               {
                                   wounded += (inSamePartyContext(member) && requiredHealing(member) > 0 &&
                                               !std::ranges::contains(reservedCureTargets, member));
                               });
    if (wounded < 2)
    {
        return std::nullopt;
    }

    const auto* geometry = spell::GetSpell(SpellID::Curaga);
    if (!geometry || geometry->getAOE() != SPELLAOE_RADIAL)
    {
        return std::nullopt;
    }

    // The five native Curaga tiers share radial geometry and target flags.
    // Skip any differently configured tier before applying a shared preview.
    constexpr std::array<std::pair<SpellID, int32>, 5> curagas{
        { { SpellID::Curaga, 60 }, { SpellID::Curaga_II, 130 }, { SpellID::Curaga_III, 270 }, { SpellID::Curaga_IV, 450 }, { SpellID::Curaga_V, 600 } }
    };
    std::array<bool, curagas.size()> ready{};
    for (size_t i = 0; i < curagas.size(); ++i)
    {
        auto* spell = spell::GetSpell(curagas[i].first);
        ready[i]    = spell && spell->getSpellFamily() == SPELLFAMILY_CURAGA &&
                      spell->getAOE() == geometry->getAOE() && essentiallyEqual(spell->getRadius(), geometry->getRadius()) &&
                      spell->getValidTarget() == geometry->getValidTarget() && trust->CanUseSpell(spell) &&
                      battleutils::CanAffordSpell(trust, spell, 0, battleutils::SpellCostCheck::Guaranteed);
    }

    if (!std::ranges::any_of(ready, [](bool tier)
                             {
                                 return tier;
                             }))
    {
        // A low-MP, moderate-wound fallback keeps the ordinary Curaga and
        // single-target emergency priorities. Cura III targets the caster.
        auto* cura     = spell::GetSpell(SpellID::Cura_III);
        auto* curagaII = spell::GetSpell(SpellID::Curaga_II);
        auto* cureII   = spell::GetSpell(SpellID::Cure_II);
        if (!cura || !curagaII || !cureII)
        {
            return std::nullopt;
        }

        if (!trust->PAI->IsEngaged() || cura->getSpellFamily() != SPELLFAMILY_CURA || cura->getAOE() != SPELLAOE_RADIAL ||
            cura->getValidTarget() != TARGET_SELF || !trust->CanUseSpell(cura) ||
            !battleutils::CanAffordSpell(trust, cura, 0, battleutils::SpellCostCheck::Guaranteed) ||
            battleutils::CanAffordSpell(trust, curagaII, 0, battleutils::SpellCostCheck::Guaranteed) ||
            std::ranges::contains(reservedCureTargets, trust))
        {
            return std::nullopt;
        }

        constexpr uint8 singleCurePercent = 55;
        CTargetFind     preview(trust);
        bool            urgentSingleCure = false;
        master->ForPartyWithTrusts([&](CBattleEntity* member)
                                   {
                                       if (inSamePartyContext(member) && member->GetHPP() < singleCurePercent &&
                                           member->GetMaxHP() - member->health.hp >= 60 && distance(trust->loc.p, member->loc.p) <= 15.0f &&
                                           !std::ranges::contains(reservedCureTargets, member) &&
                                           preview.getValidTarget(member, cureII->getValidTarget()))
                                       {
                                           urgentSingleCure = true;
                                       }
                                   });
        if (urgentSingleCure || !preview.getValidTarget(trust, cura->getValidTarget()))
        {
            return std::nullopt;
        }

        preview.reset();
        preview.findWithinArea(trust, AOE_RADIUS::TARGET, cura->getRadius(), FINDFLAGS_NONE, cura->getValidTarget());
        const auto stableWounds = std::ranges::count_if(preview.m_targets, [&](CBattleEntity* member)
                                                        {
                                                            return (member->objtype == TYPE_PC || member->objtype == TYPE_TRUST) &&
                                                                   inSamePartyContext(member) && member->GetHPP() >= singleCurePercent &&
                                                                   requiredHealing(member) > 0 && !std::ranges::contains(reservedCureTargets, member);
                                                        });
        if (stableWounds >= 2)
        {
            target = trust;
            return SpellID::Cura_III;
        }

        return std::nullopt;
    }

    // Preview with a separate finder so native admission and the eventual
    // completion still own targeting and evaluate current recipient positions.
    CTargetFind finder(trust);
    const auto  flags       = geometry->getValidTarget();
    int         bestCovered = 1;
    int32       bestNeed    = 0;
    master->ForPartyWithTrusts([&](CBattleEntity* center)
                               {
                                   if (!inSamePartyContext(center) || distance(trust->loc.p, center->loc.p) > 15.0f ||
                                       !finder.getValidTarget(center, flags) || std::ranges::contains(reservedCureTargets, center))
                                   {
                                       return;
                                   }

                                   finder.reset();
                                   finder.findWithinArea(center, AOE_RADIUS::TARGET, geometry->getRadius(), FINDFLAGS_NONE, flags);
                                   if (finder.m_targets.empty() || finder.m_targets.front() != center)
                                   {
                                       return;
                                   }

                                   int   covered    = 0;
                                   int32 mostNeeded = 0;
                                   for (auto* recipient : finder.m_targets)
                                   {
                                       if (recipient->objtype != TYPE_PC && recipient->objtype != TYPE_TRUST)
                                       {
                                           continue;
                                       }

                                       if (std::ranges::contains(reservedCureTargets, recipient))
                                       {
                                           continue;
                                       }

                                       const auto need = requiredHealing(recipient);
                                       covered += (need > 0);
                                       mostNeeded = std::max(mostNeeded, need);
                                   }

                                   if (covered > bestCovered || (covered >= 2 && covered == bestCovered && mostNeeded > bestNeed))
                                   {
                                       target      = center;
                                       bestCovered = covered;
                                       bestNeed    = mostNeeded;
                                   }
                               });
    if (bestCovered < 2)
    {
        return std::nullopt;
    }

    Maybe<SpellID> selected;
    for (size_t i = 0; i < curagas.size(); ++i)
    {
        if (ready[i])
        {
            selected = curagas[i].first;
            if (curagas[i].second >= bestNeed)
            {
                break;
            }
        }
    }

    return selected;
}

auto IsRaiseRecoveryGambit(const Gambit_t& gambit) -> bool
{
    return gambit.target_selector == G_TARGET::PARTY_DEAD && gambit.actions.size() == 1 &&
           gambit.actions.front().reaction == G_REACTION::MA && gambit.actions.front().select == G_SELECT::HIGHEST &&
           gambit.actions.front().select_arg == SPELLFAMILY_RAISE;
}

auto IsAttachedRecoveryCorpse(CTrustEntity* healer, CBattleEntity* target) -> bool
{
    auto* corpse = dynamic_cast<CTrustEntity*>(target);
    return corpse && corpse != healer && corpse->PMaster == healer->PMaster && corpse->loc.zone == healer->loc.zone &&
           corpse->PInstance == healer->PInstance && corpse->getBattleID() == healer->getBattleID() &&
           corpse->CanReceiveRaise() && !corpse->HasPendingRaise();
}

auto TrustRefreshWindow(timer::duration duration) -> timer::duration
{
    if (duration <= 0s)
    {
        return 0s;
    }

    if (duration <= 60s)
    {
        return 5s;
    }

    if (duration <= 180s)
    {
        return 15s;
    }

    if (duration <= 600s)
    {
        return 30s;
    }

    return 60s;
}

auto StatusMissingOrExpiring(const CBattleEntity* PEntity, xi::StatusEffect effect) -> bool
{
    if (!PEntity)
    {
        return false;
    }

    auto* PEffect = PEntity->StatusEffectContainer->GetStatusEffect(effect);
    if (PEffect == nullptr || PEffect->GetDuration() <= 0s)
    {
        return true;
    }

    const auto refreshWindow = TrustRefreshWindow(PEffect->GetDuration());
    return PEffect->GetStartTime() + PEffect->GetDuration() <= timer::now() + refreshWindow;
}

enum class TrustTpSkillSkipReason : uint8
{
    None          = 0,
    InvalidTarget = 1,
    CannotSee     = 2,
    OutOfRange    = 3,
};

void SetTrustTpSkillSkip(CTrustEntity* POwner, TrustTpSkillSkipReason reason, uint32 skillId = 0, CBattleEntity* PTarget = nullptr)
{
    if (!POwner)
    {
        return;
    }

    POwner->SetLocalVar("MochiTrustTpSkillSkipReason", static_cast<uint16>(reason));
    POwner->SetLocalVar("MochiTrustTpSkillSkipId", skillId);
    POwner->SetLocalVar("MochiTrustTpSkillSkipTargetTargId", PTarget ? PTarget->targid : 0);
}

auto IsValidTrustTpSkillTarget(CTrustEntity* POwner, CBattleEntity* PTarget, uint32 skillId) -> TrustTpSkillSkipReason
{
    if (!POwner || !PTarget || !PTarget->isAlive() || POwner->loc.zone != PTarget->loc.zone)
    {
        return TrustTpSkillSkipReason::InvalidTarget;
    }

    if (PTarget != POwner && !POwner->CanSeeTarget(PTarget))
    {
        return TrustTpSkillSkipReason::CannotSee;
    }

    if (skillId <= 255)
    {
        auto* PWeaponSkill = battleutils::GetWeaponSkill(skillId);
        if (!PWeaponSkill)
        {
            return TrustTpSkillSkipReason::InvalidTarget;
        }

        if (distance(POwner->loc.p, PTarget->loc.p) > PWeaponSkill->getRange() + POwner->modelHitboxSize + PTarget->modelHitboxSize)
        {
            return TrustTpSkillSkipReason::OutOfRange;
        }

        return TrustTpSkillSkipReason::None;
    }

    auto* PMobSkill = battleutils::GetMobSkill(skillId);
    if (!PMobSkill)
    {
        return TrustTpSkillSkipReason::InvalidTarget;
    }

    const bool isSelfCenteredAoE = PMobSkill->getAoe() == static_cast<uint8>(AOE_RADIUS::ATTACKER);
    if (!isSelfCenteredAoE && distance(POwner->loc.p, PTarget->loc.p) > PMobSkill->getDistance() + POwner->modelHitboxSize + PTarget->modelHitboxSize)
    {
        return TrustTpSkillSkipReason::OutOfRange;
    }

    return TrustTpSkillSkipReason::None;
}

} // namespace

// Return a new unique identifier for a gambit
auto CGambitsContainer::NewGambitIdentifier(const Gambit_t& gambit) const -> std::string
{
    return fmt::format("{}_{}_{}", gambits.size(), gambit.predicate_groups.size(), gambit.actions.size());
}

// Validate gambit before it's inserted into the gambit list
// Check levels, etc.
std::string CGambitsContainer::AddGambit(const Gambit_t& gambit)
{
    TracyZoneScoped;

    bool available = true;
    for (const auto& action : gambit.actions)
    {
        if (action.reaction == G_REACTION::MA && action.select == G_SELECT::SPECIFIC)
        {
            if (!spell::CanUseSpell(static_cast<CBattleEntity*>(POwner), static_cast<SpellID>(action.select_arg)))
            {
                available = false;
                break;
            }
        }
    }

    if (!available)
    {
        return "";
    }

    // Make a modifiable copy, assign a new identifier and store it
    Gambit_t stored   = gambit;
    stored.identifier = NewGambitIdentifier(stored);
    gambits.emplace_back(std::move(stored));
    return gambits.back().identifier;
}

void CGambitsContainer::RemoveGambit(const std::string& id)
{
    std::erase_if(gambits,
                  [&id](const Gambit_t& gambit)
                  {
                      return gambit.identifier == id;
                  });

    const auto prefix = fmt::format("{}:", id);
    std::erase_if(m_timerConditionLastTrigger, [&](const auto& kv)
                  {
                      return kv.first.starts_with(prefix);
                  });
}

void CGambitsContainer::RemoveAllGambits()
{
    gambits.clear();
    m_timerConditionLastTrigger.clear();
}

auto CGambitsContainer::HasRaiseRecoveryTarget() const -> bool
{
    auto* master = dynamic_cast<CCharEntity*>(POwner->PMaster);
    if (!master || !trustutils::CanUseTwillsTrustGameplay(master) ||
        !std::ranges::any_of(gambits, IsRaiseRecoveryGambit))
    {
        return false;
    }

    bool found = false;
    master->ForPartyWithTrusts([&](CBattleEntity* member)
                               {
                                   found = found || IsAttachedRecoveryCorpse(POwner, member);
                               });
    return found;
}

auto CGambitsContainer::Tick(timer::time_point tick, bool raiseRecoveryOnly, bool friendlyOnly) -> Task<void>
{
    TracyZoneScoped;

    if (raiseRecoveryOnly && !HasRaiseRecoveryTarget())
    {
        co_return;
    }

    auto* controller      = static_cast<CTrustController*>(POwner->PAI->GetController());
    uint8 currentPartyPos = controller->GetPartyPosition();
    auto  position_offset = static_cast<std::chrono::milliseconds>(currentPartyPos * 100);

    if ((tick + position_offset) < m_lastAction)
    {
        co_return;
    }

    // TODO: Is this necessary?
    // Not already doing something
    if (POwner->PAI->IsCurrentState<CAbilityState>() || POwner->PAI->IsCurrentState<CRangeState>() || POwner->PAI->IsCurrentState<CMagicState>() ||
        POwner->PAI->IsCurrentState<CWeaponSkillState>() || POwner->PAI->IsCurrentState<CMobSkillState>() ||
        POwner->PAI->IsCurrentState<CPetSkillState>())
    {
        co_return;
    }

    auto random_offset = static_cast<std::chrono::milliseconds>(xirand::GetRandomNumber(2000, 3000));
    m_lastAction       = tick + random_offset;

    // The two developed roles check higher-priority actions first.
    const bool prioritizeGambits = trustdevelopment::IsEnabled(POwner);
    const bool requireStarted    = raiseRecoveryOnly || friendlyOnly || prioritizeGambits;
    if (!raiseRecoveryOnly && !friendlyOnly && !prioritizeGambits && POwner->health.tp >= 1000 && TryTrustSkill())
    {
        co_return;
    }

    // Didn't WS/MS, go for other Gambits
    for (auto& gambit : gambits)
    {
        if (raiseRecoveryOnly && !IsRaiseRecoveryGambit(gambit))
        {
            continue;
        }

        if (friendlyOnly &&
            (gambit.target_selector == G_TARGET::TARGET || gambit.target_selector == G_TARGET::TRIGGER_SELF_ACTION_TARGET ||
             gambit.target_selector == G_TARGET::TRIGGER_TARGET_ACTION_SELF))
        {
            continue;
        }

        if (tick < gambit.last_used + std::chrono::seconds(gambit.retry_delay))
        {
            continue;
        }

        auto isValidMember = [this, requireStarted](CBattleEntity* PSettableTarget, CBattleEntity* PPartyTarget)
        {
            return !PSettableTarget && PPartyTarget->isAlive() && POwner->loc.zone == PPartyTarget->loc.zone &&
                   (!requireStarted || (POwner->PInstance == PPartyTarget->PInstance && POwner->PBattlefield == PPartyTarget->PBattlefield &&
                                        POwner->allegiance == PPartyTarget->allegiance)) &&
                   distance(POwner->loc.p, PPartyTarget->loc.p) <= 15.0f;
        };

        G_TARGET targetType = gambit.target_selector;

        CBattleEntity* target = nullptr;

        // Capture all potential targets
        std::vector<CBattleEntity*> potentialTargets;

        if (targetType == G_TARGET::SELF)
        {
            potentialTargets.push_back(POwner);
        }
        else if (targetType == G_TARGET::TARGET)
        {
            auto* mob = POwner->GetBattleTarget();
            potentialTargets.push_back(mob);
        }
        else if (targetType == G_TARGET::TRIGGER_SELF_ACTION_TARGET)
        {
            potentialTargets.push_back(POwner);
        }
        else if (targetType == G_TARGET::TRIGGER_TARGET_ACTION_SELF)
        {
            auto* mob = POwner->GetBattleTarget();
            potentialTargets.push_back(mob);
        }
        else if (targetType == G_TARGET::PARTY)
        {
            // clang-format off
                static_cast<CCharEntity*>(POwner->PMaster)->ForPartyWithTrusts([&](CBattleEntity* PMember)
                {
                    if (isValidMember(target, PMember))
                    {
                        potentialTargets.push_back(PMember);
                    }
                });
            // clang-format on
        }
        else if (targetType == G_TARGET::MASTER)
        {
            potentialTargets.push_back(POwner->PMaster);
        }
        else if (targetType == G_TARGET::PARTY_DEAD)
        {
            auto* mob = POwner->GetBattleTarget();
            if (!raiseRecoveryOnly && mob != nullptr)
            {
                // clang-format off
                    static_cast<CCharEntity*>(POwner->PMaster)->ForParty([&](CBattleEntity* PMember) {
                        if (PMember->isDead())
                        {
                            potentialTargets.push_back(PMember);
                        }
                    });
                // clang-format on
            }
            if (IsRaiseRecoveryGambit(gambit) && trustutils::CanUseTwillsTrustGameplay(static_cast<CCharEntity*>(POwner->PMaster)))
            {
                static_cast<CCharEntity*>(POwner->PMaster)->ForPartyWithTrusts([&](CBattleEntity* member)
                                                                               {
                                                                                   if (IsAttachedRecoveryCorpse(POwner, member))
                                                                                   {
                                                                                       potentialTargets.push_back(member);
                                                                                   }
                                                                               });
            }
        }
        else if (targetType == G_TARGET::TANK)
        {
            // clang-format off
                static_cast<CCharEntity*>(POwner->PMaster)->ForPartyWithTrusts([&](CBattleEntity* PMember)
                {
                    if (isValidMember(target, PMember) &&
                        (PMember->GetMJob() == xi::Job::PLD || PMember->GetMJob() == xi::Job::RUN))
                    {
                        potentialTargets.push_back(PMember);
                    }
                });
            // clang-format on
        }
        else if (targetType == G_TARGET::MELEE)
        {
            // clang-format off
                static_cast<CCharEntity*>(POwner->PMaster)->ForPartyWithTrusts([&](CBattleEntity* PMember)
                {
                    if (isValidMember(target, PMember) &&
                        melee_jobs.contains(PMember->GetMJob()))
                    {
                        potentialTargets.push_back(PMember);
                    }
                });
            // clang-format on
        }
        else if (targetType == G_TARGET::RANGED)
        {
            // clang-format off
                static_cast<CCharEntity*>(POwner->PMaster)->ForPartyWithTrusts([&](CBattleEntity* PMember)
                {
                    if (isValidMember(target, PMember) &&
                        (PMember->GetMJob() == xi::Job::RNG || PMember->GetMJob() == xi::Job::COR))
                    {
                        potentialTargets.push_back(PMember);
                    }
                });
            // clang-format on
        }
        else if (targetType == G_TARGET::CASTER)
        {
            // clang-format off
                static_cast<CCharEntity*>(POwner->PMaster)->ForPartyWithTrusts([&](CBattleEntity* PMember)
                {
                    if (isValidMember(target, PMember) &&
                        caster_jobs.contains(PMember->GetMJob()))
                    {
                        potentialTargets.push_back(PMember);
                    }
                });
            // clang-format on
        }
        else if (targetType == G_TARGET::TOP_ENMITY)
        {
            if (auto* PMob = dynamic_cast<CMobEntity*>(POwner->GetBattleTarget()))
            {
                // clang-format off
                    static_cast<CCharEntity*>(POwner->PMaster)->ForPartyWithTrusts([&](CBattleEntity* PMember)
                    {
                        if (isValidMember(target, PMember) &&
                            PMob->PEnmityContainer->GetHighestEnmity() == PMember)
                        {
                            potentialTargets.push_back(PMember);
                        }
                    });
                // clang-format on
            }
        }
        else if (targetType == G_TARGET::CURILLA)
        {
            // clang-format off
                static_cast<CCharEntity*>(POwner->PMaster)->ForPartyWithTrusts([&](CBattleEntity* PMember)
                {
                    if (isValidMember(target, PMember))
                    {
                        const auto& name = PMember->getName();
                        if (strcmpi(name.c_str(), "curilla") == 0)
                        {
                            potentialTargets.push_back(PMember);
                        }
                    }
                });
            // clang-format on
        }

        // For each potential target, check if the predicates resolves
        for (auto& potentialTarget : potentialTargets)
        {
            // All predicate groups must resolve successfully for the target to be considered
            bool targetMatchAllPredicates = true;
            for (size_t predicateGroupIndex = 0; predicateGroupIndex < gambit.predicate_groups.size(); ++predicateGroupIndex)
            {
                auto& predicateGroup = gambit.predicate_groups[predicateGroupIndex];
                if (!CheckTrigger(potentialTarget, gambit, predicateGroupIndex, predicateGroup))
                {
                    targetMatchAllPredicates = false;
                }
            }

            if (targetMatchAllPredicates)
            {
                if (gambit.target_selector == G_TARGET::TRIGGER_SELF_ACTION_TARGET)
                {
                    target = POwner->GetBattleTarget(); // switch back to target before action for correct target selection in actions
                    break;
                }
                else if (gambit.target_selector == G_TARGET::TRIGGER_TARGET_ACTION_SELF)
                {
                    target = POwner; // switch to self before action for correct target selection in actions
                    break;
                }
                target = potentialTarget;
                break;
            }
        }

        // No target matched, continue to next gambit
        if (!target)
        {
            continue;
        }

        // Pre resolve actions and perform simple recast/availability checks.
        // This prevents attempting to cast multiple spells in the same tick (which doesn't work)
        // and ensures all actions are available before starting.
        std::vector<bool>           canExecute(gambit.actions.size(), true);
        std::vector<Maybe<SpellID>> resolvedSpells(gambit.actions.size(), std::nullopt);

        // Helper to resolve a spell action to a valid SpellID if possible.
        auto ResolveMA = [&](const Action_t& action, CBattleEntity*& resolvedTarget) -> Maybe<SpellID>
        {
            if (action.select == G_SELECT::SPECIFIC)
            {
                return POwner->SpellContainer->GetAvailable(static_cast<SpellID>(action.select_arg));
            }
            else if (action.select == G_SELECT::HIGHEST)
            {
                return POwner->SpellContainer->GetBestAvailable(static_cast<SPELLFAMILY>(action.select_arg));
            }
            else if (action.select == G_SELECT::IROHA_CURE)
            {
                return targetType == G_TARGET::PARTY ? ResolveIrohaEmergencyCure(POwner, resolvedTarget) : std::nullopt;
            }
            else if (action.select == G_SELECT::IROHA_CURAGA)
            {
                return targetType == G_TARGET::SELF && gambit.actions.size() == 1 ? ResolveIrohaCuraga(POwner, resolvedTarget) : std::nullopt;
            }
            else if (action.select == G_SELECT::IROHA_ESUNA)
            {
                return targetType == G_TARGET::SELF && gambit.actions.size() == 1 ? ResolveIrohaEsuna(POwner) : std::nullopt;
            }
            else if (action.select == G_SELECT::VAL_BANISHGA)
            {
                return targetType == G_TARGET::TARGET && gambit.actions.size() == 1 ? Maybe<SpellID>{ SpellID::Banishga } : std::nullopt;
            }
            else if (action.select == G_SELECT::LOWEST)
            {
                // Not implemented yet: treat as unavailable
                return std::nullopt;
            }
            else if (action.select == G_SELECT::BEST_INDI)
            {
                auto* PMaster = POwner->PMaster && POwner->PMaster->objtype == TYPE_PC ? static_cast<CCharEntity*>(POwner->PMaster) : nullptr;
                if (!PMaster)
                {
                    return std::nullopt;
                }

                return POwner->SpellContainer->GetBestIndiSpell(PMaster);
            }
            else if (action.select == G_SELECT::ENTRUSTED)
            {
                auto* PMaster = static_cast<CCharEntity*>(POwner->PMaster);
                // Entrusted spells target master
                return POwner->SpellContainer->GetBestEntrustedSpell(PMaster);
            }
            else if (action.select == G_SELECT::BEST_AGAINST_TARGET)
            {
                auto spell_to_cast = static_cast<SpellID>(action.select_arg);
                return POwner->SpellContainer->GetBestAgainstTargetWeakness(resolvedTarget, spell_to_cast);
            }
            else if (action.select == G_SELECT::DEF_BAR_ELEMENT)
            {
                auto maybeSpellId = POwner->SpellContainer->GetAvailable(SpellID::Barfire);
                auto element      = POwner->GetLocalVar("[Gambit]CastElement");

                if (element != 0)
                {
                    switch (element)
                    {
                        case ELEMENT_FIRE:
                            maybeSpellId = SpellID::Barfire;
                            break;
                        case ELEMENT_ICE:
                            maybeSpellId = SpellID::Barblizzard;
                            break;
                        case ELEMENT_WIND:
                            maybeSpellId = SpellID::Baraero;
                            break;
                        case ELEMENT_EARTH:
                            maybeSpellId = SpellID::Barstone;
                            break;
                        case ELEMENT_THUNDER:
                            maybeSpellId = SpellID::Barthunder;
                            break;
                        case ELEMENT_WATER:
                            maybeSpellId = SpellID::Barwater;
                            break;
                        default:
                            break;
                    }
                }
                return maybeSpellId;
            }
            else if (action.select == G_SELECT::STORM_DAY)
            {
                return POwner->SpellContainer->GetStormDay();
            }
            else if (action.select == G_SELECT::HELIX_DAY)
            {
                return POwner->SpellContainer->GetHelixDay();
            }
            else if (action.select == G_SELECT::EN_MOB_WEAKNESS)
            {
                CBattleEntity* battleTarget = POwner->GetBattleTarget();
                return POwner->SpellContainer->EnSpellAgainstTargetWeakness(battleTarget);
            }
            else if (action.select == G_SELECT::STORM_MOB_WEAKNESS)
            {
                return POwner->SpellContainer->StormDayAgainstTargetWeakness(resolvedTarget);
            }
            else if (action.select == G_SELECT::HELIX_MOB_WEAKNESS)
            {
                return POwner->SpellContainer->StormDayAgainstTargetWeakness(resolvedTarget);
            }
            else if (action.select == G_SELECT::RANDOM)
            {
                return POwner->SpellContainer->GetSpell();
            }
            else if (action.select == G_SELECT::MB_ELEMENT)
            {
                CStatusEffect* PSCEffect = resolvedTarget->StatusEffectContainer->GetStatusEffect(xi::StatusEffect::Skillchain, 0);
                if (PSCEffect == nullptr)
                {
                    return std::nullopt;
                }

                std::list<SKILLCHAIN_ELEMENT> resonanceProperties;
                if (uint16 power = PSCEffect->GetPower())
                {
                    resonanceProperties.emplace_back((SKILLCHAIN_ELEMENT)(power & 0xF));
                    resonanceProperties.emplace_back((SKILLCHAIN_ELEMENT)(power >> 4 & 0xF));
                    resonanceProperties.emplace_back((SKILLCHAIN_ELEMENT)(power >> 8));
                }

                Maybe<SpellID> spell_id;
                for (auto& resonance_element : resonanceProperties)
                {
                    for (auto& chain_element : battleutils::GetSkillchainMagicElement(resonance_element))
                    {
                        for (size_t ii = POwner->SpellContainer->m_damageList.size(); ii > 0; --ii)
                        {
                            auto spell         = POwner->SpellContainer->m_damageList[ii - 1];
                            auto spell_element = spell::GetSpell(spell)->getElement();
                            if (spell_element == chain_element)
                            {
                                spell_id = spell;
                                break;
                            }
                        }
                    }
                }
                return spell_id;
            }

            return std::nullopt;
        };

        // First pass: validate availability and prevent executing multiple spells in the same tick.
        int firstMAIndex = -1;
        for (size_t i = 0; i < gambit.actions.size(); ++i)
        {
            const auto& action = gambit.actions[i];
            if (action.reaction == G_REACTION::MA)
            {
                if (firstMAIndex == -1)
                {
                    firstMAIndex    = static_cast<int>(i);
                    auto maybeSpell = ResolveMA(action, target);
                    if (raiseRecoveryOnly && maybeSpell.has_value())
                    {
                        auto* recoverySpell = spell::GetSpell(maybeSpell.value());
                        if (!recoverySpell || !recoverySpell->isRaise())
                        {
                            maybeSpell = std::nullopt;
                        }
                    }
                    if (friendlyOnly && maybeSpell.has_value())
                    {
                        auto* spell = spell::GetSpell(maybeSpell.value());
                        if (!spell || (spell->getValidTarget() & TARGET_ENEMY && !spell->isCure()))
                        {
                            maybeSpell = std::nullopt;
                        }
                    }
                    if (!maybeSpell.has_value())
                    {
                        // Couldn't resolve first spell -> cannot use this gambit now
                        canExecute[i] = false;
                    }
                    else
                    {
                        resolvedSpells[i] = maybeSpell;
                    }
                }
                else
                {
                    // More than one spell present: skip additional spells to avoid casting two spells in a row.
                    canExecute[i] = false;
                }
            }
            else if (action.reaction == G_REACTION::JA)
            {
                // Basic validation: SPECIFIC must exist
                if (action.select == G_SELECT::SPECIFIC)
                {
                    if (ability::GetAbility(action.select_arg) == nullptr)
                    {
                        canExecute[i] = false;
                    }
                }
                // Other JA selects rely on TP checks; allow for now.
            }
            else if (action.reaction == G_REACTION::MS)
            {
                if (action.select == G_SELECT::SPECIFIC)
                {
                    // No further pre-check available here; assume ok.
                }
            }
            else if (action.reaction == G_REACTION::RATTACK)
            {
                // Always available
            }
        }

        // If none of the actions are executable, skip this gambit
        bool anyExecutable = std::ranges::any_of(canExecute, [](bool v)
                                                 {
                                                     return v;
                                                 });
        if (!anyExecutable)
        {
            continue;
        }

        // Execute actions that passed the pre-checks. Use resolvedSpells for spells where available.
        bool executedAnyAction = false;
        for (size_t i = 0; i < gambit.actions.size(); ++i)
        {
            if (!canExecute[i])
            {
                continue;
            }

            const auto& action           = gambit.actions[i];
            uint32      resolvedActionId = action.select_arg;
            if (action.reaction == G_REACTION::MA && resolvedSpells[i].has_value())
            {
                resolvedActionId = static_cast<uint32>(resolvedSpells[i].value());
            }

            POwner->SetLocalVar("MochiTrustGambitTargetSelector", static_cast<uint16>(gambit.target_selector));
            POwner->SetLocalVar("MochiTrustGambitReaction", static_cast<uint16>(action.reaction));
            POwner->SetLocalVar("MochiTrustGambitSelect", static_cast<uint16>(action.select));
            POwner->SetLocalVar("MochiTrustGambitSelectArg", action.select_arg);
            POwner->SetLocalVar("MochiTrustGambitResolvedId", resolvedActionId);
            POwner->SetLocalVar("MochiTrustGambitTargetTargId", target ? target->targid : 0);
            break;
        }

        for (size_t i = 0; i < gambit.actions.size(); ++i)
        {
            if (!canExecute[i])
            {
                continue;
            }

            const auto& action = gambit.actions[i];
            if (friendlyOnly)
            {
                if (action.reaction == G_REACTION::JA)
                {
                    const auto* ability = ability::GetAbility(action.select_arg);
                    if (action.select != G_SELECT::SPECIFIC || !ability || (ability->getValidTarget() & TARGET_ENEMY))
                    {
                        continue;
                    }
                }
                else if (action.reaction == G_REACTION::MS)
                {
                    const auto* skill = battleutils::GetMobSkill(action.select_arg);
                    if (action.select != G_SELECT::SPECIFIC || !skill || skill->getValidTargets() != TARGET_SELF)
                    {
                        continue;
                    }
                }
                else if (action.reaction != G_REACTION::MA)
                {
                    continue;
                }
            }
            if (raiseRecoveryOnly)
            {
                auto* recoverySpell = resolvedSpells[i].has_value() ? spell::GetSpell(resolvedSpells[i].value()) : nullptr;
                if (action.reaction != G_REACTION::MA || !recoverySpell || !recoverySpell->isRaise())
                {
                    continue;
                }
            }

            if (action.reaction == G_REACTION::RATTACK)
            {
                controller->RangedAttack(target->entityId());
                executedAnyAction = true;
            }
            else if (action.reaction == G_REACTION::MA)
            {
                // Use the pre resolved spell if present, otherwise fall back
                if (resolvedSpells[i].has_value())
                {
                    const bool started = action.select == G_SELECT::VAL_BANISHGA
                                             ? controller->CastValaineralBanishga(target->entityId())
                                             : controller->Cast(target->entityId(), resolvedSpells[i].value());
                    executedAnyAction  = !requireStarted || started;
                }
                else
                {
                    // Fallback to original, keeps existing behavior for selection
                    if (action.select == G_SELECT::SPECIFIC)
                    {
                        auto spell_id = POwner->SpellContainer->GetAvailable(static_cast<SpellID>(action.select_arg));
                        if (spell_id.has_value())
                        {
                            controller->Cast(target->entityId(), spell_id.value());
                            executedAnyAction = true;
                        }
                    }
                    else if (action.select == G_SELECT::HIGHEST)
                    {
                        auto spell_id = POwner->SpellContainer->GetBestAvailable(static_cast<SPELLFAMILY>(action.select_arg));
                        if (spell_id.has_value())
                        {
                            controller->Cast(target->entityId(), spell_id.value());
                            executedAnyAction = true;
                        }
                    }
                    else if (action.select == G_SELECT::BEST_INDI)
                    {
                        auto* PMaster = POwner->PMaster && POwner->PMaster->objtype == TYPE_PC ? static_cast<CCharEntity*>(POwner->PMaster) : nullptr;
                        if (!PMaster)
                        {
                            continue;
                        }

                        auto spell_id = POwner->SpellContainer->GetBestIndiSpell(PMaster);
                        if (spell_id.has_value())
                        {
                            controller->Cast(target->entityId(), spell_id.value());
                            executedAnyAction = true;
                        }
                    }
                    else if (action.select == G_SELECT::ENTRUSTED)
                    {
                        auto* PMaster  = static_cast<CCharEntity*>(POwner->PMaster);
                        auto  spell_id = POwner->SpellContainer->GetBestEntrustedSpell(PMaster);
                        target         = PMaster;
                        if (spell_id.has_value())
                        {
                            controller->Cast(target->entityId(), spell_id.value());
                            executedAnyAction = true;
                        }
                    }
                    else if (action.select == G_SELECT::BEST_AGAINST_TARGET)
                    {
                        auto spell_to_cast = static_cast<SpellID>(action.select_arg);
                        auto spell_id      = POwner->SpellContainer->GetBestAgainstTargetWeakness(target, spell_to_cast);
                        if (spell_id.has_value())
                        {
                            controller->Cast(target->entityId(), spell_id.value());
                            executedAnyAction = true;
                        }
                    }
                    else if (action.select == G_SELECT::DEF_BAR_ELEMENT)
                    {
                        auto maybeSpellId = POwner->SpellContainer->GetAvailable(SpellID::Barfire);
                        auto element      = POwner->GetLocalVar("[Gambit]CastElement");

                        if (element != 0)
                        {
                            switch (element)
                            {
                                case ELEMENT_FIRE:
                                    maybeSpellId = SpellID::Barfire;
                                    break;
                                case ELEMENT_ICE:
                                    maybeSpellId = SpellID::Barblizzard;
                                    break;
                                case ELEMENT_WIND:
                                    maybeSpellId = SpellID::Baraero;
                                    break;
                                case ELEMENT_EARTH:
                                    maybeSpellId = SpellID::Barstone;
                                    break;
                                case ELEMENT_THUNDER:
                                    maybeSpellId = SpellID::Barthunder;
                                    break;
                                case ELEMENT_WATER:
                                    maybeSpellId = SpellID::Barwater;
                                    break;
                                default:
                                    break;
                            }

                            if (maybeSpellId.has_value())
                            {
                                controller->Cast(target->entityId(), maybeSpellId.value());
                                executedAnyAction = true;
                            }
                        }
                    }
                    else if (action.select == G_SELECT::STORM_DAY)
                    {
                        auto spell_id = POwner->SpellContainer->GetStormDay();
                        if (spell_id.has_value())
                        {
                            controller->Cast(target->entityId(), spell_id.value());
                            executedAnyAction = true;
                        }
                    }
                    else if (action.select == G_SELECT::HELIX_DAY)
                    {
                        auto spell_id = POwner->SpellContainer->GetHelixDay();
                        if (spell_id.has_value())
                        {
                            controller->Cast(target->entityId(), spell_id.value());
                            executedAnyAction = true;
                        }
                    }
                    else if (action.select == G_SELECT::EN_MOB_WEAKNESS)
                    {
                        CBattleEntity* battleTarget = POwner->GetBattleTarget();
                        auto           spell_id     = POwner->SpellContainer->EnSpellAgainstTargetWeakness(battleTarget);
                        if (spell_id.has_value())
                        {
                            controller->Cast(POwner->entityId(), spell_id.value());
                            executedAnyAction = true;
                        }
                    }
                    else if (action.select == G_SELECT::STORM_MOB_WEAKNESS)
                    {
                        auto spell_id = POwner->SpellContainer->StormDayAgainstTargetWeakness(target);
                        if (spell_id.has_value())
                        {
                            controller->Cast(POwner->entityId(), spell_id.value());
                            executedAnyAction = true;
                        }
                    }
                    else if (action.select == G_SELECT::HELIX_MOB_WEAKNESS)
                    {
                        auto spell_id = POwner->SpellContainer->StormDayAgainstTargetWeakness(target);
                        if (spell_id.has_value())
                        {
                            controller->Cast(target->entityId(), spell_id.value());
                            executedAnyAction = true;
                        }
                    }
                    else if (action.select == G_SELECT::RANDOM)
                    {
                        auto spell_id = POwner->SpellContainer->GetSpell();
                        if (spell_id.has_value())
                        {
                            controller->Cast(target->entityId(), spell_id.value());
                            executedAnyAction = true;
                        }
                    }
                    else if (action.select == G_SELECT::MB_ELEMENT)
                    {
                        CStatusEffect* PSCEffect = target->StatusEffectContainer->GetStatusEffect(xi::StatusEffect::Skillchain, 0);

                        if (PSCEffect == nullptr)
                        {
                            ShowError("G_SELECT::MB_ELEMENT: PSCEffect was null.");
                            co_return;
                        }

                        std::list<SKILLCHAIN_ELEMENT> resonanceProperties;
                        if (uint16 power = PSCEffect->GetPower())
                        {
                            resonanceProperties.emplace_back((SKILLCHAIN_ELEMENT)(power & 0xF));
                            resonanceProperties.emplace_back((SKILLCHAIN_ELEMENT)(power >> 4 & 0xF));
                            resonanceProperties.emplace_back((SKILLCHAIN_ELEMENT)(power >> 8));
                        }

                        Maybe<SpellID> spell_id;
                        for (auto& resonance_element : resonanceProperties)
                        {
                            for (auto& chain_element : battleutils::GetSkillchainMagicElement(resonance_element))
                            {
                                // NOTE: Iterating this list in reverse guarantees finding the best match
                                for (size_t ii = POwner->SpellContainer->m_damageList.size(); ii > 0; --ii)
                                {
                                    auto spell         = POwner->SpellContainer->m_damageList[ii - 1];
                                    auto spell_element = spell::GetSpell(spell)->getElement();
                                    if (spell_element == chain_element)
                                    {
                                        spell_id = spell;
                                        break;
                                    }
                                }
                            }
                        }

                        if (spell_id.has_value())
                        {
                            controller->Cast(target->entityId(), spell_id.value());
                            executedAnyAction = true;
                        }
                    }
                }
            }
            else if (action.reaction == G_REACTION::JA)
            {
                auto* PAbility = ability::GetAbility(action.select_arg);
                if (PAbility == nullptr)
                {
                    // If SPECIFIC was validated earlier this shouldn't happen; skip this action.
                    continue;
                }

                auto mLevel = POwner->GetMLevel();

                if (action.select == G_SELECT::HIGHEST_WALTZ)
                {
                    auto currentTP = POwner->health.tp;

                    // clang-format off
                        ABILITY wlist[5] =
                        {
                            ABILITY_CURING_WALTZ_V,
                            ABILITY_CURING_WALTZ_IV,
                            ABILITY_CURING_WALTZ_III,
                            ABILITY_CURING_WALTZ_II,
                            ABILITY_CURING_WALTZ,
                        };
                    // clang-format on

                    for (const auto& waltzId : wlist)
                    {
                        auto* PWaltzAbility = ability::GetAbility(waltzId);
                        if (PWaltzAbility == nullptr)
                        {
                            continue;
                        }

                        auto   waltzLevel = PWaltzAbility->getLevel();
                        uint16 tpCost     = 0;

                        if (mLevel >= waltzLevel)
                        {
                            switch (PWaltzAbility->getID())
                            {
                                case ABILITY_CURING_WALTZ_V:
                                    tpCost = 800;
                                    break;
                                case ABILITY_CURING_WALTZ_IV:
                                    tpCost = 650;
                                    break;
                                case ABILITY_CURING_WALTZ_III:
                                    tpCost = 500;
                                    break;
                                case ABILITY_CURING_WALTZ_II:
                                    tpCost = 350;
                                    break;
                                case ABILITY_CURING_WALTZ:
                                    tpCost = 200;
                                    break;
                                default:
                                    break;
                            }

                            if (tpCost != 0 && currentTP >= tpCost)
                            {
                                PAbility = PWaltzAbility;
                                controller->Ability(target->entityId(), PAbility->getID());
                                executedAnyAction = true;
                            }
                        }
                    }
                }

                if (PAbility->getValidTarget() == TARGET_SELF)
                {
                    target = POwner;
                }
                else if ((PAbility->getValidTarget() & TARGET_ENEMY) || !trustdevelopment::IsEnabled(dynamic_cast<CTrustEntity*>(POwner)))
                {
                    target = POwner->GetBattleTarget();
                }

                if (action.select == G_SELECT::SPECIFIC)
                {
                    if (target != nullptr)
                    {
                        const bool started = controller->Ability(target->entityId(), PAbility->getID());
                        executedAnyAction  = !requireStarted || started;
                    }
                }

                if (action.select == G_SELECT::BEST_SAMBA)
                {
                    auto   currentTP = POwner->health.tp;
                    uint16 tpCost    = 0;

                    if (mLevel >= 5)
                    {
                        if (mLevel > 65)
                        {
                            if (PartyHasHealer())
                            {
                                if (auto* PSambaAbility = ability::GetAbility(ABILITY_HASTE_SAMBA))
                                {
                                    PAbility = PSambaAbility;
                                    tpCost   = 350;
                                }
                            }
                            else
                            {
                                if (auto* PSambaAbility = ability::GetAbility(ABILITY_DRAIN_SAMBA_III))
                                {
                                    PAbility = PSambaAbility;
                                    tpCost   = 400;
                                }
                            }
                        }
                        else if (mLevel < 65 && mLevel > 45)
                        {
                            if (PartyHasHealer())
                            {
                                if (auto* PSambaAbility = ability::GetAbility(ABILITY_HASTE_SAMBA))
                                {
                                    PAbility = PSambaAbility;
                                    tpCost   = 350;
                                }
                            }
                            else
                            {
                                if (auto* PSambaAbility = ability::GetAbility(ABILITY_DRAIN_SAMBA_II))
                                {
                                    PAbility = PSambaAbility;
                                    tpCost   = 250;
                                }
                            }
                        }
                        else if (mLevel < 45 && mLevel > 35)
                        {
                            if (auto* PSambaAbility = ability::GetAbility(ABILITY_DRAIN_SAMBA_II))
                            {
                                PAbility = PSambaAbility;
                                tpCost   = 250;
                            }
                        }
                        else
                        {
                            if (auto* PSambaAbility = ability::GetAbility(ABILITY_DRAIN_SAMBA))
                            {
                                PAbility = PSambaAbility;
                                tpCost   = 100;
                            }
                        }
                    }

                    if (tpCost != 0 && (currentTP >= tpCost))
                    {
                        controller->Ability(target->entityId(), PAbility->getID());
                        executedAnyAction = true;
                    }
                }
                else if (action.select == G_SELECT::RUNE_DAY)
                {
                    uint32 localVarElement = POwner->GetLocalVar("[Gambit]CastElement");
                    uint32 element         = battleutils::GetDayElement();
                    auto   ability         = ABILITY_IGNIS;

                    if (localVarElement > 0)
                    {
                        element = localVarElement;
                    }

                    switch (element)
                    {
                        case ELEMENT_FIRE:
                            ability = ABILITY_UNDA;
                            break;
                        case ELEMENT_ICE:
                            ability = ABILITY_IGNIS;
                            break;
                        case ELEMENT_WIND:
                            ability = ABILITY_GELUS;
                            break;
                        case ELEMENT_EARTH:
                            ability = ABILITY_FLABRA;
                            break;
                        case ELEMENT_THUNDER:
                            ability = ABILITY_TELLUS;
                            break;
                        case ELEMENT_WATER:
                            ability = ABILITY_SULPOR;
                            break;
                        case ELEMENT_LIGHT:
                            ability = ABILITY_TENEBRAE;
                            break;
                        case ELEMENT_DARK:
                            ability = ABILITY_LUX;
                            break;
                        default:
                            ability = ABILITY_IGNIS;
                            break;
                    }
                    controller->Ability(target->entityId(), ability);
                    executedAnyAction = true;
                }
            }
            else if (action.reaction == G_REACTION::MS)
            {
                if (action.select == G_SELECT::SPECIFIC)
                {
                    const bool started = controller->MobSkill(target->entityId(), action.select_arg, std::nullopt);
                    executedAnyAction  = !requireStarted || started;
                }
            }
            else if (action.reaction == G_REACTION::ANIM_STRING)
            {
                static constexpr std::array<const char*, 5> animationList = {
                    "sp00",
                    "sp10",
                    "sp20",
                    "sp30",
                    "sp40"
                };

                if (POwner->loc.zone == nullptr || !POwner->PMaster || POwner->PAI->PathFind->IsFollowingPath())
                {
                    continue;
                }

                if (action.select == G_SELECT::RANDOM_ANIMATION)
                {
                    // action.select_arg is the number of animations to include from the animationList.
                    // Clamp to [1, animationList.size()].
                    size_t usableCount = static_cast<size_t>(action.select_arg);
                    usableCount        = std::clamp<size_t>(usableCount, 1, animationList.size());

                    const auto  randomIndex = xirand::GetRandomNumber<size_t>(0, usableCount);
                    const auto* animString  = animationList[randomIndex];

                    POwner->loc.zone->PushPacket(
                        POwner,
                        CHAR_INRANGE,
                        std::make_unique<GP_SERV_COMMAND_SCHEDULOR>(POwner, target, animString));

                    executedAnyAction = true;
                }
                else if (action.select == G_SELECT::SPECIFIC)
                {
                    size_t animIndex = static_cast<size_t>(action.select_arg);

                    if (animIndex >= animationList.size())
                    {
                        animIndex = xirand::GetRandomNumber<size_t>(0, 3);
                    }

                    const auto* animString = animationList[animIndex];

                    POwner->loc.zone->PushPacket(
                        POwner,
                        CHAR_INRANGE,
                        std::make_unique<GP_SERV_COMMAND_SCHEDULOR>(POwner, target, animString));

                    executedAnyAction = true;
                }
            }
        }

        // If we executed any action and the gambit has a retry_delay, set last_used
        if (executedAnyAction && gambit.retry_delay != 0)
        {
            gambit.last_used = tick;
        }
        if (requireStarted && executedAnyAction)
        {
            co_return;
        }
    }

    if (!raiseRecoveryOnly && !friendlyOnly && prioritizeGambits && POwner->health.tp >= 1000)
    {
        TryTrustSkill();
    }

    co_return;
}

auto CGambitsContainer::CheckTrigger(const CBattleEntity* triggerTarget, const Gambit_t& gambit, size_t predicateGroupIndex, PredicateGroup_t& predicateGroup) -> bool
{
    TracyZoneScoped;

    if (triggerTarget == nullptr)
    {
        return false;
    }

    auto*             controller = static_cast<CTrustController*>(POwner->PAI->GetController());
    std::vector<bool> predicateResults;

    // Iterate and collect results from all predicates in the group
    for (size_t predicateIndex = 0; predicateIndex < predicateGroup.predicates.size(); ++predicateIndex)
    {
        auto& predicate = predicateGroup.predicates[predicateIndex];
        switch (predicate.condition)
        {
            case G_CONDITION::ALWAYS:
            {
                predicateResults.push_back(true);
                continue;
            }
            case G_CONDITION::HPP_LT:
            {
                predicateResults.push_back(triggerTarget->GetHPP() < predicate.condition_arg);
                continue;
            }
            case G_CONDITION::HPP_GTE:
            {
                predicateResults.push_back(triggerTarget->GetHPP() >= predicate.condition_arg);
                continue;
            }
            case G_CONDITION::MPP_LT:
            {
                predicateResults.push_back(triggerTarget->GetMPP() < predicate.condition_arg);
                continue;
            }
            case G_CONDITION::MPP_GTE:
            {
                predicateResults.push_back(triggerTarget->GetMPP() >= predicate.condition_arg);
                continue;
            }
            case G_CONDITION::CASTER_HPP_LT:
            {
                predicateResults.push_back(POwner->GetHPP() < predicate.condition_arg);
                continue;
            }
            case G_CONDITION::CASTER_HPP_GTE:
            {
                predicateResults.push_back(POwner->GetHPP() >= predicate.condition_arg);
                continue;
            }
            case G_CONDITION::CASTER_MPP_LT:
            {
                predicateResults.push_back(POwner->GetMPP() < predicate.condition_arg);
                continue;
            }
            case G_CONDITION::CASTER_MPP_GTE:
            {
                predicateResults.push_back(POwner->GetMPP() >= predicate.condition_arg);
                continue;
            }
            case G_CONDITION::CASTER_STATUS:
            {
                predicateResults.push_back(POwner->StatusEffectContainer->HasStatusEffect(static_cast<xi::StatusEffect>(predicate.condition_arg)));
                continue;
            }
            case G_CONDITION::CASTER_NOT_STATUS:
            {
                predicateResults.push_back(!POwner->StatusEffectContainer->HasStatusEffect(static_cast<xi::StatusEffect>(predicate.condition_arg)));
                continue;
            }
            case G_CONDITION::CASTER_STATUS_MISSING_OR_EXPIRING:
            {
                predicateResults.push_back(StatusMissingOrExpiring(POwner, static_cast<xi::StatusEffect>(predicate.condition_arg)));
                continue;
            }
            case G_CONDITION::CASTER_STATUS_FLAG:
            {
                predicateResults.push_back(POwner->StatusEffectContainer->HasStatusEffectByFlag(static_cast<xi::StatusEffectFlag>(predicate.condition_arg)));
                continue;
            }
            case G_CONDITION::CASTER_TP_LT:
            {
                predicateResults.push_back(POwner->health.tp < static_cast<int16>(predicate.condition_arg));
                continue;
            }
            case G_CONDITION::TP_LT:
            {
                predicateResults.push_back(triggerTarget->health.tp < (int16)predicate.condition_arg);
                continue;
            }
            case G_CONDITION::TP_GTE:
            {
                predicateResults.push_back(triggerTarget->health.tp >= (int16)predicate.condition_arg);
                continue;
            }
            case G_CONDITION::STATUS:
            {
                predicateResults.push_back(triggerTarget->StatusEffectContainer->HasStatusEffect(static_cast<xi::StatusEffect>(predicate.condition_arg)));
                continue;
            }
            case G_CONDITION::NOT_STATUS:
            {
                predicateResults.push_back(!triggerTarget->StatusEffectContainer->HasStatusEffect(static_cast<xi::StatusEffect>(predicate.condition_arg)));
                continue;
            }
            case G_CONDITION::STATUS_MISSING_OR_EXPIRING:
            {
                predicateResults.push_back(StatusMissingOrExpiring(triggerTarget, static_cast<xi::StatusEffect>(predicate.condition_arg)));
                continue;
            }
            case G_CONDITION::TIMER:
            {
                if (predicate.condition_arg == 0)
                {
                    predicateResults.push_back(true);
                    continue;
                }

                const auto key      = fmt::format("{}:{}:{}", gambit.identifier, predicateGroupIndex, predicateIndex);
                const auto interval = std::chrono::seconds(predicate.condition_arg);
                const auto now      = timer::now();

                auto [it, inserted] = m_timerConditionLastTrigger.try_emplace(key, now);

                if (inserted)
                {
                    // first evaluation is true, then gated by interval
                    predicateResults.push_back(true);
                }
                else if (now - it->second >= interval)
                {
                    it->second = now;
                    predicateResults.push_back(true);
                }
                else
                {
                    predicateResults.push_back(false);
                }
                continue;
            }
            case G_CONDITION::JA_ON_COOLDOWN:
            {
                auto* PAbility = ability::GetAbility(static_cast<ABILITY>(predicate.condition_arg));
                if (PAbility)
                {
                    if (trustdevelopment::IsEnabled(dynamic_cast<CTrustEntity*>(POwner)))
                    {
                        predicateResults.push_back(POwner->PRecastContainer->HasRecast(RECAST_ABILITY, PAbility->getRecastId(), 0s));
                    }
                    else
                    {
                        predicateResults.push_back(PAbility->getRecastTime() > 0s);
                    }
                }
                else
                {
                    predicateResults.push_back(false);
                }
                continue;
            }
            case G_CONDITION::LVL_LT:
            {
                predicateResults.push_back(triggerTarget->GetMLevel() < predicate.condition_arg);
                continue;
            }
            case G_CONDITION::LVL_GTE:
            {
                predicateResults.push_back(triggerTarget->GetMLevel() >= predicate.condition_arg);
                continue;
            }
            case G_CONDITION::HAS_RUNES:
            {
                bool hasRunes = !triggerTarget->StatusEffectContainer->GetAllRuneEffects().empty();
                predicateResults.push_back(hasRunes);
                continue;
            }
            case G_CONDITION::NO_MAX_RUNE:
            {
                auto maxRuneEffect = 1;
                bool canUseRunes   = true;

                if (POwner->GetMJob() == xi::Job::RUN)
                {
                    if (POwner->GetMLevel() >= 65)
                    {
                        maxRuneEffect = 3;
                    }
                    else if (POwner->GetMLevel() >= 35)
                    {
                        maxRuneEffect = 2;
                    }
                }

                if (triggerTarget->StatusEffectContainer->GetAllRuneEffects().size() >= maxRuneEffect)
                {
                    canUseRunes = false;
                }

                predicateResults.push_back(canUseRunes);
                continue;
            }
            case G_CONDITION::NO_SAMBA:
            {
                bool noSamba = true;
                if (triggerTarget->StatusEffectContainer->HasStatusEffect(xi::StatusEffect::DrainSamba) ||
                    triggerTarget->StatusEffectContainer->HasStatusEffect(xi::StatusEffect::HasteSamba))
                {
                    noSamba = false;
                }
                predicateResults.push_back(noSamba);
                continue;
            }
            case G_CONDITION::NO_STORM:
            {
                bool noStorm = true;
                // clang-format off
                    if (triggerTarget->StatusEffectContainer->HasStatusEffect(
                    {
                        xi::StatusEffect::Firestorm,
                        xi::StatusEffect::Hailstorm,
                        xi::StatusEffect::Windstorm,
                        xi::StatusEffect::Sandstorm,
                        xi::StatusEffect::Thunderstorm,
                        xi::StatusEffect::Rainstorm,
                        xi::StatusEffect::Aurorastorm,
                        xi::StatusEffect::Voidstorm,
                        xi::StatusEffect::FirestormIi,
                        xi::StatusEffect::HailstormIi,
                        xi::StatusEffect::WindstormIi,
                        xi::StatusEffect::SandstormIi,
                        xi::StatusEffect::ThunderstormIi,
                        xi::StatusEffect::RainstormIi,
                        xi::StatusEffect::AurorastormIi,
                        xi::StatusEffect::VoidstormIi,
                    }))
                    {
                        noStorm = false;
                    }
                // clang-format on
                predicateResults.push_back(noStorm);
                continue;
            }
            case G_CONDITION::PT_HAS_TANK:
            {
                predicateResults.push_back(PartyHasTank());
                continue;
            }
            case G_CONDITION::NOT_PT_HAS_TANK:
            {
                predicateResults.push_back(!PartyHasTank());
                continue;
            }
            case G_CONDITION::STATUS_FLAG:
            {
                predicateResults.push_back(triggerTarget->StatusEffectContainer->HasStatusEffectByFlag(static_cast<xi::StatusEffectFlag>(predicate.condition_arg)));
                continue;
            }
            case G_CONDITION::HAS_TOP_ENMITY:
            {
                predicateResults.push_back((controller->GetTopEnmity()) ? controller->GetTopEnmity()->targid == POwner->targid : false);
                continue;
            }
            case G_CONDITION::NOT_HAS_TOP_ENMITY:
            {
                predicateResults.push_back((controller->GetTopEnmity()) ? controller->GetTopEnmity()->targid != POwner->targid : false);
                continue;
            }
            case G_CONDITION::SC_AVAILABLE:
            {
                auto* PSCEffect = triggerTarget->StatusEffectContainer->GetStatusEffect(xi::StatusEffect::Skillchain);
                predicateResults.push_back(PSCEffect && PSCEffect->GetStartTime() + 3s < timer::now() && PSCEffect->GetTier() == 0);
                continue;
            }
            case G_CONDITION::NOT_SC_AVAILABLE:
            {
                auto* PSCEffect = triggerTarget->StatusEffectContainer->GetStatusEffect(xi::StatusEffect::Skillchain);
                predicateResults.push_back(PSCEffect == nullptr);
                continue;
            }
            case G_CONDITION::MB_AVAILABLE:
            {
                auto* PSCEffect = triggerTarget->StatusEffectContainer->GetStatusEffect(xi::StatusEffect::Skillchain);
                predicateResults.push_back(PSCEffect && PSCEffect->GetStartTime() + 3s < timer::now() && PSCEffect->GetTier() > 0);
                continue;
            }
            case G_CONDITION::MB_ELEMENT_AVAILABLE:
            {
                const auto* effect = triggerTarget->StatusEffectContainer->GetStatusEffect(xi::StatusEffect::Skillchain);
                if (!effect || effect->GetTier() == 0 || effect->GetStartTime() + effect->GetDuration() < timer::now() + 2s)
                {
                    predicateResults.push_back(false);
                    continue;
                }
                const auto elements = battleutils::GetSkillchainMagicElement(static_cast<SKILLCHAIN_ELEMENT>(effect->GetPower()));
                predicateResults.push_back(std::ranges::find(elements, static_cast<ELEMENT>(predicate.condition_arg)) != elements.end());
                continue;
            }
            case G_CONDITION::IROHA_RECOVERY:
            case G_CONDITION::PARTY_DEFENSE_MISSING:
            {
                const auto  defense       = static_cast<xi::StatusEffect>(predicate.condition_arg);
                const bool  recovery      = predicate.condition == G_CONDITION::IROHA_RECOVERY;
                auto*       master        = dynamic_cast<CCharEntity*>(POwner->PMaster);
                auto*       recoverySkill = recovery ? battleutils::GetMobSkill(3738) : nullptr;
                const auto* defenseSpell  = !recovery && defense == xi::StatusEffect::Protect ? spell::GetSpell(SpellID::Protectra_V)
                                            : !recovery && defense == xi::StatusEffect::Shell ? spell::GetSpell(SpellID::Shellra_V)
                                                                                              : nullptr;
                const auto  radius        = recoverySkill ? recoverySkill->getRadius() : defenseSpell ? defenseSpell->getRadius()
                                                                                                      : 0.0f;
                uint8       wounded       = 0;
                bool        needed        = false;
                if (master && radius > 0.0f)
                {
                    master->ForPartyWithTrusts([&](CBattleEntity* member)
                                               {
                                                   if (!member->isAlive() || member->loc.zone != POwner->loc.zone || member->PInstance != POwner->PInstance ||
                                                       member->PBattlefield != POwner->PBattlefield || member->allegiance != POwner->allegiance ||
                                                       member->StatusEffectContainer->GetConfrontationEffect() != POwner->StatusEffectContainer->GetConfrontationEffect() ||
                                                       distance(POwner->loc.p, member->loc.p) > radius)
                                                   {
                                                       return;
                                                   }
                                                   if (recovery && member->GetHPP() <= 75)
                                                   {
                                                       ++wounded;
                                                   }
                                                   needed = needed || (recovery ? member->StatusEffectContainer->IsAsleep() : StatusMissingOrExpiring(member, defense));
                                               });
                }
                predicateResults.push_back(needed || wounded >= 3);
                continue;
            }
            case G_CONDITION::LUNGE_MB_AVAILABLE:
            {
                auto* PSCEffect     = triggerTarget->StatusEffectContainer->GetStatusEffect(xi::StatusEffect::Skillchain);
                bool  maybeUseLunge = false;

                if (PSCEffect && PSCEffect->GetStartTime() + 3s < timer::now() && PSCEffect->GetTier() > 0)
                {
                    SKILLCHAIN_ELEMENT sc = static_cast<SKILLCHAIN_ELEMENT>(PSCEffect->GetPower());

                    if (sc != SC_NONE)
                    {
                        // Only consider tier 3 or 4 skillchains (Light/Dark are tier 3/4)
                        const auto tier = battleutils::GetSkillchainTier(sc);
                        if (tier >= 3)
                        {
                            // Match Light/Dark enums (covers Light, Light II, Darkness, Darkness II)
                            if (sc == SC_LIGHT || sc == SC_LIGHT_II)
                            {
                                if (POwner->StatusEffectContainer->HasStatusEffect(
                                        {
                                            xi::StatusEffect::Lux,
                                            xi::StatusEffect::Ignis,
                                            xi::StatusEffect::Flabra,
                                            xi::StatusEffect::Sulpor,
                                        }))
                                {
                                    maybeUseLunge = true;
                                }
                            }
                            else if (sc == SC_DARKNESS || sc == SC_DARKNESS_II)
                            {
                                if (POwner->StatusEffectContainer->HasStatusEffect(
                                        {
                                            xi::StatusEffect::Tenebrae,
                                            xi::StatusEffect::Tellus,
                                            xi::StatusEffect::Unda,
                                            xi::StatusEffect::Gelus,
                                        }))
                                {
                                    maybeUseLunge = true;
                                }
                            }
                        }
                    }
                }

                predicateResults.push_back(maybeUseLunge);
                continue;
            }
            case G_CONDITION::READYING_WS:
            {
                predicateResults.push_back(triggerTarget->PAI->IsCurrentState<CWeaponSkillState>());
                continue;
            }
            case G_CONDITION::READYING_MS:
            {
                predicateResults.push_back(triggerTarget->PAI->IsCurrentState<CMobSkillState>());
                continue;
            }
            case G_CONDITION::READYING_JA:
            {
                predicateResults.push_back(triggerTarget->PAI->IsCurrentState<CAbilityState>());
                continue;
            }
            case G_CONDITION::CASTING_MA:
            {
                predicateResults.push_back(triggerTarget->PAI->IsCurrentState<CMagicState>());
                continue;
            }
            case G_CONDITION::CASTING_DEBUFF:
            {
                // Check if the target is currently casting a debuff magic spell
                bool isDebuff = false;
                if (triggerTarget->PAI->IsCurrentState<CMagicState>())
                {
                    auto spell = static_cast<CMagicState*>(triggerTarget->PAI->GetCurrentState())->GetSpell();

                    if (spell->isDebuff())
                    {
                        isDebuff = true;
                    }
                }
                predicateResults.push_back(isDebuff);
                continue;
            }
            case G_CONDITION::CASTING_ELE_MA_AOE:
            {
                bool isAOE = false;
                if (triggerTarget->PAI->IsCurrentState<CMagicState>())
                {
                    auto spellElement  = static_cast<CMagicState*>(triggerTarget->PAI->GetCurrentState())->GetSpell()->getElement();
                    auto isElementalMA = spellElement >= ELEMENT_FIRE && spellElement <= ELEMENT_WATER;
                    auto spellAOEType  = static_cast<CMagicState*>(triggerTarget->PAI->GetCurrentState())->GetSpell()->getAOE();
                    if (isElementalMA && spellAOEType == SPELLAOE_RADIAL)
                    {
                        isAOE = true;
                    }
                }
                predicateResults.push_back(isAOE);
                continue;
            }
            case G_CONDITION::CASTING_ELEMENT_MA:
            {
                bool isElementalMA = false;
                if (triggerTarget->PAI->IsCurrentState<CMagicState>())
                {
                    auto spellElement = static_cast<CMagicState*>(triggerTarget->PAI->GetCurrentState())->GetSpell()->getElement();
                    isElementalMA     = spellElement >= ELEMENT_FIRE && spellElement <= ELEMENT_WATER;
                }
                predicateResults.push_back(isElementalMA);
                continue;
            }
            case G_CONDITION::CAST_ELE_MA_SELF:
            {
                bool isElementalMAOnSelf = false;
                if (triggerTarget->PAI->IsCurrentState<CMagicState>())
                {
                    auto spellElement  = static_cast<CMagicState*>(triggerTarget->PAI->GetCurrentState())->GetSpell()->getElement();
                    auto targetID      = static_cast<CMagicState*>(triggerTarget->PAI->GetCurrentState())->target().resolve()->id;
                    bool isElementalMA = spellElement >= ELEMENT_FIRE && spellElement <= ELEMENT_WATER;
                    if (targetID == POwner->id && isElementalMA)
                    {
                        isElementalMAOnSelf = true;
                    }
                }
                predicateResults.push_back(isElementalMAOnSelf);
                continue;
            }
            case G_CONDITION::NEED_ELE_BAREFFECT:
            {
                bool needBarEffect = false;
                if (triggerTarget->PAI->IsCurrentState<CMagicState>())
                {
                    auto spellElement = static_cast<CMagicState*>(triggerTarget->PAI->GetCurrentState())->GetSpell()->getElement();

                    switch (spellElement)
                    {
                        case ELEMENT_FIRE:
                            needBarEffect = !POwner->StatusEffectContainer->HasStatusEffect(xi::StatusEffect::Barfire);
                            break;
                        case ELEMENT_ICE:
                            needBarEffect = !POwner->StatusEffectContainer->HasStatusEffect(xi::StatusEffect::Barblizzard);
                            break;
                        case ELEMENT_WIND:
                            needBarEffect = !POwner->StatusEffectContainer->HasStatusEffect(xi::StatusEffect::Baraero);
                            break;
                        case ELEMENT_EARTH:
                            needBarEffect = !POwner->StatusEffectContainer->HasStatusEffect(xi::StatusEffect::Barstone);
                            break;
                        case ELEMENT_THUNDER:
                            needBarEffect = !POwner->StatusEffectContainer->HasStatusEffect(xi::StatusEffect::Barthunder);
                            break;
                        case ELEMENT_WATER:
                            needBarEffect = !POwner->StatusEffectContainer->HasStatusEffect(xi::StatusEffect::Barwater);
                            break;
                        default:
                            needBarEffect = false;
                            spellElement  = (uint16)battleutils::GetDayElement();
                            break;
                    }
                    POwner->SetLocalVar("[Gambit]CastElement", spellElement);
                }
                predicateResults.push_back(needBarEffect);
                continue;
            }
            case G_CONDITION::IS_ECOSYSTEM:
            {
                predicateResults.push_back(triggerTarget->m_EcoSystem == static_cast<xi::Ecosystem>(predicate.condition_arg));
                continue;
            }
            case G_CONDITION::RANDOM:
            {
                predicateResults.push_back(xirand::GetRandomNumber<uint16>(100) < (int16)predicate.condition_arg);
                continue;
            }
            case G_CONDITION::HP_MISSING:
            {
                predicateResults.push_back((triggerTarget->health.maxhp - triggerTarget->health.hp) >= (int16)predicate.condition_arg);
                continue;
            }
            case G_CONDITION::SUB_ANIMATION:
            {
                predicateResults.push_back(triggerTarget->animationsub == predicate.condition_arg);
                continue;
            }
            case G_CONDITION::COVER_OPPORTUNITY:
            {
                const auto* attacker = dynamic_cast<const CMobEntity*>(POwner->GetBattleTarget());
                predicateResults.push_back(attacker && attacker->GetBattleTarget() == triggerTarget &&
                                           battleutils::HasCoverGeometry(POwner, triggerTarget, attacker));
                continue;
            }
            case G_CONDITION::VAL_URIEL_CHECK:
            {
                bool  canUseUriel = false;
                auto* PMaster     = dynamic_cast<CCharEntity*>(POwner->PMaster);
                auto* PMob        = dynamic_cast<CMobEntity*>(trustdevelopment::IsEnabled(dynamic_cast<CTrustEntity*>(POwner))
                                                                  ? POwner->GetBattleTarget()
                                                              : PMaster ? PMaster->GetBattleTarget()
                                                                        : nullptr);

                if (PMob != nullptr && PMob->PEnmityContainer != nullptr)
                {
                    bool masterHasEnmity         = PMob->PEnmityContainer->HasID(PMaster->id);
                    bool valHasEnmity            = PMob->PEnmityContainer->HasID(POwner->id);
                    bool valHasTopEnmity         = (controller->GetTopEnmity()) ? controller->GetTopEnmity()->targid == POwner->targid : false;
                    bool masterHasOffTargetAggro = false;

                    if (PMaster->PNotorietyContainer != nullptr && PMaster->PNotorietyContainer->hasEnmity())
                    {
                        for (auto it = PMaster->PNotorietyContainer->begin(); it != PMaster->PNotorietyContainer->end(); ++it)
                        {
                            if (masterHasOffTargetAggro)
                            {
                                break;
                            }

                            auto* PZoneMob = dynamic_cast<CMobEntity*>(*it);
                            if (!PZoneMob || !PZoneMob->isAlive())
                            {
                                continue;
                            }

                            if (distance(POwner->loc.p, PZoneMob->loc.p) > 10.0f)
                            {
                                continue;
                            }

                            const bool targetingMaster        = (PZoneMob->battleTarget() == PMaster);
                            const bool isMastersCurrentTarget = (PZoneMob->id == PMob->id);
                            const bool hostile                = (PZoneMob->allegiance != PMaster->allegiance);

                            if (targetingMaster && !isMastersCurrentTarget && hostile)
                            {
                                masterHasOffTargetAggro = true;
                            }
                        }
                    }

                    if ((masterHasEnmity && !valHasTopEnmity) || masterHasOffTargetAggro)
                    {
                        auto   timeNow          = std::chrono::system_clock::now();
                        uint32 lastUrielTime    = POwner->GetLocalVar("[Gambit]LastUrielTime");
                        auto   distanceToTarget = distance(POwner->loc.p, PMob->loc.p);

                        auto lastTimePoint = std::chrono::time_point<std::chrono::system_clock>(std::chrono::seconds(lastUrielTime));
                        auto timeDiff      = timeNow - lastTimePoint;
                        bool longCooldown  = (timeDiff >= std::chrono::seconds(30)); // Standard Cooldown
                        bool shortCooldown = (timeDiff >= std::chrono::seconds(5));  // New Target Cooldown

                        canUseUriel = (distanceToTarget <= 10.0f) &&
                                      ((valHasEnmity && longCooldown) || (!valHasEnmity && shortCooldown) || (masterHasOffTargetAggro && longCooldown));
                    }
                }
                predicateResults.push_back(canUseUriel);
                continue;
            }
            default:
            {
                predicateResults.push_back(false);
            }
        }
    }

    // Evaluate the group of predicates
    switch (predicateGroup.logic)
    {
        case G_LOGIC::AND:
        {
            return std::ranges::all_of(
                predicateResults,
                [](const bool result)
                {
                    return result;
                });
        }
        case G_LOGIC::OR:
        {
            return std::ranges::any_of(
                predicateResults,
                [](const bool result)
                {
                    return result;
                });
        }
        default:
            return false;
    }
}

bool CGambitsContainer::TryTrustSkill()
{
    TracyZoneScoped;

    auto* target = POwner->GetBattleTarget();

    if (!target)
    {
        return false;
    }

    auto checkTPTrigger = [&]() -> bool
    {
        if (POwner->health.tp >= 3000)
        {
            return true;
        } // Go, go, go!

        switch (tp_trigger)
        {
            case G_TP_TRIGGER::ASAP:
            {
                return true;
                break;
            }
            case G_TP_TRIGGER::RANDOM:
            {
                bool result = false;
                // clang-format off
                if (tp_value <= 1000) // If the value provided by the script is missing or too low
                {
                    tp_value = 1000; // Apply the minimum TP Hold Threshold
                }
                if (POwner->health.tp >= tp_value && xirand::GetRandomNumber<uint16>(10000) < tp_value)
                {
                    result = true;
                }
                // clang-format on
                return result;
                break;
            }
            case G_TP_TRIGGER::OPENER:
            {
                bool result = false;
                // clang-format off
                static_cast<CCharEntity*>(POwner->PMaster)->ForPartyWithTrusts([&](CBattleEntity* PMember)
                {
                    if (tp_value <= 1000) // If the value provided by the script is missing or too low
                    {
                        tp_value = 1000; // Apply the minimum TP Hold Threshold
                    }
                    if (PMember->health.tp >= tp_value && PMember != POwner)
                    {
                        result = true;
                    }
                });
                // clang-format on
                return result;
                break;
            }
            case G_TP_TRIGGER::CLOSER: // Hold TP indefinitely to close a SC.
            {
                auto* PSCEffect = target->StatusEffectContainer->GetStatusEffect(xi::StatusEffect::Skillchain);

                // TODO: ...and has a valid WS...

                return PSCEffect && PSCEffect->GetStartTime() + 3s < timer::now() && PSCEffect->GetTier() == 0;
                break;
            }
            case G_TP_TRIGGER::CLOSER_UNTIL_TP: // Will hold TP to close a SC, but WS immediately once specified value is reached.
            {
                if (tp_value <= 1500) // If the value provided by the script is missing or too low
                {
                    tp_value = 1500; // Apply the minimum TP Hold Threshold
                }
                if (POwner->health.tp >= tp_value) // tp_value reached
                {
                    return true; // Time to WS!
                }
                auto* PSCEffect = target->StatusEffectContainer->GetStatusEffect(xi::StatusEffect::Skillchain);

                // TODO: ...and has a valid WS...

                return PSCEffect && PSCEffect->GetStartTime() + 3s < timer::now() && PSCEffect->GetTier() == 0;
                break;
            }
            default:
            {
                return false;
                break;
            }
        }
    };

    Maybe<TrustSkill_t> chosen_skill;
    SKILLCHAIN_ELEMENT  chosen_skillchain = SC_NONE;
    if (checkTPTrigger() && !tp_skills.empty())
    {
        switch (tp_select)
        {
            case G_SELECT::RANDOM:
            {
                auto* PSCEffect = target->StatusEffectContainer->GetStatusEffect(xi::StatusEffect::Skillchain);

                if (!PSCEffect) // Opener, if no skillchain available select a random ws
                {
                    chosen_skill = xirand::GetRandomElement(tp_skills);
                    break;
                }

                // Closer, if a skillchain is available select a random ws that can close it, if multiple are available select the one that creates the best skillchain
                for (auto& skill : tp_skills)
                {
                    std::list<SKILLCHAIN_ELEMENT> resonanceProperties;
                    if (uint16 power = PSCEffect->GetPower())
                    {
                        resonanceProperties.emplace_back((SKILLCHAIN_ELEMENT)(power & 0xF));
                        resonanceProperties.emplace_back((SKILLCHAIN_ELEMENT)(power >> 4 & 0xF));
                        resonanceProperties.emplace_back((SKILLCHAIN_ELEMENT)(power >> 8));
                    }

                    std::list<SKILLCHAIN_ELEMENT> skillProperties;
                    skillProperties.emplace_back((SKILLCHAIN_ELEMENT)skill.primary);
                    skillProperties.emplace_back((SKILLCHAIN_ELEMENT)skill.secondary);
                    skillProperties.emplace_back((SKILLCHAIN_ELEMENT)skill.tertiary);
                    if (SKILLCHAIN_ELEMENT possible_skillchain = battleutils::FormSkillchain(resonanceProperties, skillProperties);
                        possible_skillchain != SC_NONE)
                    {
                        if (possible_skillchain >= chosen_skillchain)
                        {
                            chosen_skill      = skill;
                            chosen_skillchain = possible_skillchain;
                        }
                    }
                }
                break;
            }
            case G_SELECT::HIGHEST: // Form the best possible skillchain
            {
                auto* PSCEffect = target->StatusEffectContainer->GetStatusEffect(xi::StatusEffect::Skillchain);

                // Iroha's instant signatures cannot close before the native minimum, even at capped TP.
                if (PSCEffect && PSCEffect->GetStartTime() + 3s >= timer::now() &&
                    POwner->trustID() == 1018 && trustdevelopment::IsEnabled(POwner))
                {
                    return false;
                }

                if (!PSCEffect) // Opener
                {
                    // TODO: This relies on the skills being passed in in some kind of correct order...
                    // Probably best to do this another way
                    chosen_skill = tp_skills.at(tp_skills.size() - 1);
                    break;
                }

                // Closer
                for (auto& skill : tp_skills)
                {
                    std::list<SKILLCHAIN_ELEMENT> resonanceProperties;
                    if (uint16 power = PSCEffect->GetPower())
                    {
                        resonanceProperties.emplace_back((SKILLCHAIN_ELEMENT)(power & 0xF));
                        resonanceProperties.emplace_back((SKILLCHAIN_ELEMENT)(power >> 4 & 0xF));
                        resonanceProperties.emplace_back((SKILLCHAIN_ELEMENT)(power >> 8));
                    }

                    std::list<SKILLCHAIN_ELEMENT> skillProperties;
                    skillProperties.emplace_back((SKILLCHAIN_ELEMENT)skill.primary);
                    skillProperties.emplace_back((SKILLCHAIN_ELEMENT)skill.secondary);
                    skillProperties.emplace_back((SKILLCHAIN_ELEMENT)skill.tertiary);
                    if (SKILLCHAIN_ELEMENT possible_skillchain = battleutils::FormSkillchain(resonanceProperties, skillProperties);
                        possible_skillchain != SC_NONE)
                    {
                        if (possible_skillchain >= chosen_skillchain)
                        {
                            chosen_skill      = skill;
                            chosen_skillchain = possible_skillchain;
                        }
                    }
                }
                break;
            }
            case G_SELECT::SPECIAL_AYAME:
            {
                auto* PMaster                = static_cast<CCharEntity*>(POwner->PMaster);
                auto* PMasterController      = static_cast<CPlayerController*>(PMaster->PAI->GetController());
                auto* PMasterLastWeaponSkill = PMasterController->getLastWeaponSkill();

                if (PMasterLastWeaponSkill != nullptr)
                {
                    for (auto& skill : tp_skills)
                    {
                        std::list<SKILLCHAIN_ELEMENT> resonanceProperties;
                        resonanceProperties.emplace_back((SKILLCHAIN_ELEMENT)skill.primary);
                        resonanceProperties.emplace_back((SKILLCHAIN_ELEMENT)skill.secondary);
                        resonanceProperties.emplace_back((SKILLCHAIN_ELEMENT)skill.tertiary);

                        std::list<SKILLCHAIN_ELEMENT> skillProperties;
                        skillProperties.emplace_back((SKILLCHAIN_ELEMENT)PMasterLastWeaponSkill->getPrimarySkillchain());
                        skillProperties.emplace_back((SKILLCHAIN_ELEMENT)PMasterLastWeaponSkill->getSecondarySkillchain());
                        skillProperties.emplace_back((SKILLCHAIN_ELEMENT)PMasterLastWeaponSkill->getTertiarySkillchain());
                        if (SKILLCHAIN_ELEMENT possible_skillchain = battleutils::FormSkillchain(resonanceProperties, skillProperties);
                            possible_skillchain != SC_NONE)
                        {
                            if (possible_skillchain >= chosen_skillchain)
                            {
                                chosen_skill      = skill;
                                chosen_skillchain = possible_skillchain;
                            }
                        }
                    }
                }
                else
                {
                    chosen_skill = tp_skills.at(tp_skills.size() - 1);
                }

                break;
            }
            case G_SELECT::SPECIAL_AUGUST:
            {
                static const uint32                     NO_QUARTER  = 3658;
                static const std::unordered_set<uint32> daybreak_ws = { 3656, 3657 };
                static const std::unordered_set<uint32> regular_ws  = { 3653, 3654, 3655 };

                bool   maybeDaybreakActive = POwner->animationsub == 5; // Daybreak active is sub animation 5, retail does the same thing.
                uint32 lastSkillUsed       = POwner->GetLocalVar("[Gambit]LastDaybreakSkill");

                std::vector<TrustSkill_t> candidates;

                if (maybeDaybreakActive)
                {
                    // Only trigger No Quarter if the last skill used was ACTUALLY a Daybreak opener
                    if (daybreak_ws.contains(lastSkillUsed))
                    {
                        for (const auto& tskill : tp_skills)
                        {
                            if (tskill.skill_id == NO_QUARTER)
                            {
                                chosen_skill = tskill;
                                break;
                            }
                        }
                    }

                    // If we didn't pick No Quarter (either lastSkill was 0 or a regular skill)
                    if (!chosen_skill)
                    {
                        for (const auto& tskill : tp_skills)
                        {
                            if (daybreak_ws.contains(tskill.skill_id))
                            {
                                candidates.push_back(tskill);
                            }
                        }
                    }
                }
                else
                {
                    // Normal state: use standard rotation
                    for (const auto& tskill : tp_skills)
                    {
                        if (regular_ws.contains(tskill.skill_id))
                        {
                            candidates.push_back(tskill);
                        }
                    }
                    // Clear the localVar so the next Daybreak starts fresh
                    if (lastSkillUsed != 0)
                    {
                        POwner->SetLocalVar("[Gambit]LastDaybreakSkill", 0);
                    }
                }

                if (!candidates.empty() && !chosen_skill)
                {
                    chosen_skill = xirand::GetRandomElement(candidates);
                }

                // Only update the localVar if actually picked a skill
                applyTo(chosen_skill, [&](const TrustSkill_t& skill)
                        {
                            POwner->SetLocalVar("[Gambit]LastDaybreakSkill", skill.skill_id);
                        });

                break;
            }
            default:
            {
                break;
            }
        }
    }

    if (chosen_skill)
    {
        auto* controller = static_cast<CTrustController*>(POwner->PAI->GetController());
        if (chosen_skill->skill_type == G_REACTION::WS)
        {
            CWeaponSkill* PWeaponSkill = battleutils::GetWeaponSkill(chosen_skill->skill_id);
            if (PWeaponSkill == nullptr)
            {
                ShowError("G_REACTION::WS: PWeaponSkill was null.");
                return false;
            }

            if (chosen_skill->valid_targets & TARGET_SELF)
            {
                target = POwner;
            }
            else
            {
                target = POwner->GetBattleTarget();
            }
            auto skipReason = IsValidTrustTpSkillTarget(POwner, target, chosen_skill->skill_id);
            if (skipReason != TrustTpSkillSkipReason::None)
            {
                SetTrustTpSkillSkip(POwner, skipReason, chosen_skill->skill_id, target);
                return false;
            }

            POwner->SetLocalVar("MochiTrustGambitTargetSelector", static_cast<uint16>(chosen_skill->valid_targets & TARGET_SELF ? G_TARGET::SELF : G_TARGET::TARGET));
            POwner->SetLocalVar("MochiTrustGambitReaction", static_cast<uint16>(chosen_skill->skill_type));
            POwner->SetLocalVar("MochiTrustGambitSelect", static_cast<uint16>(G_SELECT::SPECIFIC));
            POwner->SetLocalVar("MochiTrustGambitSelectArg", chosen_skill->skill_id);
            POwner->SetLocalVar("MochiTrustGambitResolvedId", chosen_skill->skill_id);
            POwner->SetLocalVar("MochiTrustGambitTargetTargId", target ? target->targid : 0);
            SetTrustTpSkillSkip(POwner, TrustTpSkillSkipReason::None);
            controller->WeaponSkill(target->entityId(), PWeaponSkill->getID());
        }
        else // Mobskill
        {
            if (chosen_skill->valid_targets & TARGET_SELF || chosen_skill->valid_targets & TARGET_PLAYER_PARTY)
            {
                target = POwner;
            }
            else
            {
                target = POwner->GetBattleTarget();
            }
            auto skipReason = IsValidTrustTpSkillTarget(POwner, target, chosen_skill->skill_id);
            if (skipReason != TrustTpSkillSkipReason::None)
            {
                SetTrustTpSkillSkip(POwner, skipReason, chosen_skill->skill_id, target);
                return false;
            }

            POwner->SetLocalVar("MochiTrustGambitTargetSelector", static_cast<uint16>((chosen_skill->valid_targets & TARGET_SELF || chosen_skill->valid_targets & TARGET_PLAYER_PARTY) ? G_TARGET::SELF : G_TARGET::TARGET));
            POwner->SetLocalVar("MochiTrustGambitReaction", static_cast<uint16>(chosen_skill->skill_type));
            POwner->SetLocalVar("MochiTrustGambitSelect", static_cast<uint16>(G_SELECT::SPECIFIC));
            POwner->SetLocalVar("MochiTrustGambitSelectArg", chosen_skill->skill_id);
            POwner->SetLocalVar("MochiTrustGambitResolvedId", chosen_skill->skill_id);
            POwner->SetLocalVar("MochiTrustGambitTargetTargId", target ? target->targid : 0);
            SetTrustTpSkillSkip(POwner, TrustTpSkillSkipReason::None);
            controller->MobSkill(target->entityId(), chosen_skill->skill_id, std::nullopt);
        }
        return true;
    }
    return false;
}

// currently only used for Uka Totlihn to determin what samba to use.
bool CGambitsContainer::PartyHasHealer()
{
    bool hasHealer = false;
    // clang-format off
        static_cast<CCharEntity*>(POwner->PMaster)->ForPartyWithTrusts([&](CBattleEntity* PMember)
        {
            auto jobType = PMember->GetMJob();

            if (jobType == xi::Job::WHM || jobType == xi::Job::RDM || jobType == xi::Job::PLD || jobType == xi::Job::SCH)
            {
                hasHealer = true;
            }
        });
    // clang-format on
    return hasHealer;
}

// used to check for tanks in party (Volker, AA Hume)
bool CGambitsContainer::PartyHasTank()
{
    bool hasTank = false;
    // clang-format off
        static_cast<CCharEntity*>(POwner->PMaster)->ForPartyWithTrusts([&](CBattleEntity* PMember)
        {
            auto jobType = PMember->GetMJob();

            if (jobType == xi::Job::NIN || jobType == xi::Job::PLD || jobType == xi::Job::RUN)
            {
                hasTank = true;
            }
        });
    // clang-format on
    return hasTank;
}

} // namespace gambits
