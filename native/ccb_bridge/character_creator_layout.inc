// Desktop presentation. The avatar, input contexts and confirmation callbacks
// in newcharacter.cpp remain the owners of character-creation state.
namespace
{
const char *creator_label( const char *english, const char *chinese )
{
    return TranslationManager::GetInstance().GetCurrentLanguage() == "zh_CN" ? chinese : _( english );
}

struct creator_tab_view {
    const char *tab;
    const char *list;
    const char *zh_list;
    const char *action;
    const char *zh_action;
    std::function<void( character_creator_ui_impl & )> draw;
};

const std::array<creator_tab_view, CHARACTER_CREATOR_TAB_COUNT> creator_tabs = {{
    { "POINTS", "Point mode", "点数模式", "Use this mode", "选用此模式", &character_creator_ui_impl::draw_points },
    { "SCENARIO", "Starting scenarios", "开局场景", "Use this scenario", "选用此场景", &character_creator_ui_impl::draw_scenarios },
    { "PROFESSION", "Professions", "可选职业", "Use this profession", "选用此职业", &character_creator_ui_impl::draw_professions },
    { "BACKGROUND", "Backgrounds", "生活背景", "Toggle selection", "勾选 / 取消", &character_creator_ui_impl::draw_backgrounds },
    { "STATS", "Base stats", "基础属性", "", "", &character_creator_ui_impl::draw_stats },
    { "TRAITS", "Starting traits", "先天特性", "Toggle selection", "勾选 / 取消", &character_creator_ui_impl::draw_traits },
    { "SKILLS", "Starting skills", "初始技能", "", "", &character_creator_ui_impl::draw_skills },
    { "SUMMARY", "Summary", "总结", "", "", &character_creator_ui_impl::draw_summary },
}};

void creator_button( const char *label, const char *action )
{
    char_creation::draw_action_button( label, action );
}

std::string creator_browse_key( const input_context &input, const char *action, int arrow,
                               const char *symbol )
{
    const auto keys = input.keys_bound_to( action, 0, false );
    if( std::find( keys.begin(), keys.end(), input_event( arrow, input_event_t::keyboard_char ) ) != keys.end() ) {
        return symbol;
    }
    return input.get_desc( action, 1 );
}

void draw_creator_footer( const input_context &input, bool has_list )
{
    const char *previous = creator_label( "Previous", "上一页" );
    const char *next = cc_uistate.selected_tab == CHARCREATOR_SUMMARY ?
                       creator_label( "Finish", "完成创建" ) : creator_label( "Next", "下一页" );
    const std::string help = input.get_desc( "HELP_KEYBINDINGS", 1 ) + " " +
                             creator_label( "Keybindings", "键位帮助" );
    const auto &style = ImGui::GetStyle();
    const float width = ImGui::GetContentRegionAvail().x;
    const float nav_width = utf8_width( previous ) + utf8_width( next ) +
                            4 * style.FramePadding.x + style.ItemSpacing.x;
    const float nav_x = ImGui::GetCursorPosX() + width - nav_width;
    std::string hint = input.get_desc( "NEXT_TAB", 1 ) + " " + next;
    if( has_list ) {
        hint = creator_browse_key( input, "UILIST.UP", KEY_UP, "↑" ) + " " +
               creator_browse_key( input, "UILIST.DOWN", KEY_DOWN, "↓" ) + " " +
               creator_label( "Browse", "浏览" ) + "    " + hint;
    }
    if( utf8_width( hint ) + utf8_width( help ) + 2 * style.FramePadding.x +
        2 * style.ItemSpacing.x + nav_width <= width ) {
        cataimgui::draw_colored_text( hint, c_light_gray );
        ImGui::SameLine();
    }
    creator_button( help.c_str(), "HELP_KEYBINDINGS" );
    ImGui::SameLine( nav_x );
    creator_button( previous, "PREV_TAB" );
    ImGui::SameLine();
    creator_button( next, "NEXT_TAB" );
}

cataimgui::bounds creator_list_bounds( ImVec2 origin )
{
    const ImVec2 available = ImGui::GetContentRegionAvail();
    return { origin.x, origin.y, std::floor( available.x * 0.30f ),
             std::max( 1.0f, available.y - ImGui::GetFrameHeightWithSpacing() - 1.0f ) };
}

void draw_creator_detail_heading( const std::string &name )
{
    creator_title = remove_color_tags( name );
    if( name.empty() ) {
        draw_colored_text_wrap( _( "No entries found!" ), c_light_gray );
        return;
    }
    const auto tab = cc_uistate.selected_tab;
    const bool numeric = tab == CHARCREATOR_STATS || tab == CHARCREATOR_SKILLS;
    const auto &view = creator_tabs[tab];
    const char *label = numeric ? "" : creator_label( view.action, view.zh_action );
    const float controls = numeric ? 10.0f : utf8_width( label ) + 4.0f;
    const float width = ImGui::GetContentRegionAvail().x;
    cataimgui::draw_colored_text( name, c_white, std::max( 1.0f, width - controls - 2 ) );
    if( utf8_width( name ) + controls + 2 < width ) {
        ImGui::SameLine( ImGui::GetCursorPosX() + width - controls );
    }
    if( numeric ) {
        creator_button( "-", "DECREASE_VALUE" );
        ImGui::SameLine();
        creator_button( "+", "INCREASE_VALUE" );
    } else {
        creator_button( label, "CONFIRM" );
    }
    ImGui::Separator();
}
} // namespace

