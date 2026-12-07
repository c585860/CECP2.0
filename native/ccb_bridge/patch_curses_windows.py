"""Reflow desktop curses windows at their layout entry points, before hit testing."""
from pathlib import Path
import sys

source, output = map(Path, sys.argv[1:])
text = '#include "bridge_window_layout.hpp"\n' + source.read_text(encoding="utf-8")


def edit(old, new, count=1):
    global text
    if text.count(old) != count:
        raise ValueError(f"{source.name}: expected {count} occurrences of {old!r}, got {text.count(old)}")
    text = text.replace(old, new)


if source.stem == "ui_helpers":
    edit("    const int content_width = FULL_SCREEN_WIDTH - ( w_border ? border_width * 2 : 0 );",
         """    const int inset_x = w_border ? border_width + ccb_bridge::window_pad_x : 0;
    const int inset_y = w_border ? border_width + ccb_bridge::window_pad_y : 0;
    // Use spare space for the frame first, retaining the original page capacity.
    const int frame_w = std::min( TERMX, FULL_SCREEN_WIDTH + ( w_border ? 2 * ccb_bridge::window_pad_x : 0 ) );
    const int frame_h = std::min( TERMY, FULL_SCREEN_HEIGHT + ( w_border ? 2 * ccb_bridge::window_pad_y : 0 ) );
    const int content_width = frame_w - 2 * inset_x;""")
    edit("        FULL_SCREEN_HEIGHT\n        - ( w_border ? border_width * 2 : 0 )", "        frame_h - 2 * inset_y")
    edit("""    point offset( TERMX > FULL_SCREEN_WIDTH ? ( TERMX - FULL_SCREEN_WIDTH ) / 2 : 0,
                  TERMY > FULL_SCREEN_HEIGHT ? ( TERMY - FULL_SCREEN_HEIGHT ) / 2 : 0 );""",
         "    point offset( ( TERMX - frame_w ) / 2, ( TERMY - frame_h ) / 2 );")
    edit("newwin( FULL_SCREEN_HEIGHT, FULL_SCREEN_WIDTH, offset )", "newwin( frame_h, frame_w, offset )")
    edit("offset += point::south_east * border_width;", "offset += point( inset_x, inset_y );")

elif source.stem == "output":
    text = '#include "bridge_window_layers.hpp"\n#include "bridge_scrollable_text.hpp"\n' + text
    edit("    ui_adaptor ui;\n", "    ui_adaptor ui;\n    ccb_bridge::ModalScope modal( &ui );\n", 2)
    edit("int line_num = data.use_full_win || data.without_border ? 0 : 1;",
         "const int line_num = data.use_full_win || data.without_border ? 0 : 1 + ccb_bridge::window_pad_y;")
    edit("const int b = data.use_full_win ? 0 : ( data.without_border ? 1 : 2 );",
         "const int b = data.use_full_win ? 0 : ( data.without_border ? 1 : 1 + ccb_bridge::window_pad_x );")
    edit("height = getmaxy( win ) - ( data.use_full_win ? 0 : 2 );",
         "height = std::max( 1, getmaxy( win ) - ( data.use_full_win ? 0 : data.without_border ? 2 : 2 * line_num ) );")
    edit("folded = foldstring( buffer, width - 1 );", "folded = foldstring( buffer, std::max( 1, width - 1 ) );")
    edit(".offset_y( data.without_border && data.use_full_win ? 0 : 1 )", ".offset_y( line_num )")
    edit("constexpr point text2( 1, 1 );",
         "constexpr point text2( 1 + ccb_bridge::window_pad_x, 1 + ccb_bridge::window_pad_y );")
    edit('    input_context ctxt( "SCROLLABLE_TEXT" );\n', "")
    edit("    // NOLINTNEXTLINE(cata-use-named-point-constants)\n    constexpr point text2",
         """    input_context ctxt( "SCROLLABLE_TEXT" );
    ccb_bridge::show_scrollable_text( init_window, title, text, ctxt, BORDER_COLOR );
}

void ccb_bridge::show_scrollable_text( const std::function<catacurses::window()> &init_window,
                                      const std::string &title, const std::string &text,
                                      input_context &ctxt, nc_color border )
{
    constexpr point text2""")
    edit("draw_border( w, BORDER_COLOR, title );", "draw_border( w, border, title );")
    edit("                beg_line += text_h;", "                beg_line = std::min( beg_line + text_h, max_beg_line );")
    edit("text_w = std::max( 0, width - 2 );", "text_w = std::max( 1, width - 2 * text2.x );")
    edit("text_h = std::max( 0, height - 2 );", "text_h = std::max( 1, height - 2 * text2.y );")
    edit("        ui.position_from_window( w );\n    };\n    screen_resize_cb( ui );",
         "        beg_line = std::clamp( beg_line, 0, max_beg_line );\n"
         "        ui.position_from_window( w );\n    };\n    screen_resize_cb( ui );")

