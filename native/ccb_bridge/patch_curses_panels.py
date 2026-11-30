"""Inset the independent desktop character, construction and dialogue windows."""
from pathlib import Path
import sys

source, output = map(Path, sys.argv[1:])
text = source.read_text(encoding="utf-8")


def replace(old, new, count=1):
    global text
    if text.count(old) != count:
        raise ValueError(f"{source.name}: expected {count} layout anchor(s): {old!r}")
    text = text.replace(old, new)


if source.stem in {"npctalk", "mp_inventory_activity"}:
    replace('#include "ui_manager.h"', '#include "ui_manager.h"\n#include "bridge_window_layers.hpp"')
else:
    replace('#include "output.h"', '#include "output.h"\n#include "bridge_window_layout.hpp"')

if source.stem == "construction":
    replace('#include "ui_manager.h"', '#include "ui_manager.h"\n#include "bridge_window_layers.hpp"')
    replace("    ui_adaptor ui;\n", "    ui_adaptor ui;\n    std::optional<ccb_bridge::ModalScope> modal( std::in_place, &ui );\n")
    replace("                        ui.reset();", "                        modal.reset();\n                        ui.reset();")
    # Preserve the map preview and sidebars. Only inset the two columns inside w_con.
    replace("const int w_list_x0 = 1;", "constexpr int w_list_x0 = 1 + ccb_bridge::window_pad_x;")
    replace("w_height - 3 - 3 - static_cast<int>( notes.size() )",
            "std::max( 1, w_height - 6 - 2 * ccb_bridge::window_pad_y - static_cast<int>( notes.size() ) )")
    replace("w_list_height = w_height - 4;", "w_list_height = w_height - 4 - 2 * ccb_bridge::window_pad_y;")
    replace("w_y0 + 3", "w_y0 + 3 + ccb_bridge::window_pad_y")
    replace("available_window_width = w_width - pos_x - 1;",
            "available_window_width = w_width - pos_x - 1 - ccb_bridge::window_pad_x;")
    replace("point( 1, 2 ), LINE_OXOX", "point( 1, 2 + ccb_bridge::window_pad_y ), LINE_OXOX")
    replace("point( 0, 2 ), LINE_XXXO", "point( 0, 2 + ccb_bridge::window_pad_y ), LINE_XXXO")
    replace("point( list_width, 2 ), LINE_XOXX", "point( list_width, 2 + ccb_bridge::window_pad_y ), LINE_XOXX")
    replace("point::south_east, BORDER_COLOR, ' ', w_list_width",
            "point( w_list_x0, 1 + ccb_bridge::window_pad_y ), BORDER_COLOR, ' ', w_list_width")
    replace('mvwprintz( w_con, point( 1, 1 ), c_yellow, "<< %s >>"',
            'trim_and_print( w_con, point( w_list_x0, 1 + ccb_bridge::window_pad_y ), w_list_width, c_yellow, "<< %s >>"')
    replace("point( pos_x, 1 )", "point( pos_x, 1 + ccb_bridge::window_pad_y )", 2)
    replace("available_window_width, w_height - 2 );",
            "available_window_width, w_height - 2 - 2 * ccb_bridge::window_pad_y );")
    replace("point( pos_x, 2 )", "point( pos_x, 2 + ccb_bridge::window_pad_y )")
    replace("w_height - 1 - static_cast<int>( notes.size() )",
            "w_height - 1 - ccb_bridge::window_pad_y - static_cast<int>( notes.size() )")
    replace("w_height - 2 - static_cast<int>( notes.size() )",
            "w_height - 2 - ccb_bridge::window_pad_y - static_cast<int>( notes.size() )")
    replace("int ypos = 3;", "int ypos = 3 + ccb_bridge::window_pad_y;")
    replace("ypos > available_buffer_height + 3", "ypos >= available_buffer_height + 3 + ccb_bridge::window_pad_y")
    replace("constructs.size(), point( 0, 3 )", "constructs.size(), point( 0, 3 + ccb_bridge::window_pad_y )")

elif source.stem in {"npctalk", "mp_inventory_activity"}:
    # Dialogue has independent local and multiplayer response loops over the same
    # rendering class. Register only the adaptor that actually owns the input loop.
    anchor = """    ui_adaptor ui;
    const auto resize_cb = [&]( ui_adaptor & ui ) {
        d_win.resize( ui );
    };"""
    replace(anchor, anchor.replace("    const auto resize_cb", "    ccb_bridge::ModalScope modal( &ui );\n    const auto resize_cb"))

