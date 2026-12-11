#include "tactical_ai_core.hpp"

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <limits>
#include <string>
#include <unordered_map>
#include <vector>

#include "bodypart.h"
#include "calendar.h"
#include "character.h"
#include "coordinate_conversions.h"
#include "creature.h"
#include "creature_tracker.h"
#include "effect.h"
#include "enums.h"
#include "faction.h"
#include "field_type.h"
#include "game.h"
#include "game_constants.h"
#include "item.h"
#include "item_location.h"
#include "map.h"
#include "mapdata.h"
#include "messages.h"
#include "monster.h"
#include "mtype.h"
#include "npc.h"
#include "overmapbuffer.h"
#include "rng.h"
#include "sounds.h"
#include "trap.h"
#include "type_id.h"
#include "units.h"
#include "units_utility.h"
#include "vehicle.h"
#include "vpart_position.h"
#include "vpart_range.h"

namespace
{

constexpr double PI_VAL = 3.14159265358979323846;

const species_id species_CROSSED( "CROSSED" );

const efftype_id eff_crossed_frenzy( "eff_crossed_frenzy" );
const efftype_id eff_crossed_gear_tainted( "eff_crossed_gear_tainted" );
const efftype_id eff_crossed_s1_surface( "eff_crossed_s1_surface" );
const efftype_id eff_crossed_s2_incubating( "eff_crossed_s2_incubating" );
const efftype_id eff_crossed_s3_prodrome( "eff_crossed_s3_prodrome" );
const efftype_id eff_crossed_s4_rash( "eff_crossed_s4_rash" );

const bodypart_str_id bp_mouth( "mouth" );
const bodypart_str_id bp_eyes( "eyes" );

const ter_str_id ter_t_door_o( "t_door_o" );
const ter_str_id ter_t_door_c( "t_door_c" );
const ter_str_id ter_t_door_glass_o( "t_door_glass_o" );
const ter_str_id ter_t_door_boarded( "t_door_boarded" );
const ter_str_id ter_t_window_frame( "t_window_frame" );
const ter_str_id ter_t_window_empty( "t_window_empty" );
const ter_str_id ter_t_window_no_curtains( "t_window_no_curtains" );
const ter_str_id ter_t_window_boarded( "t_window_boarded" );
const ter_str_id ter_t_pavement( "t_pavement" );
const ter_str_id ter_t_pavement_y( "t_pavement_y" );
const ter_str_id ter_t_sidewalk( "t_sidewalk" );
const ter_str_id ter_t_floor( "t_floor" );
const ter_str_id ter_t_linoleum_white( "t_linoleum_white" );

const furn_str_id furn_f_null( "f_null" );
const furn_str_id furn_f_sandbag_half( "f_sandbag_half" );
const furn_str_id furn_f_sandbag_wall( "f_sandbag_wall" );
const furn_str_id furn_f_barricade_road( "f_barricade_road" );

const trap_str_id trap_tr_caltrops( "tr_caltrops" );
const trap_str_id trap_tr_beartrap( "tr_beartrap" );

// ==================== Demand-Driven Diverse Architectural Blueprint System ====================
enum class BuildLayer : int {
    TERRAIN = 0,
    FURNITURE = 1,
    TRAP = 2
};

struct BlueprintTask {
    tripoint_abs_ms pos = tripoint_abs_ms::zero;
    BuildLayer layer = BuildLayer::FURNITURE;
    std::string target_id;     // ANY valid CCB terrain / furniture / trap ID!
    std::string display_label; // Human-readable Chinese label for construction logs
    bool light_fire = false;   // Ignite safe contained brazier fire for warmth/light
    bool completed = false;
};

struct SquadDefenseBlueprint {
    bool initialized = false;
    int stage_queued = 1; // 1=Perimeter Walls/Gate/Sandbags, 2=Guardhouse/Facilities/Brazier, 3=Bastion/Armory
    tripoint_abs_ms anchor = tripoint_abs_ms::zero;
    double front_rad = PI_VAL * 0.5;
    bool is_military = true;
    bool is_raider = false;
    std::vector<BlueprintTask> tasks;
    std::vector<tripoint_abs_ms> firing_posts;
    time_point last_build_callout = calendar::before_time_starts;
};

struct NpcTacticalMemory {
    int stage = 0; // 0=idle, 1=outer warned, 2=inner ultimatum, 3=lethal breach
    time_point last_shout = calendar::before_time_starts;
    time_point inner_entered = calendar::before_time_starts;
    time_point next_build_check = calendar::before_time_starts;
    int builds_done = 0;

    // Orderly defense anchor
    bool has_home_anchor = false;
    tripoint_abs_ms home_anchor = tripoint_abs_ms::zero;

