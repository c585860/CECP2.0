"""Adapt CCB's native character creator to the desktop terminal host."""
import sys
from pathlib import Path

source, output = map(Path, sys.argv[1:])
text = source.read_text(encoding="utf-8")


def edit(old, new):
    global text
    if text.count(old) != 1:
        raise ValueError(f"{source}: expected one creator anchor {old[:80]!r}")
    text = text.replace(old, new)


def section(start, stop, replacement):
    first = text.index(start)
    last = text.index(stop, first + len(start))
    edit(text[first:last], replacement)


edit('#include "character_creator_ui.h"', '#include "character_creator_ui.h"\n#include "input.h"\n#include "translation_manager.h"')
# The summary calls this at the end of its table, where the remaining content
# height can be negative. A page is the visible window height in either pane.
section("static void set_detail_scroll()", "#if defined(TILES)", """static void set_detail_scroll()
{
    if( !cc_uistate.scrolled_down && !cc_uistate.scrolled_up ) {
        return;
    }
    const float page = std::max( 1.0f, ImGui::GetWindowHeight() - ImGui::GetTextLineHeightWithSpacing() );
    const float next = ImGui::GetScrollY() + ( cc_uistate.scrolled_down ? page : -page );
    ImGui::SetScrollY( std::clamp( next, 0.0f, ImGui::GetScrollMaxY() ) );
    cc_uistate.scrolled_down = false;
    cc_uistate.scrolled_up = false;
}

""")
section("static int list_detail_columns()", "static std::string get_character_stat_name",
        """namespace {
const char *creator_label( const char *english, const char *chinese );
void draw_creator_detail_heading( const std::string &name );
}

static int list_detail_columns()
{
    return 1;
}

static void setup_list_detail_ui( const std::string &name = {} )
{
    ImGui::TableSetupColumn( "##detail", ImGuiTableColumnFlags_WidthStretch );
    ImGui::TableNextRow();
    ImGui::TableNextColumn();
    draw_creator_detail_heading( name );
    set_detail_scroll();
}

""")
edit("character_creator_ui_impl::character_creator_ui_impl( character_creator_ui *parent ) :",
     '#include "character_creator_layout.inc"\n\ncharacter_creator_ui_impl::character_creator_ui_impl( character_creator_ui *parent ) :')
section("void character_creator_ui_impl::draw_controls()", "#if defined(TILES)\n// Build a throwaway", "")
section("void character_creator_ui_impl::draw_top_bar(", "#if defined(__ANDROID__)", "")

# Both panes use the parent's content rectangle in ImTui cells. Resizing the
# viewport, folding the header or changing the list filter must not move hit boxes.
section("    current_uilist->desired_bounds = uilist_reset_desired_bounds();",
        "    current_uilist->reposition();", "    current_uilist->desired_bounds = creator_list_bounds( new_position );\n")
edit("        menu->desired_bounds = uilist_reset_desired_bounds();", """        const auto &view = creator_tabs[cc_uistate.selected_tab];
        menu->text = string_format( "%s  (%d)", creator_label( view.list, view.zh_list ), menu->entries.size() );""")
edit("            new_uilist->desc_enabled = true;", """            new_uilist->input_category = "CHARACTER_CREATOR";
            new_uilist->desc_enabled = false;""")
edit("static void append_screen_reader_active(", """static void set_creator_choice( uilist_entry &entry, bool applied )
{
    entry.extratxt.txt = applied ? "✓" : "";
    entry.text_color = applied ? COL_SELECTED : COL_NOT_SELECTED;
}

static void append_screen_reader_active(""")
for entry, old, applied in [
        ("entry", "pool == cc_uistate.pool ? COL_SELECTED : ", "pool == cc_uistate.pool"),
        ("entry", "scen == cc_uistate.get_selected_scenario() ? COL_SELECTED : ", "scen == get_scenario()"),
        ("entry", "prof_id == cc_uistate.get_selected_profession() ? COL_SELECTED :\n                                   ",
         "prof_id == u.prof->ident()"),
        ("entry", "u.hobbies.count( &*prof_id ) ? COL_SELECTED : ", "u.hobbies.count( &*prof_id ) != 0"),
        ("trait_entry", "u.has_trait( current_trait ) ? COL_SELECTED : ", "u.has_trait( current_trait )")]:
    edit(f"{entry}.text_color = {old}COL_NOT_SELECTED;", f"set_creator_choice( {entry}, {applied} );")
