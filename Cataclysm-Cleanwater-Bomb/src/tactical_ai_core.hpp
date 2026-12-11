#pragma once
#ifndef CATA_SRC_TACTICAL_AI_CORE_HPP
#define CATA_SRC_TACTICAL_AI_CORE_HPP

#include <cstdint>
#include <string>
#include <vector>

#include "calendar.h"
#include "coordinates.h"

class Creature;
class map;
class monster;
class npc;

namespace tactical_ai
{

// Per-turn O(N) spatial bucket index eliminating O(N^2) NPC x Monster full-bubble scans.
// Buckets are 16x16 tiles in map bubble coordinates; lazily rebuilt once per calendar::turn.
class SpatialCreatureIndex
{
    public:
        static constexpr int BUCKET_SHIFT = 4; // 16x16 tiles per bucket
        static constexpr int GRID_DIM = 16;    // covers 0..255 bubble coords cleanly

        static const SpatialCreatureIndex &for_turn( const map &here );

        // Append pointers to nearby NPCs / monsters within Chebyshev radius `radius` on same z-level.
        void query_npcs( const tripoint_bub_ms &origin, int radius,
                         std::vector<const npc *> &out ) const;
        void query_monsters( const tripoint_bub_ms &origin, int radius,
                             std::vector<const monster *> &out ) const;

    private:
        void rebuild( const map &here );
        static int bucket_idx( int x, int y );

        time_point built_turn = calendar::before_time_starts;
        std::size_t built_mon_count = 0;
        std::size_t built_npc_count = 0;
        std::vector<const npc *> npc_buckets[GRID_DIM * GRID_DIM];
        std::vector<const monster *> mon_buckets[GRID_DIM * GRID_DIM];
};

// Refactored modular C++ NPC tactical decision tree (strictly excludes vanilla hub NPCs & player allies):
//   1. Real Vanilla Vehicle Operations (boarding, 3-tile swept avoidance, hard braking & whole-crew dismount)
//   2. 3-Stage Escalating Perimeter Quarantine + Biohazard PPE / Tainted-Blood Screening
//   3. SquadBlackboard: Orderly Blueprint Defense Posts, Wedge Formation March & Bounding Overwatch Assault
//   4. Purposeful Blueprint Fortification (ordered sandbag wall with sally-port, flank barricades, caltrop belt, window sealing)
// Returns true if the decision tree consumed the NPC's action/moves for this step.
bool tick_npc_decision_tree( npc &who, map &here, float current_danger );

// Returns the squad commander's designated priority target for synchronized focus-fire (nullptr for vanilla NPCs).
Creature *get_squad_focus_target( const npc &who, map &here );

// High-IQ Crossed Alpha Command Aura + Decapitation Frenzy Collapse + Human Rally Beacon Evacuation.
// O(1) instant skip for non-Crossed / non-mod monsters (zero impact on vanilla CCB).
bool tick_monster_tactical_ai( monster &mon, map &here );

// Dynamic road convoy & motorized patrol spawner with Day-1 -> Day-2+ escalation.
// Data-driven gated: strictly inactive when Crossed_Core NPC templates are not loaded (0 impact on vanilla CCB).
void tick_dynamic_convoys( map &here );

// Leader-led Dynamic Settlement & Territory Warfare Director:
//   - Discovers & dynamically establishes Human Fortified Strongholds & Super-Crossed Warlord Citadels
//   - Marks live color-coded stronghold pins on the Overmap (M key)
//   - Grows strongholds Lv.1 -> Lv.2 -> Lv.3 with expanding blueprint fortification rings
//   - Simulates leader decapitation collapse, stronghold fall, and liberation/capture!
// Strictly inactive when Crossed_Core templates are absent (0 impact on vanilla CCB).
void tick_settlement_director( map &here );

// Lightweight AI intent & short-lived battlefield speech bark telemetry for 2D/3D frontends.
enum class AiIntent : uint8_t {
    NONE = 0,
    PATROL = 1,
    ALERT = 2,
    COMBAT = 3,
    FLANK = 4,
    RETREAT = 5,
    HEAL_RELOAD = 6,
    BUILD = 7,
    FRENZY = 8
};

void record_creature_bark( const Creature &c, std::string text,
                           time_duration ttl = 5_turns );
void record_creature_intent( const Creature &c, AiIntent intent,
                             time_duration ttl = 4_turns );
uint8_t get_creature_ai_intent( const Creature &c );
std::string get_creature_bark( const Creature &c );

} // namespace tactical_ai

#endif // CATA_SRC_TACTICAL_AI_CORE_HPP
