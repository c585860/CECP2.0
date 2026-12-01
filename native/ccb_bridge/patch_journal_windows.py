"""Group diary panes under one focus owner and pad the diary and proficiency frames."""

import sys
from pathlib import Path

source, output = map(Path, sys.argv[1:])
text = source.read_text(encoding="utf-8")


def edit(old, new, count=1):
    global text
    if text.count(old) != count:
        raise ValueError(f"{source}: expected {count} matches for {old[:80]!r}")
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
}''')

if source.stem == "proficiency_ui":
    edit("    int column_width = 0;", """    static constexpr int header_rows = 4;
    static constexpr int divider_y = inset_y + header_rows;
    static constexpr int body_y = divider_y + 1;""")
    edit("    werase( w_details );", "    werase( w_details );\n    const int width = getmaxx( w_details );")
    first = text.index("void prof_window::draw_details()")
    details = text[first:text.index("void prof_window::draw_profs()", first)]
    edit(details, details.replace("point( 1, y", "point( 0, y")
         .replace("column_width - 2", "width").replace("column_width - 1", "width"))
    edit("point( 1, i )", "point( 0, i )")
    edit("point( 2, i )", "point( 1, i )")
    edit("column_width - 2", "getmaxx( w_profs ) - 1")
    edit("point( 1, 0 ), w - 2", "point::zero, w")
    section("        fold_and_print( w_header", "    }\n    std::string hint_txt", """        const auto lines = foldstring( cats[current_cat]->_description.translated(), w );
        for( int i = 0; i < std::min<int>( header_rows - 2, lines.size() ); ++i ) {
            trim_and_print( w_header, point( 0, i + 1 ), w, c_light_gray, lines[i] );
        }
""")
    edit("right_print( w_header, 0, 1, c_white, hint_txt );",
         "right_print( w_header, header_rows - 1, 0, c_white, trim_by_length( hint_txt, w ) );")
    edit("    draw_border( w_border,", "    werase( w_border );\n    draw_border( w_border,")
    for x in ["1", "0", "w - 1"]:
        edit(f"point( {x}, 4 )", f"point( {x}, divider_y )")
    edit("point( column_width + 1, 5 ), LINE_XOXO, h - 6", "point( w / 2, body_y ), LINE_XOXO, h - body_y - 1")
    edit("point( column_width + 1, 4 )", "point( w / 2, divider_y )")
    edit("point( column_width + 1, h - 1 )", "point( w / 2, h - 1 )")
    edit(".offset_y( 5 )", ".offset_y( body_y )")
    edit("std::min( 28, TERMY )", "std::min( 32, TERMY )")
    section("    max_rows = h - 6;", "\n}", """    max_rows = h - body_y - inset_y;
    top_prof = std::clamp( top_prof, std::max( 0, sel_prof - max_rows + 1 ), sel_prof );
    w_border = catacurses::newwin( h, w, origin );
    w_header = catacurses::newwin( header_rows, w - 2 * inset_x, origin + point( inset_x, inset_y ) );
    w_profs = catacurses::newwin( max_rows, center - inset_x - 1, origin + point( inset_x, body_y ) );
    w_details = catacurses::newwin( max_rows, w - inset_x - center - 2, origin + point( center + 2, body_y ) );""")
    edit("current_ui = create_or_get_ui_adaptor();", "current_ui = create_or_get_ui_adaptor();\n    ccb_bridge::ModalScope scope( current_ui.get() );")
elif source.stem == "diary_ui":
    section("static std::pair<point, point> diary_window_position()", "void diary::show_diary_ui", "")
    edit("    entries_per_page = entries_per_page - borderspace * 2;",
         """    const int top_inset = border ? inset_y : 0;
    const int text_x = border ? inset_x : xoffset + 1;
    entries_per_page = std::max( 1, entries_per_page - 2 * top_inset );""")
    edit("width - 1 - borderspace", "width - text_x - ( border ? inset_x : 0 )")
    edit("point( xoffset + 1, y + borderspace )", "point( text_x, y + top_inset )")
    edit("0 + borderspace", "top_inset")
    edit("    const int borderspace = border ? 1 : 0;\n    const int top_inset", "    const int top_inset")
    cmd_start = text.index("        std::string desc = string_format")
    commands = text[cmd_start:text.index("        center_print", cmd_start)]
    section("    ui_adaptor ui_diary;", "        werase( w_changes );", """    ui_adaptor ui_diary;
    ccb_bridge::ModalScope scope( &ui_diary );
    std::vector<std::string> commands;
    bool book_art = false;
    ui_diary.on_screen_resize( [&]( ui_adaptor &ui ) {
        const int width = std::min( TERMX, std::clamp( 3 * TERMX / 4, 80, 140 ) );
        const int height = std::min( TERMY, 40 );
        const point origin( ( TERMX - width ) / 2, ( TERMY - height ) / 2 );
        const point content = origin + point( inset_x, inset_y );
        const int inner_w = width - 2 * inset_x;
        const int inner_h = height - 2 * inset_y;
""" + commands + """        desc += "   " + ctxt.get_desc( "VIEW_SCORES", _( "View achievements, scores, and kills" ),
                                       input_context::allow_all_keys );
        commands = foldstring( desc, inner_w );
        const int header_h = std::clamp<int>( commands.size(), 1, std::max( 1, inner_h / 3 ) );
        const int info_h = std::clamp( inner_h / 6, 3, 6 );
        const int book_h = inner_h - header_h - info_h;
        const int pages_w = std::clamp( inner_w / 5, 14, 26 );
        const int book_w = inner_w - pages_w - 1;
        const point book = content + point( pages_w + 1, header_h );
        book_art = book_h >= 18 && book_w >= 48;
        const int side = book_art ? 4 : 1;
        const int head_y = book_art ? 3 : 1;
        const int pane_y = head_y + 1;
        const int pane_h = book_h - pane_y - side;
        const int middle = ( book_w - 1 ) / 2;
        w_diary = catacurses::newwin( height, width, origin );
        w_desc = catacurses::newwin( header_h, inner_w, content );
        w_pages = catacurses::newwin( book_h, pages_w, content + point( 0, header_h ) );
        w_border = catacurses::newwin( book_h, book_w, book );
        w_head = catacurses::newwin( 1, book_w - 2 * side, book + point( side, head_y ) );
        w_changes = catacurses::newwin( pane_h, middle - side, book + point( side, pane_y ) );
        w_text = catacurses::newwin( pane_h, book_w - middle - 1 - side, book + point( middle + 1, pane_y ) );
        w_info = catacurses::newwin( info_h, inner_w, content + point( 0, header_h + book_h ) );
        ui.position_from_window( w_diary );
    } );
    ui_diary.mark_resize();
    ui_diary.on_redraw( [&]( const ui_adaptor & ) {
        werase( w_diary );
        draw_border( w_diary, BORDER_COLOR, string_format( _( "%s's Diary" ), c_diary->owner ), c_light_gray );
        wnoutrefresh( w_diary );
""")
    edit("        draw_diary_border( w_border );", """        if( book_art ) {
            draw_diary_border( w_border );
        } else {
            draw_border( w_border );
            wattron( w_border, BORDER_COLOR );
            mvwvline( w_border, point( ( getmaxx( w_border ) - 1 ) / 2, 2 ), LINE_XOXO, getmaxy( w_border ) - 3 );
            wattroff( w_border, BORDER_COLOR );
        }""")
    edit("point::south_east, getmaxx( w_head ) - 2", "point::zero, getmaxx( w_head )")
    for prev, pane in [("w_text", "w_pages"), ("w_pages", "w_desc"), ("w_desc", "w_info")]:
        start = f"        wnoutrefresh( {prev} );\n    }} );"
        section(start, f"        werase( {pane} );", f"        wnoutrefresh( {prev} );\n\n")
    section("        draw_border( w_desc );", "        wnoutrefresh( w_desc );", """        for( int i = 0; i < std::min<int>( commands.size(), getmaxy( w_desc ) ); ++i ) {
            trim_and_print( w_desc, point( 0, i ), getmaxx( w_desc ), c_white, commands[i] );
        }
""")
    edit("        draw_border( w_info );", """        wattron( w_info, BORDER_COLOR );
        mvwhline( w_info, point::zero, LINE_OXOX, getmaxx( w_info ) );
        wattroff( w_info, BORDER_COLOR );""")
    edit("point::south_east, getmaxx( w_info ) - 2", "point::south, getmaxx( w_info )")
    section("        ui_pages.invalidate_ui();", "        ui_manager::redraw_invalidated();", "")
    edit('        } else if( action == "VIEW_SCORES" ) {', '''        } else if( action == "HELP_KEYBINDINGS" ) {
            ui_diary.mark_resize();
        } else if( action == "VIEW_SCORES" ) {''')
else:
    raise ValueError(f"Unsupported journal window unit: {source}")

if not output.exists() or output.read_text(encoding="utf-8") != text:
    output.write_text(text, encoding="utf-8")