elif source.stem == "dialogue_win":
    replace("static const int RESPONSES_LINES = 15;", """static const int RESPONSES_LINES = 15;
static constexpr int inner_x = 1 + ccb_bridge::window_pad_x;
static constexpr int inner_y = 1 + ccb_bridge::window_pad_y;""")
    start = text.index("    history_win = catacurses::newwin(")
    end = text.index("    // Reset size-dependant state", start)
    text = text[:start] + """    const int divider_y = maxy - inner_y - RESPONSES_LINES - 1;
    const point origin( win_beginx, win_beginy );
    history_win = catacurses::newwin( divider_y - inner_y - 1, maxx - 2 * inner_x,
                                     origin + point( inner_x, inner_y + 1 ) );
    resp_win = catacurses::newwin( RESPONSES_LINES - 1, maxx / 2 - inner_x,
                                  origin + point( inner_x, divider_y + 2 ) );

""" + text[end:]
    replace("int ycurrent = getmaxy( d_win ) - 1 - RESPONSES_LINES + 1;",
            "int ycurrent = getbegy( resp_win ) - getbegy( d_win );")
    replace("for( const std::string &line : responses_debug ) {\n            ycurrent += fold_and_print( d_win, point( actions_xoffset, ycurrent - 1 ), xmid - 4, c_yellow,\n                                        line );",
            """for( const std::string &line : responses_debug ) {
            const int width = getmaxx( d_win ) - inner_x - actions_xoffset;
            for( const std::string &folded : foldstring( line, width ) ) {
                if( ycurrent >= getmaxy( d_win ) - inner_y ) {
                    break;
                }
                trim_and_print( d_win, point( actions_xoffset, ycurrent++ ), width, c_yellow, folded );
            }""")
    replace("print_colored_text( d_win, point( actions_xoffset, ycurrent ), cur_color, c_magenta,",
            "trim_and_print( d_win, point( actions_xoffset, ycurrent ), getmaxx( d_win ) - inner_x - actions_xoffset, c_magenta,", 5)
    replace("mvwprintz( d_win, point( 2, 1 ), default_color(),",
            "trim_and_print( d_win, point( inner_x, inner_y ), getmaxx( d_win ) - 2 * inner_x, default_color(),", 2)
    replace("const int ybar = ymax - 1 - RESPONSES_LINES - 1;", "const int ybar = ymax - inner_y - RESPONSES_LINES - 1;")
    replace("int x_debug = 15 + utf8_width( name );", "int x_debug = inner_x + 13 + utf8_width( name );")
    replace("mvwprintz( d_win, point( x_debug, 1 ), debug_flags[i] ? c_yellow : c_brown, debug_show_toggle[i] );",
            """if( x_debug >= xmax - inner_x ) {
                break;
            }
            trim_and_print( d_win, point( x_debug, inner_y ), xmax - inner_x - x_debug,
                            debug_flags[i] ? c_yellow : c_brown, debug_show_toggle[i] );""")
    replace('mvwprintz( d_win, point( x_debug, 1 ), default_color(), "talk_topic: " + debug_topic_name );',
            """if( x_debug < xmax - inner_x ) {
            trim_and_print( d_win, point( x_debug, inner_y ), xmax - inner_x - x_debug,
                            default_color(), "talk_topic: " + debug_topic_name );
        }""")
    replace("mvwprintz( d_win, point( 2, ybar + 1 ),",
            "trim_and_print( d_win, point( inner_x, ybar + 1 ), xmax - 2 * inner_x,", 3)

