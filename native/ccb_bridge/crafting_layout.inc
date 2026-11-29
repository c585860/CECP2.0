// Included in the generated crafting_gui translation unit to reuse the native picker state.
namespace
{
const char *craft_label( const char *english, const char *chinese )
{
    return TranslationManager::GetInstance().GetCurrentLanguage() == "zh_CN" ? chinese : _( english );
}

void glyphs( ImVec2 pos, const std::string &text, nc_color color )
{
    ImGui::GetWindowDrawList()->AddText( pos, ImGui::GetColorU32( cataimgui::imvec4_from_color( color ) ),
                                         text.c_str() );
}

std::string bar( int width )
{
    std::string s;
    for( int i = 0; i < width; ++i ) {
        s += "─";
    }
    return s;
}

void frame( ImVec2 pos, int width, int height, nc_color color )
{
    if( width < 2 || height < 2 ) {
        return;
    }
    const std::string edge = bar( width - 2 );
    glyphs( pos, "┌" + edge + "┐", color );
    glyphs( { pos.x, pos.y + height - 1 }, "└" + edge + "┘", color );
    const ImRect &clip = ImGui::GetCurrentWindow()->ClipRect;
    const int first = std::max( 1, static_cast<int>( clip.Min.y - pos.y ) );
    const int end = std::min( height - 1, static_cast<int>( clip.Max.y - pos.y + 1 ) );
    for( int y = first; y < end; ++y ) {
        glyphs( { pos.x, pos.y + y }, "│", color );
        glyphs( { pos.x + width - 1, pos.y + y }, "│", color );
    }
}

void rule()
{
    glyphs( ImGui::GetCursorScreenPos(), bar( static_cast<int>( ImGui::GetContentRegionAvail().x ) ), c_dark_gray );
    ImGui::Dummy( { 1, 1 } );
}

void wrapped( const std::string &s, nc_color color )
{
    cataimgui::draw_colored_text( s, color, std::max( 1.0f, ImGui::GetContentRegionAvail().x - 1 ) );
}

// A single ImGui item owns both the entire hit area and its layout advance.
bool chip( const char *id, const std::string &label, bool active, bool framed = false,
           int width = 0, bool align_left = false )
{
    const int w = width ? width : utf8_width( label ) + 4;
    const ImVec2 pos = ImGui::GetCursorScreenPos();
    const bool clicked = ImGui::InvisibleButton( id, { static_cast<float>( w ), 3 } );
    if( active || framed || ImGui::IsItemHovered() ) {
        frame( pos, w, 3, active ? c_yellow : c_dark_gray );
    }
    const auto s = utf8_truncate( label, std::max( 1, w - 2 ) );
    glyphs( { pos.x + ( align_left ? 2 : std::max( 1, ( w - utf8_width( s ) ) / 2 ) ), pos.y + 1 }, s,
            active ? c_yellow : c_light_gray );
    return clicked;
}

const ImGuiWindowFlags fixed_panel = ImGuiWindowFlags_NoNav | ImGuiWindowFlags_NoScrollbar |
                                     ImGuiWindowFlags_NoScrollWithMouse;
const char *favorites = "CSC_*_FAVORITE";
const char *recent = "CSC_*_RECENT";
const char *hidden = "CSC_*_HIDDEN";

// Page a strip at label boundaries so a clipped wide character is never clickable.
int tab_strip( const std::vector<std::string> &labels, int active, int &offset, bool &reveal,
               int width, bool framed )
{
    const int n = static_cast<int>( labels.size() );
    offset = std::clamp( offset, 0, n - 1 );
    const auto end_of_page = [&]( int first ) {
        int used = first ? 4 : 0;
        int i = first;
        while( i < n ) {
            const int wanted = utf8_width( labels[i] ) + 4;
            if( i > first && used + wanted + ( i + 1 < n ? 4 : 0 ) > width ) {
                break;
            }
            used += wanted + 1;
            ++i;
        }
        return i;
    };
    if( reveal ) {
        if( active >= 0 ) {
            offset = std::min( offset, active );
            while( active >= end_of_page( offset ) ) {
                ++offset;
            }
        }
        reveal = false;
    }
    const ImVec2 pos = ImGui::GetCursorScreenPos();
    const float wheel = ImGui::GetIO().MouseWheel;
    if( wheel != 0 && ImGui::IsWindowHovered() &&
        ImGui::IsMouseHoveringRect( pos, { pos.x + width, pos.y + 3 } ) ) {
        const int steps = static_cast<int>( std::ceil( std::abs( wheel ) ) );
        if( wheel > 0 ) {
            offset = std::max( 0, offset - steps );
        } else {
            for( int i = 0; i < steps && end_of_page( offset ) < n; ++i ) {
                ++offset;
            }
        }
    }
    const int first = offset;
    const int end = end_of_page( first );
    int clicked = -1;
    if( first ) {
        if( chip( "prev", "‹", false, false, 3 ) ) {
            --offset;
        }
        ImGui::SameLine( 0, 1 );
    }
    for( int i = first; i < end; ++i ) {
        ImGui::PushID( i );
        const int limit = width - ( first ? 4 : 0 ) - ( end < n ? 4 : 0 );
        if( chip( "tab", labels[i], i == active, framed, std::min( utf8_width( labels[i] ) + 4, limit ) ) ) {
            clicked = i;
        }
        ImGui::PopID();
        if( i + 1 < n ) {
            ImGui::SameLine( 0, 1 );
        }
    }
    if( end < n && chip( "next", "›", false, false, 3 ) ) {
        ++offset;
    }
    return clicked;
}

template<class Draw>
void panel( const char *id, ImVec2 pos, int w, int h, Draw draw )
{
    frame( pos, w, h, c_light_gray );
    ImGui::SetCursorScreenPos( { pos.x + 2, pos.y + 1 } );
    if( ImGui::BeginChild( id, { static_cast<float>( w - 4 ), static_cast<float>( h - 2 ) },
                           false, fixed_panel ) ) {
        draw();
    }
    ImGui::EndChild();
}
} // namespace

