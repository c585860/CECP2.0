// Included by the desktop bridge's generated popup.cpp. Both hit testing and
// rendering use the same measured terminal-cell rectangles.
class query_popup_impl : public cataimgui::window
{
    public:
        explicit query_popup_impl( query_popup *owner ) :
            cataimgui::window( "QUERY_POPUP", ImGuiWindowFlags_NoTitleBar |
                               ImGuiWindowFlags_NoScrollbar | ImGuiWindowFlags_NoScrollWithMouse ),
            parent( owner ) {}

        short keyboard_selected_option = 0;
        int get_mouse_selected_option() const { return mouse_selected_option; }
        bool can_scroll_body() const {
            return static_cast<int>( parent->folded_msg.size() ) > body_rows;
        }
        void scroll_body( int lines ) {
            first_line = std::clamp( first_line + lines, 0,
                                     std::max( 0, static_cast<int>( parent->folded_msg.size() ) - body_rows ) );
        }
        int page_lines() const { return std::max( 1, body_rows - 1 ); }
        void on_resized() override;

    protected:
        void draw_controls() override;
        cataimgui::bounds get_bounds() override {
            return { -1.f, parent->ontop ? 0.f : -1.f, static_cast<float>( outer_width ),
                     static_cast<float>( outer_height ) };
        }

    private:
        query_popup *parent;
        short mouse_selected_option = -1;
        short last_keyboard_selected_option = -1;
        int outer_width = 4;
        int outer_height = 2;
        int body_rows = 0;
        int button_rows = 0;
        int footer_y = 0;
        int first_line = 0;
        int first_button_row = 0;
};

void query_popup_impl::on_resized()
{
    const ImVec2 viewport = ImGui::GetMainViewport()->Size;
    const int frame = 2 * static_cast<int>( ImGui::GetStyle().FramePadding.x );
    const int spacing = static_cast<int>( ImGui::GetStyle().ItemSpacing.x );
    const int max_width = parent->fullscr ? static_cast<int>( viewport.x ) :
                          std::min( static_cast<int>( viewport.x ), FULL_SCREEN_WIDTH );
    const int compact_width = max_width - 2 * ccb_bridge::short_dialog_padding.x;
    input_context ctxt( parent->category, parent->pref_kbd_mode );
    std::vector<std::string> labels;
    int button_width = 0;
    for( const auto &opt : parent->options ) {
        const auto &name = ctxt.get_action_name( opt.action );
        labels.push_back( remove_color_tags( ctxt.get_desc( opt.action, name, opt.filter ) ) );
        button_width += utf8_width( labels.back() ) + frame + ( labels.size() > 1 ? spacing : 0 );
    }
    const bool compact = !parent->fullscr && parent->text.find( '\n' ) == std::string::npos &&
                         utf8_width( parent->text, true ) <= compact_width && button_width <= compact_width;
    const auto padding = compact ? ccb_bridge::short_dialog_padding : ccb_bridge::standard_padding;
    ccb_bridge::set_window_padding( this, padding );
    const int pad_y = padding.y;
    const int limit = std::max( 1, max_width - 2 * padding.x );
    parent->folded_msg = foldstring( parent->text, limit );
    int content_width = 1;
    for( const std::string &line : parent->folded_msg ) {
        content_width = std::max( content_width, utf8_width( line, true ) );
    }

    parent->buttons.clear();
    std::vector<int> row_widths;
    for( const std::string &label : labels ) {
        const int width = std::min( limit, utf8_width( label ) + frame );
        if( row_widths.empty() || row_widths.back() + spacing + width > limit ) {
            row_widths.push_back( 0 );
        }
        int &used = row_widths.back();
        const int x = used == 0 ? 0 : used + spacing;
        parent->buttons.emplace_back( label, point( x, static_cast<int>( row_widths.size() ) - 1 ) );
        parent->buttons.back().width = width;
        used = x + width;
        content_width = std::max( content_width, used );
    }
    content_width = parent->fullscr ? limit : std::min( content_width, limit );
    for( auto &btn : parent->buttons ) {
        btn.pos.x += content_width - row_widths[btn.pos.y];
    }

    const int available_rows = std::max( 1, static_cast<int>( viewport.y ) - 2 * pad_y );
    const int lines = static_cast<int>( parent->folded_msg.size() );
    button_rows = std::min( static_cast<int>( row_widths.size() ),
                            std::max( 1, available_rows - ( lines > 0 ? 1 : 0 ) ) );
    const bool gap = !compact && lines > 0 && button_rows > 0 && available_rows >= button_rows + 2;
    body_rows = std::min( lines, available_rows - button_rows - static_cast<int>( gap ) );
    scroll_body( 0 );
    first_button_row = std::clamp( first_button_row, 0,
                                   static_cast<int>( row_widths.size() ) - button_rows );
    outer_width = content_width + 2 * padding.x;
    outer_height = parent->fullscr ? static_cast<int>( viewport.y ) :
                   body_rows + static_cast<int>( gap ) + button_rows + 2 * pad_y;
    footer_y = outer_height - pad_y - button_rows;
}

void query_popup_impl::draw_controls()
{
    ccb_bridge::identify_window( this );
    ImGui::SetNavCursorVisible( true );
    mouse_selected_option = -1;
    const ImVec2 origin = ImGui::GetCursorPos();
    for( int i = 0; i < body_rows; ++i ) {
        ImGui::SetCursorPos( { origin.x, origin.y + i } );
        cataimgui::draw_colored_text( parent->folded_msg[first_line + i], parent->default_text_color );
    }

    if( keyboard_selected_option >= 0 &&
        static_cast<size_t>( keyboard_selected_option ) < parent->buttons.size() ) {
        const int row = parent->buttons[keyboard_selected_option].pos.y;
        first_button_row = std::clamp( first_button_row, row - button_rows + 1, row );
    }
    for( size_t i = 0; i < parent->buttons.size(); ++i ) {
        const auto &btn = parent->buttons[i];
        const int row = btn.pos.y - first_button_row;
        if( row < 0 || row >= button_rows ) {
            continue;
        }
        ImGui::SetCursorPos( { origin.x + btn.pos.x, static_cast<float>( footer_y + row ) } );
        ImGui::PushID( static_cast<int>( i ) );
        const int text_width = std::max( 1, btn.width - 2 * static_cast<int>( ImGui::GetStyle().FramePadding.x ) );
        const std::string label = trim_by_length( btn.text, text_width );
        ImGui::Button( label.c_str(), { static_cast<float>( btn.width ), 1.f } );
        if( ImGui::IsItemHovered() ) {
            mouse_selected_option = static_cast<short>( i );
            if( label != btn.text ) {
                ImGui::SetTooltip( "%s", btn.text.c_str() );
            }
        }
        if( keyboard_selected_option != last_keyboard_selected_option &&
            keyboard_selected_option == static_cast<short>( i ) && ImGui::IsWindowFocused() ) {
            ImGui::SetKeyboardFocusHere( -1 );
        }
        ImGui::PopID();
    }
    if( ImGui::IsWindowFocused() ) {
        last_keyboard_selected_option = keyboard_selected_option;
    }
}
