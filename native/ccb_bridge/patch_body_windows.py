"""Lay out the bionics and mutation managers inside one padded curses frame."""

import sys
from pathlib import Path

source, output = map(Path, sys.argv[1:])
text = source.read_text(encoding="utf-8")


def edit(old, new, count=1):
    global text
    if text.count(old) != count:
        raise ValueError(f"{source}: expected {count} matches for {old[:70]!r}")
    text = text.replace(old, new)


def section(start, end, replacement):
    left = text.index(start)
    edit(text[left:text.index(end, left + len(start))], replacement)


edit('#include "ui_manager.h"', '''#include "ui_manager.h"
#include "bridge_window_layers.hpp"
#include "bridge_window_layout.hpp"

namespace {
constexpr int inset_x = 1 + ccb_bridge::window_pad_x;
constexpr int inset_y = 1 + ccb_bridge::window_pad_y;
constexpr int list_x = inset_x + 1; // the scrollbar occupies the first content column
}''')
edit("    ui_adaptor ui;", "    ui_adaptor ui;\n    ccb_bridge::ModalScope modal_scope( &ui );")

if source.stem == "bionics_ui":
    section("static void draw_bionics_titlebar(", "    map &here = get_map();", '''static std::vector<std::string> bionics_title_lines( avatar *p, bionic_menu_mode mode, int width )
{
''')
    edit("    werase( window );\n    std::string fuel_string;", "    std::string fuel_string;")
    section("    const int pwr_str_pos = right_print", "    std::string desc_append", '''    const std::string power = string_format(
            _( "Bionic Power: <color_light_blue>%s</color>/<color_light_blue>%ikJ</color>" ),
            power_string, units::to_kilojoule( p->get_max_power_level() ) );
''')
    section("    int lines_count = fold_and_print", "//builds the power usage", '''    std::string header = power + "\\n" + desc;
    if( !fuel_string.empty() ) {
        header += "\\n" + fuel_string;
    }
    return foldstring( header, width );
}

''')
    section("    // Draw symbols to connect additional lines", "    wnoutrefresh( win );", "")
    edit("    const int LIST_START_Y = 7;", "")
    edit("int last_x, const bionic_id", "int last_x, int list_y, const bionic_id")
    edit(" + LIST_START_Y", " + list_y")
    edit("    const int TITLE_HEIGHT = 4;", "    std::vector<std::string> header;")
    edit("    bionic_menu_mode menu_mode = ACTIVATING;\n", "")
    edit("    bool hide = false;", '''    bool hide = false;
    bionic_menu_mode menu_mode = ACTIVATING;
    int description_offset = 0;
    std::optional<bionic_uid> description_bionic;''')
    section("        // Main window\n", "        ui.position_from_window( wBio );", '''        WIDTH = FULL_SCREEN_WIDTH + ( TERMX - FULL_SCREEN_WIDTH ) / 2;
        const int inner_width = WIDTH - 2 * inset_x;
        header = bionics_title_lines( this, menu_mode, inner_width );
        const int title_height = std::clamp( static_cast<int>( header.size() ), 1, TERMY - 2 * inset_y - TITLE_TAB_HEIGHT - 3 );
        HEIGHT = std::min( TERMY, std::max( FULL_SCREEN_HEIGHT, 2 * inset_y + title_height +
                           TITLE_TAB_HEIGHT + std::max( 3, static_cast<int>( my_bionics->size() ) ) ) );
        const point start( ( TERMX - WIDTH ) / 2, ( TERMY - HEIGHT ) / 2 );
        list_start_y = inset_y + title_height + TITLE_TAB_HEIGHT;
        LIST_HEIGHT = HEIGHT - inset_y - list_start_y;
        half_list_view_location = LIST_HEIGHT / 2;
        const int left_width = inner_width / 2;
        wBio = catacurses::newwin( HEIGHT, WIDTH, start );
        w_title = catacurses::newwin( title_height, inner_width, start + point( inset_x, inset_y ) );
        w_tabs = catacurses::newwin( TITLE_TAB_HEIGHT, inner_width, start + point( inset_x, inset_y + title_height ) );
        w_description = catacurses::newwin( LIST_HEIGHT, inner_width - left_width - 1,
                                            start + point( inset_x + left_width + 1, list_start_y ) );
''')
    edit("        mvwputch( wBio, point( getmaxx( wBio ) - 1, 2 ), BORDER_COLOR, LINE_XOXX ); // -|", "")
    edit("        const int pos_x = WIDTH - 2 - max_width;", '''        const int inner_width = WIDTH - 2 * inset_x;
        const int slots_width = std::min( max_width, inner_width / 2 );
        const int pos_x = WIDTH - inset_x - slots_width;
        const bool slots = get_option<bool>( "CBM_SLOTS_ENABLED" );
        const int list_width = menu_mode == EXAMINING ? inner_width / 2 - 1 :
                               slots ? pos_x - list_x - 1 : inner_width - 1;''')
    edit("            const int total = get_total_bionics_slots", '''            if( static_cast<int>( bps.size() ) >= LIST_HEIGHT ) {
                break;
            }
            const int total = get_total_bionics_slots''')
    edit("mvwprintw( wBio, point( pos_x, i + list_start_y ), bps[i] );",
         "trim_and_print( wBio, point( pos_x, i + list_start_y ), slots_width, c_light_gray, bps[i] );")
    edit("point( 2, list_start_y ), pos_x - 1", "point( list_x, list_start_y ), list_width")
    edit("list_start_y + static_cast<int>( i ) - scroll_position == HEIGHT - 1",
         "static_cast<int>( i ) - scroll_position >= LIST_HEIGHT")
    edit("point( 2, list_start_y + i - scroll_position ), WIDTH - 3", "point( list_x, list_start_y + i - scroll_position ), list_width")
    section("                    draw_connectors( wBio,", "                    // redraw highlighted", '''                    const int start_x = list_x + utf8_width( desc ) + 1;
                    if( start_x + 3 < pos_x ) {
                        draw_connectors( wBio, point( start_x, list_start_y + i - scroll_position ),
                                         pos_x - 1, list_start_y, bio_id, bp_to_pos );
                    }

''')
    edit("                        const int i = bp_to_pos[elem.first];", '''                        const auto found = bp_to_pos.find( elem.first );
                        if( found == bp_to_pos.end() ) {
                            continue;
                        }
                        const int i = found->second;''')
    edit("mvwprintz( wBio, point( pos_x, i + list_start_y ), c_yellow, bps[i] );",
         "trim_and_print( wBio, point( pos_x, i + list_start_y ), slots_width, c_yellow, bps[i] );")
    edit("point( 0, list_start_y )", "point( inset_x, list_start_y )")
    edit("        draw_bionics_titlebar( w_title, this, menu_mode );", '''        werase( w_title );
        for( int row = 0; row < getmaxy( w_title ) && row < static_cast<int>( header.size() ); ++row ) {
            trim_and_print( w_title, point( 0, row ), getmaxx( w_title ), c_white, header[row] );
        }
        wnoutrefresh( w_title );''')
    edit("        //track which list we are looking at", '''        if( WIDTH > 0 && header != bionics_title_lines( this, menu_mode, WIDTH - 2 * inset_x ) ) {
            ui.mark_resize();
        }
        //track which list we are looking at''')
    # Construct the description once, including colored labels, then fold to the actual pane.
    section("    const std::string poweronly_string", "    wnoutrefresh( win );", '''    const std::string power = build_bionic_poweronly_string( bio, p );
    std::string body = colorize( bio.id->name.translated(), c_white );
    if( !power.empty() ) {
        body += "\\n" + string_format( _( "Power usage: %s" ), power );
    }
    body += "\\n" + colorize( bio.id->description.translated(), c_light_blue );
    if( get_option<bool>( "CBM_SLOTS_ENABLED" ) ) {
        body += "\\n\\n" + list_occupied_bps( bio.id, _( "This bionic occupies the following body parts:" ), false );
    }
    if( bio.has_weapon() ) {
        body += "\\n" + string_format( _( "Installed weapon: %s" ), bio.get_weapon().tname() );
    }
    auto lines = foldstring( body, width );
    const int rows = getmaxy( win );
    if( static_cast<int>( lines.size() ) > rows ) {
        lines = foldstring( body, width - 1 );
    }
    offset = std::clamp( offset, 0, std::max( 0, static_cast<int>( lines.size() ) - rows ) );
    for( int row = 0; row < rows && row + offset < static_cast<int>( lines.size() ); ++row ) {
        trim_and_print( win, point( 0, row ), width, c_light_gray, lines[offset + row] );
    }
    if( static_cast<int>( lines.size() ) > rows ) {
        draw_scrollbar( win, offset, rows, lines.size(), point( width - 1, 0 ), c_white, true );
    }
''')
    edit("const int num_of_bp, avatar *p", "int &offset, avatar *p")
    section("            draw_description( w_description", "        }\n    } );", '''            const bionic &current = *( *current_bionic_list )[cursor];
            if( description_bionic != current.get_uid() ) {
                description_bionic = current.get_uid();
                description_offset = 0;
            }
            draw_description( w_description, current, description_offset, this );
''')
    edit('    ctxt.register_action( "TOGGLE_SAFE_FUEL" );', '''    ctxt.register_action( "PAGE_UP" );
    ctxt.register_action( "PAGE_DOWN" );
    ctxt.register_action( "TOGGLE_SAFE_FUEL" );''')
    edit('        if( action == "DOWN" ) {', '''        if( menu_mode == EXAMINING && ( action == "PAGE_UP" || action == "PAGE_DOWN" ) ) {
            description_offset += ( action == "PAGE_UP" ? -1 : 1 ) * std::max( 1, LIST_HEIGHT - 1 );
        } else if( action == "DOWN" ) {''')
