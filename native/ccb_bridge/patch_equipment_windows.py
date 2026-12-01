"""Generate the desktop layouts for the advanced inventory and clothing manager."""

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
}''')

if source.stem == "advanced_inv":
    edit("bool compact = TERMX <= 100;", "const bool compact = getmaxx( window ) <= 50;")
    edit("2, 1, w_width - 1, head_height - 2", "2, 1, getmaxx( head ) - 2, head_height - 2")
    section("        ui->on_screen_resize(", "            const int max_w_width", '''        // Both callbacks can outlive this call when an item transfer reopens the inventory.
        const auto frame = std::make_shared<catacurses::window>();
        ui->on_screen_resize( [&, frame]( ui_adaptor & ui ) {
''')
    section("            w_height = std::max( min_w_height", "            head = catacurses::newwin", '''            const int outer_width = std::min( TERMX, max_w_width );
            const int left_edge = ( TERMX - outer_width ) / 2;
            *frame = catacurses::newwin( TERMY, outer_width, point( left_edge, 0 ) );
            headstart = inset_y;
            colstart = left_edge + inset_x;
            w_height = TERMY - 2 * inset_y - head_height;
            w_width = outer_width - 2 * inset_x;

''')
    # Keep an odd terminal's extra column in the right pane.
    edit("panes[right].window = catacurses::newwin( w_height, w_width / 2,",
         "panes[right].window = catacurses::newwin( w_height, w_width - w_width / 2,")
    edit("return w_width / 2;", "return getmaxx( panes[dest].window );")
    edit("w_width / 2 - fmtw", "getmaxx( w ) - fmtw")
    edit("w_width / 2 - 4", "getmaxx( panes[src].window ) - 4", 2)
    edit("ui.position( point( colstart, headstart ), point( w_width, head_height + w_height ) );",
         "ui.position_from_window( *frame );")
    edit("        ui->on_redraw( [&]( const ui_adaptor & ) {", '''        ui->on_redraw( [&, frame]( const ui_adaptor & ) {
            werase( *frame );
            draw_border( *frame );
            wnoutrefresh( *frame );''')
    edit("    while( !exit ) {", "    ccb_bridge::ModalScope modal_scope( ui.get() );\n    while( !exit ) {")
elif source.stem == "armor_layers":
    section("    const int win_w = getmaxx( w );", "    wattroff( w, BORDER_COLOR );", '''    const int left_divider = inset_x + 1 + left_pane_w;
    const int right_divider = left_divider + 1 + mid_pane_w;
    const int header_line = inset_y + 1;
    const int rows = getmaxy( w ) - 2 * inset_y - 2;
    werase( w );
    draw_border( w );
    wattron( w, BORDER_COLOR );
    mvwhline( w, point( inset_x, header_line ), 0, getmaxx( w ) - 2 * inset_x );
    mvwvline( w, point( left_divider, header_line + 1 ), 0, rows );
    mvwvline( w, point( right_divider, header_line + 1 ), 0, rows );
    mvwhline( w, point( left_divider + 1, encumb_top - 1 ), 0, mid_pane_w );
    mvwaddch( w, point( left_divider, header_line ), LINE_OXXX );
    mvwaddch( w, point( right_divider, header_line ), LINE_OXXX );
    mvwaddch( w, point( left_divider, encumb_top - 1 ), LINE_XXXO );
    mvwaddch( w, point( right_divider, encumb_top - 1 ), LINE_XOXX );
''')
    edit("    ui_adaptor ui;\n", "    ui_adaptor ui;\n    ccb_bridge::ModalScope modal_scope( &ui );\n")
    section("        cont_h = win_h - 4;", "        ui.position_from_window", '''        const int inner_width = win_w - 2 * inset_x;
        const int column_width = inner_width - 3; // one scrollbar gutter and two dividers
        const int top = inset_y + 2;
        cont_h = win_h - 2 * inset_y - 2;
        left_w = ( column_width + 1 ) / 3;
        right_w = column_width / 3;
        middle_w = column_width - left_w - right_w;
        const int middle_x = inset_x + 1 + left_w + 1;
        const int encumbrance_rows = std::min( num_of_parts + 1, std::max( 1, cont_h - 5 ) );
        const int details_rows = cont_h - 1 - encumbrance_rows;
        encumb_top = top + details_rows + 1;
        leftListLines = rightListLines = cont_h - 2;
        w_sort_armor = catacurses::newwin( win_h, win_w, win );
        w_sort_cat = catacurses::newwin( 1, inner_width, win + point( inset_x, inset_y ) );
        w_sort_left = catacurses::newwin( cont_h, left_w, win + point( inset_x + 1, top ) );
        w_sort_middle = catacurses::newwin( details_rows, middle_w, win + point( middle_x, top ) );
        w_sort_right = catacurses::newwin( cont_h, right_w, win + point( middle_x + middle_w + 1, top ) );
        w_encumb = catacurses::newwin( encumbrance_rows, middle_w, win + point( middle_x, encumb_top ) );
''')
    edit(".offset_x( 0 )", ".offset_x( inset_x )")
    edit(".offset_x( left_w + 1 )", ".offset_x( inset_x + 1 + left_w )")
    edit(".offset_x( 2 + left_w + middle_w )", ".offset_x( inset_x + 2 + left_w + middle_w )")
    edit(".offset_y( 4 ) //Header allowance", ".offset_y( inset_y + 3 ) // First list row", 2)
    edit(".offset_y( 4 + mid_pane.header_lines )", ".offset_y( inset_y + 3 + mid_pane.header_lines )")
    visible = "std::max( 1, getmaxy( w_sort_middle ) - 1 - static_cast<int>( mid_pane.header_lines ) )"
    edit("cont_h - num_of_parts - 3 - mid_pane.header_lines", visible)
    edit("cont_h - num_of_parts - 2 - mid_pane.header_lines", visible)
    edit("mid_pane.offset + mid_pane_height <=", "mid_pane.offset + mid_pane_height <")
    # Even long mod/localized names must leave a row for the scrollable description.
    section("    status.header_lines = fold_and_print", "    const item_penalties penalties", '''    const auto title = foldstring( worn_item_it->type_name( 1 ), win_width - 1 );
    const size_t title_rows = std::min( title.size(), win_height - 1 );
    for( size_t row = 0; row < title_rows; ++row ) {
        trim_and_print( w_sort_middle, point( 0, row ), win_width - 1, c_white, title[row] );
    }
    status.header_lines = title_rows > 0 ? title_rows - 1 : 0;
''')
    edit("    status.size = mid_pane_text.size();", '''    status.size = mid_pane_text.size();
    const int visible_rows = static_cast<int>( win_height - title_rows );
    status.offset = std::clamp( status.offset, 0, std::max( 0, static_cast<int>( status.size ) - visible_rows ) );''')
else:
    raise ValueError(f"Unsupported source {source}")

if not output.exists() or text != output.read_text(encoding="utf-8"):
    output.write_text(text, encoding="utf-8")