void character_creator_ui_impl::draw_top_bar( const avatar &u ) const
{
    if( ImGui::BeginTable( "identity", 2, ImGuiTableFlags_SizingStretchProp ) ) {
        ImGui::TableSetupColumn( "name", ImGuiTableColumnFlags_WidthStretch, 0.30f );
        ImGui::TableSetupColumn( "scenario", ImGuiTableColumnFlags_WidthStretch, 0.70f );
        ImGui::TableNextRow();
        ImGui::TableNextColumn();
        char_creation::draw_name( u, cc_uistate.no_name_entered );
        ImGui::TableNextColumn();
        char_creation::draw_scenario_profession( u );
        ImGui::EndTable();
    }
    if( !cc_uistate.top_bar_is_open ) {
        return;
    }
    char_creation::draw_gender( u );
    ImGui::SameLine();
    char_creation::draw_outfit();
    ImGui::SameLine();
    char_creation::draw_age( u );
    if( cc_uistate.recalc_rating ) {
        cc_uistate.rating_string = player_difficulty::getInstance().difficulty_to_string( u );
        cc_uistate.recalc_rating = false;
    }
    draw_colored_text_wrap( cc_uistate.rating_string, c_white );
    creator_button( _( "Save Template" ), "SAVE_TEMPLATE" );
    ImGui::SameLine();
    creator_button( creator_label( "Random name", "随机姓名" ), "RANDOMIZE_CHAR_NAME" );
    ImGui::SameLine();
    creator_button( creator_label( "Random description", "随机描述" ), "RANDOMIZE_CHAR_DESCRIPTION" );
    ImGui::SameLine();
    creator_button( _( "Reset Calendar" ), "RESET_CALENDAR" );
    if( cc_uistate.generation_type == character_type::RANDOM && !MAP_SHARING::isSharing() ) {
        creator_button( _( "All" ), "REROLL_CHARACTER" );
        ImGui::SameLine();
        creator_button( _( "Keep Scenario" ), "REROLL_CHARACTER_WITH_SCENARIO" );
    }
}

