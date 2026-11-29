"""Adapt the upstream recipe picker to the bridge's cell-based desktop layout."""
from pathlib import Path
import sys
from textwrap import indent

source, output = map(Path, sys.argv[1:])
text = source.read_text(encoding="utf-8")


def edit(old, new):
    global text
    if text.count(old) != 1:
        raise ValueError(f"Ambiguous or missing crafting anchor: {old[:90]}")
    text = text.replace(old, new)


def span(start, end):
    i = text.index(start)
    return text[i:text.index(end, i + len(start))]


edit('#include "crafting_gui.h"', '#include "crafting_gui.h"\n#include "bridge_craft_preview.hpp"\n'
     '#include "translation_manager.h"\n#include <imgui/imgui_internal.h>')
edit("        // --- Tab state ---", """        struct book_group {
            std::string id;
            std::string label;
            int count = 0;
        };
        struct book_row {
            int group;
            int index;  // index into current/available, or -1 for a group heading
        };
        std::vector<book_group> groups;
        std::vector<book_row> rows;
        std::set<std::string> collapsed;
        std::string special, focused_group;
        bool scroll_to_group = false;
        int craftable_count = 0;
        int category_offset = 0, group_offset = 0;
        bool craftable_only = false, result_page = false, open_search = false;
        const recipe *heading_recipe = nullptr;
        const Character *heading_crafter = nullptr;
        std::optional<item> heading_product;
        void group_recipes( recipe_list_data data );
        void select_category( int index );
        void select_group( const std::string &id );
        void draw_recipe_heading( const recipe &recp, int batch_size );
        void draw_result();
        // --- Tab state ---""")
edit("        bool is_done() const", """        ~crafting_ui_impl() override {
            ccb_bridge::clear_craft_preview();
        }
        bool is_done() const""")
edit('ImGuiWindowFlags_NoMove | ImGuiWindowFlags_NoNav ),',
     'ImGuiWindowFlags_NoMove | ImGuiWindowFlags_NoNav | ImGuiWindowFlags_NoTitleBar | ImGuiWindowFlags_NoScrollbar ),')
edit("if( !cat.is_hidden &&", "if( !cat.is_wildcard && !cat.is_hidden &&")
edit("    tab = tab_list( crafting_cats );\n    subtab", "    if( crafting_cats.empty() ) {\n        crafting_cats.emplace_back( \"CC_*\" );\n    }\n    tab = tab_list( crafting_cats );\n    subtab")
edit(span("// --- get_bounds ---", "// --- draw_recipe_info_panel ---"),
     '#include "crafting_layout.inc"\n\n')
edit(span("        // --- Summary ---", "        // Line 4: lighting warning"),
     """        const int batch_size = get_batch_size();
        const float region_w = ImGui::GetContentRegionAvail().x;
        draw_recipe_heading( recp, batch_size );

""")
# Keep upstream's per-step proficiencies, time, tools, inventory override and detail actions.
start = "        // --- Recipe ---"
end = "        // Nested recipe groups:"
requirements = span(start, end)
requirements = requirements.replace(span("            ImGui::NewLine();\n            {\n                const char *recipe_hdr", "            const temp_crafting_inventory"),
                                    """            const ImVec2 box = ImGui::GetCursorScreenPos();
            ImGui::Dummy( ImVec2( 0, 1 ) );
            ImGui::Indent( 2 );
            if( ImGui::BeginTable( "requirements", 1, ImGuiTableFlags_NoPadOuterX,
                                   { std::max( 1.0f, region_w - 5 ), 0 } ) ) {
            ImGui::TableNextColumn();
""")
byproducts = span("            // Byproducts\n", "            // Multi step details")
requirements = requirements.replace(byproducts, """            rule();
""")
table_body = requirements.index("            ImGui::TableNextColumn();")
end_box = requirements.rindex("        }\n")
requirements = requirements[:table_body] + indent(requirements[table_body:end_box], "    ") + """                ImGui::EndTable();
            }
            ImGui::Unindent( 2 );
            const int height = static_cast<int>( ImGui::GetCursorScreenPos().y - box.y ) + 1;
            frame( box, static_cast<int>( region_w ) - 1, height, c_light_gray );
            ImGui::Dummy( ImVec2( 0, 1 ) );
""" + requirements[end_box:]
# Keep warnings and the optional modifier table below materials and tools.
warnings = span("        // Line 4: lighting warning", start)
edit(warnings + span(start, end), requirements + warnings)
edit('_( "Components:" )', 'craft_label( "Components:", "所需材料" )')
edit('_( "Tools:" )', 'craft_label( "Tools:", "所需工具" )')
# In ImTui text rasterizes one cell to the right of the layout cursor.
# Register the inline control on the rendered cells, including both brackets.
edit(span("    int idx = info_nav_active ? info_nav_count", "\n}\n\nvoid crafting_ui_impl::draw_recipe_info_panel"), """    const int idx = info_nav_count++;
    const bool focused = info_nav_active && info_nav_cursor == idx;
    if( focused && need_scroll_to_selected_recipe_details ) {
        ImGui::SetScrollHereY();
        need_scroll_to_selected_recipe_details = false;
    }
    const ImVec2 pos = ImGui::GetCursorScreenPos();
    ImGui::SetCursorScreenPos( { std::floor( pos.x ) + 1, std::floor( pos.y ) } );
    ImGui::PushID( idx );
    // The ImTui default touch padding includes the first blank cell on the right.
    ImVec2 &padding = ImGui::GetStyle().TouchExtraPadding;
    const ImVec2 saved_padding = padding;
    padding = { 0, 0 };
    const bool clicked = ImGui::InvisibleButton( "##info_link",
                         { static_cast<float>( utf8_width( label ) ), 1 } );
    const bool hovered = ImGui::IsItemHovered();
    padding = saved_padding;
    ImGui::PopID();
    glyphs( pos, label, focused || hovered ? c_white : col );
    return clicked || ( info_nav_active && info_nav_activated == idx );""")