elif source.stem == "mutation_ui":
    edit('#include "avatar.h"', '#include "avatar.h"\n#include "catacharset.h"')
    section("    mvwaddch( win, point( 0, border_y )", "    wattroff( win, BORDER_COLOR );", '''    mvwhline( win, point( inset_x, border_y ), LINE_OXOX, width - 2 * inset_x );
''')
    section("static void show_mutations_titlebar(", "    std::string desc;", '''static std::string mutation_header( const mutation_menu_mode menu_mode, const input_context &ctxt )
{
''')
    section("    // NOLINTNEXTLINE(cata-use-named-point-constants)", "void avatar::power_mutations()", '''    return desc;
}

''')
    section("    const int TITLE_HEIGHT = 2;", "    int HEIGHT = 0;", '''    const int DESCRIPTION_HEIGHT = 5;
    int HEADER_LINE_Y = 0;
    int list_start_y = 0;
''')
    edit('    input_context ctxt( "MUTATIONS", keyboard_mode::keychar );\n', "")
    edit("    ui_adaptor ui;", '''    input_context ctxt( "MUTATIONS", keyboard_mode::keychar );
    ui_adaptor ui;''')
    section("        HEIGHT = std::min( TERMY", "        ui.position_from_window( wBio );", '''        WIDTH = FULL_SCREEN_WIDTH + ( TERMX - FULL_SCREEN_WIDTH ) / 2;
        const int inner_width = WIDTH - 2 * inset_x;
        int title_height = 1;
        for( const auto mode : { mutation_menu_mode::activating, mutation_menu_mode::examining,
                                 mutation_menu_mode::hiding, mutation_menu_mode::reassigning } ) {
            title_height = std::max( title_height, static_cast<int>( foldstring( mutation_header( mode, ctxt ), inner_width ).size() ) );
        }
        title_height = std::min( title_height, TERMY - 2 * inset_y - DESCRIPTION_HEIGHT - 5 );
        HEIGHT = std::min( TERMY, std::max( FULL_SCREEN_HEIGHT, 2 * inset_y + title_height +
                           std::max( 2, mutations_count ) + DESCRIPTION_HEIGHT + 3 ) );
        const point start( ( TERMX - WIDTH ) / 2, ( TERMY - HEIGHT ) / 2 );
        HEADER_LINE_Y = inset_y + title_height;
        list_start_y = HEADER_LINE_Y + 2;
        DESCRIPTION_LINE_Y = HEIGHT - inset_y - DESCRIPTION_HEIGHT - 1;
        wBio = catacurses::newwin( HEIGHT, WIDTH, start );
        w_title = catacurses::newwin( title_height, inner_width, start + point( inset_x, inset_y ) );
        w_description = catacurses::newwin( DESCRIPTION_HEIGHT, inner_width - 1,
                                            start + point( list_x, DESCRIPTION_LINE_Y + 1 ) );
        second_column = inset_x + inner_width * 2 / 5;
        recalc_max_scroll_position();
''')
    edit("DESCRIPTION_LINE_Y : HEIGHT - 1", "DESCRIPTION_LINE_Y : HEIGHT - inset_y")
    section("        mvwhline( wBio, point( 1, HEADER_LINE_Y )", "        wattroff( wBio, BORDER_COLOR );", '''        mvwhline( wBio, point( inset_x, HEADER_LINE_Y ), LINE_OXOX, WIDTH - 2 * inset_x );
''')
    edit("point( 2, HEADER_LINE_Y + 1 )", "point( list_x, HEADER_LINE_Y + 1 )")
    edit("point( 2, list_start_y )", "point( list_x, list_start_y )")
    section("                mvwprintz( wBio, point( 2, list_start_y + i", "            }\n        }\n\n        if( active.empty()", '''                const int row = list_start_y + i - scroll_position;
                const std::string marker = td.show_sprite ? "" : _( " H" );
                const std::string label = string_format( "%c %s", td.key, mutation_name( md.id ) );
                const int name_width = second_column - list_x - 1 - utf8_width( marker );
                trim_and_print( wBio, point( list_x, row ), name_width, type, label );
                if( !marker.empty() ) {
                    mvwprintz( wBio, point( list_x + std::min( name_width, utf8_width( label ) ), row ), c_cyan, marker );
                }
''')
    edit('mvwprintz( wBio, point( second_column + 2, list_start_y + i - scroll_position ),\n                           type, mut_desc );',
         'trim_and_print( wBio, point( second_column + 2, list_start_y + i - scroll_position ),\n                                WIDTH - inset_x - second_column - 2, type, mut_desc );')
    edit("point( 0, list_start_y )", "point( inset_x, list_start_y )")
    edit("foldstring( description, WIDTH - 2 )", "foldstring( description, getmaxx( w_description ) )")
    edit("point( 0, i - fline ), WIDTH - 2", "point( 0, i - fline ), getmaxx( w_description )")
    edit("point( 0, catacurses::getmaxy( wBio ) - winh - 1 )", "point( inset_x, DESCRIPTION_LINE_Y + 1 )")
    edit("const int fline = do_scroll ? examine_pos % ( desc.size() + 1 - winh ) : 0;", '''examine_pos = std::clamp( examine_pos, 0, std::max( 0, static_cast<int>( desc.size() ) - winh ) );
            const int fline = examine_pos;''')
    edit("        show_mutations_titlebar( w_title, menu_mode, ctxt );", '''        werase( w_title );
        fold_and_print( w_title, point::zero, getmaxx( w_title ), c_white, mutation_header( menu_mode, ctxt ) );
        wnoutrefresh( w_title );''')
else:
    raise ValueError(f"Unsupported source {source}")

if not output.exists() or text != output.read_text(encoding="utf-8"):
    output.write_text(text, encoding="utf-8")
