void string_input_popup::create_window()
{
    // Curses uses a full cell for each edge of its frame.
    const int max_width = std::min( TERMX, FULL_SCREEN_WIDTH );
    const int title_width = utf8_width( _title, true );
    const int compact_inner = max_width - 2 * ( 1 + ccb_bridge::short_dialog_padding.x );
    const bool compact = _description.empty() && _title.find( '\n' ) == std::string::npos &&
                         title_width + ( _title.empty() ? 0 : 1 ) +
                         ( _width > 0 ? std::min( _width, compact_inner - 1 ) : 5 ) <= compact_inner;
    const auto padding = compact ? ccb_bridge::short_dialog_padding : ccb_bridge::standard_padding;
    const int inset_x = 1 + padding.x;
    const int inset_y = 1 + padding.y;
    const int max_inner = std::max( 1, max_width - 2 * inset_x );
    const int requested = _width > 0 ? _width : std::max( 5, max_inner - title_width - 1 );
    const int field = std::clamp( requested, 1, std::max( 1, max_inner - 1 ) );
    if( _max_length <= 0 ) {
        _max_length = _width > 0 ? _width : 1024;
    }
    w_width = _width <= 0 ? max_width :
              std::min( max_width, 2 * inset_x + title_width + ( _title.empty() ? 0 : 1 ) + field );
    const int inner = w_width - 2 * inset_x;
    title_split = foldstring( _title, inner );
    if( title_split.empty() ) {
        title_split.emplace_back();
    }
    if( !title_split.back().empty() && utf8_width( title_split.back(), true ) + 1 + field > inner ) {
        title_split.emplace_back();
    }
    const int max_rows = std::max( 1, TERMY - 2 * inset_y );
    if( static_cast<int>( title_split.size() ) > max_rows ) {
        title_split.resize( max_rows );
        title_split.back().clear();
    }
    title_height = static_cast<int>( title_split.size() ) - 1;
    titlesize = utf8_width( title_split.back(), true );
    _startx = titlesize + ( titlesize == 0 ? 0 : 1 );
    _endx = std::min( _startx + field, inner );
    _starty = title_height;
    const int description_rows = _description.empty() ? 0 :
                                 static_cast<int>( foldstring( _description, inner ).size() );
    description_height = std::min( description_rows, max_rows - title_height - 1 );
    w_height = 2 * inset_y + description_height + title_height + 1;
    const point pos( ( TERMX - w_width ) / 2, ( TERMY - w_height ) / 2 );
    const point body = pos + point( inset_x, inset_y );
    w_full = catacurses::newwin( w_height, w_width, pos );
    desc_view_ptr.reset();
    if( description_height > 0 ) {
        if( description_rows > description_height ) {
            // scrolling_text_view reserves its first column for the scrollbar.
            w_description = catacurses::newwin( description_height, inner + 1, body - point( 1, 0 ) );
            desc_view_ptr = std::make_unique<scrolling_text_view>( w_description );
            desc_view_ptr->set_text( _description );
        } else {
            w_description = catacurses::newwin( description_height, inner, body );
            fold_and_print( w_description, point::zero, inner, _desc_color, _description );
        }
    }
    w_title_and_entry = catacurses::newwin( title_height + 1, inner, body + point( 0, description_height ) );
    custom_window = false;
}