cataimgui::bounds crafting_ui_impl::get_bounds()
{
    const ImVec2 v = ImGui::GetMainViewport()->Size;
    return { 0, 0, v.x, v.y };
}

void crafting_ui_impl::draw_controls()
{
    hide_if_hidden();
    ccb_bridge::clear_craft_preview( ImGui::GetCurrentWindow()->RootWindow->ID );
    if( recalc_unread ) {
        recalculate_unread();
    }
    ImGui::PushStyleVar( ImGuiStyleVar_ItemSpacing, ImVec2( 0, 0 ) );
    const ImVec2 origin = ImGui::GetCursorScreenPos();
    const ImVec2 avail = ImGui::GetContentRegionAvail();
    const int width = static_cast<int>( avail.x );
    const int height = static_cast<int>( avail.y );
    is_wide = ImGui::GetMainViewport()->Size.x >= 120;
    draw_category_tabs();
    const int usable = width - ( is_wide ? 2 : 1 );
    const int left = is_wide ? usable * 24 / 100 : std::max( 26, usable / 3 );
    const int mid = is_wide ? usable * 46 / 100 : usable - left;
    const float y = origin.y + 4;
    const int h = std::max( 8, height - 5 );
    panel( "book", { origin.x, y }, left, h, [&]() { draw_recipe_list(); } );
    panel( "recipe", { origin.x + left + 1, y }, mid, h, [&]() {
        if( !is_wide ) {
            if( chip( "req", craft_label( "Requirements", "制作需求" ), !result_page ) ) {
                result_page = false;
            }
            ImGui::SameLine( 0, 1 );
            if( chip( "out", craft_label( "Result", "成品" ), result_page ) ) {
                result_page = true;
            }
        }
        if( !is_wide && result_page ) {
            draw_result();
        } else {
            draw_recipe_info_panel();
        }
    } );
    if( is_wide ) {
        panel( "result", { origin.x + left + mid + 2, y }, usable - left - mid, h,
               [&]() { draw_result(); } );
    }
    if( info_nav_active ) {
        info_nav_cursor = std::min( info_nav_cursor, std::max( 0, info_nav_count - 1 ) );
    }
    ImGui::SetCursorScreenPos( { origin.x, origin.y + height - 1 } );
    if( ctxt_ptr ) {
        const auto tip = [&]( const char *action, const char *label ) {
            return ctxt_ptr->get_desc( action, label, input_context::allow_all_keys );
        };
        std::string tips = tip( "CONFIRM", info_nav_active ? _( "Activate" ) : _( "Craft" ) ) +
                           "   " + tip( "FILTER", _( "Search" ) );
        if( !is_wide ) {
            tips += "   " + tip( "SCROLL_RECIPE_INFO_DOWN", craft_label( "Requirements", "制作需求" ) ) +
                    "   " + tip( "SCROLL_ITEM_INFO_DOWN", craft_label( "Result", "成品" ) );
        }
        tips += "   " + tip( "HELP_KEYBINDINGS", _( "Help" ) );
        cataimgui::draw_colored_text( tips, c_light_gray, width );
    }
    ImGui::PopStyleVar();
}