edit("if( current.empty() || !is_wide )", "if( current.empty() )")
edit("// Nested groups and practice recipes are shown in the middle column",
     'wrapped( cur_recipe->get_description( *crafter ), c_light_gray );')
# Run the original global search and availability pipeline once per rebuild.
edit("crafting_category_id( tab.cur() ), subtab.cur() );",
     'crafting_category_id( tab.cur() ), special.empty() ? "CSC_ALL" : special );')
edit('const bool skip_sort = ( subtab.cur() == "CSC_*_RECENT" );',
     'const bool skip_sort = filterstring.empty() && special == "CSC_*_RECENT";')
edit("        current = std::move( list_result.entries );\n"
     "        indent_vec = std::move( list_result.indent );\n"
     "        available = std::move( list_result.available );\n"
     "        num_hidden = list_result.num_hidden;", "        group_recipes( std::move( list_result ) );")
edit("    if( keepline && line >= 0 &&", "    if( line >= 0 &&")
edit("    if( keepline && prev_rcp )", "    if( prev_rcp )")
edit("        indent_vec.assign( current.size(), 0 );", """        indent_vec.assign( current.size(), 0 );
        groups.clear();
        rows.clear();
        for( int i = 0; i < static_cast<int>( current.size() ); ++i ) {
            rows.push_back( { -1, i } );
        }""")
edit("    // In batch mode, sync line", """    last_line = -1;
    pending_line_click = -1;
    user_moved_line = false;
    // In batch mode, sync line""")
edit("    std::string action = action_in;", """    std::string action = open_search ? "FILTER" : action_in;
    open_search = false;""")
edit(span('    } else if( action == "LEFT" )', '    } else if( action == "DOWN" )'), """    } else if( action == "LEFT" || action == "RIGHT" ) {
        if( !batch && filterstring.empty() && special.empty() && !groups.empty() ) {
            int i = 0;
            for( const book_group &group : groups ) {
                if( group.id == focused_group ) {
                    break;
                }
                ++i;
            }
            const int n = static_cast<int>( groups.size() );
            const int next = i == n ? ( action == "RIGHT" ? 0 : n - 1 ) :
                             ( i + n + ( action == "RIGHT" ? 1 : -1 ) ) % n;
            select_group( groups[next].id );
        }
    } else if( action == "NEXT_TAB" || action == "PREV_TAB" ) {
        if( !batch ) {
            const int n = static_cast<int>( crafting_cats.size() ) + 1;
            const int i = special == "CSC_*_FAVORITE" ? 0 : tab.cur_index() + 1;
            select_category( ( i + n + ( action == "NEXT_TAB" ? 1 : -1 ) ) % n - 1 );
        }
""")
edit('recalc = filterstring.empty() && subtab.cur() == "CSC_*_FAVORITE";',
     'recalc = filterstring.empty() && special == "CSC_*_FAVORITE";')
for panel, result in (("ITEM", "true"), ("RECIPE", "false")):
    for direction in ("UP", "DOWN"):
        anchor = f'    }} else if( action == "SCROLL_{panel}_INFO_{direction}" ) {{'
        scroll = "item_info_scroll" if panel == "ITEM" else "recipe_info_scroll"
        edit(anchor, anchor + f'\n        if( !is_wide && result_page != {result} ) {{\n'
             f'            result_page = {result};\n            {scroll} = cataimgui::scroll::begin;\n'
             '            return;\n        }')
edit('    } else if( action == "TOGGLE_INFO_NAV" ) {', '    } else if( action == "TOGGLE_INFO_NAV" ) {\n        result_page = false;')
edit("    if( pending_line_click >= 0 ) {", "    if( pending_line_click >= 0 && pending_line_click < static_cast<int>( current.size() ) ) {")
if not output.exists() or output.read_text(encoding="utf-8") != text:
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_text(text, encoding="utf-8")