    // Real vehicle driving state
    tripoint_abs_ms last_drive_pos = tripoint_abs_ms::zero;
    int stuck_turns = 0;
    int reverse_turns = 0;
    time_point dismount_cooldown_until = calendar::before_time_starts;
    time_point last_order_shout = calendar::before_time_starts;
};

// Per-turn Shared Squad Blackboard (eliminates "各打各的"!)
struct SquadBlackboardEntry {
    int commander_id = -1;
    std::string faction_id;
    bool is_raider = false;
    bool is_defender = false;
    tripoint_abs_ms anchor = tripoint_abs_ms::zero;
    tripoint_bub_ms cmd_pos = tripoint_bub_ms::zero;
    double formation_heading = 0.0;
    Creature *designated_target = nullptr;
    std::vector<int> member_ids; // Deterministic slot ordering: 0=Cmd, 1=Left, 2=Right, 3=FlankL, 4=FlankR, last=Engineer
    bool wait_for_stragglers = false;
};

struct CreatureBarkEntry {
    std::string text;
    time_point expires_at = calendar::before_time_starts;
};

struct CreatureIntentOverride {
    tactical_ai::AiIntent intent = tactical_ai::AiIntent::NONE;
    time_point expires_at = calendar::before_time_starts;
};

std::unordered_map<uintptr_t, CreatureBarkEntry> g_creature_barks;
std::unordered_map<uintptr_t, CreatureIntentOverride> g_creature_intents;

struct SectorWorldState {
    time_point built_turn = calendar::before_time_starts;
    std::vector<tripoint_bub_ms> alpha_positions;     // Active Crossed Alpha / Raider Leader command nodes
    std::vector<tripoint_bub_ms> prev_alpha_positions; // For detecting Alpha decapitation collapse!
    std::vector<tripoint_bub_ms> human_rally_beacons; // Active Human Defense Line anchors for civilian/cop rally
    std::unordered_map<int, SquadBlackboardEntry> npc_to_squad;
    time_point last_decap_msg = calendar::before_time_starts;
};

std::unordered_map<int, NpcTacticalMemory> g_npc_tactical_mem;
std::unordered_map<int, SquadDefenseBlueprint> g_squad_blueprints; // keyed by commander_id
std::unordered_map<uintptr_t, time_point> g_mon_tactical_cd;
SectorWorldState g_sector_state;

// ==================== Vanilla Core Pack Safe Guards ====================
bool is_crossed_mod_active()
{
    static const npc_template_id tmpl_mil_officer( "npc_crossed_checkpoint_officer" );
    static const npc_template_id tmpl_raider_driver( "npc_crossed_raider_driver" );
    return tmpl_mil_officer.is_valid() && tmpl_raider_driver.is_valid();
}

bool is_vanilla_safe_hub_faction( const std::string &fid )
{
    return fid.empty() || fid == "no_faction" || fid == "your_followers" ||
           fid == "free_merchants" || fid == "tacoma_commune" || fid == "old_guard" ||
           fid == "hub01" || fid == "exodii" || fid == "robofac" || fid == "isolated_artisans" ||
           fid == "wasteland_scavengers" || fid == "lobby_beggars" || fid == "ish_church" ||
           fid == "gods_chosen";
}

bool is_crossed_tactical_faction( const std::string &fid )
{
    return fid == "crossed_cdc_remnant" || fid == "crossed_walled_farm" ||
           fid == "crossed_purifiers" || fid == "crossed_raiders";
}

bool is_crossed_raider_npc( const npc &who )
{
    const faction *fac = who.get_faction();
    return fac != nullptr && fac->id.str() == "crossed_raiders";
}

bool is_tactical_squad_npc( const npc &who )
{
    if( who.is_player_ally() || who.is_dead() || who.is_hallucination() ) {
        return false;
    }
    if( who.mission == NPC_MISSION_SHOPKEEP || who.mission == NPC_MISSION_SHELTER ||
        who.mission == NPC_MISSION_GUARD_ALLY || who.mission == NPC_MISSION_CAMP_RESIDENT ) {
        return false;
    }
    const faction *fac = who.get_faction();
    if( fac == nullptr ) {
        return false;
    }
    const std::string fid = fac->id.str();
    if( is_vanilla_safe_hub_faction( fid ) ) {
        return false;
    }
    return is_crossed_tactical_faction( fid );
}

bool is_perimeter_guard_npc( const npc &who )
{
    if( !is_tactical_squad_npc( who ) || who.is_enemy() ) {
        return false;
    }
    const faction *fac = who.get_faction();
    if( fac == nullptr ) {
        return false;
    }
    const std::string fid = fac->id.str();
    if( fid == "crossed_cdc_remnant" || fid == "crossed_walled_farm" || fid == "crossed_purifiers" ) {
        if( fac->likes_u >= 35 ) {
            return false;
        }
        return who.mission == NPC_MISSION_GUARD || who.mission == NPC_MISSION_GUARD_PATROL;
    }
    return false;
}

bool is_military_guard( const npc &who )
{
    if( const faction *fac = who.get_faction() ) {
        const std::string fid = fac->id.str();
        if( fid == "crossed_cdc_remnant" || fid == "crossed_purifiers" ) {
            return true;
        }
    }
    const std::string cls = who.myclass.str();
    return cls.find( "SOLDIER" ) != std::string::npos || cls.find( "GUARD" ) != std::string::npos;
}

bool is_vehicle_operator_role( const npc &who )
{
    if( !is_tactical_squad_npc( who ) ) {
        return false;
    }
    if( is_crossed_raider_npc( who ) ) {
        return true;
    }
    if( is_military_guard( who ) && who.mission == NPC_MISSION_GUARD_PATROL ) {
        return true;
    }
    return false;
}

bool is_open_road_or_entry( const ter_id &tid )
{
    return tid == ter_t_pavement.id() || tid == ter_t_pavement_y.id() ||
           tid == ter_t_sidewalk.id() || tid == ter_t_floor.id() ||
           tid == ter_t_linoleum_white.id();
}

bool is_cover_tile( const map &here, const tripoint_bub_ms &p )
{
    if( !here.inbounds( p ) ) {
        return false;
    }
    const furn_id fid = here.furn( p );
    if( fid == furn_f_sandbag_half.id() || fid == furn_f_sandbag_wall.id() ||
        fid == furn_f_barricade_road.id() ) {
        return true;
    }
    return here.veh_at( p ).has_value();
}

// Single-step greedy tactical movement toward `goal` avoiding walls, fire, traps, and occupied tiles.
bool step_npc_toward( npc &who, map &here, const tripoint_bub_ms &goal )
{
    const tripoint_bub_ms cur = who.pos_bub( here );
    if( cur == goal || cur.z() != goal.z() ) {
        return false;
    }
    const int cur_dist = rl_dist( cur, goal );
    tripoint_bub_ms best = cur;
    int best_score = std::numeric_limits<int>::max();

    for( int dy = -1; dy <= 1; ++dy ) {
        for( int dx = -1; dx <= 1; ++dx ) {
            if( dx == 0 && dy == 0 ) {
                continue;
            }
            const tripoint_bub_ms cand( cur.x() + dx, cur.y() + dy, cur.z() );
            if( !here.inbounds( cand ) ) {
                continue;
            }
            if( here.impassable( cand ) && !here.open_door( who, cand, true, true ) ) {
                continue;
            }
            if( get_creature_tracker().creature_at( cand ) != nullptr ) {
                continue;
            }
            if( here.dangerous_field_at( cand ) ) {
                continue;
            }
            if( const optional_vpart_position vp = here.veh_at( cand ) ) {
                if( vp->vehicle().is_moving() ) {
                    continue;
                }
            }
            const int nd = rl_dist( cand, goal );
            if( nd > cur_dist ) {
                continue;
            }
            const int euclid_sq = ( cand.x() - goal.x() ) * ( cand.x() - goal.x() ) +
                                  ( cand.y() - goal.y() ) * ( cand.y() - goal.y() );
            int penalty = 0;
            if( here.tr_at( cand ).id != trap_str_id::NULL_ID() ) {
                penalty += 25;
            }
            const int score = nd * 100 + euclid_sq + penalty;
            if( score < best_score ) {
                best_score = score;
                best = cand;
            }
        }
    }

    if( best != cur ) {
        who.move_to( best );
        return true;
    }
    return false;
}

// ==================== Real Vanilla Vehicle Helper Functions ====================
bool is_vehicle_usable_for_npc( const vehicle &veh, map &here )
{
    const Character &player = get_player_character();
    if( veh.is_owned_by( player, true ) ) {
        return false;
    }
    for( const int vp_idx : veh.boarded_parts() ) {
        const Character *psg = veh.get_passenger( vp_idx );
        if( psg != nullptr && ( psg->is_avatar() || ( psg->as_npc() != nullptr && psg->as_npc()->is_player_ally() ) ) ) {
            return false;
        }
    }
    if( veh.is_falling || veh.is_in_water() ) {
        return false;
    }
    if( veh.safe_velocity( here, true ) < 400 ) {
        return false;
    }
    for( const vpart_reference &ctrl : veh.get_avail_parts( VPFLAG_CONTROLS ) ) {
        if( !ctrl.part().is_broken() ) {
            return true;
        }
    }
    return false;
}

std::optional<tripoint_bub_ms> find_free_driver_seat( const vehicle &veh, const map &here )
{
    for( const vpart_reference &ctrl : veh.get_avail_parts( VPFLAG_CONTROLS ) ) {
        const tripoint_bub_ms seat_pos = ctrl.pos_bub( here );
        if( !here.inbounds( seat_pos ) ) {
            continue;
        }
        const std::optional<vpart_reference> seat = here.veh_at( seat_pos ).part_with_feature(
                    VPFLAG_BOARDABLE, true );
        if( !seat || seat->part().has_flag( vp_flag::passenger_flag ) ) {
            continue;
        }
        if( get_creature_tracker().creature_at( seat_pos ) != nullptr ) {
            continue;
        }
        return seat_pos;
    }
    return std::nullopt;
}

bool is_safe_vehicle_margin( const tripoint_bub_ms &p, int margin = 12 )
{
    return p.x() >= margin && p.x() < ( MAPSIZE_X - margin ) &&
           p.y() >= margin && p.y() < ( MAPSIZE_Y - margin );
}

bool safe_board_vehicle( map &here, const tripoint_bub_ms &seat_pos, npc &who )
{
    if( !here.inbounds( seat_pos ) || who.is_dead() ) {
        return false;
    }
    const std::optional<vpart_reference> vp = here.veh_at( seat_pos ).part_with_feature(
                VPFLAG_BOARDABLE, true );
    if( !vp || vp->part().has_flag( vp_flag::passenger_flag ) ) {
        return false;
    }
    const Creature *occ = get_creature_tracker().creature_at( seat_pos );
    if( occ != nullptr && occ != &who ) {
        return false;
    }
    here.board_vehicle( seat_pos, &who );
    return who.in_vehicle;
}

std::optional<tripoint_bub_ms> find_free_passenger_seat( const vehicle &veh, const map &here )
{
    for( const vpart_reference &seat : veh.get_avail_parts( VPFLAG_BOARDABLE ) ) {
        const tripoint_bub_ms seat_pos = seat.pos_bub( here );
        if( !here.inbounds( seat_pos ) ) {
            continue;
        }
        // Must check the primary boardable part returned by veh_at(seat_pos).part_with_feature(VPFLAG_BOARDABLE, true)!
        const std::optional<vpart_reference> primary = here.veh_at( seat_pos ).part_with_feature(
                    VPFLAG_BOARDABLE, true );
        if( !primary || primary->part().has_flag( vp_flag::passenger_flag ) ) {
            continue;
        }
        if( get_creature_tracker().creature_at( seat_pos ) != nullptr ) {
            continue;
        }
        return seat_pos;
    }
    return std::nullopt;
}

bool dismount_npc_cleanly( npc &who, map &here, vehicle *veh, NpcTacticalMemory &mem )
{
    const tripoint_bub_ms my_pos = who.pos_bub( here );
    if( veh != nullptr && who.controlling_vehicle ) {
        veh->cruise_velocity = 0;
        if( std::abs( veh->velocity ) <= 600 ) {
            veh->stop( here );
        }
        who.controlling_vehicle = false;
    }
    if( who.in_vehicle ) {
        here.unboard_vehicle( my_pos );
    }
    mem.stuck_turns = 0;
    mem.reverse_turns = 0;
    mem.dismount_cooldown_until = calendar::turn + 25_turns;

    for( int dy = -1; dy <= 1; ++dy ) {
        for( int dx = -1; dx <= 1; ++dx ) {
            if( dx == 0 && dy == 0 ) {
                continue;
            }
            const tripoint_bub_ms cand( my_pos.x() + dx, my_pos.y() + dy, my_pos.z() );
            if( !here.inbounds( cand ) || here.impassable( cand ) || here.veh_at( cand ) ) {
                continue;
            }
            if( get_creature_tracker().creature_at( cand ) != nullptr ) {
                continue;
            }
            who.move_to( cand );
            return true;
        }
    }
    who.mod_moves( -100 );
    return true;
}

void dismount_entire_crew( vehicle &veh, npc &driver, map &here )
{
    veh.cruise_velocity = 0;
    veh.stop( here );

    std::vector<npc *> crew_to_exit;
    for( const int vp_idx : veh.boarded_parts() ) {
        Character *psg = veh.get_passenger( vp_idx );
        if( psg == nullptr || psg->is_avatar() || psg->is_dead_state() ) {
            continue;
        }
        if( npc *guy = psg->as_npc() ) {
            if( !guy->is_player_ally() ) {
                crew_to_exit.push_back( guy );
            }
        }
    }
    if( std::find( crew_to_exit.begin(), crew_to_exit.end(), &driver ) == crew_to_exit.end() ) {
        crew_to_exit.push_back( &driver );
    }

    for( npc *guy : crew_to_exit ) {
        if( guy == nullptr || guy->is_dead() ) {
            continue;
        }
        const tripoint_bub_ms p = guy->pos_bub( here );
        guy->controlling_vehicle = false;
        if( guy->in_vehicle ) {
            here.unboard_vehicle( p );
        }
        auto &gmem = g_npc_tactical_mem[guy->getID().get_value()];
        gmem.stuck_turns = 0;
        gmem.reverse_turns = 0;
        gmem.dismount_cooldown_until = calendar::turn + 28_turns;
        // Anchor newly deployed military squads to their parked vehicle hull!
        if( !is_crossed_raider_npc( *guy ) && !gmem.has_home_anchor ) {
            gmem.home_anchor = veh.pos_abs();
            gmem.has_home_anchor = true;
        }

        bool stepped = false;
        for( int r = 1; r <= 2 && !stepped; ++r ) {
            for( const tripoint_bub_ms &cand : here.points_in_radius( p, r ) ) {
                if( cand == p || !here.inbounds( cand ) || here.impassable( cand ) || here.veh_at( cand ) ) {
                    continue;
                }
                if( get_creature_tracker().creature_at( cand ) != nullptr ) {
                    continue;
                }
                guy->setpos( here, cand );
                stepped = true;
                break;
            }
        }
    }
}

bool should_yield_to_creature( const npc &driver, const Creature &other )
{
    if( &other == &driver || other.is_dead_state() ) {
        return false;
    }
    const bool raider = is_crossed_raider_npc( driver );
    if( const npc *other_npc = other.as_npc() ) {
        if( !raider ) {
            return !is_crossed_raider_npc( *other_npc );
        }
        return is_crossed_raider_npc( *other_npc );
    }
    if( other.is_avatar() ) {
        return !raider && !driver.is_enemy();
    }
    if( const monster *m = other.as_monster() ) {
        const bool is_crossed = m->in_species( species_CROSSED );
        if( raider ) {
            return is_crossed;
        }
        return !is_crossed && ( m->faction == mfaction_str_id( "human" ) ||
                                m->faction == mfaction_str_id( "crossed_defenders" ) ||
                                m->attitude( &driver ) == MATT_FRIEND );
    }
    return false;
}

bool is_driving_lane_clear( const map &here, const vehicle &self_veh, const npc &driver,
                            const tripoint_bub_ms &origin, double deg, int steps,
                            bool *out_yield_blocker = nullptr )
{
    if( out_yield_blocker != nullptr ) {
        *out_yield_blocker = false;
    }
    const double rad = deg * ( PI_VAL / 180.0 );
    const double vx = std::cos( rad );
    const double vy = std::sin( rad );
    const double px = -vy;
    const double py = vx;

    for( int s = 1; s <= steps; ++s ) {
        for( int lat = -1; lat <= 1; ++lat ) {
            const int tx = origin.x() + static_cast<int>( std::lround( vx * s + px * lat ) );
            const int ty = origin.y() + static_cast<int>( std::lround( vy * s + py * lat ) );
            const tripoint_bub_ms probe( tx, ty, origin.z() );
            if( !here.inbounds( probe ) || !is_safe_vehicle_margin( probe, 10 ) ) {
                return false;
            }
            if( const optional_vpart_position vp = here.veh_at( probe ) ) {
                if( &vp->vehicle() != &self_veh ) {
                    if( out_yield_blocker != nullptr && s <= 4 ) {
                        *out_yield_blocker = true;
                    }
                    return false;
                }
                continue;
            }
            if( const Creature *cr = get_creature_tracker().creature_at( probe ) ) {
                if( should_yield_to_creature( driver, *cr ) ) {
                    if( out_yield_blocker != nullptr && s <= 4 ) {
                        *out_yield_blocker = true;
                    }
                    return false;
                }
            }
            if( s >= 2 && here.impassable_ter_furn( probe ) ) {
                return false;
            }
        }
    }
    return true;
}

// Find highest-priority hostile target visible to `who` using the O(N) spatial index!
Creature *find_primary_hostile_mut( const npc &who, map &here, int radius )
{
    const tripoint_bub_ms my_pos = who.pos_bub( here );
    const bool raider = is_crossed_raider_npc( who );
    const tactical_ai::SpatialCreatureIndex &spatial = tactical_ai::SpatialCreatureIndex::for_turn( here );

    static std::vector<const monster *> mon_buf;
    static std::vector<const npc *> npc_buf;
    spatial.query_monsters( my_pos, radius, mon_buf );
    spatial.query_npcs( my_pos, radius, npc_buf );

    Creature *best = nullptr;
    float best_score = -1e9f;

    Character &player = get_player_character();
    if( !player.is_dead_state() && player.pos_bub( here ).z() == my_pos.z() ) {
        const int d = rl_dist( my_pos, player.pos_bub( here ) );
        if( d <= radius && ( who.is_enemy() || raider ) && who.sees( here, player ) ) {
            const float sc = 120.0f - d * 2.5f;
            if( sc > best_score ) {
                best_score = sc;
                best = &player;
            }
        }
    }

    for( const monster *m_const : mon_buf ) {
        if( m_const == nullptr || m_const->is_dead() || m_const->pos_bub( here ).z() != my_pos.z() ) {
            continue;
        }
        const int d = rl_dist( my_pos, m_const->pos_bub( here ) );
        if( d > radius ) {
            continue;
        }
        const bool is_crossed = m_const->in_species( species_CROSSED );
        if( raider && is_crossed ) {
            continue;
        }
        if( !raider && !is_crossed ) {
            if( m_const->attitude( &who ) == MATT_FRIEND || m_const->faction == mfaction_str_id( "human" ) ||
                m_const->faction == mfaction_str_id( "crossed_defenders" ) ) {
                continue;
            }
        }
        if( !who.sees( here, *m_const ) ) {
            continue;
        }
        float prio = 60.0f;
        const std::string mid = m_const->type->id.str();
        if( mid.find( "alpha" ) != std::string::npos ) {
            prio += 95.0f;
        } else if( mid.find( "rpg" ) != std::string::npos || mid.find( "grenadier" ) != std::string::npos ||
                   mid.find( "arsonist" ) != std::string::npos ) {
            prio += 70.0f;
        } else if( mid.find( "heavy_mg" ) != std::string::npos || mid.find( "sniper" ) != std::string::npos ) {
            prio += 50.0f;
        }
        const float sc = prio - d * 2.0f;
        if( sc > best_score ) {
            best_score = sc;
            best = const_cast<monster *>( m_const );
        }
    }

    for( const npc *other_const : npc_buf ) {
        if( other_const == nullptr || other_const == &who || other_const->is_dead() ||
            other_const->pos_bub( here ).z() != my_pos.z() ) {
            continue;
        }
        const int d = rl_dist( my_pos, other_const->pos_bub( here ) );
        if( d > radius ) {
            continue;
        }
        const bool other_raider = is_crossed_raider_npc( *other_const );
        if( raider == other_raider ) {
            continue;
        }
        if( !who.sees( here, *other_const ) ) {
            continue;
        }
        const float sc = 115.0f - d * 2.2f;
        if( sc > best_score ) {
            best_score = sc;
            best = const_cast<npc *>( other_const );
        }
    }

    return best;
}

// ==================== Demand-Driven Diverse Architectural Blueprint Generator ====================
// Dynamically picks ANY suitable vanilla CCB terrain / furniture / trap according to faction & settlement stage:
//   Stage 1 (Lv.1 Perimeter & Security): seal windows/doors, sandbag embrasures, barbed wire / chainlink / palisade + gate
//   Stage 2 (Lv.2 Guardhouse & Facilities): 3x3 metal/wood guardhouse, glowing brazier/woodstove, beds, workbench, lockers, crates, traps
//   Stage 3 (Lv.3 Fortified Bastion): outer perimeter bastion ring, armory racks, water tank, heavy traps
void queue_blueprint_stage( SquadDefenseBlueprint &bp, map &here, int stage )
{
    const tripoint_bub_ms anchor_bub = here.get_bub( bp.anchor );
    if( !here.inbounds( anchor_bub ) ) {
        return;
    }
    const double fx = std::cos( bp.front_rad );
    const double fy = std::sin( bp.front_rad );
    const double px = -fy;
    const double py = fx;

    auto add_task = [&]( const tripoint_bub_ms &pt, BuildLayer layer, const std::string &tid,
                         const std::string &label, bool light_fire = false ) {
        if( !here.inbounds( pt ) || !is_safe_vehicle_margin( pt, 8 ) ) {
            return;
        }
        if( here.veh_at( pt ) ) {
            return;
        }
        const tripoint_abs_ms abs_pt = here.get_abs( pt );
        for( const BlueprintTask &ex : bp.tasks ) {
            if( ex.pos == abs_pt && ex.layer == layer ) {
                return;
            }
        }
        bp.tasks.push_back( { abs_pt, layer, tid, label, light_fire, false } );
    };

    auto rel_pt = [&]( double fwd, double lat ) {
        return tripoint_bub_ms(
                   anchor_bub.x() + static_cast<int>( std::lround( fx * fwd + px * lat ) ),
                   anchor_bub.y() + static_cast<int>( std::lround( fy * fwd + py * lat ) ),
                   anchor_bub.z() );
    };

    if( stage == 1 ) {
        // 1A. Seal broken windows & close open doors within 7 tiles
        for( const tripoint_bub_ms &pt : here.points_in_radius( anchor_bub, 7 ) ) {
            if( !here.inbounds( pt ) ) {
                continue;
            }
            const ter_id tid = here.ter( pt );
            if( tid == ter_t_window_frame.id() || tid == ter_t_window_empty.id() ||
                tid == ter_t_window_no_curtains.id() ) {
                add_task( pt, BuildLayer::TERRAIN, "t_window_boarded", "加固木板防爆窗" );
            } else if( tid == ter_t_door_o.id() || tid == ter_t_door_glass_o.id() ) {
                add_task( pt, BuildLayer::TERRAIN, "t_door_c", "防线闭锁门户" );
            }
        }

        // 1B. Front Firing Line (+2 forward): Military -> sandbag embrasures + chainlink gate;
        // Survivors -> wooden palisade + palisade gate; Raiders -> road barricades + barbed wire!
        for( int lat = -3; lat <= 3; ++lat ) {
            const tripoint_bub_ms pt = rel_pt( 2.0, lat );
            if( !here.inbounds( pt ) || here.impassable( pt ) || !is_open_road_or_entry( here.ter( pt ) ) ) {
                continue;
            }
            if( lat == 0 ) {
                if( bp.is_raider ) {
                    add_task( pt, BuildLayer::TRAP, "tr_beartrap", "入口伏击捕兽夹" );
                } else if( bp.is_military ) {
                    add_task( pt, BuildLayer::TERRAIN, "t_chaingate_c", "军用防化铁网大门" );
                } else {
                    add_task( pt, BuildLayer::TERRAIN, "t_palisade_gate", "原木营地哨卡大门" );
                }
            } else if( std::abs( lat ) <= 2 ) {
                if( bp.is_raider ) {
                    add_task( pt, BuildLayer::FURNITURE, "f_barricade_road", "血十字伏击路障" );
                } else {
                    add_task( pt, BuildLayer::FURNITURE, "f_sandbag_half", "半高沙袋射击掩体" );
                }
            } else {
                if( bp.is_raider ) {
                    add_task( pt, BuildLayer::TERRAIN, "t_fence_barbed", "带刺铁丝封锁网" );
                } else if( bp.is_military ) {
                    add_task( pt, BuildLayer::FURNITURE, "f_sandbag_wall", "沙袋角堡掩体" );
                } else {
                    add_task( pt, BuildLayer::TERRAIN, "t_palisade", "原木尖桩围墙" );
                }
            }
        }

        // 1C. Immediate Camp Warmth & Light (Brazier with glowing fire behind the line!) + initial Supply Crate
        add_task( rel_pt( -1.0, 0.0 ), BuildLayer::FURNITURE, "f_brazier", "营地照明取暖火盆", true );
        add_task( rel_pt( -1.0, -2.0 ), BuildLayer::FURNITURE, "f_crate_c", "前线弹药补给箱" );
        add_task( rel_pt( -1.0, 2.0 ), BuildLayer::FURNITURE, "f_table", "战地战术指挥桌" );

        // 1D. Outer Deterrence Strip (+3 forward)
        for( int lat : { -2, 0, 2 } ) {
            const tripoint_bub_ms pt = rel_pt( 3.0, lat );
            if( here.inbounds( pt ) && !here.impassable( pt ) && is_open_road_or_entry( here.ter( pt ) ) ) {
                if( bp.is_raider ) {
                    add_task( pt, BuildLayer::TRAP, one_in( 2 ) ? "tr_beartrap" : "tr_nailboard", "血十字伏击陷阱" );
                } else if( bp.is_military ) {
                    add_task( pt, BuildLayer::TRAP, "tr_caltrops", "反冲锋铁蒺藜带" );
                } else {
                    add_task( pt, BuildLayer::TRAP, "tr_nailboard", "防攀越钉板陷阱" );
                }
            }
        }
    } else if( stage == 2 ) {
        // Stage 2 (Lv.2): Erect a REAL 3x3 Field Guardhouse / Command Bunker + Medical & Workshop Facilities!
        const std::string wall_id = bp.is_military ? "t_wall_metal" : "t_wall_wood";
        const std::string door_id = bp.is_military ? "t_door_metal_c" : "t_door_c";
        const std::string wall_lbl = bp.is_military ? "军用钢板岗哨墙" : "木结构哨所墙体";
        // Build 3x3 enclosure centered at (-3, -3) behind the firing line
        for( int dy = -1; dy <= 1; ++dy ) {
            for( int dx = -1; dx <= 1; ++dx ) {
                const tripoint_bub_ms pt = rel_pt( -3.0 + dy, -3.0 + dx );
                if( !here.inbounds( pt ) || !is_open_road_or_entry( here.ter( pt ) ) ) {
                    continue;
                }
                if( dx == 0 && dy == 0 ) {
                    add_task( pt, BuildLayer::TERRAIN, "t_floor", "岗哨室内地板" );
                    add_task( pt, BuildLayer::FURNITURE, "f_makeshift_bed", "战地伤员医疗床" );
                } else if( dy == 1 && dx == 0 ) {
                    add_task( pt, BuildLayer::TERRAIN, door_id, "岗哨防爆门" );
                } else {
                    add_task( pt, BuildLayer::TERRAIN, wall_id, wall_lbl );
                }
            }
        }
        // Logistics, Workshop & Armory Facilities on the opposite flank (-2..3, +2..3)
        add_task( rel_pt( -2.0, 2.0 ), BuildLayer::FURNITURE, "f_workbench", "枪械载具维修工作台" );
        add_task( rel_pt( -2.0, 3.0 ), BuildLayer::FURNITURE, "f_locker", "军械防化储物柜" );
        add_task( rel_pt( -3.0, 2.0 ), BuildLayer::FURNITURE, "f_rack", "据点物资货架" );
        add_task( rel_pt( -3.0, 0.0 ), BuildLayer::FURNITURE, "f_woodstove", "据点取暖炊事铁炉" );
        add_task( rel_pt( -1.0, 1.0 ), BuildLayer::FURNITURE, "f_camp_chair", "哨兵值班折叠椅" );

        // Outer Flank Barbed Wire & Barricades (+4 forward)
        for( int lat : { -4, -3, 3, 4 } ) {
            const tripoint_bub_ms pt = rel_pt( 4.0, lat );
            if( here.inbounds( pt ) && !here.impassable( pt ) && is_open_road_or_entry( here.ter( pt ) ) ) {
                add_task( pt, BuildLayer::TERRAIN, "t_fence_barbed", "外围带刺铁丝阻绝网" );
            }
        }
    } else if( stage >= 3 ) {
        // Stage 3 (Lv.3): Fortified Citadel Bastion Wall, Water Tank, Armory Counter & Heavy Traps!
        const std::string outer_wall = bp.is_military ? "t_chainfence" : "t_palisade";
        const std::string outer_lbl = bp.is_military ? "外圈高强度铁丝网围墙" : "外圈原木尖桩城墙";
        for( int lat : { -5, -4, 4, 5 } ) {
            add_task( rel_pt( 2.0, lat ), BuildLayer::TERRAIN, outer_wall, outer_lbl );
            add_task( rel_pt( -4.0, lat ), BuildLayer::TERRAIN, outer_wall, outer_lbl );
        }
        add_task( rel_pt( -3.0, 3.0 ), BuildLayer::FURNITURE, "f_standing_tank", "据点洁净洗消储水塔" );
        add_task( rel_pt( -2.0, -1.0 ), BuildLayer::FURNITURE, "f_counter", "军需检疫登记柜台" );
        add_task( rel_pt( -2.0, 1.0 ), BuildLayer::FURNITURE, "f_crate_c", "重火力弹药储备箱" );
        if( bp.is_raider ) {
            add_task( rel_pt( 4.0, -1.0 ), BuildLayer::TRAP, "tr_spike_pit", "血十字尖刺陷阱坑" );
            add_task( rel_pt( 4.0, 1.0 ), BuildLayer::TRAP, "tr_spike_pit", "血十字尖刺陷阱坑" );
        }
    }
    bp.stage_queued = std::max( bp.stage_queued, stage );
}

SquadDefenseBlueprint &ensure_defense_blueprint( int commander_id, map &here,
        const tripoint_bub_ms &anchor_bub, double front_rad, bool is_military, bool is_raider = false )
{
    SquadDefenseBlueprint &bp = g_squad_blueprints[commander_id];
    if( bp.initialized ) {
        return bp;
    }
    bp.initialized = true;
    bp.anchor = here.get_abs( anchor_bub );
    bp.front_rad = front_rad;
    bp.is_military = is_military;
    bp.is_raider = is_raider;
    bp.tasks.clear();
    bp.firing_posts.clear();

    queue_blueprint_stage( bp, here, 1 );

    const double fx = std::cos( front_rad );
    const double fy = std::sin( front_rad );
    const double px = -fy;
    const double py = fx;
    static constexpr double post_fwd[6] = { 0.0, 1.0, 1.0, 0.0, 0.0, 1.0 };
    static constexpr double post_lat[6] = { 0.0, -2.0, 2.0, -3.0, 3.0, 0.0 };
    for( int i = 0; i < 6; ++i ) {
        const tripoint_bub_ms pt(
            anchor_bub.x() + static_cast<int>( std::lround( fx * post_fwd[i] + px * post_lat[i] ) ),
            anchor_bub.y() + static_cast<int>( std::lround( fy * post_fwd[i] + py * post_lat[i] ) ),
            anchor_bub.z() );
        if( here.inbounds( pt ) ) {
            bp.firing_posts.push_back( here.get_abs( pt ) );
        }
    }

    return bp;
}

// ==================== Per-Turn Sector & Shared Squad Blackboard ====================
void rebuild_sector_and_blackboard( map &here )
{
    if( g_sector_state.built_turn == calendar::turn ) {
        return;
    }
    g_sector_state.built_turn = calendar::turn;
    g_sector_state.prev_alpha_positions = g_sector_state.alpha_positions;
    g_sector_state.alpha_positions.clear();
    g_sector_state.human_rally_beacons.clear();
    g_sector_state.npc_to_squad.clear();

    if( g_squad_blueprints.size() > 128 ) {
        g_squad_blueprints.clear();
    }

    // 1. Collect all active Crossed Alphas (command network nodes!)
    for( const monster &m : g->all_monsters() ) {
        if( m.is_dead() || !m.in_species( species_CROSSED ) ) {
            continue;
        }
        if( m.type->id.str().find( "alpha" ) != std::string::npos ) {
            g_sector_state.alpha_positions.push_back( m.pos_bub( here ) );
        }
    }

    // Detect Alpha Decapitation Collapse: only if an Alpha disappeared WELL INSIDE the reality bubble
    // (avoiding false triggers when the player walks away and an Alpha simply exits the bubble edge!).
    const tripoint_bub_ms player_pos_bub = get_player_character().pos_bub( here );
    if( !g_sector_state.prev_alpha_positions.empty() &&
        g_sector_state.alpha_positions.size() < g_sector_state.prev_alpha_positions.size() ) {
        for( const tripoint_bub_ms &old_a : g_sector_state.prev_alpha_positions ) {
            const bool inside_bubble_margin =
                old_a.x() > 14 && old_a.x() < SEEX * MAPSIZE - 14 &&
                old_a.y() > 14 && old_a.y() < SEEY * MAPSIZE - 14 &&
                rl_dist( old_a, player_pos_bub ) <= 40;
            if( !inside_bubble_margin ) {
                continue;
            }
            bool still_there = false;
            for( const tripoint_bub_ms &cur_a : g_sector_state.alpha_positions ) {
                if( rl_dist( old_a, cur_a ) <= 8 ) {
                    still_there = true;
                    break;
                }
            }
            if( !still_there ) {
                int panicked = 0;
                for( monster &m : g->all_monsters() ) {
                    if( m.is_dead() || !m.in_species( species_CROSSED ) ) {
                        continue;
                    }
                    if( rl_dist( old_a, m.pos_bub( here ) ) <= 26 ) {
                        if( eff_crossed_frenzy.is_valid() ) {
                            m.add_effect( eff_crossed_frenzy, 30_turns );
                        }
                        ++panicked;
                    }
                }
                if( panicked >= 2 && ( calendar::turn - g_sector_state.last_decap_msg ) >= 10_turns ) {
                    g_sector_state.last_decap_msg = calendar::turn;
                    add_msg( m_good,
                             "【战术斩首】战区血十字超智统帅被击毙！周边 %d 名血十字失去指挥，阵型崩解陷入癫狂混乱！",
                             panicked );
                }
            }
        }
    }

    // 2. Collect all active tactical squad NPCs (excluding vanilla core pack hubs & player allies!)
    std::vector<npc *> tactical_npcs;
    for( npc &guy : g->all_npcs() ) {
        if( is_tactical_squad_npc( guy ) ) {
            tactical_npcs.push_back( &guy );
            if( is_crossed_raider_npc( guy ) && guy.name.find( "指挥" ) != std::string::npos ) {
                g_sector_state.alpha_positions.push_back( guy.pos_bub( here ) );
            }
        }
    }

    // 3. Connected-component clustering by (faction, distance <= 22 tiles) -> Shared SquadBlackboardEntry
    std::vector<bool> visited( tactical_npcs.size(), false );
    for( std::size_t i = 0; i < tactical_npcs.size(); ++i ) {
        if( visited[i] ) {
            continue;
        }
        std::vector<npc *> cluster;
        std::vector<std::size_t> q{ i };
        visited[i] = true;
        while( !q.empty() ) {
            const std::size_t cur_idx = q.back();
            q.pop_back();
            npc *cur = tactical_npcs[cur_idx];
            cluster.push_back( cur );
            for( std::size_t j = 0; j < tactical_npcs.size(); ++j ) {
                if( visited[j] ) {
                    continue;
                }
                npc *cand = tactical_npcs[j];
                if( cand->get_faction() == cur->get_faction() &&
                    cand->pos_bub( here ).z() == cur->pos_bub( here ).z() &&
                    rl_dist( cur->pos_bub( here ), cand->pos_bub( here ) ) <= 22 ) {
                    visited[j] = true;
                    q.push_back( j );
                }
            }
        }

        // Elect Commander (officer / patrol commander first, then lowest ID for stability)
        std::sort( cluster.begin(), cluster.end(), []( const npc * a, const npc * b ) {
            const bool a_off = a->name.find( "指挥" ) != std::string::npos || a->mission == NPC_MISSION_GUARD_PATROL;
            const bool b_off = b->name.find( "指挥" ) != std::string::npos || b->mission == NPC_MISSION_GUARD_PATROL;
            if( a_off != b_off ) {
                return a_off;
            }
            return a->getID().get_value() < b->getID().get_value();
        } );

        npc *cmd = cluster.front();
        SquadBlackboardEntry entry;
        entry.commander_id = cmd->getID().get_value();
        entry.faction_id = cmd->get_faction() ? cmd->get_faction()->id.str() : "";
        entry.is_raider = is_crossed_raider_npc( *cmd );
        entry.is_defender = !entry.is_raider &&
                            ( cmd->mission == NPC_MISSION_GUARD || cmd->mission == NPC_MISSION_GUARD_PATROL );
        entry.cmd_pos = cmd->pos_bub( here );

        // Shared squad target: best priority threat seen by Commander (or any member if Commander is occluded)
        Creature *shared_target = find_primary_hostile_mut( *cmd, here, 34 );
        if( shared_target == nullptr ) {
            for( npc *m : cluster ) {
                if( m != cmd ) {
                    shared_target = find_primary_hostile_mut( *m, here, 30 );
                    if( shared_target != nullptr ) {
                        break;
                    }
                }
            }
        }
        entry.designated_target = shared_target;

        // Compute formation heading toward shared target (or road direction)
        if( shared_target != nullptr ) {
            const tripoint_bub_ms tp = shared_target->pos_bub( here );
            entry.formation_heading = std::atan2( static_cast<double>( tp.y() - entry.cmd_pos.y() ),
                                                  static_cast<double>( tp.x() - entry.cmd_pos.x() ) );
        } else {
            entry.formation_heading = PI_VAL * 0.5;
        }

        // Defense anchor + Human Rally Beacon
        auto &cmd_mem = g_npc_tactical_mem[entry.commander_id];
        if( entry.is_defender && !cmd_mem.has_home_anchor && !cmd->in_vehicle ) {
            int sx = entry.cmd_pos.x();
            int sy = entry.cmd_pos.y();
            int cnt = 1;
            for( const tripoint_bub_ms &pt : here.points_in_radius( entry.cmd_pos, 5 ) ) {
                if( is_cover_tile( here, pt ) ) {
                    sx += pt.x();
                    sy += pt.y();
                    ++cnt;
                }
            }
            cmd_mem.home_anchor = here.get_abs( tripoint_bub_ms( sx / cnt, sy / cnt, entry.cmd_pos.z() ) );
            cmd_mem.has_home_anchor = true;
        }
        entry.anchor = cmd_mem.has_home_anchor ? cmd_mem.home_anchor : here.get_abs( entry.cmd_pos );
        if( entry.is_defender ) {
            g_sector_state.human_rally_beacons.push_back( here.get_bub( entry.anchor ) );
            ensure_defense_blueprint( entry.commander_id, here, here.get_bub( entry.anchor ),
                                      entry.formation_heading, is_military_guard( *cmd ), false );
        } else if( entry.is_raider &&
                   ( cmd->name.find( "灰烬" ) != std::string::npos || cmd->name.find( "统帅" ) != std::string::npos ) ) {
            // Super-Crossed Warlord Citadels ALSO actively construct diverse ambush defenses & camp facilities!
            ensure_defense_blueprint( entry.commander_id, here, here.get_bub( entry.anchor ),
                                      entry.formation_heading, false, true );
        }

        // Check if any wingman is lagging behind > 6 tiles during march -> Commander pauses to dress ranks!
        for( npc *m : cluster ) {
            const int mid = m->getID().get_value();
            entry.member_ids.push_back( mid );
            if( m != cmd && !m->in_vehicle && rl_dist( m->pos_bub( here ), entry.cmd_pos ) > 6 ) {
                entry.wait_for_stragglers = true;
            }
        }

        for( int mid : entry.member_ids ) {
            g_sector_state.npc_to_squad[mid] = entry;
        }
    }
}

// ==================== Node 1: Real Vanilla Vehicle Operations ====================
bool evaluate_npc_vehicle_ops( npc &who, map &here, NpcTacticalMemory &mem )
{
    if( !is_tactical_squad_npc( who ) ) {
        return false;
    }

    const tripoint_bub_ms my_pos = who.pos_bub( here );
    const bool raider = is_crossed_raider_npc( who );
    const Creature *hostile = find_primary_hostile_mut( who, here, 42 );

    if( who.in_vehicle ) {
        const optional_vpart_position vp = here.veh_at( my_pos );
        if( !vp ) {
            who.in_vehicle = false;
            who.controlling_vehicle = false;
            return false;
        }
        vehicle &veh = vp->vehicle();

        if( who.controlling_vehicle ) {
            const bool usable = !veh.is_falling && !veh.is_in_water() &&
                                veh.safe_velocity( here, true ) >= 400;
            if( !usable ) {
                if( get_player_character().sees( here, my_pos ) ) {
                    add_msg( m_info, "%s 的载具损毁/断油，全员立刻跳车转入徒步作战！", who.disp_name() );
                }
                dismount_entire_crew( veh, who, here );
                who.mod_moves( -100 );
                return true;
            }

            const tripoint_abs_ms cur_abs = veh.pos_abs();
            if( std::abs( veh.cruise_velocity ) >= 400 && rl_dist( cur_abs, mem.last_drive_pos ) <= 1 ) {
                mem.stuck_turns++;
            } else {
                mem.stuck_turns = 0;
            }
            mem.last_drive_pos = cur_abs;

            if( !is_safe_vehicle_margin( my_pos, 10 ) ) {
                // Approaching reality bubble edge -> brake & dismount cleanly so vehicle never clips out of bounds!
                dismount_entire_crew( veh, who, here );
                who.mod_moves( -100 );
                return true;
            }

            if( mem.stuck_turns >= 5 ) {
                if( get_player_character().sees( here, my_pos ) ) {
                    add_msg( m_info, "%s 见车辆受阻，果断停车率全车人员下车展开步兵队形！", who.disp_name() );
                }
                dismount_entire_crew( veh, who, here );
                who.mod_moves( -100 );
                return true;
            }

            // Tactical arrival braking + whole-crew synchronized dismount!
            if( hostile != nullptr ) {
                const int hdist = rl_dist( my_pos, hostile->pos_bub( here ) );
                const int engage_dist = raider ? 14 : 18;
                if( hdist <= engage_dist ) {
                    veh.cruise_velocity = 0;
                    if( std::abs( veh.velocity ) > 650 ) {
                        veh.thrust( here, veh.velocity > 0 ? -1 : 1 );
                        who.mod_moves( -100 );
                        return true;
                    }
                    if( get_player_character().sees( here, my_pos ) ) {
                        add_msg( raider ? m_bad : m_warning,
                                 raider
                                 ? "%s 猛踩刹车停稳！全车血十字狂笑着推开车门扑了出来！"
                                 : "%s 将军车横停急刹，大喊：「发现敌情！全员立刻下车，依托车体展开防线！」",
                                 who.disp_name() );
                    }
                    dismount_entire_crew( veh, who, here );
                    who.mod_moves( -80 );
                    return false;
                }
            }

            if( !veh.engine_on ) {
                for( const int eng_idx : veh.engines ) {
                    if( !veh.part( eng_idx ).is_broken() ) {
                        veh.part( eng_idx ).enabled = true;
                    }
                }
                veh.engine_on = true;
                sounds::sound( my_pos, 32, sounds::sound_t::movement, "轰隆——载具引擎发动轰鸣！" );
            }

            const double cur_deg = units::to_degrees( veh.face.dir() );
            double target_deg = cur_deg;
            bool has_goal_dir = false;
            if( hostile != nullptr ) {
                const tripoint_bub_ms hp = hostile->pos_bub( here );
                target_deg = std::atan2( static_cast<double>( hp.y() - my_pos.y() ),
                                         static_cast<double>( hp.x() - my_pos.x() ) ) * ( 180.0 / PI_VAL );
                if( target_deg < 0.0 ) {
                    target_deg += 360.0;
                }
                has_goal_dir = true;
            } else {
                double best_road_deg = cur_deg;
                int best_road_score = -1;
                for( int offset = -45; offset <= 45; offset += 15 ) {
                    double cand_deg = std::fmod( cur_deg + offset + 360.0, 360.0 );
                    if( !is_driving_lane_clear( here, veh, who, my_pos, cand_deg, 6 ) ) {
                        continue;
                    }
                    int road_pts = 0;
                    const double rad = cand_deg * ( PI_VAL / 180.0 );
                    for( int s = 2; s <= 7; ++s ) {
                        const tripoint_bub_ms pr( my_pos.x() + static_cast<int>( std::lround( std::cos( rad ) * s ) ),
                                                  my_pos.y() + static_cast<int>( std::lround( std::sin( rad ) * s ) ),
                                                  my_pos.z() );
                        if( here.inbounds( pr ) &&
                            ( here.ter( pr ) == ter_t_pavement.id() || here.ter( pr ) == ter_t_pavement_y.id() ) ) {
                            road_pts += 2;
                        }
                    }
                    const int score = road_pts * 10 - std::abs( offset );
                    if( score > best_road_score ) {
                        best_road_score = score;
                        best_road_deg = cand_deg;
                        has_goal_dir = true;
                    }
                }
                target_deg = best_road_deg;
            }

            if( mem.reverse_turns > 0 ) {
                --mem.reverse_turns;
                veh.cruise_velocity = -600;
                veh.turn( vehicles::steer_increment );
                who.mod_moves( -100 );
                return true;
            }

            double delta = std::fmod( target_deg - cur_deg + 540.0, 360.0 ) - 180.0;
            bool yield_blocker = false;
            const bool lane_clear = is_driving_lane_clear( here, veh, who, my_pos, cur_deg, 6, &yield_blocker );

            if( !lane_clear ) {
                const bool left_ok = is_driving_lane_clear( here, veh, who, my_pos,
                                     std::fmod( cur_deg - 30.0 + 360.0, 360.0 ), 5 );
                const bool right_ok = is_driving_lane_clear( here, veh, who, my_pos,
                                      std::fmod( cur_deg + 30.0, 360.0 ), 5 );
                if( yield_blocker ) {
                    veh.cruise_velocity = 0;
                    if( std::abs( veh.velocity ) > 400 ) {
                        veh.thrust( here, veh.velocity > 0 ? -1 : 1 );
                    } else {
                        veh.stop( here );
                    }
                    if( ( calendar::turn - mem.last_shout ) >= 6_turns ) {
                        mem.last_shout = calendar::turn;
                        sounds::sound( my_pos, 26, sounds::sound_t::alarm, "哔哔——！让开道路！" );
                    }
                    if( left_ok ) {
                        veh.turn( -vehicles::steer_increment );
                        veh.cruise_velocity = 500;
                    } else if( right_ok ) {
                        veh.turn( vehicles::steer_increment );
                        veh.cruise_velocity = 500;
                    }
                } else if( left_ok && !right_ok ) {
                    veh.turn( -vehicles::steer_increment );
                    veh.cruise_velocity = 700;
                } else if( right_ok && !left_ok ) {
                    veh.turn( vehicles::steer_increment );
                    veh.cruise_velocity = 700;
                } else if( left_ok && right_ok ) {
                    veh.turn( delta < 0.0 ? -vehicles::steer_increment : vehicles::steer_increment );
                    veh.cruise_velocity = 800;
                } else {
                    mem.reverse_turns = 2;
                    veh.cruise_velocity = -500;
                }
            } else {
                if( has_goal_dir && std::abs( delta ) >= 12.0 ) {
                    veh.turn( delta > 0.0 ? vehicles::steer_increment : -vehicles::steer_increment );
                }
                const int max_tactical_vel = raider ? 1800 : 1200;
                const int safe_cap = std::max( 600, std::min( max_tactical_vel, veh.safe_velocity( here, true ) ) );
                veh.cruise_velocity = ( hostile != nullptr ) ? safe_cap : std::min( 900, safe_cap );
            }
            who.mod_moves( -100 );
            return true;
        }

        // Passenger inside allied vehicle
        Character *drv = veh.get_driver( here );
        const bool allied_driving = drv != nullptr && !drv->is_dead_state() &&
                                    std::abs( veh.velocity ) >= 650 && std::abs( veh.cruise_velocity ) >= 200;
        if( hostile != nullptr && rl_dist( my_pos, hostile->pos_bub( here ) ) <= 18 && !allied_driving ) {
            return dismount_npc_cleanly( who, here, &veh, mem );
        }
        if( allied_driving ) {
            const item_location wield = who.get_wielded_item();
            if( hostile != nullptr && wield && wield->is_gun() ) {
                return false;
            }
            who.mod_moves( -100 );
            return true;
        }
        return false;
    }

    // On foot: board nearby allied-driven or unoccupied vehicle if out of CQB
    if( calendar::turn < mem.dismount_cooldown_until ) {
        return false;
    }
    if( hostile != nullptr && rl_dist( my_pos, hostile->pos_bub( here ) ) <= 14 ) {
        return false;
    }

    for( const wrapped_vehicle &wv : here.get_vehicles() ) {
        if( wv.v == nullptr ) {
            continue;
        }
        vehicle &veh = *wv.v;
        if( rl_dist( my_pos, veh.pos_bub( here ) ) > 10 || veh.is_moving() ) {
            continue;
        }
        Character *drv = veh.get_driver( here );
        if( drv == nullptr || drv->is_dead_state() || drv == &who ) {
            continue;
        }
        const npc *drv_npc = drv->as_npc();
        if( drv_npc == nullptr || drv_npc->get_faction() != who.get_faction() ) {
            continue;
        }
        if( const std::optional<tripoint_bub_ms> seat = find_free_passenger_seat( veh, here ) ) {
            if( rl_dist( my_pos, *seat ) <= 1 ) {
                if( safe_board_vehicle( here, *seat, who ) ) {
                    who.mod_moves( -100 );
                    return true;
                }
            } else if( step_npc_toward( who, here, *seat ) ) {
                return true;
            }
        }
    }

    if( !is_vehicle_operator_role( who ) ) {
        return false;
    }
    const bool wants_vehicle = raider || ( hostile != nullptr && rl_dist( my_pos, hostile->pos_bub( here ) ) >= 18 );
    if( !wants_vehicle ) {
        return false;
    }

    vehicle *best_veh = nullptr;
    tripoint_bub_ms best_seat = my_pos;
    int best_dist = 11;
    for( const wrapped_vehicle &wv : here.get_vehicles() ) {
        if( wv.v == nullptr ) {
            continue;
        }
        vehicle &veh = *wv.v;
        if( veh.is_moving() || veh.get_driver( here ) != nullptr ) {
            continue;
        }
        if( rl_dist( my_pos, veh.pos_bub( here ) ) > 12 || !is_vehicle_usable_for_npc( veh, here ) ) {
            continue;
        }
        if( const std::optional<tripoint_bub_ms> seat = find_free_driver_seat( veh, here ) ) {
            const int d = rl_dist( my_pos, *seat );
            if( d < best_dist ) {
                best_dist = d;
                best_veh = &veh;
                best_seat = *seat;
            }
        }
    }

    if( best_veh != nullptr ) {
        if( best_dist <= 1 ) {
            if( safe_board_vehicle( here, best_seat, who ) ) {
                who.controlling_vehicle = true;
                mem.last_drive_pos = best_veh->pos_abs();
                mem.stuck_turns = 0;
                who.mod_moves( -100 );
                return true;
            }
        } else if( step_npc_toward( who, here, best_seat ) ) {
            return true;
        }
    }

    return false;
}

// ==================== Node 2: Perimeter Quarantine + Biohazard PPE / Blood Screening ====================
bool evaluate_perimeter_guard( npc &who, map &here, float current_danger, NpcTacticalMemory &mem )
{
    if( !is_perimeter_guard_npc( who ) ) {
        return false;
    }
    if( current_danger > 6.0f ) {
        return false;
    }

    Character &player = get_player_character();
    const tripoint_bub_ms my_pos = who.pos_bub( here );
    const tripoint_bub_ms pl_pos = player.pos_bub( here );
    if( my_pos.z() != pl_pos.z() ) {
        return false;
    }
    const int dist = rl_dist( my_pos, pl_pos );
    if( dist > 18 ) {
        if( mem.stage > 0 && mem.stage < 3 ) {
            mem.stage = 0;
        }
        return false;
    }
    if( !who.sees( here, player ) ) {
        return false;
    }

    const bool mil = is_military_guard( who );
    const item_location pl_wield = player.get_wielded_item();
    const bool pl_armed_gun = pl_wield && pl_wield->is_gun();
    const bool can_shout = ( calendar::turn - mem.last_shout ) >= 5_turns;

    // Crossed Lore Biohazard Check:
    // 1. Visible Crossed rash / fresh tainted blood on gear -> immediate panic & lethal quarantine!
    // 2. Clean sealed PPE (mouth+eyes env_resist >= 5) + no taint + unarmed -> guarded tolerance at outer perimeter!
    const bool pl_visibly_tainted =
        ( eff_crossed_gear_tainted.is_valid() && player.has_effect( eff_crossed_gear_tainted ) ) ||
        ( eff_crossed_s1_surface.is_valid() && player.has_effect( eff_crossed_s1_surface ) ) ||
        ( eff_crossed_s3_prodrome.is_valid() && player.has_effect( eff_crossed_s3_prodrome ) ) ||
        ( eff_crossed_s4_rash.is_valid() && player.has_effect( eff_crossed_s4_rash ) );

    const bool pl_clean_ppe = !pl_visibly_tainted && !pl_armed_gun &&
                              player.get_env_resist( bp_mouth.id() ) >= 5 &&
                              player.get_env_resist( bp_eyes.id() ) >= 4;

    auto escalate_squad_lethal = [&]( const char *shout_msg ) {
        mem.stage = 3;
        mem.last_shout = calendar::turn;
        sounds::sound( my_pos, 32, sounds::sound_t::speech, shout_msg );
        add_msg( m_bad, "%s 厉声大喊：%s", who.disp_name(), shout_msg );
        tactical_ai::record_creature_bark( who, "全员开火！击毙闯入者！", 6_turns );
        tactical_ai::record_creature_intent( who, tactical_ai::AiIntent::COMBAT, 8_turns );
        who.set_attitude( NPCATT_KILL );
        for( npc &ally : g->all_npcs() ) {
            if( &ally == &who || ally.is_dead() || ally.is_player_ally() ) {
                continue;
            }
            if( rl_dist( my_pos, ally.pos_bub( here ) ) <= 18 && is_perimeter_guard_npc( ally ) &&
                ally.get_faction() == who.get_faction() ) {
                ally.set_attitude( NPCATT_KILL );
                g_npc_tactical_mem[ally.getID().get_value()].stage = 3;
                tactical_ai::record_creature_intent( ally, tactical_ai::AiIntent::COMBAT, 8_turns );
            }
        }
        who.regen_ai_cache();
    };

    // Biohazard Tainted Blood / Rash Panic (within 11 tiles!)
    if( pl_visibly_tainted && dist <= 11 ) {
        escalate_squad_lethal(
            "「警报！！那个人身上沾着新鲜感染血/红疹！！绝不能让他靠近防线——全员开火击毙！！」" );
        return false;
    }

    // Clean Sealed PPE + Unarmed -> hold fire outside 5 tiles (allows peaceful passing/dialogue!)
    if( pl_clean_ppe && dist >= 6 && dist <= 14 ) {
        if( can_shout ) {
            mem.last_shout = calendar::turn;
            mem.stage = 0;
            add_msg( m_info,
                     "%s 端详了你的干净防化面具与空手姿态：「防化规范合格，没有血污……别硬闯车队内部，你可以在外围通行或对话。」",
                     who.disp_name() );
        }
        return false;
    }

    const bool inner_timeout = ( mem.stage >= 2 ) && ( calendar::turn - mem.inner_entered >= 4_turns );
    if( dist <= 5 || inner_timeout || ( mem.stage >= 1 && dist <= 8 && pl_armed_gun ) ) {
        escalate_squad_lethal( mil
                               ? "「你越过军事封锁线了！！全员自由开火，直接击毙闯入者！！」"
                               : "「警告无效！这人想硬闯抢物资——开枪干掉他！！」" );
        return false;
    }

    if( dist <= 9 ) {
        if( mem.stage < 2 ) {
            mem.stage = 2;
            mem.inner_entered = calendar::turn;
            mem.last_shout = calendar::turn;
            const char *msg = mil
                              ? "「最后一次警告！！立刻举手后退（或收起武器穿戴干净防化装备）！再前进一步直接射杀！！」"
                              : "「别再往前迈一步！！枪口已经瞄准你了，立刻滚出去！！」";
            sounds::sound( my_pos, 26, sounds::sound_t::speech, msg );
            add_msg( m_warning, "%s 端起武器瞄准你怒吼：%s", who.disp_name(), msg );
            tactical_ai::record_creature_bark( who, mil ? "最后警告！立刻后退！" : "再进一步就开枪！", 6_turns );
            tactical_ai::record_creature_intent( who, tactical_ai::AiIntent::ALERT, 6_turns );
            for( npc &ally : g->all_npcs() ) {
                if( &ally != &who && !ally.is_dead() && rl_dist( my_pos, ally.pos_bub( here ) ) <= 16 &&
                    ally.get_faction() == who.get_faction() ) {
                    auto &am = g_npc_tactical_mem[ally.getID().get_value()];
                    if( am.stage < 2 ) {
                        am.stage = 2;
                        am.inner_entered = calendar::turn;
                    }
                }
            }
            who.mod_moves( -100 );
            return true;
        }
        if( can_shout ) {
            mem.last_shout = calendar::turn;
            add_msg( m_warning, "%s 扣住扳机厉声喝道：「数到三还不退后就开枪！」", who.disp_name() );
        }
        who.mod_moves( -100 );
        return true;
    }

    if( dist <= 15 ) {
        if( mem.stage < 1 || can_shout ) {
            mem.stage = std::max( mem.stage, 1 );
            mem.last_shout = calendar::turn;
            const char *msg = mil
                              ? "「停步！这里是国民警卫队军车防线与检疫区！禁止携带武器靠近，立刻后退！」"
                              : "「站住！这家超市已经被我们接管了！外面全是疯子，不准靠近，否则开火！」";
            sounds::sound( my_pos, 24, sounds::sound_t::speech, msg );
            add_msg( m_warning, "%s 朝你挥枪警告：%s", who.disp_name(), msg );
            tactical_ai::record_creature_bark( who, mil ? "停步！前方军事检疫区！" : "站住！禁区禁止靠近！", 5_turns );
            tactical_ai::record_creature_intent( who, tactical_ai::AiIntent::ALERT, 6_turns );
            who.mod_moves( -100 );
            return true;
        }
    }

    return false;
}

// ==================== Node 3: Visible Demand-Driven Architectural Construction ====================
bool evaluate_blueprint_fortification( npc &who, map &here, float current_danger,
                                       const SquadBlackboardEntry &sq, NpcTacticalMemory &mem )
{
    if( who.is_dead() || who.in_vehicle ) {
        return false;
    }
    // Allow real visible construction even with distant gunfire; only pause if directly threatened within <= 7 tiles!
    if( current_danger > 22.0f || mem.builds_done >= 32 ) {
        return false;
    }
    const tripoint_bub_ms my_pos = who.pos_bub( here );
    if( sq.designated_target != nullptr && rl_dist( my_pos, sq.designated_target->pos_bub( here ) ) <= 7 ) {
        return false;
    }

    auto bp_it = g_squad_blueprints.find( sq.commander_id );
    if( bp_it == g_squad_blueprints.end() || !bp_it->second.initialized ) {
        return false;
    }
    SquadDefenseBlueprint &bp = bp_it->second;

    // Up to 2 active builders per squad (non-commander slots) build while Commander & riflemen stand overwatch!
    const int my_id = who.getID().get_value();
    bool is_builder = ( sq.member_ids.size() <= 1 );
    if( !is_builder && my_id != sq.commander_id ) {
        const std::size_t n = sq.member_ids.size();
        if( my_id == sq.member_ids[n - 1] || ( n >= 3 && my_id == sq.member_ids[n - 2] ) ) {
            is_builder = true;
        }
    }
    if( !is_builder ) {
        return false;
    }

    // Count progress & find next uncompleted architectural task!
    int done_cnt = 0;
    int total_cnt = static_cast<int>( bp.tasks.size() );
    for( const BlueprintTask &t : bp.tasks ) {
        if( t.completed ) {
            ++done_cnt;
        }
    }

    for( BlueprintTask &task : bp.tasks ) {
        if( task.completed ) {
            continue;
        }
        const tripoint_bub_ms pt = here.get_bub( task.pos );
        if( !here.inbounds( pt ) || pt.z() != my_pos.z() || here.veh_at( pt ) ) {
            task.completed = true;
            continue;
        }

        // Validate target ID & skip if already satisfied
        if( task.layer == BuildLayer::TERRAIN ) {
            const ter_str_id target_ter( task.target_id );
            if( !target_ter.is_valid() || here.ter( pt ) == target_ter.id() ) {
                task.completed = true;
                continue;
            }
        } else if( task.layer == BuildLayer::FURNITURE ) {
            const furn_str_id target_furn( task.target_id );
            if( !target_furn.is_valid() || here.furn( pt ) == target_furn.id() || here.impassable( pt ) ) {
                task.completed = true;
                continue;
            }
        } else if( task.layer == BuildLayer::TRAP ) {
            const trap_str_id target_trap( task.target_id );
            if( !target_trap.is_valid() || here.tr_at( pt ).id != trap_str_id::NULL_ID() || here.impassable( pt ) ) {
                task.completed = true;
                continue;
            }
        }

        const int dist = rl_dist( my_pos, pt );
        if( dist == 0 ) {
            for( const tripoint_bub_ms &adj : here.points_in_radius( my_pos, 1 ) ) {
                if( adj != my_pos && here.inbounds( adj ) && !here.impassable( adj ) &&
                    get_creature_tracker().creature_at( adj ) == nullptr ) {
                    who.move_to( adj );
                    return true;
                }
            }
            return false;
        }

        if( dist > 1 ) {
            if( dist <= 16 && step_npc_toward( who, here, pt ) ) {
                return true;
            }
            return false;
        }

        if( get_creature_tracker().creature_at( pt ) != nullptr ) {
            continue;
        }

        // Execute diverse CCB construction!
        if( task.layer == BuildLayer::TERRAIN ) {
            here.ter_set( pt, ter_str_id( task.target_id ).id() );
            who.mod_moves( -180 );
        } else if( task.layer == BuildLayer::FURNITURE ) {
            here.furn_set( pt, furn_str_id( task.target_id ).id() );
            if( task.light_fire ) {
                here.add_field( pt, fd_fire, 1, 2_hours );
            }
            who.mod_moves( -160 );
        } else if( task.layer == BuildLayer::TRAP ) {
            here.trap_set( pt, trap_str_id( task.target_id ).id() );
            who.mod_moves( -140 );
        }

        task.completed = true;
        ++done_cnt;
        mem.builds_done++;
        tactical_ai::record_creature_intent( who, tactical_ai::AiIntent::BUILD, 5_turns );
        tactical_ai::record_creature_bark( who, "修筑" + task.display_label, 4_turns );
        sounds::sound( pt, 18, sounds::sound_t::activity, "叮当——砰砰！据点施工敲打声！" );
        if( get_player_character().sees( here, my_pos ) &&
            ( calendar::turn - bp.last_build_callout ) >= 3_turns ) {
            bp.last_build_callout = calendar::turn;
            add_msg( m_info, "%s 为据点建成了【%s】！（建设进度 %d/%d）",
                     who.disp_name(), task.display_label, done_cnt, total_cnt );
        }
        return true;
    }

    return false;
}

// ==================== Node 4: Dedicated Firing Posts + Formation March & Bounding Assault ====================
bool evaluate_squad_formation_and_posts( npc &who, map &here, const SquadBlackboardEntry &sq,
        NpcTacticalMemory &mem )
{
    if( who.in_vehicle ) {
        return false;
    }
    const tripoint_bub_ms my_pos = who.pos_bub( here );
    const int my_id = who.getID().get_value();
    int my_slot = 0;
    for( std::size_t i = 0; i < sq.member_ids.size(); ++i ) {
        if( sq.member_ids[i] == my_id ) {
            my_slot = static_cast<int>( i );
            break;
        }
    }

    const bool is_cmd = ( my_id == sq.commander_id );
    const Creature *hostile = sq.designated_target;
    const item_location wield = who.get_wielded_item();
    const bool has_gun = wield && wield->is_gun();

    // Commander periodic tactical callouts
    if( is_cmd && sq.member_ids.size() >= 2 && hostile != nullptr &&
        ( calendar::turn - mem.last_order_shout ) >= 14_turns ) {
        mem.last_order_shout = calendar::turn;
        const char *order_msg = sq.is_defender
                                ? "「全员按指定射击位就位！依托沙袋与车体集火同一目标，严禁散乱追击！」"
                                : "「保持楔形攻击队形交替跃进！前锋压制，两翼包抄集火！」";
        sounds::sound( my_pos, 26, sounds::sound_t::speech, order_msg );
        tactical_ai::record_creature_bark( who, sq.is_defender ? "各就各位！集火目标！" : "楔形推进！两翼包抄！", 6_turns );
        tactical_ai::record_creature_intent( who, sq.is_defender ? tactical_ai::AiIntent::COMBAT : tactical_ai::AiIntent::FLANK, 6_turns );
        if( get_player_character().sees( here, my_pos ) ) {
            add_msg( sq.is_raider ? m_bad : m_info, "%s 挥手下令：%s", who.disp_name(), order_msg );
        }
    }

    // ---------- MODE A: Dedicated Blueprint Firing Posts (Orderly Defense) ----------
    if( sq.is_defender ) {
        const tripoint_bub_ms anchor = here.get_bub( sq.anchor );
        const int dist_from_anchor = rl_dist( my_pos, anchor );

        // A1. Close-quarters tactical step-back (<= 3 tiles) so ranged defenders don't break formation into melee!
        if( has_gun && hostile != nullptr && rl_dist( my_pos, hostile->pos_bub( here ) ) <= 3 ) {
            const tripoint_bub_ms hp = hostile->pos_bub( here );
            const tripoint_bub_ms retreat_pt(
                my_pos.x() + ( my_pos.x() >= hp.x() ? 1 : -1 ),
                my_pos.y() + ( my_pos.y() >= hp.y() ? 1 : -1 ),
                my_pos.z() );
            if( here.inbounds( retreat_pt ) && !here.impassable( retreat_pt ) &&
                get_creature_tracker().creature_at( retreat_pt ) == nullptr ) {
                who.move_to( retreat_pt );
                return true;
            }
        }

        // A2. Dedicated Assigned Firing Post from SquadDefenseBlueprint!
        tripoint_bub_ms my_post = anchor;
        auto bp_it = g_squad_blueprints.find( sq.commander_id );
        if( bp_it != g_squad_blueprints.end() && !bp_it->second.firing_posts.empty() ) {
            const auto &posts = bp_it->second.firing_posts;
            my_post = here.get_bub( posts[my_slot % posts.size()] );
        }

        const int dist_to_post = rl_dist( my_pos, my_post );
        // Anti-scatter tether: never wander > 9 tiles from defense anchor!
        if( dist_from_anchor > 9 && ( hostile == nullptr || rl_dist( my_pos, hostile->pos_bub( here ) ) > 4 ) ) {
            if( step_npc_toward( who, here, my_post ) ) {
                return true;
            }
        }

        // March cleanly to dedicated firing post when idle OR when enemy is still > 8 tiles away!
        if( dist_to_post >= 2 && ( hostile == nullptr || rl_dist( my_pos, hostile->pos_bub( here ) ) > 8 ) ) {
            if( step_npc_toward( who, here, my_post ) ) {
                return true;
            }
        }

        // Already standing at assigned firing post (dist <= 1) -> Hold position and let npc::move() fire volleys!
        return false;
    }

    // ---------- MODE B: Wedge Formation March & Bounding Overwatch Assault (Attackers / Raiders) ----------
    if( hostile != nullptr ) {
        const tripoint_bub_ms hp = hostile->pos_bub( here );
        const int hdist = rl_dist( my_pos, hp );

        // Commander Pace Discipline: if wingmen lag > 6 tiles behind while advancing from far out (14..34 tiles),
        // Commander holds 1 turn to let the wedge dress ranks (no lone rambo sprinting ahead!).
        if( is_cmd && sq.wait_for_stragglers && hdist >= 14 && hdist <= 34 ) {
            if( ( calendar::turn - mem.last_order_shout ) >= 8_turns ) {
                mem.last_order_shout = calendar::turn;
                if( get_player_character().sees( here, my_pos ) ) {
                    add_msg( m_bad, "%s 举拳示意暂停：「前锋稍停！两翼跟上楔形队形再推进！」", who.disp_name() );
                }
            }
            if( has_gun ) {
                return false; // Commander lays down covering fire while waiting!
            }
            who.mod_moves( -100 );
            return true;
        }

        // Exact Geometric Wedge Formation Slot relative to Commander + Formation Heading!
        // Slot 0: (0, 0)         [Commander / Point]
        // Slot 1: back 2, left 2 [Left Point]
        // Slot 2: back 2, right 2 [Right Point]
        // Slot 3: back 4, left 4 [Left Flank]
        // Slot 4: back 4, right 4 [Right Flank]
        // Slot 5: back 4, center  [Rear Overwatch]
        static constexpr double w_back[6] = { 0.0, 2.0, 2.0, 4.0, 4.0, 4.0 };
        static constexpr double w_side[6] = { 0.0, -2.0, 2.0, -4.0, 4.0, 0.0 };
        const double fx = std::cos( sq.formation_heading );
        const double fy = std::sin( sq.formation_heading );
        const double px = -fy;
        const double py = fx;

        const int s_idx = my_slot % 6;
        if( !is_cmd && hdist >= 9 && hdist <= 36 ) {
            const tripoint_bub_ms form_slot(
                sq.cmd_pos.x() - static_cast<int>( std::lround( fx * w_back[s_idx] - px * w_side[s_idx] ) ),
                sq.cmd_pos.y() - static_cast<int>( std::lround( fy * w_back[s_idx] - py * w_side[s_idx] ) ),
                my_pos.z() );
            // Bounding Overwatch: odd slots bound on turns 0..1, even slots bound on turns 2..3 (modulo 4)
            const int phase = ( to_turns<int>( calendar::turn - calendar::turn_zero ) / 2 ) % 2;
            const bool my_bound_turn = ( ( my_slot % 2 ) == phase );
            const int slot_err = rl_dist( my_pos, form_slot );
            if( slot_err >= 3 && ( !has_gun || my_bound_turn || slot_err >= 7 ) ) {
                if( here.inbounds( form_slot ) && step_npc_toward( who, here, form_slot ) ) {
                    return true;
                }
            }
        }
    }

    return false;
}

} // namespace

