# Trust job99 catalogs

Mochirii's two developed Trust profiles are **Valaineral PLD99/WAR99** and
**Iroha II SAM99/WHM99**. Valaineral leads with Paladin tanking and uses
Warrior actions to support enmity and mitigation. Iroha II leads with Samurai
weapon skills and skillchains. Her White Mage actions take priority when the
party needs urgent healing, cleansing or revival.

Each profile has its own opt-in setting, `main.TRUST_JOB99_VALAINERAL` or
`main.TRUST_JOB99_IROHA_II`. The shipped defaults are off. The developed
profiles give both jobs level-99 main-job action privileges, selected legal
merits and eligible rank-20 job-point effects as a Mochirii extension. Actions still require the
appropriate modeled weapon, resources, stance, recast, target and range.
Valaineral retains his sword, shield and Uriel Blade. Iroha II models a
two-handed polearm and retains her signature Flare II.

Native stat scaling follows the summon level below 99. At 99, the existing
weighted item-level calculation feeds a separate stat level capped at 119.
Action levels remain 99, and the native skill table caps at 99. Shield Barrier
uses the approved modeled +130 DEF contribution to eligible Protect at stat
level 119. Other stat levels remain open for retail measurement.
[Square Enix Trust scaling and roles](https://we-are-vanadiel.finalfantasyxi.com/post/?id=922&lang=en) ·
[Valaineral update](https://forum.square-enix.com/ffxi/threads/58672) ·
[Iroha II polearm update](https://forum.square-enix.com/ffxi/threads/64115) ·
[Job-point gifts](https://forum.square-enix.com/ffxi/threads/45366)

## Historical source inventories

The [Valaineral](valaineral.json) and [Iroha II](iroha_ii.json) catalogs
preserve the October 28, 2026 source audit at
`02c7f2f7729161b1fd3e9588bc28f7c1c652b02a`. The JSON entries retain their
source pins, evidence class, prerequisites and candidate status as of that
audit. Activation, placeholder and test status fields within the JSON describe
that snapshot. Read the current implementation for action admission and the
verification checklist below for later evidence.

## How the developed Trusts choose actions

- **Valaineral** prioritizes Invincible or Intervene when endangered, Cover
  for a threatened ally in valid geometry, and Shield Bash or Fealty when
  the enemy prepares an eligible action. Provoke and Flash support enmity.
  Defensive buffs, cures and waking sleeping allies take precedence over
  optional Warrior offense. Berserk and Aggressor require off-tank conditions.
- **Iroha II** prioritizes urgent healing, waking and cleansing before
  Samurai actions. Hasso supports offense, while Seigan and Third Eye
  respond to active tanking. She uses polearm skillchains and reserves Flare II
  for a compatible fire burst. Protectra, Shellra, Reraise and Auspice upkeep
  require sufficient MP and a missing or expiring effect where applicable.
- **Conditional access.** Both profiles keep eligible actions outside their
  autonomous rotations. The native action gates still apply. Travel is a
  summoner request. Passive traits apply through the native trait path, and
  weapon-specific skills require the appropriate modeled weapon.

## Verification checklist

- [x] **Accepted baseline.** Signed [PR 91](https://github.com/xartaiusx/XI-Server/pull/91)
  at `bc25998c16d0c1f93308c90d255cdb75a06599f9` qualified native actions
  on Linux, macOS and Windows Debug and passed CodeQL. Live play on that build
  verified Iroha II's Asylum and Auspice effects. Earlier accepted releases
  recorded ordinary engagement, both roles and revival in three-member play.
- [x] **Divine Caress component.** Isolated native tests verified the
  220-second one-use ward for a matching ailment after a successful native
  cleanse, including an eligible secondary AoE recipient. Tests also covered
  failed Cursna, a hostile mob skill's packet result, and the conditional
  Blindna AI sequence. [Duration update](https://forum.square-enix.com/ffxi/threads/11231) ·
  [AoE recipient clarification](https://forum.square-enix.com/ffxi/threads/21525-%E5%A5%B3%E7%A5%9E%E3%81%AE%E6%84%9B%E6%92%AB%E3%82%92%E8%AA%BF%E6%95%B4%E3%81%97%E3%81%A6%E3%81%BB%E3%81%97%E3%81%84%E3%80%82/page2) ·
  [Doom and job-point observations](https://wiki.ffo.jp/html/21071.html)
- [x] **Hasso and Seigan component.** Isolated native tests verified Iroha
  II's developed 35% stance fraction, the legacy 25% Hasso control, and
  preserved raw Zanshin and the separate +40 follow-up attack bonus.
  [LandSandBoat stance gift correction](https://github.com/LandSandBoat/server/commit/881d1891c478af8cdfefcba70dd13e8341dff9ec)
- [x] **Isolated pilot checks.** The combined feature run passed 128 C++
  and 224 Lua cases. Both native learned lists matched their full approved
  sets (25 spells for Valaineral and 112 for Iroha II). The run verified
  Iroha's Solace Sacrifice transfer, self-target rejection and Auspice
  choice at 55% MP, including the lower-MP and active-buff controls.
  [Testing guide](../../docs/wiki/Testing.md#trust-pilot-checks)
- [x] **Combat regressions.** Isolated native fixtures verified the four
  offensive Amatsu signatures under Meikyo Shisui, including TP spending
  across three actions and a rejected action. Rise from Ashes retains its
  existing cost. Developed Valaineral wakes full-health allies from Sleep I,
  Sleep II and Lullaby. The fixtures also cover awake allies and legacy rules.
- [ ] **Hosted checks and live acceptance.** Run required checks on the
  exact release revision and verify the autonomous choices and effects in
  representative three-member play.
- [ ] **Open mechanics.** Retail measurements are pending for the full
  modeled shield curve and Rise from Ashes' precise recovery coefficients.
  Divine Caress against originless effects, Sacrosanctity's decay behavior
  and Animus Misery's stored-damage effects also need evidence. Ranked
  Auspice miss accuracy, the exact Solace Sacrifice transfer cap, and
  additional conditional AI choices remain open.

## Iroha II recovery and travel

The provisional Mochirii MP budget for Rise from Ashes is one quarter of the
recipient's maximum HP, rounded down and capped at missing MP. The award
uses the recipient's missing MP independently of actual HP recovered.
[Retail recovery observation](https://www.ffxiah.com/forum/topic/58159/cloud-of-darkness-htbf/11/)

Enter `/p !irohatravel help` to list the nine destinations. Mochirii's Windower
profile routes the party command. Use `!irohatravel help` directly in chat
without the addon. In eligible ordinary play, `/p !irohatravel holla` asks the
summoner's own developed Iroha II to cast Teleport-Holla. The summoner needs
the matching Gate Crystal and must be in range and out of combat. Iroha II
uses her own MP and normal spell timing. The spell transports the requester.
[Gate Crystals](https://ffxiclopedia.fandom.com/wiki/Gate_Crystals) ·
[Square Enix Recall update](https://www.playonline.com/pcd/update/ff11us/20080311cPxl31/detail.html)