void character_creator_ui_impl::draw_controls()
{
    avatar &u = get_avatar();
    draw_colored_text_wrap( creator_label( "Create Character", "角色创建" ), c_white );
    if( legacy_point_pool( cc_uistate.pool ) ) {
        ImGui::SameLine();
        draw_colored_text_wrap( point_pool_status_text( u, cc_uistate.pool ), c_white );
    }
    ImGui::Separator();
    creator_button( cc_uistate.top_bar_is_open ? creator_label( "Basic info [-]", "基本信息 [-]" ) :
                    creator_label( "Basic info [+]", "基本信息 [+]" ), "TOGGLE_TOP_BAR" );
    draw_top_bar( u );
    ImGui::Separator();

    // Keyboard actions already set selected_tab and refresh the list. Mouse
    // navigation uses the same refresh, once, after the strip is drawn.
    cc_uistate.switched_tab = character_creator_tab_LAST;
    const float strip_width = ImGui::GetContentRegionAvail().x;
    const float tab_right = ImGui::GetCursorScreenPos().x + strip_width;
    const float spacing = ImGui::GetStyle().ItemSpacing.x;
    const float tab_min = std::min( 12.0f, std::floor( ( strip_width - ( creator_tabs.size() - 1 ) * spacing ) /
                                    creator_tabs.size() ) );
    for( size_t i = 0; i < creator_tabs.size(); ++i ) {
        const char *label = _( creator_tabs[i].tab );
        const float tab_width = std::max( tab_min, utf8_width( label ) + 2 * ImGui::GetStyle().FramePadding.x );
        if( i > 0 && ImGui::GetItemRectMax().x + spacing + tab_width <= tab_right ) {
            ImGui::SameLine();
        }
        const auto tab = static_cast<character_creator_tab>( i );
        const bool active = tab == cc_uistate.selected_tab;
        ImGui::PushStyleColor( ImGuiCol_Button, active ? ImGui::GetStyleColorVec4( ImGuiCol_HeaderActive ) :
                               ImGui::GetStyleColorVec4( ImGuiCol_WindowBg ) );
        const bool clicked = ImGui::Button( label, ImVec2( tab_width, 0.0f ) );
        ImGui::PopStyleColor();
        if( clicked && !active ) {
            cc_uistate.selected_tab = tab;
            ui_parent->upon_switching_tab();
        }
    }
    cc_uistate.previous_tab = cc_uistate.selected_tab;
    ImGui::Separator();
    const auto &view = creator_tabs[cc_uistate.selected_tab];
    const auto menu = ui_parent->get_current_tab_uilist();
    const ImVec2 pos = ImGui::GetCursorScreenPos();
    const auto list_bounds = creator_list_bounds( pos );
    const float height = list_bounds.h;
    creator_lines.clear();
    creator_title.clear();
    creator_summary_fields.clear();
    creator_summary_skills.clear();
    if( menu ) {
        const auto &bounds = menu->desired_bounds;
        if( !bounds || bounds->x != pos.x || bounds->y != pos.y ||
            bounds->w != list_bounds.w || bounds->h != height ) {
            ui_parent->update_uilist_position( pos );
        }
        ImGui::SetCursorPosX( ImGui::GetCursorPosX() + list_bounds.w + 1 );
    }
    ImGui::PushID( static_cast<int>( cc_uistate.selected_tab ) );
    if( ImGui::BeginChild( "detail", ImVec2( 0, height ) ) ) {
        if( menu && menu->selected < 0 ) {
            draw_colored_text_wrap( _( "No entries found!" ), c_light_gray );
        } else {
            collecting_creator_detail = true;
            view.draw( *this );
            collecting_creator_detail = false;
        }
    }
    ImGui::EndChild();
    ImGui::PopID();
    ImGui::SetCursorScreenPos( ImVec2( pos.x, pos.y + height ) );
    ImGui::Separator();
    draw_creator_footer( ui_parent->get_current_tab_input(), menu != nullptr );
    // Publish the same avatar, rules and detail values consumed by the native
    // controls. Godot owns typography and geometry, including the list scroll.
    if( !get_option<bool>( "SCREEN_READER_MODE" ) ) {
        std::ostringstream stream;
        JsonOut out( stream );
        out.start_object();
        out.member( "tab", static_cast<int>( cc_uistate.selected_tab ) );
        out.member( "lang", TranslationManager::GetInstance().GetCurrentLanguage() );
        out.member( "expanded", cc_uistate.top_bar_is_open );
        out.member( "name", u.name );
        out.member( "gender", remove_color_tags( char_creation::get_gender_string( u.get_gender() ) ) );
        out.member( "outfit", remove_color_tags( char_creation::get_gender_string( outfit ) ) );
        out.member( "age", u.age_string( get_scenario()->start_of_game() ) );
        out.member( "scenario", get_scenario()->gender_appropriate_name( u.get_gender() ) );
        out.member( "profession", u.prof->gender_appropriate_name( u.get_gender() ) );
        out.member( "rating", cc_uistate.rating_string );
        out.member( "balance", legacy_point_pool( cc_uistate.pool ) ?
                    point_pool_status_text( u, cc_uistate.pool ) : "" );
        out.member( "tabs" ); out.start_array();
        for( const auto &t : creator_tabs ) out.write( _( t.tab ) );
        out.end_array();
        out.member( "list", creator_label( view.list, view.zh_list ) );
        out.member( "action", *view.action ? creator_label( view.action, view.zh_action ) : "" );
        out.member( "focused", menu ? menu->selected : -1 );
        out.member( "title", creator_title );
        out.member( "lines", creator_lines );
        out.member( "scroll", creator_scroll_steps );
        out.member( "filterable", menu && menu->filtering );
        if( cc_uistate.selected_tab == CHARCREATOR_SUMMARY ) {
            out.member( "summary" );
            out.start_object();
            out.member( "fields", creator_summary_fields );
            out.member( "skills", creator_summary_skills );
            out.member( "stats" );
            out.start_array();
            const std::array<int, 4> stats = { u.get_str_base(), u.get_dex_base(), u.get_int_base(), u.get_per_base() };
            for( size_t i = 0; i < stats.size(); ++i ) {
                out.write( std::make_pair( get_character_stat_name( static_cast<int>( i ) ), stats[i] ) );
            }
            out.end_array();
            out.member( "height", u.height_string() );
            out.member( "blood", io::enum_to_string( u.my_blood_type ) + ( u.blood_rh_factor ? "+" : "-" ) );
            const auto &loc = u.random_start_location ? get_scenario()->start_location().obj() : u.start_location.obj();
            if( !loc.requires_campus() ) out.member( "outskirts", u.start_outskirts );
            out.end_object();
        }
        if( cc_uistate.selected_tab == CHARCREATOR_POINTS ) {
            switch( cc_uistate.get_selected_pool() ) {
                case pool_type::FREEFORM: out.member( "rules", "free" ); break;
                case pool_type::MULTI_POOL: out.member( "rules", "multi" ); break;
                case pool_type::ONE_POOL: out.member( "rules", "single" ); break;
                default: break;
            }
        }
        out.member( "reroll", cc_uistate.generation_type == character_type::RANDOM && !MAP_SHARING::isSharing() );
        const auto &input = ui_parent->get_current_tab_input();
        out.member( "browse", menu ? creator_browse_key( input, "UILIST.UP", KEY_UP, "↑" ) + " " +
                    creator_browse_key( input, "UILIST.DOWN", KEY_DOWN, "↓" ) : "" );
        out.member( "next_key", input.get_desc( "NEXT_TAB", 1 ) );
        if( cc_uistate.selected_tab == CHARCREATOR_PROFESSION && !cc_uistate.get_selected_profession().is_null() ) {
            const auto &prof = *cc_uistate.get_selected_profession();
            out.member( "cost", prof.point_cost() - u.prof->point_cost() );
            if( get_option<bool>( "SHOW_OVERMAP_MOD_SOURCE" ) ) out.member( "origin", get_origin( prof.src ) );
            if( !prof.can_pick().success() ) out.member( "unavailable", prof.can_pick().str() );
        }
        out.end_object();
        ccb_bridge::stage_creator_body( ImGui::GetCurrentWindow()->RootWindow->ID, menu.get(), stream.str() );
    }
}
