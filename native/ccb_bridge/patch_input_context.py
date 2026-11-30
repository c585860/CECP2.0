#!/usr/bin/env python3
"""Adapt the desktop CCB keybinding menu and route map zoom to Godot."""

import sys
from pathlib import Path

source, output = map(Path, sys.argv[1:])
text = source.read_text(encoding="utf-8")


def replace_once(old, new):
    global text
    if text.count(old) != 1:
        raise RuntimeError(f"Cannot locate a unique input context hook in {source}: {old}")
    text = text.replace(old, new, 1)


header = '#include "input_context.h"\n'
replace_once(header, header + '''#include "bridge_state.hpp"
#include "bridge_window_layers.hpp"
#include "bridge_window_layout.hpp"
#include <cfloat>
''')
anchor = '    keybindings_ui kb_menu( permit_execute_action, this );\n'
replace_once(anchor, anchor + '    ccb_bridge::ModalScope modal_scope( &kb_menu );\n'
             '    kb_menu.action_count = static_cast<int>( org_registered_actions.size() );\n')
anchor = '        int width = 0;\n'
replace_once(anchor, anchor + '''        int action_count = 0;
        int height = 0;
        int preferred_width = 0;
        int keys_width = 0;
        struct legend_row {
            std::string text;
            int button;
        };
        std::vector<legend_row> legend_rows;
        void draw_legend();
''')
replace_once('void keybindings_ui::init()\n{\n    width = TERMX >= 100 ? 100 : 80;\n}',
             '#include "keybindings_layout.inc"\n')
replace_once('float( str_height_to_pixels( TERMY ) )', 'float( str_height_to_pixels( height ) )')
start = text.index('    size_t legend_idx = 0;')
end = text.index('    if( last_status != status', start)
replace_once(text[start:end], '''    draw_legend();
    ImGui::PushItemWidth( -FLT_MIN );
    draw_filter( *ctxt, status == kb_menu_status::filter );
    ImGui::PopItemWidth();
''')
replace_once('"KB_KEYS", 4, ImGuiTableFlags_ScrollY', '"KB_KEYS", 4, ImGuiTableFlags_ScrollY | ImGuiTableFlags_NoPadOuterX')
start = text.index('        ImGui::TableSetupColumn( "Action Name",')
end = text.index('        float row_height', start)
replace_once(text[start:end], '''        ImGui::TableSetupColumn( "Action Name", ImGuiTableColumnFlags_WidthStretch );
        ImGui::TableSetupColumn( "Assigned Key(s)", ImGuiTableColumnFlags_WidthFixed,
                                 std::min<float>( keys_width, ImGui::GetWindowWidth() * 0.45f ) );
''')
replace_once('                cataimgui::draw_colored_text( ctxt->get_action_name( action_id ),',
             '''                const float name_space = ImGui::GetContentRegionAvail().x;
                const std::string name = ctxt->get_action_name( action_id );
                cataimgui::draw_colored_text( name,''')
replace_once('                ImGui::TableSetColumnIndex( 3 );\n                ImGui::Text( "%s", ctxt->get_desc( action_id ).c_str() );',
             '''                if( ImGui::IsItemHovered() && utf8_width( name, true ) > name_space ) {
                    ImGui::SetTooltip( "%s", remove_color_tags( name ).c_str() );
                }
                ImGui::TableSetColumnIndex( 3 );
                const float key_space = ImGui::GetContentRegionAvail().x;
                const std::string keys = ctxt->get_desc( action_id );
                ImGui::TextUnformatted( keys.c_str() );
                if( ImGui::IsItemHovered() && utf8_width( keys ) > key_space ) {
                    ImGui::SetTooltip( "%s", keys.c_str() );
                }''')
anchor = 'void keybindings_ui::draw_controls()\n{\n'
replace_once(anchor, anchor + '    ccb_bridge::identify_window( this );\n')
anchor = '    scoped_activation active_context( *this );\n'
replace_once(anchor, anchor + '''    const auto has_action = [this]( const char * action ) {
        return std::find( registered_actions.begin(), registered_actions.end(), action ) !=
               registered_actions.end();
    };
    const bool bridge_map_zoom = category == "LOOK" ||
                                 ( category == "DEFAULTMODE" && has_action( "look" ) );
    if( bridge_map_zoom ) {
        if( !has_action( "zoom_in" ) ) {
            register_action( "zoom_in" );
        }
        if( !has_action( "zoom_out" ) ) {
            register_action( "zoom_out" );
        }
    }
    const auto forward_bridge_zoom = [bridge_map_zoom]( const std::string & action ) {
        if( bridge_map_zoom && ( action == "zoom_in" || action == "zoom_out" ) ) {
            ccb_bridge::state().map_zoom_steps.fetch_add( action == "zoom_in" ? 1 : -1,
                    std::memory_order_relaxed );
            return true;
        }
        return false;
    };
''')
anchor = '            inp_mngr.set_timeout( old_timeout );\n            return context_direct_action;'
replace_once(anchor, '''            if( !forward_bridge_zoom( context_direct_action ) ) {
                inp_mngr.set_timeout( old_timeout );
                return context_direct_action;
            }''')
anchor = '            result = &context_direct_action;\n            break;'
replace_once(anchor, '''            if( forward_bridge_zoom( context_direct_action ) ) {
                continue;
            }
''' + anchor)
anchor = '        const std::string &action = input_to_action( next_action );\n'
replace_once(anchor, anchor + '''        if( forward_bridge_zoom( action ) ) {
            continue;
        }
''')

if not output.exists() or output.read_text(encoding="utf-8") != text:
    output.write_text(text, encoding="utf-8")