void crafting_ui_impl::select_category( int index )
{
    special = index < 0 ? favorites : "";
    if( index >= 0 ) {
        tab.set_index( index );
        subtab = tab_list( crafting_category_id( tab.cur() )->subcategories );
    }
    focused_group.clear();
    collapsed.clear();
    filterstring.clear();
    recalc = force_select_tab = force_select_subtab = true;
}

void crafting_ui_impl::select_group( const std::string &id )
{
    const bool special_view = id == recent || id == hidden;
    if( special != favorites || special_view ) {
        special = special_view ? id : "";
    }
    focused_group = special_view ? "" : id;
    scroll_to_group = !focused_group.empty();
    collapsed.clear();
    if( !focused_group.empty() ) {
        for( const auto &g : groups ) {
            if( g.id != id ) {
                collapsed.insert( g.id );
            }
        }
    }
    force_select_subtab = recalc = true;
}

void crafting_ui_impl::draw_category_tabs()
{
    const ImVec2 pos = ImGui::GetCursorScreenPos();
    const int width = static_cast<int>( ImGui::GetContentRegionAvail().x );
    frame( pos, width, 3, c_light_gray );
    const std::string title = _( "Crafting" );
    glyphs( { pos.x + 2, pos.y + 1 }, title, c_white );
    const float divider = pos.x + utf8_width( title ) + 4;
    glyphs( { divider, pos.y + 1 }, "│", c_light_gray );
    ImGui::SetCursorScreenPos( { divider + 2, pos.y } );
    std::vector<std::string> labels{ _( "Favorites" ) };
    for( const auto &cat : crafting_cats ) {
        labels.emplace_back( _( get_cat_unprefixed( cat ) ) );
    }
    const int i = tab_strip( labels, special == favorites ? 0 : tab.cur_index() + 1, category_offset,
                             force_select_tab, width - static_cast<int>( divider - pos.x ) - 3, false );
    if( i >= 0 && !batch ) {
        select_category( i - 1 );
    }
}

void crafting_ui_impl::draw_subcategory_tabs()
{
    std::vector<std::string> ids{ "" }, labels{ _( "All" ) };
    if( filterstring.empty() ) {
        if( special.empty() ) {
            for( const auto &g : groups ) {
                if( !g.id.empty() && g.id != "CSC_ALL" ) {
                    ids.push_back( g.id );
                    labels.push_back( g.label );
                }
            }
        }
        ids.insert( ids.end(), { recent, hidden } );
        labels.insert( labels.end(), { craft_label( "Recent", "最近" ), craft_label( "Hidden", "隐藏" ) } );
    }
    const std::string &id = special == recent || special == hidden ? special : focused_group;
    const auto it = std::find( ids.begin(), ids.end(), id );
    const int active = it == ids.end() ? 0 : static_cast<int>( it - ids.begin() );
    const int i = tab_strip( labels, active, group_offset, force_select_subtab,
                             static_cast<int>( ImGui::GetContentRegionAvail().x ) - 1, true );
    if( i >= 0 ) {
        select_group( ids[i] );
    }
}