elif source.stem == "options":
    text = '#include "bridge_state.hpp"\n#include "bridge_tileset_options.hpp"\n#include "bridge_window_layers.hpp"\n' + text
    # Godot handles sound effects in the desktop build.
    edit("effect_option_hide = COPT_NO_SOUND_HIDE;", "effect_option_hide = COPT_NO_HIDE;")
    cache = "void options_manager::update_options_cache()\n{\n"
    edit(cache, cache + """    const float gain = ::get_option<bool>( "SOUND_ENABLED" ) ?
                       ::get_option<int>( "SOUND_EFFECT_VOLUME" ) / 100.0f : 0.0f;
    ccb_bridge::state().sound_effect_gain.store( gain, std::memory_order_relaxed );
    ccb_bridge::refresh_active_tileset_config();
""")
    # Publish previews and rollbacks on the CCB thread before the next frame.
    select_option = "                        on_select_option( cOPTIONS[curr_item.data] );"
    edit(select_option, select_option + """
                        if( curr_item.data == "TILES" || curr_item.data == "USE_TILES" ) {
                            ccb_bridge::refresh_active_tileset_config();
                        }""")
    restore_options = "            OPTIONS = OPTIONS_OLD;"
    edit(restore_options, restore_options + "\n            ccb_bridge::refresh_active_tileset_config();")
    edit("    ui_adaptor ui;\n    ui.on_screen_resize( init_windows );\n    init_windows( ui );",
         "    ui_adaptor ui;\n    ccb_bridge::ModalScope modal( &ui );\n    ui.on_screen_resize( init_windows );\n    init_windows( ui );")
    edit("    const int iWorldOffset = world_options_only ? 2 : 0;",
         """    constexpr int inset_x = 1 + ccb_bridge::window_pad_x;
    constexpr int inset_y = 1 + ccb_bridge::window_pad_y;
    const int iWorldOffset = world_options_only ? 2 : 0;""")
    edit("iContentHeight = TERMY - 3 - iTooltipHeight - iWorldOffset;",
         "iContentHeight = TERMY - 2 * inset_y - 1 - iTooltipHeight - iWorldOffset;")
    for height, row, target_row in [
        ("iTooltipHeight", "1 + iWorldOffset", "inset_y + iWorldOffset"),
        ("1", "1 + iTooltipHeight + iWorldOffset", "inset_y + iTooltipHeight + iWorldOffset"),
        ("iContentHeight", "iTooltipHeight + 2 + iWorldOffset", "inset_y + iTooltipHeight + 1 + iWorldOffset"),
    ]:
        edit(f"newwin( {height}, iMinScreenWidth - 2,", f"newwin( {height}, iMinScreenWidth - 2 * inset_x,")
        edit(f"point( 1 + iOffsetX, {row} )", f"point( inset_x + iOffsetX, {target_row} )")
    edit(".offset_y( iTooltipHeight + 2 + iWorldOffset )", ".offset_y( getbegy( w_options ) )")
    edit("draw_borders_external( w_options_border, iTooltipHeight + 1 + iWorldOffset, vert_lines,",
         "draw_borders_external( w_options_border, getbegy( w_options_header ), vert_lines,")
    edit("point( x + 1, getmaxy( w ) - 1 )", "point( x + 1 + ccb_bridge::window_pad_x, getmaxy( w ) - 1 )")
    edit("point::zero, iMinScreenWidth - 2, c_white, tooltip", "point::zero, getmaxx( w_options_tooltip ), c_white, tooltip")
    edit("""        case COPT_CURSES_HIDE: // NOLINT(bugprone-branch-clone)
#if !defined(TILES) // If not defined, it's the curses interface.
            return true;
#else
            return false;
#endif""", """        case COPT_CURSES_HIDE: // NOLINT(bugprone-branch-clone)
            return false;""")
    edit("""        case COPT_NO_SOUND_HIDE:
#if !defined(SDL_SOUND) // If not defined, we have no sound support.
            return true;
#else
            return false;
#endif""", """        case COPT_NO_SOUND_HIDE:
            return false;""")
    edit("""#else
    ( void ) terminal_size_changed;
#endif""", """#else
    if( terminal_size_changed ) {
        const int set_x = std::clamp( ::get_option<int>( "TERMINAL_X" ), 80, 320 );
        const int set_y = std::clamp( ::get_option<int>( "TERMINAL_Y" ), 24, 120 );
        get_option( "TERMINAL_X" ).setValue( set_x );
        get_option( "TERMINAL_Y" ).setValue( set_y );
        save();
        ccb_bridge::apply_host_resize( set_x, set_y );
    }
#endif""")