namespace tactical_ai
{

int SpatialCreatureIndex::bucket_idx( int x, int y )
{
    const int bx = std::clamp( x >> BUCKET_SHIFT, 0, GRID_DIM - 1 );
    const int by = std::clamp( y >> BUCKET_SHIFT, 0, GRID_DIM - 1 );
    return by * GRID_DIM + bx;
}

void SpatialCreatureIndex::rebuild( const map &here )
{
    for( auto &b : npc_buckets ) {
        b.clear();
    }
    for( auto &b : mon_buckets ) {
        b.clear();
    }
    built_npc_count = 0;
    for( const npc &guy : g->all_npcs() ) {
        const tripoint_bub_ms p = guy.pos_bub( here );
        npc_buckets[bucket_idx( p.x(), p.y() )].push_back( &guy );
        ++built_npc_count;
    }
    built_mon_count = 0;
    for( const monster &critter : g->all_monsters() ) {
        const tripoint_bub_ms p = critter.pos_bub( here );
        mon_buckets[bucket_idx( p.x(), p.y() )].push_back( &critter );
        ++built_mon_count;
    }
    built_turn = calendar::turn;
}

const SpatialCreatureIndex &SpatialCreatureIndex::for_turn( const map &here )
{
    static SpatialCreatureIndex instance;
    const std::size_t cur_mons = g->num_creatures();
    if( instance.built_turn != calendar::turn ||
        ( instance.built_mon_count + instance.built_npc_count + 1 ) != cur_mons ) {
        instance.rebuild( here );
    }
    return instance;
}

void SpatialCreatureIndex::query_npcs( const tripoint_bub_ms &origin, int radius,
                                       std::vector<const npc *> &out ) const
{
    out.clear();
    const int x0 = std::clamp( ( origin.x() - radius ) >> BUCKET_SHIFT, 0, GRID_DIM - 1 );
    const int x1 = std::clamp( ( origin.x() + radius ) >> BUCKET_SHIFT, 0, GRID_DIM - 1 );
    const int y0 = std::clamp( ( origin.y() - radius ) >> BUCKET_SHIFT, 0, GRID_DIM - 1 );
    const int y1 = std::clamp( ( origin.y() + radius ) >> BUCKET_SHIFT, 0, GRID_DIM - 1 );
    for( int by = y0; by <= y1; ++by ) {
        for( int bx = x0; bx <= x1; ++bx ) {
            const auto &b = npc_buckets[by * GRID_DIM + bx];
            for( const npc *guy : b ) {
                out.push_back( guy );
            }
        }
    }
}

void SpatialCreatureIndex::query_monsters( const tripoint_bub_ms &origin, int radius,
        std::vector<const monster *> &out ) const
{
    out.clear();
    const int x0 = std::clamp( ( origin.x() - radius ) >> BUCKET_SHIFT, 0, GRID_DIM - 1 );
    const int x1 = std::clamp( ( origin.x() + radius ) >> BUCKET_SHIFT, 0, GRID_DIM - 1 );
    const int y0 = std::clamp( ( origin.y() - radius ) >> BUCKET_SHIFT, 0, GRID_DIM - 1 );
    const int y1 = std::clamp( ( origin.y() + radius ) >> BUCKET_SHIFT, 0, GRID_DIM - 1 );
    for( int by = y0; by <= y1; ++by ) {
        for( int bx = x0; bx <= x1; ++bx ) {
            const auto &b = mon_buckets[by * GRID_DIM + bx];
            for( const monster *m : b ) {
                out.push_back( m );
            }
        }
    }
}

Creature *get_squad_focus_target( const npc &who, map &here )
{
    if( !is_tactical_squad_npc( who ) ) {
        return nullptr;
    }
    rebuild_sector_and_blackboard( here );
    const auto it = g_sector_state.npc_to_squad.find( who.getID().get_value() );
    if( it == g_sector_state.npc_to_squad.end() ) {
        return nullptr;
    }
    Creature *t = it->second.designated_target;
    if( t == nullptr || t->is_dead_state() || !who.sees( here, *t ) ) {
        return nullptr;
    }
    return t;
}

bool tick_npc_decision_tree( npc &who, map &here, float current_danger )
{
    if( who.is_dead() || who.is_hallucination() ) {
        return false;
    }
    // Fast-path exit for all vanilla hub NPCs, shopkeepers, and player followers (zero overhead & zero regression!)
    if( !is_tactical_squad_npc( who ) ) {
        return false;
    }

    rebuild_sector_and_blackboard( here );

    if( g_npc_tactical_mem.size() > 512 ) {
        g_npc_tactical_mem.clear();
    }
    NpcTacticalMemory &mem = g_npc_tactical_mem[who.getID().get_value()];

    // Priority 1: Real Vanilla Vehicle Operations (driving, 3-tile avoidance, braking & synchronized whole-crew dismount)
    if( evaluate_npc_vehicle_ops( who, here, mem ) ) {
        return true;
    }

    // Priority 2: Perimeter Quarantine + Crossed Biohazard PPE & Tainted-Blood Screening
    if( evaluate_perimeter_guard( who, here, current_danger, mem ) ) {
        return true;
    }

    const auto sq_it = g_sector_state.npc_to_squad.find( who.getID().get_value() );
    if( sq_it != g_sector_state.npc_to_squad.end() ) {
        // Priority 3: Purposeful Blueprint Fortification (designated Engineer builds while riflemen cover!)
        if( evaluate_blueprint_fortification( who, here, current_danger, sq_it->second, mem ) ) {
            return true;
        }
        // Priority 4: Dedicated Firing Posts + Wedge Formation March & Bounding Overwatch Assault
        if( evaluate_squad_formation_and_posts( who, here, sq_it->second, mem ) ) {
            return true;
        }
    }

    return false;
}

bool tick_monster_tactical_ai( monster &mon, map &here )
{
    if( mon.is_dead() ) {
        return false;
    }

    const bool is_crossed = mon.in_species( species_CROSSED );
    const bool is_human_rally = !is_crossed && is_crossed_mod_active() &&
                                ( mon.faction == mfaction_str_id( "human" ) ||
                                  mon.faction == mfaction_str_id( "crossed_defenders" ) );
    // O(1) instant skip for ALL vanilla core pack monsters!
    if( !is_crossed && !is_human_rally ) {
        return false;
    }

    // Decapitation Frenzy Collapse: frenzied Crossed lose all command cohesion and
    // blindly attack the nearest living creature (including other Crossed!) every turn.
    if( is_crossed && eff_crossed_frenzy.is_valid() && mon.has_effect( eff_crossed_frenzy ) ) {
        const tripoint_bub_ms fpos = mon.pos_bub( here );
        Creature *nearest = nullptr;
        int best_dist = 7;
        for( const tripoint_bub_ms &pt : here.points_in_radius( fpos, 6 ) ) {
            if( pt == fpos || !here.inbounds( pt ) ) {
                continue;
            }
            Creature *crit = get_creature_tracker().creature_at( pt );
            if( crit == nullptr || crit == &mon || crit->is_dead_state() ) {
                continue;
            }
            const int d = rl_dist( fpos, pt );
            if( d < best_dist ) {
                best_dist = d;
                nearest = crit;
            }
        }
        if( nearest != nullptr ) {
            if( best_dist <= 1 ) {
                if( one_in( 3 ) ) {
                    record_creature_bark( mon, "哈哈哈哈！全都宰了！", 4_turns );
                }
                mon.melee_attack( *nearest );
                return true;
            }
            mon.set_dest( here.get_abs( nearest->pos_bub( here ) ) );
            return false;
        }
    }

    const uintptr_t key = reinterpret_cast<uintptr_t>( &mon );
    if( g_mon_tactical_cd.size() > 2048 ) {
        g_mon_tactical_cd.clear();
    }
    const auto it = g_mon_tactical_cd.find( key );
    if( it != g_mon_tactical_cd.end() && calendar::turn < it->second ) {
        return false;
    }
    g_mon_tactical_cd[key] = calendar::turn + time_duration::from_turns( rng( 10, 18 ) );

    rebuild_sector_and_blackboard( here );
    const tripoint_bub_ms my_pos = mon.pos_bub( here );

    // ---------- Human Rally Beacon & Civilian Evacuation ----------
    if( is_human_rally ) {
        if( g_sector_state.human_rally_beacons.empty() ) {
            return false;
        }
        tripoint_bub_ms nearest_beacon = g_sector_state.human_rally_beacons.front();
        int best_d = rl_dist( my_pos, nearest_beacon );
        for( const tripoint_bub_ms &b : g_sector_state.human_rally_beacons ) {
            const int d = rl_dist( my_pos, b );
            if( d < best_d ) {
                best_d = d;
                nearest_beacon = b;
            }
        }
        // Fleeing civilians & loose cops/militia within 8..32 tiles actively rally to the nearest Human Defense Line!
        if( best_d >= 7 && best_d <= 32 ) {
            mon.set_dest( here.get_abs( nearest_beacon ) );
        }
        return false;
    }

    // ---------- Crossed Alpha Command Aura + Coordinated Siege Breaching/Trapping ----------
    bool under_alpha_command = false;
    for( const tripoint_bub_ms &ap : g_sector_state.alpha_positions ) {
        if( rl_dist( my_pos, ap ) <= 28 ) {
            under_alpha_command = true;
            break;
        }
    }

    // When commanded by an Alpha (and NOT frenzied after decapitation), push coherently toward Human Defense Lines!
    if( under_alpha_command && ( !eff_crossed_frenzy.is_valid() || !mon.has_effect( eff_crossed_frenzy ) ) ) {
        if( !g_sector_state.human_rally_beacons.empty() ) {
            tripoint_bub_ms target_line = g_sector_state.human_rally_beacons.front();
            int best_d = rl_dist( my_pos, target_line );
            for( const tripoint_bub_ms &b : g_sector_state.human_rally_beacons ) {
                const int d = rl_dist( my_pos, b );
                if( d < best_d ) {
                    best_d = d;
                    target_line = b;
                }
            }
            if( best_d >= 6 && best_d <= 36 ) {
                mon.set_dest( here.get_abs( target_line ) );
            }
        }
    }

    const std::string mid = mon.type->id.str();
    const bool is_trapper = mid.find( "trapper" ) != std::string::npos || mid.find( "alpha" ) != std::string::npos;
    const bool is_breacher = mid.find( "breacher" ) != std::string::npos ||
                             mid.find( "arsonist" ) != std::string::npos ||
                             mid.find( "grenadier" ) != std::string::npos ||
                             mid.find( "alpha" ) != std::string::npos;
    if( !is_trapper && !is_breacher ) {
        return false;
    }

    if( is_breacher ) {
        for( const tripoint_bub_ms &pt : here.points_in_radius( my_pos, 1 ) ) {
            if( pt == my_pos || !here.inbounds( pt ) ) {
                continue;
            }
            const ter_id tid = here.ter( pt );
            const furn_id fid = here.furn( pt );
            if( tid == ter_t_door_boarded.id() || tid == ter_t_window_boarded.id() ||
                fid == furn_f_barricade_road.id() || fid == furn_f_sandbag_half.id() ) {
                here.add_field( pt, fd_fire, 1, 8_minutes );
                mon.mod_moves( -150 );
                record_creature_bark( mon, "烧光他们的防线！哈哈！", 5_turns );
                record_creature_intent( mon, AiIntent::COMBAT, 5_turns );
                if( get_player_character().sees( here, pt ) ) {
                    add_msg( m_bad, "%s 狞笑着点燃燃烧瓶，将面前的防线工事烧成火墙！", mon.disp_name() );
                }
                return true;
            }
        }
    }

    if( is_trapper ) {
        for( const tripoint_bub_ms &pt : here.points_in_radius( my_pos, 1 ) ) {
            if( pt == my_pos || !here.inbounds( pt ) || get_creature_tracker().creature_at( pt ) != nullptr ) {
                continue;
            }
            if( here.impassable( pt ) || here.tr_at( pt ).id != trap_str_id::NULL_ID() ) {
                continue;
            }
            bool chokepoint = false;
            for( const tripoint_bub_ms &adj : here.points_in_radius( pt, 1 ) ) {
                if( !here.inbounds( adj ) ) {
                    continue;
                }
                if( here.veh_at( adj ) || here.ter( adj ) == ter_t_door_c.id() ||
                    here.ter( adj ) == ter_t_door_o.id() ) {
                    chokepoint = true;
                    break;
                }
            }
            if( chokepoint ) {
                const trap_id tid = one_in( 2 ) ? trap_tr_caltrops.id() : trap_tr_beartrap.id();
                here.trap_set( pt, tid );
                mon.mod_moves( -180 );
                record_creature_bark( mon, "埋好陷阱，等他们踩上来！", 5_turns );
                record_creature_intent( mon, AiIntent::BUILD, 5_turns );
                if( get_player_character().sees( here, pt ) ) {
                    add_msg( m_warning, "%s 鬼祟地在门廊/载具旁埋下了血十字伏击陷阱！", mon.disp_name() );
                }
                return true;
            }
        }
    }

    return false;
}

void tick_dynamic_convoys( map &here )
{
    static const npc_template_id tmpl_mil_officer( "npc_crossed_checkpoint_officer" );
    static const npc_template_id tmpl_mil_soldier( "npc_crossed_convoy_soldier" );
    static const npc_template_id tmpl_raider_driver( "npc_crossed_raider_driver" );
    static const npc_template_id tmpl_raider_leader( "npc_crossed_raider_leader" );
    static const npc_template_id tmpl_raider_gunner( "npc_crossed_raider_gunner" );

    if( !tmpl_mil_officer.is_valid() || !tmpl_mil_soldier.is_valid() ||
        !tmpl_raider_driver.is_valid() || !tmpl_raider_leader.is_valid() ||
        !tmpl_raider_gunner.is_valid() ) {
        return;
    }

    static time_point next_convoy_spawn = calendar::before_time_starts;
    if( next_convoy_spawn > calendar::turn + 400_turns ) {
        next_convoy_spawn = calendar::before_time_starts;
    }
    if( next_convoy_spawn == calendar::before_time_starts ) {
        // Calm natural pacing: first road patrol enters after 75..120 turns (never abrupt on turn 10!)
        next_convoy_spawn = calendar::turn + time_duration::from_turns( rng( 75, 120 ) );
        return;
    }
    if( calendar::turn < next_convoy_spawn ) {
        return;
    }
    next_convoy_spawn = calendar::turn + time_duration::from_turns( rng( 220, 360 ) );

    Character &player = get_player_character();
    const tripoint_bub_ms pl_pos = player.pos_bub( here );
    if( pl_pos.z() != 0 ) {
        return;
    }

    // Strict cap: at most 1 active dynamic road convoy at a time (no traffic spam!)
    int active_npc_vehicles = 0;
    for( const wrapped_vehicle &wv : here.get_vehicles() ) {
        if( wv.v == nullptr ) {
            continue;
        }
        Character *drv = wv.v->get_driver( here );
        if( drv != nullptr && !drv->is_avatar() && !drv->is_dead_state() ) {
            ++active_npc_vehicles;
        }
    }
    if( active_npc_vehicles >= 1 ) {
        return;
    }

    int active_tactical_npcs = 0;
    for( const npc &guy : g->all_npcs() ) {
        if( !guy.is_dead() && is_tactical_squad_npc( guy ) ) {
            ++active_tactical_npcs;
        }
    }
    if( active_tactical_npcs >= 14 ) {
        return;
    }

    bool found_spot = false;
    tripoint_bub_ms spawn_pt = pl_pos;
    units::angle spawn_dir = 0_degrees;

    auto is_road_tile = [&]( const tripoint_bub_ms &p ) {
        if( !here.inbounds( p ) ) {
            return false;
        }
        const ter_id tid = here.ter( p );
        return tid == ter_t_pavement.id() || tid == ter_t_pavement_y.id();
    };

    for( int attempt = 0; attempt < 56; ++attempt ) {
        const double ang = rng_float( 0.0, 2.0 * PI_VAL );
        // Spawn strictly at outer sector edge (44..54 tiles) & OUTSIDE player line-of-sight -> zero pop-in!
        const int rad = rng( 44, 54 );
        const tripoint_bub_ms cand(
            pl_pos.x() + static_cast<int>( std::lround( std::cos( ang ) * rad ) ),
            pl_pos.y() + static_cast<int>( std::lround( std::sin( ang ) * rad ) ),
            0 );
        if( !is_road_tile( cand ) || !is_safe_vehicle_margin( cand, 16 ) ) {
            continue;
        }
        if( player.sees( here, cand ) ) {
            continue;
        }
        // Don't spawn on top of an already crowded road with vehicles nearby
        bool car_nearby = false;
        for( const wrapped_vehicle &wv : here.get_vehicles() ) {
            if( wv.v != nullptr && rl_dist( cand, wv.v->pos_bub( here ) ) <= 10 ) {
                car_nearby = true;
                break;
            }
        }
        if( car_nearby ) {
            continue;
        }
        bool clear = true;
        int road_tiles = 0;
        for( int dy = -3; dy <= 3 && clear; ++dy ) {
            for( int dx = -3; dx <= 3; ++dx ) {
                const tripoint_bub_ms probe( cand.x() + dx, cand.y() + dy, 0 );
                if( !here.inbounds( probe ) || here.impassable( probe ) ||
                    here.furn( probe ) != furn_f_null.id() || here.veh_at( probe ) ||
                    get_creature_tracker().creature_at( probe ) != nullptr ) {
                    clear = false;
                    break;
                }
                if( is_road_tile( probe ) ) {
                    ++road_tiles;
                }
            }
        }
        if( !clear || road_tiles < 28 ) {
            continue;
        }

        int ew_road = 0;
        int ns_road = 0;
        for( int d = -8; d <= 8; ++d ) {
            if( is_road_tile( tripoint_bub_ms( cand.x() + d, cand.y(), 0 ) ) ) {
                ++ew_road;
            }
            if( is_road_tile( tripoint_bub_ms( cand.x(), cand.y() + d, 0 ) ) ) {
                ++ns_road;
            }
        }
        if( ew_road >= ns_road ) {
            spawn_dir = ( pl_pos.x() >= cand.x() ) ? 0_degrees : 180_degrees;
        } else {
            spawn_dir = ( pl_pos.y() >= cand.y() ) ? 90_degrees : 270_degrees;
        }
        spawn_pt = cand;
        found_spot = true;
        break;
    }

    if( !found_spot ) {
        return;
    }

    // Day-1 -> Day-2+ World Escalation (0-6h Outbreak Defense -> 6-24h Siege -> 24h+ Raider Takeover!)
    const int elapsed_hours = to_hours<int>( calendar::turn - calendar::start_of_cataclysm );
    const int roll = rng( 1, 100 );
    bool is_raider = false;
    bool is_police = false;
    if( elapsed_hours < 6 ) {
        // Phase 1 (0..6h): Heavy military & police response, early raider cars
        is_police = ( roll > 55 && roll <= 85 );
        is_raider = ( roll > 85 );
    } else if( elapsed_hours < 24 ) {
        // Phase 2 (6..24h): Fierce frontline tug-of-war
        is_police = ( roll > 30 && roll <= 45 );
        is_raider = ( roll > 45 );
    } else {
        // Phase 3 (24h+): Order collapses, Crossed motor gangs dominate highways
        is_raider = ( roll > 25 );
    }

    std::string vid;
    npc_template_id drv_tmpl = tmpl_mil_officer;
    npc_template_id p1_tmpl = tmpl_mil_soldier;
    npc_template_id p2_tmpl = tmpl_mil_soldier;
    int init_vel = 1200;
    const char *announce = nullptr;

    if( is_raider ) {
        vid = one_in( 2 ) ? "pickup" : "suv";
        drv_tmpl = tmpl_raider_driver;
        p1_tmpl = tmpl_raider_leader;
        p2_tmpl = tmpl_raider_gunner;
        init_vel = 1800;
        announce = "远处街口传来刺耳轮胎摩擦与引擎轰鸣——血十字飙车突击队驾车高速杀来！";
    } else if( is_police ) {
        vid = "policesuv";
        drv_tmpl = tmpl_mil_officer;
        p1_tmpl = tmpl_mil_soldier;
        p2_tmpl = tmpl_mil_soldier;
        init_vel = 1300;
        announce = "远处大道传来警车引擎轰鸣，警方特勤防卫小队正驾车机动驰援！";
    } else {
        vid = one_in( 2 ) ? "humvee" : "armored_car";
        drv_tmpl = tmpl_mil_officer;
        p1_tmpl = tmpl_mil_soldier;
        p2_tmpl = tmpl_mil_soldier;
        init_vel = 1200;
        announce = "远处大道传来重型军车引擎轰鸣——国民警卫队装甲巡逻车正沿街道驶来！";
    }

    const vproto_id vtype( vid );
    if( !vtype.is_valid() ) {
        return;
    }

    vehicle *veh = here.add_vehicle( vtype, spawn_pt, spawn_dir, 80,
                                     veh_spawn_status::PRISTINE, false, true );
    if( veh == nullptr ) {
        return;
    }

    const std::optional<tripoint_bub_ms> drv_seat = find_free_driver_seat( *veh, here );
    if( !drv_seat ) {
        return;
    }

    std::vector<tripoint_bub_ms> pass_seats;
    for( const vpart_reference &seat : veh->get_avail_parts( VPFLAG_BOARDABLE ) ) {
        if( seat.part().has_flag( vp_flag::passenger_flag ) ) {
            continue;
        }
        const tripoint_bub_ms sp = seat.pos_bub( here );
        if( sp == *drv_seat || !here.inbounds( sp ) ) {
            continue;
        }
        if( std::find( pass_seats.begin(), pass_seats.end(), sp ) != pass_seats.end() ) {
            continue;
        }
        if( get_creature_tracker().creature_at( sp ) != nullptr ) {
            continue;
        }
        pass_seats.push_back( sp );
        if( pass_seats.size() >= 2 ) {
            break;
        }
    }

    struct CrewSlot {
        character_id cid;
        tripoint_bub_ms seat;
        bool is_driver;
    };
    std::vector<CrewSlot> crew;
    crew.push_back( { here.place_npc( drv_seat->xy(), drv_tmpl ), *drv_seat, true } );
    if( pass_seats.size() >= 1 ) {
        crew.push_back( { here.place_npc( pass_seats[0].xy(), p1_tmpl ), pass_seats[0], false } );
    }
    if( pass_seats.size() >= 2 ) {
        crew.push_back( { here.place_npc( pass_seats[1].xy(), p2_tmpl ), pass_seats[1], false } );
    }

    g->load_npcs();

    bool driver_boarded = false;
    for( const CrewSlot &slot : crew ) {
        npc *member = g->find_npc( slot.cid );
        if( member == nullptr || member->is_dead() ) {
            continue;
        }
        if( safe_board_vehicle( here, slot.seat, *member ) && slot.is_driver ) {
            member->controlling_vehicle = true;
            driver_boarded = true;
            auto &mem = g_npc_tactical_mem[member->getID().get_value()];
            mem.last_drive_pos = veh->pos_abs();
            mem.stuck_turns = 0;
        }
    }

    if( driver_boarded ) {
        for( const int eng_idx : veh->engines ) {
            if( !veh->part( eng_idx ).is_broken() ) {
                veh->part( eng_idx ).enabled = true;
            }
        }
        veh->engine_on = true;
        veh->cruise_velocity = std::min( init_vel, std::max( 600, veh->safe_velocity( here, true ) ) );
        sounds::sound( spawn_pt, 44, sounds::sound_t::movement, "轰隆隆——车队引擎轰鸣逼近！" );
        if( announce != nullptr ) {
            add_msg( is_raider ? m_bad : m_info, "%s", announce );
        }
    }
}

// ==================== Leader-Led Dynamic Settlements & Territory Warfare Director ====================
namespace
{

enum class SettlementOwner : int {
    HUMAN = 0,
    CROSSED = 1,
    CONTESTED = 2
};

struct DynamicSettlement {
    int id = 0;
    SettlementOwner owner = SettlementOwner::HUMAN;
    int level = 1; // 1=Forward Camp, 2=Fortified Block, 3=Walled City Citadel
    std::string name;
    int leader_npc_id = -1;
    tripoint_abs_ms center_abs = tripoint_abs_ms::zero;
    tripoint_abs_omt omt_pos = tripoint_abs_omt::zero;
    time_point founded_turn = calendar::before_time_starts;
    time_point next_growth_turn = calendar::before_time_starts;
};

std::vector<DynamicSettlement> g_settlements;
int g_next_settlement_id = 1;
time_point g_last_settlement_tick = calendar::before_time_starts;
time_point g_next_seed_attempt = calendar::before_time_starts;

void sync_settlement_overmap_pin( const DynamicSettlement &st )
{
    std::string pin;
    if( st.owner == SettlementOwner::HUMAN ) {
        const char *tier = ( st.level >= 3 ) ? "扩张防线营地" : ( st.level == 2 ? "建屋武装营地" : "前线临时哨卡" );
        pin = "H:g;【人类据点 Lv." + std::to_string( st.level ) + "】" + st.name + "（" + tier + "）";
    } else if( st.owner == SettlementOwner::CROSSED ) {
        const char *tier = ( st.level >= 3 ) ? "血十字扩张营寨" : ( st.level == 2 ? "血十字武装营地" : "血十字掠夺前哨" );
        pin = "C:r;【血十字据点 Lv." + std::to_string( st.level ) + "】" + st.name + "（" + tier + "·斩首可瓦解）";
    } else {
        pin = "!:y;【争夺/已斩首瓦解】" + st.name + "（可趁乱抄掠军火或肃清光复）";
    }
    overmap_buffer.set_seen( st.omt_pos, om_vision_level::full );
    overmap_buffer.add_note( st.omt_pos, pin );
}

void expand_settlement_blueprint_ring( DynamicSettlement &st, map &here )
{
    if( st.leader_npc_id < 0 ) {
        return;
    }
    auto it = g_squad_blueprints.find( st.leader_npc_id );
    if( it == g_squad_blueprints.end() ) {
        return;
    }
    SquadDefenseBlueprint &bp = it->second;
    // Queue the next architectural construction tier (Lv.2 Guardhouse+Brazier+Beds+Workbench; Lv.3 Outer Bastion+Water Tank)
    queue_blueprint_stage( bp, here, st.level );

    // Reinforce garrison by 1 new guard NPC when expanding (respecting global 14-NPC cap!)
    int active_tactical = 0;
    for( const npc &guy : g->all_npcs() ) {
        if( !guy.is_dead() && is_tactical_squad_npc( guy ) ) {
            ++active_tactical;
        }
    }
    if( active_tactical < 14 ) {
        const tripoint_bub_ms anchor = here.get_bub( st.center_abs );
        const npc_template_id reinf_tmpl( st.owner == SettlementOwner::CROSSED
                                          ? "npc_crossed_raider_gunner"
                                          : "npc_crossed_convoy_soldier" );
        if( reinf_tmpl.is_valid() && here.inbounds( anchor ) ) {
            for( const tripoint_bub_ms &cand : here.points_in_radius( anchor, 3 ) ) {
                if( here.inbounds( cand ) && !here.impassable( cand ) && !here.veh_at( cand ) &&
                    get_creature_tracker().creature_at( cand ) == nullptr ) {
                    here.place_npc( cand.xy(), reinf_tmpl );
                    g->load_npcs();
                    break;
                }
            }
        }
    }
}

void try_seed_dynamic_stronghold( map &here, bool seed_crossed )
{
    static const npc_template_id tmpl_colonel( "npc_crossed_leader_colonel" );
    static const npc_template_id tmpl_soldier( "npc_crossed_convoy_soldier" );
    static const npc_template_id tmpl_warlord( "npc_crossed_warlord_smokey" );
    static const npc_template_id tmpl_raider_drv( "npc_crossed_raider_driver" );
    static const npc_template_id tmpl_raider_gun( "npc_crossed_raider_gunner" );

    if( !tmpl_colonel.is_valid() || !tmpl_warlord.is_valid() ) {
        return;
    }

    Character &player = get_player_character();
    const tripoint_bub_ms pl_pos = player.pos_bub( here );
    if( pl_pos.z() != 0 ) {
        return;
    }

    // Spawn strictly OUTSIDE player sight at 45..54 tiles AND >= 72 tiles away from any existing settlement!
    tripoint_bub_ms site = pl_pos;
    bool found = false;
    for( int attempt = 0; attempt < 48; ++attempt ) {
        const double ang = rng_float( 0.0, 2.0 * PI_VAL );
        const int rad = rng( 45, 54 );
        const tripoint_bub_ms cand(
            pl_pos.x() + static_cast<int>( std::lround( std::cos( ang ) * rad ) ),
            pl_pos.y() + static_cast<int>( std::lround( std::sin( ang ) * rad ) ),
            0 );
        if( !here.inbounds( cand ) || !is_safe_vehicle_margin( cand, 16 ) || player.sees( here, cand ) ) {
            continue;
        }
        const tripoint_abs_ms cand_abs = here.get_abs( cand );
        bool too_close_to_other = false;
        for( const DynamicSettlement &ex : g_settlements ) {
            if( rl_dist( cand_abs, ex.center_abs ) < 72 ) {
                too_close_to_other = true;
                break;
            }
        }
        if( too_close_to_other ) {
            continue;
        }
        bool clear = true;
        int paved = 0;
        for( int dy = -4; dy <= 4 && clear; ++dy ) {
            for( int dx = -4; dx <= 4; ++dx ) {
                const tripoint_bub_ms pr( cand.x() + dx, cand.y() + dy, 0 );
                if( !here.inbounds( pr ) || here.impassable( pr ) ||
                    here.furn( pr ) != furn_f_null.id() || here.veh_at( pr ) ||
                    get_creature_tracker().creature_at( pr ) != nullptr ) {
                    clear = false;
                    break;
                }
                const ter_id tid = here.ter( pr );
                if( tid == ter_t_pavement.id() || tid == ter_t_pavement_y.id() || tid == ter_t_sidewalk.id() ) {
                    ++paved;
                }
            }
        }
        if( clear && paved >= 40 ) {
            site = cand;
            found = true;
            break;
        }
    }
    if( !found ) {
        return;
    }

    // Place Leader + 2 builders/guards so they actively BUILD the outpost from scratch on-site!
    const character_id leader_cid = here.place_npc( point_bub_ms( site.x(), site.y() ),
                                    seed_crossed ? tmpl_warlord : tmpl_colonel );
    here.place_npc( point_bub_ms( site.x() - 1, site.y() + 1 ), seed_crossed ? tmpl_raider_drv : tmpl_soldier );
    here.place_npc( point_bub_ms( site.x() + 1, site.y() + 1 ), seed_crossed ? tmpl_raider_gun : tmpl_soldier );
    g->load_npcs();

    DynamicSettlement st;
    st.id = g_next_settlement_id++;
    st.owner = seed_crossed ? SettlementOwner::CROSSED : SettlementOwner::HUMAN;
    st.level = 1;
    st.name = seed_crossed ? "统帅「灰烬」战地前哨" : "陈铁军前线临时哨卡";
    st.leader_npc_id = leader_cid.get_value();
    st.center_abs = here.get_abs( site );
    st.omt_pos = project_to<coords::omt>( st.center_abs );
    st.founded_turn = calendar::turn;
    st.next_growth_turn = calendar::turn + 55_turns;
    g_settlements.push_back( st );
    sync_settlement_overmap_pin( st );

    add_msg( seed_crossed ? m_bad : m_good,
             seed_crossed
             ? "【无线电警报】远处街区侦测到血十字统帅「灰烬」正在扎营施工建立前哨！（大地图 M 已标红点 C）"
             : "【无线电广播】远处大道侦测到陆军上校陈铁军正带队施工建立前线哨卡！（大地图 M 已标绿点 H）" );
}

} // namespace

void tick_settlement_director( map &here )
{
    if( !is_crossed_mod_active() ) {
        return;
    }

    // Reset state cleanly if a new game / earlier save was loaded
    static bool g_citadels_revealed = false;
    if( g_last_settlement_tick > calendar::turn + 10_turns ) {
        g_settlements.clear();
        g_last_settlement_tick = calendar::before_time_starts;
        g_next_seed_attempt = calendar::before_time_starts;
        g_citadels_revealed = false;
    }

    // One-time Radio-Intel Locator for the macro 2x2 (48x48) Walled City-States on the current Overmap!
    if( !g_citadels_revealed && calendar::turn >= calendar::start_of_game + 2_turns ) {
        g_citadels_revealed = true;
        const tripoint_abs_omt pl_omt = get_player_character().pos_abs_omt();
        auto reveal_2x2 = [&]( const std::string &sw_id, const std::string &pin_text, bool is_bad ) -> bool {
            const tripoint_abs_omt found = overmap_buffer.find_closest(
                pl_omt, sw_id, 120, false, ot_match_type::type, true );
            if( found.is_invalid() ) {
                return false;
            }
            // Reveal a 3x3 OMT area around the 2x2 city-state so the entire citadel & approach road show on M map!
            for( int dy = -1; dy <= 1; ++dy ) {
                for( int dx = -1; dx <= 1; ++dx ) {
                    overmap_buffer.set_seen( found + point_rel_omt( dx, dy ), om_vision_level::full );
                }
            }
            overmap_buffer.add_note( found, pin_text );
            const int d_omt = rl_dist( pl_omt, found );
            add_msg( is_bad ? m_bad : m_good,
                     "【战区无线电定位】大地图（M 键）已标出 %s（约 %d 个大地图格处），可驾车沿公路前往！",
                     pin_text, d_omt );
            return true;
        };
        reveal_2x2( "crossed_human_city_sw", "H:G;【人类高墙城邦·苍穹堡垒 (2x2)】气闸检疫城门/司令部/医疗院/军需集市/车库", false );
        reveal_2x2( "crossed_warlord_city_sw", "C:R;【血十字战争巢城·猩红铁砧 (2x2)】超智统帅大殿/军火库/改装车队（斩首可瓦解）", true );
    }
    if( g_last_settlement_tick != calendar::before_time_starts &&
        ( calendar::turn - g_last_settlement_tick ) < 10_turns ) {
        return;
    }
    g_last_settlement_tick = calendar::turn;

    const tripoint_bub_ms pl_pos = get_player_character().pos_bub( here );
    if( pl_pos.z() != 0 ) {
        return;
    }

    // 1. Auto-discover any mapgen-spawned or dynamically formed Leader Strongholds / Warlord Citadels!
    for( const npc &guy : g->all_npcs() ) {
        if( guy.is_dead() || !is_tactical_squad_npc( guy ) || guy.in_vehicle ) {
            continue;
        }
        const bool is_human_leader = !is_crossed_raider_npc( guy ) &&
                                     ( guy.name.find( "陈铁军" ) != std::string::npos ||
                                       guy.name.find( "老周" ) != std::string::npos ||
                                       guy.name.find( "指挥官" ) != std::string::npos );
        const bool is_crossed_warlord = is_crossed_raider_npc( guy ) &&
                                        ( guy.name.find( "灰烬" ) != std::string::npos ||
                                          guy.name.find( "统帅" ) != std::string::npos ||
                                          guy.name.find( "指挥" ) != std::string::npos );
        if( !is_human_leader && !is_crossed_warlord ) {
            continue;
        }

        const tripoint_abs_ms gpos = guy.pos_abs();
        bool already_tracked = false;
        for( const DynamicSettlement &st : g_settlements ) {
            if( rl_dist( st.center_abs, gpos ) <= 28 ) {
                already_tracked = true;
                break;
            }
        }
        if( already_tracked ) {
            continue;
        }

        DynamicSettlement st;
        st.id = g_next_settlement_id++;
        st.owner = is_crossed_warlord ? SettlementOwner::CROSSED : SettlementOwner::HUMAN;
        st.level = ( guy.name.find( "陈铁军" ) != std::string::npos || guy.name.find( "灰烬" ) != std::string::npos ) ? 2 : 1;
        st.name = guy.disp_name() + ( is_crossed_warlord ? "的血十字巢城" : "的防线据点" );
        st.leader_npc_id = guy.getID().get_value();
        st.center_abs = gpos;
        st.omt_pos = project_to<coords::omt>( gpos );
        st.founded_turn = calendar::turn;
        st.next_growth_turn = calendar::turn + 100_turns;
        g_settlements.push_back( st );
        sync_settlement_overmap_pin( st );

        add_msg( is_crossed_warlord ? m_bad : m_good,
                 is_crossed_warlord
                 ? "【大地图情报】发现血十字战争巢城：%s！（已标记红色 C，斩首统帅即可瓦解全城！）"
                 : "【大地图情报】发现人类领袖据点：%s！（已标记绿色 H，穿干净防化装备可靠近交涉交易）",
                 st.name );
    }

    // 2. Distant, natural outpost seeding (first after 120 turns, never right beside player on both sides!)
    if( g_next_seed_attempt == calendar::before_time_starts ) {
        g_next_seed_attempt = calendar::turn + 120_turns;
    } else if( calendar::turn >= g_next_seed_attempt ) {
        int near_human = 0;
        int near_crossed = 0;
        const tripoint_abs_ms pl_abs = here.get_abs( pl_pos );
        for( const DynamicSettlement &st : g_settlements ) {
            if( rl_dist( pl_abs, st.center_abs ) <= 110 ) {
                if( st.owner == SettlementOwner::HUMAN ) {
                    ++near_human;
                } else if( st.owner == SettlementOwner::CROSSED ) {
                    ++near_crossed;
                }
            }
        }
        if( near_human == 0 ) {
            try_seed_dynamic_stronghold( here, false );
            g_next_seed_attempt = calendar::turn + 240_turns;
        } else if( near_crossed == 0 ) {
            try_seed_dynamic_stronghold( here, true );
            g_next_seed_attempt = calendar::turn + 360_turns;
        } else {
            g_next_seed_attempt = calendar::turn + 360_turns;
        }
    }

    // 3. Simulate Live Growth, Leader Decapitation Collapse, Fall & Liberation for loaded settlements!
    const tripoint_abs_ms pl_abs = here.get_abs( pl_pos );
    for( DynamicSettlement &st : g_settlements ) {
        if( rl_dist( pl_abs, st.center_abs ) > 58 ) {
            continue; // Outside active reality bubble -> pause local combat checks safely
        }
        const tripoint_bub_ms sbub = here.get_bub( st.center_abs );
        if( !here.inbounds( sbub ) ) {
            continue;
        }

        // Count live leader, human defenders, and Crossed occupiers within 20 tiles
        bool leader_alive = false;
        int human_defenders = 0;
        int crossed_occupiers = 0;
        bool other_warlord_alive = false;

        for( const npc &guy : g->all_npcs() ) {
            if( guy.is_dead() ) {
                continue;
            }
            const int d = rl_dist( sbub, guy.pos_bub( here ) );
            if( d > 22 ) {
                continue;
            }
            if( guy.getID().get_value() == st.leader_npc_id ) {
                leader_alive = true;
            }
            if( is_crossed_raider_npc( guy ) ) {
                ++crossed_occupiers;
                if( guy.name.find( "灰烬" ) != std::string::npos || guy.name.find( "统帅" ) != std::string::npos ||
                    guy.name.find( "指挥" ) != std::string::npos ) {
                    other_warlord_alive = true;
                }
            } else if( is_tactical_squad_npc( guy ) ) {
                ++human_defenders;
            }
        }
        for( const monster &m : g->all_monsters() ) {
            if( m.is_dead() || rl_dist( sbub, m.pos_bub( here ) ) > 18 ) {
                continue;
            }
            if( m.in_species( species_CROSSED ) ) {
                ++crossed_occupiers;
                if( m.type->id.str().find( "alpha" ) != std::string::npos ) {
                    other_warlord_alive = true;
                }
            } else if( m.faction == mfaction_str_id( "crossed_defenders" ) ) {
                ++human_defenders;
            }
        }

        // Check blueprint construction completion ratio to drive visible Lv.1 -> Lv.2 -> Lv.3 development!
        bool bp_ready_for_upgrade = false;
        auto bp_it = g_squad_blueprints.find( st.leader_npc_id );
        if( bp_it != g_squad_blueprints.end() && !bp_it->second.tasks.empty() ) {
            int done = 0;
            for( const BlueprintTask &t : bp_it->second.tasks ) {
                if( t.completed ) {
                    ++done;
                }
            }
            if( done * 10 >= static_cast<int>( bp_it->second.tasks.size() ) * 7 ) {
                bp_ready_for_upgrade = true;
            }
        }

        // Case A: Crossed Warlord Citadel -> Check Decapitation Collapse!
        if( st.owner == SettlementOwner::CROSSED ) {
            if( !leader_alive && !other_warlord_alive ) {
                st.owner = SettlementOwner::CONTESTED;
                sync_settlement_overmap_pin( st );
                for( monster &m : g->all_monsters() ) {
                    if( !m.is_dead() && m.in_species( species_CROSSED ) && rl_dist( sbub, m.pos_bub( here ) ) <= 32 ) {
                        if( eff_crossed_frenzy.is_valid() ) {
                            m.add_effect( eff_crossed_frenzy, 40_turns );
                        }
                    }
                }
                add_msg( m_good,
                         "【据点斩首瓦解！】%s 的超智统帅已被击毙！！周边血十字失去指挥陷入内乱，快趁机抄掠军火库或肃清残敌光复据点！",
                         st.name );
                continue;
            }
            if( leader_alive && st.level < 3 && ( bp_ready_for_upgrade || calendar::turn >= st.next_growth_turn ) ) {
                st.level++;
                st.next_growth_turn = calendar::turn + 90_turns;
                expand_settlement_blueprint_ring( st, here );
                sync_settlement_overmap_pin( st );
                add_msg( m_bad, "【血十字据点发展】%s 完成本阶段施工升级至 Lv.%d，正在扩建新建筑与外围陷阱！",
                         st.name, st.level );
            }
        } else if( st.owner == SettlementOwner::HUMAN ) {
            // Case B: Human Stronghold -> Check Fall to Crossed!
            if( !leader_alive && human_defenders == 0 && crossed_occupiers >= 3 ) {
                st.owner = SettlementOwner::CROSSED;
                st.level = 1;
                st.name = "沦陷的" + st.name;
                sync_settlement_overmap_pin( st );
                add_msg( m_bad,
                         "【无线电紧急播报】%s 已被血十字攻破沦陷！守军全灭，该街区已沦为血十字控制区！",
                         st.name );
                continue;
            }
            if( leader_alive && human_defenders >= 2 && st.level < 3 &&
                ( bp_ready_for_upgrade || calendar::turn >= st.next_growth_turn ) ) {
                st.level++;
                st.next_growth_turn = calendar::turn + 90_turns;
                expand_settlement_blueprint_ring( st, here );
                sync_settlement_overmap_pin( st );
                add_msg( m_good, "【人类据点发展】%s 完成本阶段施工升级至 Lv.%d，工兵开始建造哨所木屋、医疗床与军械设施！",
                         st.name, st.level );
            }
        } else if( st.owner == SettlementOwner::CONTESTED ) {
            // Case C: Liberated once Crossed occupiers are cleared!
            if( crossed_occupiers <= 1 ) {
                st.owner = SettlementOwner::HUMAN;
                st.level = 1;
                st.name = "已光复的街区据点";
                sync_settlement_overmap_pin( st );
                add_msg( m_good,
                         "【据点光复！】原血十字巢城残敌已全部肃清，该街区重新划入人类安全区（大地图已翻绿 H）！" );
            }
        }
    }
}

void record_creature_bark( const Creature &c, std::string text, time_duration ttl )
{
    if( text.empty() ) {
        return;
    }
    if( g_creature_barks.size() > 256 ) {
        for( auto it = g_creature_barks.begin(); it != g_creature_barks.end(); ) {
            if( calendar::turn >= it->second.expires_at ) {
                it = g_creature_barks.erase( it );
            } else {
                ++it;
            }
        }
        if( g_creature_barks.size() > 256 ) {
            g_creature_barks.clear();
        }
    }
    const uintptr_t key = reinterpret_cast<uintptr_t>( &c );
    g_creature_barks[key] = CreatureBarkEntry{ std::move( text ), calendar::turn + ttl };
}

void record_creature_intent( const Creature &c, AiIntent intent, time_duration ttl )
{
    if( g_creature_intents.size() > 512 ) {
        for( auto it = g_creature_intents.begin(); it != g_creature_intents.end(); ) {
            if( calendar::turn >= it->second.expires_at ) {
                it = g_creature_intents.erase( it );
            } else {
                ++it;
            }
        }
        if( g_creature_intents.size() > 512 ) {
            g_creature_intents.clear();
        }
    }
    const uintptr_t key = reinterpret_cast<uintptr_t>( &c );
    g_creature_intents[key] = CreatureIntentOverride{ intent, calendar::turn + ttl };
}

std::string get_creature_bark( const Creature &c )
{
    if( c.is_dead_state() ) {
        return std::string();
    }
    const uintptr_t key = reinterpret_cast<uintptr_t>( &c );
    const auto it = g_creature_barks.find( key );
    if( it == g_creature_barks.end() ) {
        return std::string();
    }
    if( calendar::turn >= it->second.expires_at ) {
        g_creature_barks.erase( it );
        return std::string();
    }
    return it->second.text;
}

uint8_t get_creature_ai_intent( const Creature &c )
{
    if( c.is_dead_state() ) {
        return static_cast<uint8_t>( AiIntent::NONE );
    }
    const uintptr_t key = reinterpret_cast<uintptr_t>( &c );
    const auto oit = g_creature_intents.find( key );
    if( oit != g_creature_intents.end() ) {
        if( calendar::turn < oit->second.expires_at ) {
            return static_cast<uint8_t>( oit->second.intent );
        }
        g_creature_intents.erase( oit );
    }

    if( const monster *mon = c.as_monster() ) {
        if( eff_crossed_frenzy.is_valid() && mon->has_effect( eff_crossed_frenzy ) ) {
            return static_cast<uint8_t>( AiIntent::FRENZY );
        }
        if( mon->morale < -15 ) {
            return static_cast<uint8_t>( AiIntent::RETREAT );
        }
        const Character &pl = get_player_character();
        const monster_attitude att = mon->attitude( &pl );
        if( att == MATT_FLEE ) {
            return static_cast<uint8_t>( AiIntent::RETREAT );
        }
        if( att == MATT_ATTACK || mon->anger >= 10 ) {
            return static_cast<uint8_t>( AiIntent::COMBAT );
        }
        if( mon->has_dest() ) {
            return static_cast<uint8_t>( AiIntent::PATROL );
        }
        return static_cast<uint8_t>( AiIntent::NONE );
    }

    if( const npc *n = c.as_npc() ) {
        if( eff_crossed_frenzy.is_valid() && n->has_effect( eff_crossed_frenzy ) ) {
            return static_cast<uint8_t>( AiIntent::FRENZY );
        }
        const int nid = n->getID().get_value();
        const auto mit = g_npc_tactical_mem.find( nid );
        if( mit != g_npc_tactical_mem.end() ) {
            if( mit->second.stage >= 3 ) {
                return static_cast<uint8_t>( AiIntent::COMBAT );
            }
            if( mit->second.stage >= 1 ) {
                return static_cast<uint8_t>( AiIntent::ALERT );
            }
        }
        const npc_attitude att = n->get_attitude();
        if( att == NPCATT_FLEE || att == NPCATT_FLEE_TEMP ) {
            return static_cast<uint8_t>( AiIntent::RETREAT );
        }
        if( att == NPCATT_HEAL ) {
            return static_cast<uint8_t>( AiIntent::HEAL_RELOAD );
        }
        if( att == NPCATT_KILL || n->is_enemy() ) {
            return static_cast<uint8_t>( AiIntent::COMBAT );
        }
        const auto sq_it = g_sector_state.npc_to_squad.find( nid );
        if( sq_it != g_sector_state.npc_to_squad.end() ) {
            const SquadBlackboardEntry &sq = sq_it->second;
            if( sq.designated_target != nullptr ) {
                return static_cast<uint8_t>( sq.is_defender ? AiIntent::COMBAT : AiIntent::FLANK );
            }
            return static_cast<uint8_t>( AiIntent::PATROL );
        }
        return static_cast<uint8_t>( AiIntent::NONE );
    }

    return static_cast<uint8_t>( AiIntent::NONE );
}

} // namespace tactical_ai