void crafting_ui_impl::draw_recipe_list()
{
    const ImVec2 start = ImGui::GetCursorScreenPos();
    const int w = static_cast<int>( ImGui::GetContentRegionAvail().x ) - 1;
    const std::string count = batch ? std::to_string( current.size() ) :
                              string_format( craft_label( "%d recipes", "%d 个配方" ), num_recipe );
    glyphs( start, batch ? _( "Batch" ) : craft_label( "Recipes", "配方库" ), c_white );
    glyphs( { start.x + w - utf8_width( count ), start.y }, count, c_light_gray );
    ImGui::Dummy( { 1, 1 } );
    rule();
    if( !batch ) {
        const std::string hint = filterstring.empty() ? craft_label( "Search…", "搜索配方名称…" ) : filterstring;
        if( chip( "search", hint, false, true, w, true ) ) {
            open_search = true;
        }
        const int first = ( w - 1 ) / 2;
        if( chip( "all", string_format( "%s %d", _( "All" ), num_recipe ), !craftable_only, true, first ) ) {
            craftable_only = false;
            recalc = true;
        }
        ImGui::SameLine( 0, 1 );
        if( chip( "available", string_format( "%s %d", craft_label( "Can craft", "可制作" ), craftable_count ),
                  craftable_only, true, w - first - 1 ) ) {
            craftable_only = true;
            recalc = true;
        }
        draw_subcategory_tabs();
    }
    if( ImGui::BeginChild( "rows", ImGui::GetContentRegionAvail(), false, ImGuiWindowFlags_NoNav ) ) {
        const int row_width = static_cast<int>( ImGui::GetContentRegionAvail().x );
        ImGuiListClipper clipper;
        clipper.Begin( static_cast<int>( rows.size() ), 1 );
        if( scroll_to_group || need_scroll_to_selected ) {
            for( int r = 0; r < static_cast<int>( rows.size() ); ++r ) {
                const bool target_header = scroll_to_group && rows[r].index < 0 &&
                                           groups[rows[r].group].id == focused_group;
                if( target_header || ( !scroll_to_group && rows[r].index == line ) ) {
                    clipper.IncludeItemByIndex( r );
                    break;
                }
            }
        }
        while( clipper.Step() ) {
            for( int r = clipper.DisplayStart; r < clipper.DisplayEnd; ++r ) {
                const auto &row = rows[r];
                const auto pos = ImGui::GetCursorScreenPos();
                ImGui::PushID( r );
                const bool selected = row.index >= 0 && row.index == line;
                const bool click = ImGui::Selectable( "##row", selected, 0, { static_cast<float>( row_width ), 1 } );
                if( row.index < 0 ) {
                    const auto &g = groups[row.group];
                    if( scroll_to_group && g.id == focused_group ) {
                        ImGui::SetScrollHereY( 0.0f );
                        scroll_to_group = need_scroll_to_selected = false;
                    }
                    const bool closed = collapsed.count( g.id ) > 0;
                    glyphs( pos, utf8_truncate( string_format( "%s %s (%d)", closed ? "▸" : "▾", g.label, g.count ),
                                               row_width ), c_white );
                    if( click ) {
                        if( closed ) {
                            collapsed.erase( g.id );
                        } else {
                            collapsed.insert( g.id );
                        }
                        recalc = true;
                    }
                } else {
                    const int i = row.index;
                    const int indent = std::min( 1 + indent_vec[i], std::max( 1, row_width / 3 ) );
                    std::string label = current[i]->result_name( true );
                    if( batch ) {
                        label = string_format( _( "%2dx %s" ), i + 1, label );
                    }
                    if( current[i]->is_nested() ) {
                        label = ( uistate.expanded_recipes.count( current[i]->ident() ) ? "▾ " : "▸ " ) + label;
                    }
                    glyphs( { pos.x + indent, pos.y }, utf8_truncate( label, std::max( 1, row_width - indent - 2 ) ),
                            selected ? c_white : c_light_gray );
                    if( !current[i]->is_nested() && available[i].can_craft ) {
                        glyphs( { pos.x + row_width - 1, pos.y }, "●", c_light_green );
                    }
                    if( click ) {
                        pending_line_click = i;
                    }
                    if( selected && need_scroll_to_selected ) {
                        ImGui::SetScrollHereY( 0.4f );
                        need_scroll_to_selected = false;
                    }
                }
                ImGui::PopID();
            }
        }
    }
    ImGui::EndChild();
}