elif source.stem == "inventory_ui":
    text = '#include "bridge_window_layers.hpp"\n' + text
    begin = "    shared_ptr_fast<ui_adaptor> ui = create_or_get_ui_adaptor();\n"
    edit(begin, begin + "    ccb_bridge::ModalScope modal( ui.get() );\n", 8)
    # The examiner combines two independent adaptors into a single full-screen page.
    edit("    ccb_bridge::ModalScope modal( ui.get() );\n    debug_print_timer( tp_start );\n\n    ui_adaptor ui_examine;",
         "    debug_print_timer( tp_start );\n\n    ui_adaptor ui_examine;")
    edit("const int nc_width = 2 * ( 1 + border );", "const int nc_width = 2 * ( border + ccb_bridge::window_pad_x );")
    edit("const int nc_height = get_header_height() + 1 + 2 * border;",
         "const int nc_height = get_header_height() + 2 + 2 * ( border + ccb_bridge::window_pad_y );")
    edit("2 * ( border + 1 )", "2 * ( border + ccb_bridge::window_pad_x )", 3)
    edit("point( border + 1, border )", "point( border + ccb_bridge::window_pad_x, border + ccb_bridge::window_pad_y )")
    edit("point( border + 1, border + 1 )", "point( border + ccb_bridge::window_pad_x, border + ccb_bridge::window_pad_y + 1 )")
    edit("border + get_header_height()", "border + ccb_bridge::window_pad_y + get_header_height()", 2)
    edit("size_t y = border;", "size_t y = border + ccb_bridge::window_pad_y;")
    edit("size_t x = border + 1;", "size_t x = border + ccb_bridge::window_pad_x;")
    edit("size_t y = get_header_height() + border + 1;", "size_t y = get_header_height() + border + ccb_bridge::window_pad_y + 1;")
    edit("border + 1, c_dark_gray,", "border + ccb_bridge::window_pad_x, c_dark_gray,", 2)
    edit("getmaxy( w_inv ) - 1", "getmaxy( w_inv ) - border - ccb_bridge::window_pad_y - 1", 3)
    edit("point( 4, getmaxy( w_inv )", "point( border + ccb_bridge::window_pad_x + 2, getmaxy( w_inv )")
    edit("point( 2, getmaxy( w_inv )", "point( border + ccb_bridge::window_pad_x, getmaxy( w_inv )")
    start = text.index("        int filter_offset = 0;", text.index("void inventory_selector::draw_footer"))
    end = text.index("\n    }\n}", start)
    text = text[:start] + """        const int inset = border + ccb_bridge::window_pad_x;
        const int inner = std::max( 1, getmaxx( w ) - 2 * inset );
        const int row = getmaxy( w ) - border - ccb_bridge::window_pad_y - 1;
        const auto footer = get_footer( mode );
        const std::string category = trim_by_length( string_format( "< [%s] %s >",
                                     ctxt.get_desc( "VIEW_CATEGORY_MODE" ), _( io::enum_to_string( _uimode ) ) ),
                                     std::max( 1, inner / 3 ) );
        const int right = getmaxx( w ) - inset - utf8_width( category, true );
        mvwprintz( w, point( right, row ), c_light_gray, category );

        int left = inset;
        if( has_available_choices() || !filter.empty() ) {
            const std::string label = string_format( filter.empty() ? _( "[%s] Filter" ) : _( "[%s] Filter: " ),
                                      ctxt.get_desc( "INVENTORY_FILTER" ) );
            const int space = std::max( 1, ( right - left ) / 2 - 4 );
            const std::string prompt = "< " + trim_by_length( label + colorize( filter, c_white ), space ) + " >";
            trim_and_print( w, point( left, row ), right - left, c_light_gray, prompt );
            left += utf8_width( prompt, true ) + 1;
        }
        const int middle = right - left - 1;
        if( !footer.first.empty() && middle > 0 ) {
            const std::string mode_name = trim_by_length( footer.first, middle );
            mvwprintz( w, point( left + ( middle - utf8_width( mode_name, true ) ) / 2, row ),
                       footer.second, mode_name );
        }""" + text[end:]