elif source.stem == "player_display":
    replace('#include "ui_manager.h"', '#include "ui_manager.h"\n#include "bridge_window_layers.hpp"')
    # Give the whole sheet one frame. Shared panel borders and their hit rectangles
    # translate together rather than giving every stat, trait or skill a second frame.
    replace("static const unsigned int grid_width = 26;", "")
    start = text.index("void Character::disp_info(")
    text = text[:start].replace("FULL_SCREEN_WIDTH", "getmaxx( w_info )") + text[start:]
    replace("point( 18, line_to_draw + 1 )", "point( getmaxx( w_stats ) - 8, line_to_draw + 1 )")
    replace("point( 21, line_to_draw + 1 )", "point( getmaxx( w_stats ) - 5, line_to_draw + 1 )")
    replace("point( 25 - utf8_width", "point( getmaxx( w_stats ) - 1 - utf8_width", 3)
    replace('mvwprintz( w_speed, pos, hcol, "%s", entry.description );',
            "trim_and_print( w_speed, pos, width - 8, hcol, entry.description );")
    replace("pos + point( 18, 0 )", "pos + point( width - 7, 0 )")
    replace("pos + point( 19, 0 )", "pos + point( width - 6, 0 )", 2)
    # At 80 columns keep all seven encumbrance cells clear of the warmth field.
    replace("int column = std::max( 10, ( width / 2 ) - 3 );",
            "int column = std::min( std::max( 10, width / 2 - 3 ), std::max( 1, width - 13 ) );")
    replace("const unsigned int info_win_size_y = 6;", "unsigned int info_win_size_y = 1;")
    replace("unsigned int infooffsetybottom = infooffsetytop + 1 + info_win_size_y;",
            "unsigned int infooffsetybottom = 0;")
    # The bottom of all three columns belongs to the same grid edge. Leave the
    # first stacked pane content-sized when possible and give its sibling the rest.
    replace("return { first_win_size_y_max, second_win_size_y_max };",
            "return { first_win_size_y_max, available_height - 1 - first_win_size_y_max };")
    replace("    const unsigned int skill_win_size_y_max = 1 + skillslist.size();\n", "")
    replace("""        const unsigned int maxy = static_cast<unsigned>( TERMY );
        skill_win_size_y = skill_win_size_y_max;
        if( skill_win_size_y + infooffsetybottom > maxy ) {
            skill_win_size_y = maxy - infooffsetybottom;
        }""", "        skill_win_size_y = sheet_height - infooffsetybottom;")
    replace('    right_print( w_tip, 0, 0, c_light_gray, string_format( "%s", LINE_XOXO_S ) );\n', "")
    # Full-height columns can contain blank rows below the final entry.
    replace("                line = std::clamp( p.value().y - 1, 0, int( line_count ) );",
            "                line = std::clamp( p.value().y - 1, 0, std::max( 0, int( line_count ) - 1 ) );")
    replace("mouse_line = std::clamp( p.value().y - 1, 0, int( line_count ) );",
            "mouse_line = std::max( 0, p.value().y - 1 );")
    replace("if( curtab == player_display_tab::skills && skillslist[mouse_line].is_header )",
            "if( mouse_line >= int( line_count ) ||\n"
            "                        ( curtab == player_display_tab::skills && skillslist[mouse_line].is_header ) )")

    begin = text.index("    catacurses::window w_tip;\n    ui_adaptor ui_tip;", start)
    end = text.index("    bool done = false;", begin)
    segment = text[begin:end]
    segment = segment.replace("1, FULL_SCREEN_WIDTH + 1, point::zero",
                              "1, sheet_width - 2, origin + point::north")
    segment = segment.replace("info_win_size_y, FULL_SCREEN_WIDTH,", "info_win_size_y, sheet_width - 2,")
    segment = segment.replace("TERMY - infooffsetybottom", "sheet_height - infooffsetybottom")
    # Keep the upstream content dimensions and callbacks. Replace each clipped
    # border surface with a rectangle registered against the common page.
    for name in ("stats", "encumb", "speed", "info", "skills", "traits", "bionics", "effects", "proficiencies"):
        win = f"w_{name}"
        first = segment.index(f"        {win} = catacurses::newwin(")
        after_win = segment.index(";", first) + 1
        last = f"        ui_{name}.position_from_window( {win}_border );"
        after_border = segment.index(last, after_win) + len(last)
        creation = segment[first:after_win].replace("catacurses::newwin(", f"sheet_panel( border_{name},")
        segment = segment[:first] + creation + f"\n        ui_{name}.position_from_window( {win} );" + segment[after_border:]
        segment = segment.replace(f"    catacurses::window {win}_border;\n", "")
        segment = segment.replace(f"        borders.draw_border( {win}_border );\n        wnoutrefresh( {win}_border );\n", "")
    if "_border;" in segment or "_border )" in segment or "FULL_SCREEN_WIDTH" in segment:
        raise ValueError(f"{source.name}: unexpected per-pane border code")
    text = text[:begin] + """    constexpr int inner_x = 1 + ccb_bridge::window_pad_x;
    constexpr int inner_y = 1 + ccb_bridge::window_pad_y;
    int grid_width = 0;
    int sheet_width = 0;
    unsigned int sheet_height = 0;
    point origin = point::zero;
    catacurses::window frame;
    ui_adaptor page;
    ccb_bridge::ModalScope modal( &page );
    page.on_screen_resize( [&]( ui_adaptor &adaptor ) {
        grid_width = std::min( 26, ( TERMX - 2 * inner_x - 4 ) / 3 );
        sheet_width = grid_width * 3 + 4;
        const int frame_width = sheet_width + 2 * inner_x;
        const point frame_origin( ( TERMX - frame_width ) / 2, 0 );
        // At the 24-row minimum give the header the top margin's row so both
        // stacked lists below the description can still show a selectable row.
        const int header_y = TERMY <= 24 ? 1 : inner_y;
        origin = frame_origin + point( inner_x + 1, header_y + 1 );
        sheet_height = TERMY - inner_y - 1 - origin.y;
        info_win_size_y = std::clamp( static_cast<int>( sheet_height ) - 20, 1, 6 );
        infooffsetybottom = infooffsetytop + 1 + info_win_size_y;
        frame = catacurses::newwin( TERMY, frame_width, frame_origin );
        adaptor.position_from_window( frame );
    } );
    page.mark_resize();
    page.on_redraw( [&]( const ui_adaptor & ) {
        werase( frame );
        draw_border( frame );
        borders.draw_border( frame );
        wnoutrefresh( frame );
    } );
    const auto sheet_panel = [&]( border_helper::border_info &border, int height, int width,
                                 const point &pos ) {
        const point content = origin + pos;
        border.set( content + point::north_west, point( width + 2, height + 2 ) );
        // Panel bodies already start one column in. Leave the matching column
        // after the title shortcut, values or scrollbar, outside the hit area.
        return catacurses::newwin( height, width - 1, content );
    };
""" + segment + text[end:]
    # Keep the only list row available on a two-line panel. The power indicator
    # takes the free space left of the heading when the full power row won't fit.
    replace("    const point pow_pos( 1, 1 );", """    const int first_entry = getmaxy( w_bionics ) > 2 || bionicslist.empty() ? 2 : 1;
    if( first_entry == 1 ) {
        const int space = ( getmaxx( w_bionics ) - utf8_width( _( title_BIONICS ) ) ) / 2;
        if( space > 0 ) {
            trim_and_print( w_bionics, point::zero, space, c_light_blue, "%d %s", power_amount, power_unit );
        }
    } else {
        const point pow_pos( 1, 1 );""")
    index = text.index("        const point pow_pos(")
    end = text.index("    const int height = getmaxy( w_bionics ) - 2;", index)
    block = text[index:end].splitlines(keepends=True)
    text = text[:index] + block[0] + "".join("    " + line for line in block[1:]) + "    }\n" + text[end:]
    replace("const int height = getmaxy( w_bionics ) - 2;  // -2 for headline and power_level",
            "const int height = std::max( 0, getmaxy( w_bionics ) - first_entry );")
    index = text.index("    const int height = std::max( 0, getmaxy( w_bionics )")
    end = text.index("    wnoutrefresh( w_bionics );", index)
    text = text[:index] + text[index:end].replace("1, 2 + i - i_start", "1, first_entry + i - i_start").replace(
        "width + 1, 2", "width + 1, first_entry") + text[end:]

    # Reuse the infobox's own folding, scrolling and color tags for the two
    # upstream tabs which otherwise draw at fixed row offsets.
    start = text.index("static void draw_stats_info(")
    end = text.index("static void draw_encumbrance_tab(", start)
    info = text[start:end].replace("const unsigned line )", "const unsigned line, const unsigned info_line )")
    info = info.replace("nc_color col_temp = c_light_gray;", """std::string description;
    const auto append = [&]( const nc_color &color, const std::string &part ) {
        if( !description.empty() ) {
            description += '\\n';
        }
        description += colorize( part, color );
    };""")
    for offset in ("0", "1 + lines", "2 + lines"):
        info = info.replace("const int lines = fold_and_print", "fold_and_print").replace(
            f"fold_and_print( w_info, point( 1, {offset} ), getmaxx( w_info ) - 2, ", "append( ")
    for row in (3, 4, 5):
        info = info.replace(f"print_colored_text( w_info, point( 1, {row} ), col_temp, ", "append( ")
    info = info.replace("    wnoutrefresh( w_info );", "    draw_x_info( w_info, description, info_line );\n    wnoutrefresh( w_info );")
    text = text[:start] + info + text[end:]
    replace("draw_stats_info( w_info, you, line );", "draw_stats_info( w_info, you, line, info_line );")
    start = text.index("static void draw_speed_info(")
    end = text.index("static void draw_skills_info(", start)
    info = text[start:end].replace("unsigned int line,", "unsigned int line, const unsigned info_line,")
    info = info.replace("    if( speedlist[line].val != 0 )", "    std::string description;\n    if( speedlist[line].val != 0 )")
    info = info.replace("mvwprintz( w_info, point( 1, 0 ), c_light_gray, speedlist[line].description );", "description = speedlist[line].description;")
    info = info.replace("mvwprintz( w_info, point( 1, 0 ), c_light_gray,", "description = string_format(")
    info = info.replace("mvwprintz( w_info, point( 1, 1 ), c_light_gray,", "description += '\\n';\n        description += string_format(")
    info = info.replace("\n    wnoutrefresh( w_info );", "\n    draw_x_info( w_info, description, info_line );\n    wnoutrefresh( w_info );")
    text = text[:start] + info + text[end:]
    replace("draw_speed_info( w_info, line, speedlist );", "draw_speed_info( w_info, line, info_line, speedlist );")
else:
    raise ValueError(f"Unknown desktop panel source: {source.name}")

if not output.exists() or output.read_text(encoding="utf-8") != text:
    output.write_text(text, encoding="utf-8")