edit("uilist_entry skill_entry = get_uilist_entry( get_skill_entry_text(\n"
     "                                               cc_uistate.sorted_skills[i]->ident(), u ) );",
     """const skill_id &id = cc_uistate.sorted_skills[i]->ident();
                uilist_entry skill_entry = get_uilist_entry( remove_color_tags( get_skill_entry_text( id, u ) ) );""")
edit("                skill_entry.retval = i;", """                set_creator_choice( skill_entry, u.get_skill_level( id ) > 0 );
                skill_entry.retval = i;""")
edit("                entry.enabled = prof_id->can_pick().success();",
     """                entry.ctxt = &*prof_id == profession::generic() ? creator_label( "General", "通用" ) :
                             string_format( creator_label( "%d pt", "%d 点" ), prof_id->point_cost() );
                entry.enabled = prof_id->can_pick().success();""")
edit("cataimgui::draw_colored_text( hobby->gender_appropriate_name( u.get_gender() ), COL_NOTE_MINOR );",
     'draw_colored_text_wrap( "✓ " + hobby->gender_appropriate_name( u.get_gender() ), COL_SELECTED );')
for label, value in [("Point mode", "pool_name"), ("Scenario", "scenario_name"),
                     ("Profession", "profession_name"), ("Background", "hobby_name")]:
    edit(f'setup_list_detail_ui( string_format( _( "{label}: %s" ), {value} ) );',
         f"setup_list_detail_ui( {value} );")
edit('cataimgui::draw_colored_text( displayed_player_name, c_white );',
     'draw_colored_text_wrap( displayed_player_name, c_white );')
edit('draw_action_button( _( "Name:" ), "CHANGE_NAME" );',
     'draw_action_button( creator_label( "Name:", "改名" ), "CHANGE_NAME" );')
edit('draw_action_button( _( "Outfit:" ), "CHANGE_OUTFIT" );',
     'draw_action_button( creator_label( "Outfit:", "服装性别：" ), "CHANGE_OUTFIT" );')
for original, chinese in [
        ("Points remaining: %s", "剩余点数：%s"),
        ("Spendable points (shared, not additive) — stats: %1$s, traits: %2$s, skills: %3$s",
         "可用点数（各项共享，不可相加）　属性 %1$s　特性 %2$s　技能 %3$s"),
        ("Net cost: %d point(s)", "消耗 %d 点"), ("Net refund: %d point(s)", "返还 %d 点"),
        ("Net cost: 0 points", "消耗 0 点"),
        ("Remaining points will be discarded, are you sure you want to proceed?",
         "剩余点数将被舍弃。要继续创建角色吗？")]:
    edit(f'_( "{original}" )', f'creator_label( "{original}", "{chinese}" )')
edit('ImGui::PushStyleVar( ImGuiStyleVar_CellPadding, { 20.0f, 0.0f } );',
     'ImGui::PushStyleVar( ImGuiStyleVar_CellPadding, { 1.0f, 0.0f } );')
edit('const int summary_cols = 3 + preview_extra_columns();',
     'const int summary_cols = ImGui::GetContentRegionAvail().x < 100 ? 1 : 3 + preview_extra_columns();')
edit('ImGuiTableFlags_SizingFixedFit | ImGuiTableFlags_NoHostExtendX | ImGuiTableFlags_BordersInnerV',
     'ImGuiTableFlags_SizingStretchSame | ImGuiTableFlags_BordersInnerV')