void crafting_ui_impl::draw_result()
{
    ImGui::TextColored( cataimgui::imvec4_from_color( c_white ), "%s", craft_label( "Result", "成品" ) );
    rule();
    draw_item_info_panel();
}

void crafting_ui_impl::group_recipes( recipe_list_data data )
{
    groups.clear();
    rows.clear();
    current.clear();
    available.clear();
    indent_vec.clear();
    num_hidden = data.num_hidden;
    const bool grouped = special.empty() && filterstring.empty();
    std::map<std::string, std::vector<int>> members;
    std::string parent;
    for( int i = 0; i < static_cast<int>( data.entries.size() ); ++i ) {
        if( data.indent[i] == 0 ) {
            parent = grouped ? data.entries[i]->subcategory : "";
        }
        members[parent].push_back( i );
    }
    const auto add = [&]( const std::string &id ) {
        std::string label = id.empty() || id == "CSC_ALL" ? _( "All" ) :
                            _( get_subcat_unprefixed( tab.cur(), id ) );
        groups.push_back( { id, label, 0 } );
    };
    if( grouped ) {
        for( const std::string &id : crafting_category_id( tab.cur() )->subcategories ) {
            if( members.count( id ) ) {
                add( id );
            }
        }
    }
    for( const auto &entry : members ) {
        if( std::none_of( groups.begin(), groups.end(), [&]( const book_group &g ) {
        return g.id == entry.first;
        } ) ) {
            add( entry.first );
        }
    }
    std::set<recipe_id> total, craftable;
    for( int gi = 0; gi < static_cast<int>( groups.size() ); ++gi ) {
        auto &g = groups[gi];
        const bool expanded = !collapsed.count( g.id ) || !grouped;
        const auto &indices = members.at( g.id );
        std::set<recipe_id> visited;
        std::vector<const recipe *> leaves;
        // The native tree can hide known leaves under a folded nested recipe.
        // Count these once even when the same ID also appears as a regular row.
        const auto visit = [&]( const auto &self, const recipe *r ) -> void {
            if( !visited.insert( r->ident() ).second ) {
                return;
            }
            if( r->is_nested() ) {
                for( const recipe_id &id : r->nested_category_data ) {
                    if( available_recipes->contains( &id.obj() ) && ( show_hidden || !uistate.hidden_recipes.count( id ) ) ) {
                        self( self, &id.obj() );
                    }
                }
            } else {
                ++g.count;
                total.insert( r->ident() );
                const auto &a = cached_availability( *availability_cache, *crafter, *r, camp_crafting, inventory_override );
                if( a.can_craft ) {
                    craftable.insert( r->ident() );
                    leaves.push_back( r );
                }
            }
        };
        for( int i : indices ) {
            visit( visit, data.entries[i] );
        }
        if( grouped ) {
            rows.push_back( { gi, -1 } );
        }
        if( !expanded ) {
            continue;
        }
        const auto append = [&]( const recipe *r, const availability &a, int indent ) {
            rows.push_back( { gi, static_cast<int>( current.size() ) } );
            current.push_back( r );
            available.push_back( a );
            indent_vec.push_back( indent );
        };
        if( craftable_only ) {
            for( const recipe *r : leaves ) {
                append( r, availability_cache->at( r ), 0 );
            }
        } else {
            // Lead a category with selectable products. Keep each native nested tree intact,
            // and preserve order in search, history and other special views.
            for( int pass = 0; pass < ( grouped ? 2 : 1 ); ++pass ) {
                bool tree = false;
                for( int i : indices ) {
                    if( data.indent[i] == 0 ) {
                        tree = data.entries[i]->is_nested();
                    }
                    if( !grouped || tree == ( pass == 1 ) ) {
                        append( data.entries[i], data.available[i], data.indent[i] );
                    }
                }
            }
        }
    }
    num_recipe = static_cast<int>( total.size() );
    craftable_count = static_cast<int>( craftable.size() );
}

