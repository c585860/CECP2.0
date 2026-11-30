        slider_inc_map.clear();
        btn_map.clear();
        const int frame_width = getmaxx( w_confirmation );
        const int width = frame_width - 2 * left;
        const int right = left + width; // exclusive
        const int bottom = top + content_height;
        const int button_row = 2 + option_count * 3;
        const int selection_row = sel_opt == 0 ? 0 :
                                  sel_opt <= option_count ? 3 + ( sel_opt - 1 ) * 3 : button_row;
        if( recalc_startpos ) {
            calcStartPos( top_opt, selection_row, content_height, button_row + 1 );
        }
        const int origin = top - top_opt;
        const auto in_body = [&]( int y ) { return y >= top && y < bottom; };
        // Each active rectangle is in the same window-local cells used for printing.
        const auto hit = [&]( int option, int x, int y, int count ) {
            if( count > 0 ) {
                btn_map.emplace( option, inclusive_rectangle<point>( point( x, y ),
                                 point( x + count - 1, y ) ) );
            }
        };
        werase( w_confirmation );
        draw_border( w_confirmation, BORDER_COLOR, _( "< Create World >" ), c_white );

        if( in_body( origin ) ) {
            const std::string label = _( "World name:" );
            const int name_x = std::min( right - 1, left + utf8_width( label ) + 1 );
            trim_and_print( w_confirmation, point( left, origin ), name_x - left, c_white, label );
            const std::string name = noname ? _( "________NO NAME ENTERED!________" ) : worldname;
            const nc_color color = noname ? c_light_gray : c_pink;
            trim_and_print( w_confirmation, point( name_x, origin ), right - name_x,
                            sel_opt == 0 ? hilite( color ) : color, name );
            hit( 0, left, origin, std::min( width, name_x - left + std::max( 1, utf8_width( name ) ) ) );
        }

        const options_manager::cOpt &map_mode = world->WORLD_OPTIONS.at( map_generation_id );
        for( int i = 0; i < option_count; ++i ) {
            const int y = origin + 2 + 3 * i;
            const bool selected = sel_opt == i + 1;
            const bool is_map_mode = i == 0;
            if( in_body( y ) ) {
                trim_and_print( w_confirmation, point( left + 2, y ), width - 2, c_white,
                                is_map_mode ? map_mode.getMenuText() : wg_sliders[i - 1]->name().translated() );
                hit( i + 1, left, y, width );
            }
            if( !in_body( y + 1 ) ) {
                continue;
            }
            const int slider_width = width / 2 - 4;
            const std::string value = is_map_mode ? map_mode.getValueName() :
                                      get_opt_slider( slider_width, wg_slevels[i - 1],
                                              wg_sliders[i - 1]->count() - 1, selected, custom_opts );
            const int arrow = is_map_mode ? std::min( right - 1, left + 3 + utf8_width( value ) ) :
                              left + width / 2;
            trim_and_print( w_confirmation, point( left + 2, y + 1 ), arrow - left - 2,
                            selected ? hilite( c_white ) : c_white, value );
            if( selected || is_map_mode ) {
                const nc_color color = selected ? hilite( c_yellow ) : c_yellow;
                mvwputch( w_confirmation, point( left, y + 1 ), color, '<' );
                mvwputch( w_confirmation, point( arrow, y + 1 ), color, '>' );
            }
            for( int side = 0; side < 2; ++side ) {
                const point p( side == 0 ? left : arrow, y + 1 );
                slider_inc_map.emplace( i * 2 + side, inclusive_rectangle<point>( p, p ) );
            }
            // One entry per option in btn_map. Include both visible rows in its hit area.
            btn_map[i + 1] = inclusive_rectangle<point>( point( left, std::max( y, top ) ),
                             point( arrow, y + 1 ) );
            if( !is_map_mode ) {
                trim_and_print( w_confirmation, point( arrow + 3, y + 1 ), right - arrow - 3,
                                c_white, custom_opts ? _( "Custom" ) :
                                wg_sliders[i - 1]->level_name( wg_slevels[i - 1] ).translated() );
            }
        }

        if( in_body( origin + button_row ) ) {
            int idx = 0;
            const auto action_button = [&]( const char *action, const char *label ) {
                const int option = option_count + idx + 1;
                const bool selected = sel_opt == option;
                const nc_color accent = selected ? hilite( c_yellow ) : c_yellow;
                const nc_color base = selected ? hilite( c_white ) : c_white;
                const std::string text = colorize( "[", accent ) +
                                         colorize( ctxt.get_desc( action, 1U ), selected ? hilite( c_light_green ) : c_light_green ) +
                                         colorize( "][", accent ) + " " + label + " " + colorize( "]", accent );
                const int begin = left + width * idx / 3;
                const int end = left + width * ( idx + 1 ) / 3;
                const int count = std::min( utf8_width( text, true ), end - begin - 1 );
                const int x = begin + ( end - begin - count ) / 2;
                trim_and_print( w_confirmation, point( x, origin + button_row ), count, base, text );
                hit( option, x, origin + button_row, count );
                ++idx;
            };
            action_button( "FINALIZE", _( "Finish" ) );
            action_button( "RESET", _( "Reset" ) );
            action_button( "RANDOMIZE", _( "Randomize" ) );
        }
        scrollbar().border_color( BORDER_COLOR ).offset_x( 0 ).offset_y( top )
        .content_size( button_row + 1 ).viewport_pos( top_opt ).viewport_size( content_height )
        .apply( w_confirmation );

        mvwhline( w_confirmation, point( 1, bottom ), BORDER_COLOR, LINE_OXOX, frame_width - 2 );
        mvwputch( w_confirmation, point( 0, bottom ), BORDER_COLOR, LINE_XXXO );
        mvwputch( w_confirmation, point( frame_width - 1, bottom ), BORDER_COLOR, LINE_XOXX );
        std::string hint = string_format(
            _( "Press [<color_yellow>%s</color>] to pick a random name for your world.\n"
               "Navigate options with [<color_yellow>directional keys</color>] "
               "and confirm with [<color_yellow>%s</color>].\n"
               "Press [<color_yellow>%s</color>] to see additional control information." ),
            ctxt.get_desc( "PICK_RANDOM_WORLDNAME", 1U ), ctxt.get_desc( "CONFIRM", 1U ),
            ctxt.get_desc( "HELP_KEYBINDINGS", 1U ) );
        if( sel_opt == 1 ) {
            hint = map_mode.getTooltip();
        } else if( !custom_opts && sel_opt > 1 && sel_opt <= option_count ) {
            hint = wg_sliders[sel_opt - 2]->level_desc( wg_slevels[sel_opt - 2] ).translated();
        }
        const int footer_y = win_height - top - 3;
        nc_color hint_color = c_light_gray;
        int hint_y = bottom + 1;
        for( const std::string &line : foldstring( hint, width ) ) {
            if( hint_y >= footer_y ) {
                break;
            }
            print_colored_text( w_confirmation, point( left, hint_y++ ), hint_color, c_light_gray, line );
        }
        trim_and_print( w_confirmation, point( left, footer_y ), width, c_light_gray, _( "Advanced settings:" ) );
        const auto footer_link = [&]( int index, int y, const std::string &label ) {
            trim_and_print( w_confirmation, point( left, y ), width, c_light_gray, label );
            hit( index, left, y, std::min( width, utf8_width( label, true ) ) );
        };
        footer_link( option_count + 4, footer_y + 1,
                     string_format( _( "[<color_yellow>%s</color>] - Advanced options" ),
                                    ctxt.get_desc( "ADVANCED_SETTINGS", 1U ) ) );
        footer_link( option_count + 5, footer_y + 2,
                     string_format( _( "[<color_yellow>%s</color>] - Open mod manager" ),
                                    ctxt.get_desc( "PICK_MODS", 1U ) ) );
