// Desktop ImTui measures both widget bounds and translated text in terminal cells.
void keybindings_ui::init()
{
    const auto padding = ccb_bridge::short_menu_padding;
    ccb_bridge::set_window_padding( this, padding );
    const int button_frame = 2 * static_cast<int>( ImGui::GetStyle().FramePadding.x );
    if( preferred_width == 0 ) {
        // Capture the unfiltered table once. Typing a filter must not resize the window.
        int name_width = 0;
        for( const auto &action : filtered_registered_actions ) {
            name_width = std::max( name_width, utf8_width( ctxt->get_action_name( action ), true ) );
            keys_width = std::max( keys_width, utf8_width( ctxt->get_desc( action ), true ) );
        }
        keys_width = std::max( keys_width, 1 );
        // Include two one-cell marker columns, table spacing and the scrollbar.
        preferred_width = name_width + keys_width + 8;
        for( size_t i = 0; i < legend.size(); ++i ) {
            const int button = i < buttons.size() ? utf8_width( buttons[i].second, true ) + button_frame + 1 : 0;
            preferred_width = std::max( preferred_width, utf8_width( legend[i], true ) + button );
        }
        preferred_width += 2 * padding.x;
    }
    width = std::min( { preferred_width, TERMX, 100 } );
    const int inner = std::max( 1, width - 2 * padding.x );
    legend_rows.clear();
    for( size_t i = 0; i < legend.size(); ++i ) {
        std::string text = legend[i];
        while( !text.empty() && text.back() == '\n' ) {
            text.pop_back();
        }
        const bool has_button = i < buttons.size();
        const int button_width = has_button ? utf8_width( buttons[i].second, true ) + button_frame : 0;
        const bool separate_button = has_button && inner - button_width <= 2;
        const int wrap = has_button && !separate_button ? inner - button_width - 1 : inner;
        int button = has_button && !separate_button ? static_cast<int>( i ) : -1;
        for( const auto &line : foldstring( text, wrap ) ) {
            legend_rows.push_back( { line, button } );
            button = -1;
        }
        if( separate_button ) {
            legend_rows.push_back( { {}, static_cast<int>( i ) } );
        }
    }
    // The title and filter each occupy one row. The terminal separator occupies zero.
    height = std::min( TERMY, 2 + static_cast<int>( legend_rows.size() ) + std::max( 1, action_count ) );
}

void keybindings_ui::draw_legend()
{
    const float right = ImGui::GetCursorPosX() + ImGui::GetContentRegionAvail().x;
    const int frame = 2 * static_cast<int>( ImGui::GetStyle().FramePadding.x );
    for( const legend_row &row : legend_rows ) {
        if( !row.text.empty() || row.button < 0 ) {
            cataimgui::draw_colored_text( row.text, c_white );
        }
        if( row.button >= 0 ) {
            if( !row.text.empty() ) {
                ImGui::SameLine();
            }
            const auto &button = buttons[row.button];
            const std::string full = remove_color_tags( button.second );
            const std::string label = trim_by_length( full, std::max( 1, width - 2 * ccb_bridge::short_menu_padding.x - frame ) );
            ImGui::SetCursorPosX( right - utf8_width( label ) - frame );
            ImGui::BeginDisabled( status == kb_menu_status::filter );
            ImGui::PushID( button.first.c_str() );
            action_button( button.first, label );
            if( label != full && ImGui::IsItemHovered() ) {
                ImGui::SetTooltip( "%s", full.c_str() );
            }
            ImGui::PopID();
            ImGui::EndDisabled();
        }
    }
}