# Dispatch widget actions outside the draw pass. The native callback applies
# exactly the same scenario constraints, trait conflicts and template I/O as Enter.
edit("            handle_action( cc_uistate.top_bar_button_action );\n            cc_uistate.top_bar_button_action.clear();",
     """            const std::string action = std::exchange( cc_uistate.top_bar_button_action, {} );
            if( action == "CONFIRM" ) {
                const auto list = get_current_tab_uilist();
                if( list && list->selected >= 0 && list->selected < static_cast<int>( list->entries.size() ) &&
                    ( list->entries[list->selected].enabled || list->allow_disabled ) ) {
                    list->ret = list->entries[list->selected].retval;
                    cc_callback.select( list.get() );
                    cc_callback.confirm( list.get() );
                }
            } else if( action == "HELP_KEYBINDINGS" ) {
                get_current_tab_input().display_menu();
            } else {
                handle_action( action );
            }""")
edit("                    current_tab_uilist->query_once( current_tab_input, 33 );\n                }",
     """                    current_tab_uilist->query_once( current_tab_input, 33 );
                } else {
                    handle_action( current_tab_input.handle_input( 33 ) );
                }""")
edit("        const int current_level = you.get_skill_level( selected_skill );",
     """        if( selected_skill.is_null() ) {
            return;
        }
        const int current_level = you.get_skill_level( selected_skill );""")
edit("    auto mod_stat_base = [&you]( int mod_value ) {", """    auto mod_stat_base = [&you]( int mod_value ) {
        if( cc_uistate.selected_stat_index < 0 ||
            cc_uistate.selected_stat_index >= static_cast<int>( cc_uistate.stats.size() ) ) {
            return;
        }""")
edit("        you.set_gender( !you.get_gender(), false );",
     "        you.set_gender( !you.get_gender(), false );\n        update_uilist_entries();")

# Capture presentation at the native text API, upstream of layout, clipping and
# translation. The Godot view never infers commands by reading terminal glyphs.
text = text.replace("cataimgui::draw_colored_text(", "creator_native_text(")
edit("static void draw_colored_text_wrap(", '#include "creator_detail.inc"\n\nstatic void draw_colored_text_wrap(')
edit('#include "translation_manager.h"', '#include "translation_manager.h"\n#include "creator_view.hpp"\n#include "imgui/imgui_internal.h"\n#include <sstream>')
edit("    if( ImGui::Button( button_text.c_str() ) ) {", """    if( collecting_creator_detail ) {
        creator_lines.push_back( { "button", button_text, button_action } );
    }
    if( ImGui::Button( button_text.c_str() ) ) {""")
edit('    draw_colored_text_wrap( category, c_cyan );', '''    const creator_detail_group group( "pair", category,
            item_names.empty() ? _( "None" ) : enumerate_as_string( item_names, enumeration_conjunction::none ) );
    draw_colored_text_wrap( category, c_cyan );''')
edit('    draw_colored_text_wrap( _( "Profession story:" ), COL_HEADER );',
     '    const creator_detail_group story( "text", selected_profession.description( u.get_gender() ), "" );\n'
     '    draw_colored_text_wrap( _( "Profession story:" ), COL_HEADER );')
edit('    draw_colored_text_wrap( _( "Profession items:" ), COL_HEADER );',
     '    draw_colored_text_wrap( creator_label( "Profession items:", "开局装备" ), c_cyan );')
edit('draw_profession_inventory_items( _( "Inventory:" ), assembled_inventory );',
     'draw_profession_inventory_items( creator_label( "Inventory:", "随身物品" ), assembled_inventory );')
edit('creator_native_text( _( "Near Boston, Massachusetts" ), c_white );',
     'creator_native_text( creator_label( "Near Boston, Massachusetts", "马萨诸塞州波士顿附近" ), c_white );')