void crafting_ui_impl::draw_recipe_heading( const recipe &recp, int batch_size )
{
    const ImVec2 pos = ImGui::GetCursorScreenPos();
    const int width = static_cast<int>( ImGui::GetContentRegionAvail().x );
    if( !recp.is_nested() && !recp.is_practice() && recp.result() ) {
        const int box_w = width < 44 ? 10 : 13;
        const int box_h = width < 44 ? 4 : 5;
        frame( pos, box_w, box_h, c_light_gray );
        if( heading_recipe != &recp || heading_crafter != crafter ) {
            heading_product.emplace( get_recipe_result_item( recp, *crafter ) );
            heading_recipe = &recp;
            heading_crafter = crafter;
        }
        const item &result = *heading_product;
        std::string desc = result.variant_description();
        if( desc.empty() ) {
            desc = result.type->description.translated();
        }
        ccb_bridge::CraftPreviewStaging p;
        p.x = static_cast<int>( pos.x ) + 1;
        p.y = static_cast<int>( pos.y ) + 1;
        p.w = box_w - 2;
        p.h = box_h - 2;
        const ImRect &clip = ImGui::GetCurrentWindow()->ClipRect;
        p.clip_x = std::max( p.x, static_cast<int>( std::ceil( clip.Min.x ) ) );
        p.clip_y = std::max( p.y, static_cast<int>( std::ceil( clip.Min.y ) ) );
        p.clip_w = std::min( p.x + p.w, static_cast<int>( clip.Max.x ) ) - p.clip_x;
        p.clip_h = std::min( p.y + p.h, static_cast<int>( clip.Max.y ) ) - p.clip_y;
        p.valid = p.clip_w > 0 && p.clip_h > 0;
        p.item_id = result.typeId().str();
        p.variant = recp.variant();
        p.fallback_cp = result.symbol().empty() ? '?' : UTF8_getch( result.symbol() );
        p.fallback_fg = ImGui::ColorConvertFloat4ToU32( cataimgui::imvec4_from_color( result.color() ) );
        p.owner_window = ImGui::GetCurrentWindow()->RootWindow->ID;
        ccb_bridge::craft_preview_staging = std::move( p );
        ImGui::Indent( box_w + 2 );
        wrapped( recp.result_name( true ), c_white );
        wrapped( desc, c_light_gray );
        ImGui::Unindent( box_w + 2 );
        ImGui::SetCursorScreenPos( { pos.x, std::max( pos.y + box_h, ImGui::GetCursorScreenPos().y ) } );
    } else {
        wrapped( recp.result_name( true ), c_white );
        wrapped( recp.get_description( *crafter ), c_light_gray );
    }
    rule();
    if( !recp.is_nested() ) {
        ImGui::TextColored( cataimgui::imvec4_from_color( c_white ), "%s", craft_label( "Requirements", "制作需求" ) );
        const auto turns = expected_time( recp, batch_size ) / to_moves<int>( 1_turns );
        ImGui::Text( "%s", craft_label( "Time", "制作时间" ) );
        ImGui::SameLine( 0, 2 );
        ImGui::TextColored( cataimgui::imvec4_from_color( c_cyan ), "%s", approx_craft_time( turns ).c_str() );
        ImGui::Text( "%s", craft_label( "Success", "成功率" ) );
        ImGui::SameLine( 0, 2 );
        ImGui::TextColored( cataimgui::imvec4_from_color( c_yellow ), "%.0f%%", 100 * crafter->recipe_success_chance( recp ) );
        ImGui::SameLine( 0, 3 );
        if( clickable_text( "-", c_light_gray ) ) {
            pending_batch_delta = -1;
        }
        ImGui::SameLine( 0, 1 );
        ImGui::Text( "×%d", batch_size );
        ImGui::SameLine( 0, 1 );
        if( clickable_text( "+", c_light_gray ) ) {
            pending_batch_delta = 1;
        }
        if( crafting_group.size() > 1 ) {
            wrapped( string_format( "%s: %s", _( "Crafter" ), crafter->name_and_maybe_activity() ), c_light_gray );
        }
    }
}