elif source.stem == "morale":
    text = '#include "bridge_window_layers.hpp"\n' + text
    edit("= 2; // including border", "= 1 + ccb_bridge::window_pad_x; // including border", 2)
    edit("int line = 0;\n        for( const morale_line", "int line = ccb_bridge::window_pad_y;\n        for( const morale_line")
    edit("win_h = FULL_SCREEN_HEIGHT;", "win_h = std::min( TERMY, FULL_SCREEN_HEIGHT + 2 * ccb_bridge::window_pad_y );")
    edit("win_h - static_lines_height", "win_h - 2 * ccb_bridge::window_pad_y - static_lines_height")
    edit("line = win_h - static_cast<int>( bottom_lines.size() );",
         "line = win_h - ccb_bridge::window_pad_y - static_cast<int>( bottom_lines.size() );")
    edit("top_lines.size() ), c_white, true", "top_lines.size() + ccb_bridge::window_pad_y ), c_white, true")
    edit("ml.ml.draw( w, top_lines.size() );", "ml.ml.draw( w, ccb_bridge::window_pad_y + top_lines.size() );")
    edit("ml.ml.draw( w, static_cast<int>", "ml.ml.draw( w, ccb_bridge::window_pad_y + static_cast<int>")
    edit("    ui_adaptor ui;\n", "    ui_adaptor ui;\n    ccb_bridge::ModalScope modal( &ui );\n")

elif source.stem == "character_health":
    text = '#include "bridge_scrollable_text.hpp"\n' + text
    start = text.index("    const int win_w = 46;", text.index("void Character::conduct_blood_analysis()"))
    end = text.index("\n}", start)
    text = text[:start] + """    std::string result;
    for( size_t i = 0; i < effect_descriptions.size(); ++i ) {
        if( i > 0 ) {
            result += '\\n';
        }
        result += colorize( effect_descriptions[i], colors[i] );
    }
    if( result.empty() ) {
        result = _( "No effects." );
    }
    input_context ctxt( "BLOOD_TEST_RESULTS" );
    g->invalidate_main_ui_adaptor();
    ccb_bridge::show_scrollable_text( [&]() {
        constexpr int inset_x = 1 + ccb_bridge::window_pad_x;
        constexpr int inset_y = 1 + ccb_bridge::window_pad_y;
        const int width = std::min( TERMX, 44 + 2 * inset_x );
        const int rows = static_cast<int>( foldstring( result, width - 2 * inset_x ).size() );
        const int height = std::min( TERMY, rows + 2 * inset_y );
        return catacurses::newwin( height, width, point( ( TERMX - width ) / 2, ( TERMY - height ) / 2 ) );
    }, _( "Blood Test Results" ), result, ctxt, c_red );""" + text[end:]

elif source.stem == "messages":
    text = '#include "bridge_window_layers.hpp"\n' + text
    edit("void Messages::dialog::run()\n{\n    ui_adaptor ui;", "void Messages::dialog::run()\n{\n    ui_adaptor ui;\n    ccb_bridge::ModalScope modal( &ui );")
    edit("static constexpr int border_width = 1;", """static constexpr int inset_x = 1 + ccb_bridge::window_pad_x;
        static constexpr int inset_y = 1 + ccb_bridge::window_pad_y;""")
    edit("border_width * 2 + time_width", "inset_x * 2 + time_width")
    edit("border_width * 2 >= w_height", "inset_y * 2 + 1 >= w_height")
    edit("w_width - border_width * 2", "w_width - inset_x * 2")
    edit("w_height - border_width * 2", "w_height - inset_y * 2 - 1")
    edit("w_fh_width - border_width * 2", "w_fh_width - inset_x * 2")
    edit("help_text.size() + border_width * 2", "std::min( w_height, static_cast<int>( help_text.size() ) + inset_y * 2 + 1 )")
    edit("size_t line = 0; line < help_text.size(); ++line", "int line = 0; line < w_fh_height - 2 * inset_y - 1; ++line")
    edit(".offset_y( border_width )", ".offset_y( inset_y )")
    edit("border_width + time_width", "inset_x + time_width", 3)
    edit("border_width + line", "inset_y + line", 4)
    edit("border_width + last_line", "inset_y + last_line")
    edit("border_width + msg_width", "inset_x + msg_width")
    edit("point( border_width,", "point( inset_x,", 4)
    edit("border_width + 2,", "inset_x + 2,", 2)
    edit("w_fh_width - border_width - 2", "w_fh_width - inset_x - 2", 2)
    edit("w_fh_height - 1", "w_fh_height - inset_y - 1", 3)
    edit("w_height - 1 ), border_color", "w_height - inset_y - 1 ), border_color", 2)
    edit("w_height - 1 ), filter_color", "w_height - inset_y - 1 ), filter_color")
    edit("mvwprintz( w, point( inset_x, w_height - inset_y - 1 ), border_color,",
         "trim_and_print( w, point( inset_x, w_height - inset_y - 1 ), w_width - 2 * inset_x, border_color,", 2)
    edit("w_height - inset_y - 1 ), filter_color, \"%s\", filter_str",
         "w_height - inset_y - 1 ), filter_color, \"%s\", trim_by_length( filter_str, w_width - 2 * inset_x - 4 )")
else:
    raise ValueError(f"Unknown curses window source: {source}")

if not output.exists() or output.read_text(encoding="utf-8") != text:
    output.write_text(text, encoding="utf-8")