edit('std::string vehicle_details = _( "None!" );',
     'std::string vehicle_details = creator_label( "None!", "无" );')
# Mark only the values inside each upstream summary section, so translations
# and viewport-dependent wrapping never determine how the host groups them.
for function, field, anchor in [
        ("draw_starting_vehicle", "vehicle", "    creator_native_text( vehicle_details,"),
        ("draw_character_traits", "traits", "    for( const trait_and_var &character_trait"),
        ("draw_character_proficiencies", "proficiencies", "        for( const proficiency_id &prof : prof_proficiencies"),
        ("draw_hobby_selected", "backgrounds", "    for( const profession *hobby : u.hobbies"),
        ("draw_location", "location", "    if( you.random_start_location )"),
        ("draw_starting_city", "city", "    if( you.starting_city.has_value() )"),
        ("draw_profession_bionics", "bionics", "        for( const auto &b : prof_CBMs")]:
    start = text.index(f"void {function}(")
    body = text[start:text.index("\n}", start)]
    if body.count(anchor) != 1:
        raise ValueError(f"Expected one {field} value block in {function}")
    indent = anchor[:len(anchor) - len(anchor.lstrip())]
    edit(body, body.replace(anchor, f'{indent}const creator_summary_field group( "{field}" );\n{anchor}'))
edit("            if( skill_level > 0 ) {\n                ImGui::TableNextRow();",
     """            if( skill_level > 0 ) {
                if( collecting_creator_detail && cc_uistate.selected_tab == CHARCREATOR_SUMMARY ) {
                    creator_summary_skills.emplace_back( skill->name(), skill_level );
                }
                ImGui::TableNextRow();""")
anchor = "bool character_creator_ui::display( pool_type &pool )\n{\n"
edit(anchor, anchor + '    ccb_bridge::CreatorSession host_session( !get_option<bool>( "SCREEN_READER_MODE" ) );\n')
edit("    while( !cc_uistate.finished_character_creator ) {", """
    creator_scroll_steps = 0;
    while( !cc_uistate.finished_character_creator ) {""")
edit("        if( !cc_uistate.top_bar_button_action.empty() ) {", """        if( const auto cmd = ccb_bridge::take_creator_command();
            cmd && cmd->tab == cc_uistate.selected_tab ) {
            const auto list = get_current_tab_uilist();
            if( cmd->action == "TAB" && cmd->index >= 0 && cmd->index < CHARACTER_CREATOR_TAB_COUNT &&
                cmd->index != cc_uistate.selected_tab ) {
                cc_uistate.selected_tab = static_cast<character_creator_tab>( cmd->index );
                upon_switching_tab();
            } else if( ( cmd->action == "BROWSE" || cmd->action == "ACTIVATE" ) && list ) {
                if( ccb_bridge::browse_creator_row( *list, cmd->index ) && cmd->action == "ACTIVATE" ) {
                    cc_uistate.top_bar_button_action = "CONFIRM";
                }
            } else if( list && ( cmd->action == "UILIST.LEFT" || cmd->action == "UILIST.RIGHT" ||
                                 cmd->action == "UILIST.FILTER" ) ) {
                ccb_bridge::queue_creator_list_action( list.get(), cmd->action );
            } else if( cmd->action == "CONFIRM" || current_tab_input.is_registered_action( cmd->action ) ) {
                cc_uistate.top_bar_button_action = cmd->action;
            }
        }
        if( !cc_uistate.top_bar_button_action.empty() ) {""")
edit("        cc_uistate.scrolled_up = true;", "        cc_uistate.scrolled_up = true;\n        --creator_scroll_steps;")
edit("        cc_uistate.scrolled_down = true;", "        cc_uistate.scrolled_down = true;\n        ++creator_scroll_steps;")

if not output.exists() or output.read_text(encoding="utf-8") != text:
    output.write_text(text, encoding="utf-8")
