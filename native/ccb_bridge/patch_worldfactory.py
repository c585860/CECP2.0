"""Adapt the desktop world setup page to the terminal's framed content area."""
from pathlib import Path
import sys

source, output = map(Path, sys.argv[1:])
text = source.read_text(encoding="utf-8")


def replace_once(old, new):
    global text
    if text.count(old) != 1:
        raise ValueError(f"Expected one world setup anchor: {old[:80]}")
    text = text.replace(old, new)


replace_once('#include "worldfactory.h"', '#include "worldfactory.h"\n#include "bridge_window_layout.hpp"\n#include "bridge_window_layers.hpp"')
replace_once("    if( show_prompt ) {\n        if( world_to_copy.empty() ) {",
             "    if( show_prompt ) {\n        background_pane page_background;\n        if( world_to_copy.empty() ) {")
# Position the list, hint and header windows relative to the same frame.
for anchor in ["    const auto on_move = []( bool is_error )",
               "    catacurses::window w_border;\n    catacurses::window w_mods;"]:
    old = "    ui_adaptor ui;\n" + ("\n" if "on_move" in anchor else "") + anchor
    replace_once(old, old.replace("    ui_adaptor ui;", "    ui_adaptor ui;\n    ccb_bridge::ModalScope modal( &ui );"))
replace_once("    const int iTooltipHeight = 3;",
             """    constexpr int inset_x = 1 + ccb_bridge::window_pad_x;
    constexpr int inset_y = 1 + ccb_bridge::window_pad_y;
    const int iTooltipHeight = 3;""")
replace_once("iContentHeight = TERMY - 3 - iTooltipHeight;", "iContentHeight = TERMY - 2 * inset_y - 1 - iTooltipHeight;")
for rows, old_y, y in [("iTooltipHeight", "1", "inset_y"),
                       ("1", "1 + iTooltipHeight", "inset_y + iTooltipHeight"),
                       ("iContentHeight", "iTooltipHeight + 2", "inset_y + iTooltipHeight + 1")]:
    start = text.index("        w_worlds_tooltip = catacurses::newwin")
    end = text.index("        world_list_top_left", start)
    segment = text[start:end]
    old = f"{rows}, iMinScreenWidth - 2,\n                                               point( 1 + iOffsetX, {old_y} )"
    if segment.count(old) != 1:
        raise ValueError(f"World selection child window anchor: {old!r}")
    text = text[:start] + segment.replace(old, f"{rows}, iMinScreenWidth - 2 * inset_x,\n                                               point( inset_x + iOffsetX, {y} )") + text[end:]
replace_once("world_list_width = iMinScreenWidth - 2;", "world_list_width = getmaxx( w_worlds );")
replace_once("w_worlds_border, point( 0, 4 ), LINE_XXXO", "w_worlds_border, point( 0, inset_y + iTooltipHeight ), LINE_XXXO")
replace_once("w_worlds_border, point( iMinScreenWidth - 1, 4 ), LINE_XOXX", "w_worlds_border, point( iMinScreenWidth - 1, inset_y + iTooltipHeight ), LINE_XOXX")
replace_once("point( mapLine + 1, TERMY - 1 )", "point( mapLine + inset_x, TERMY - 1 )")
replace_once("w_worlds_tooltip, point::zero, 78,", "w_worlds_tooltip, point::zero, getmaxx( w_worlds_tooltip ),")
replace_once("wprintz( w_worlds, sel_this ? hilite( c_white ) : c_white, txt );",
             "wprintz( w_worlds, sel_this ? hilite( c_white ) : c_white, trim_by_length( txt, world_list_width - 6 ) );")
replace_once("w_mods   = catacurses::newwin( TERMY - 13, iMinScreenWidth - 1, point( iOffsetX, 5 ) );",
             """w_mods   = catacurses::newwin( getmaxy( w_border ) - 2 * ( 1 + ccb_bridge::window_pad_y ),
                                       iMinScreenWidth - 2 * ( 1 + ccb_bridge::window_pad_x ),
                                       point( iOffsetX + 1 + ccb_bridge::window_pad_x, 5 + ccb_bridge::window_pad_y ) );""")
# The curses bridge copies entire window surfaces. Flush the parent before the
# headers and description, including after writing the parent's filter prompt.
replace_once("            wnoutrefresh( header_windows[i] );", "")
replace_once("        wnoutrefresh( w_description );\n        wnoutrefresh( win );",
             """        wnoutrefresh( win );
        for( const auto &header : header_windows ) {
            wnoutrefresh( header );
        }
        wnoutrefresh( w_description );""")
replace_once('    const point namebar_pos( 3 + utf8_width( _( "World name:" ) ), 1 );',
             '    const int left = 1 + ccb_bridge::window_pad_x;\n'
             '    const int top = 1 + ccb_bridge::window_pad_y;')
replace_once("        content_height = win_height - namebar_pos.y - 10;",
             "        content_height = win_height - 2 * top - 9;")
start = text.index("        slider_inc_map.clear();\n        btn_map.clear();")
end = text.index("        wnoutrefresh( w_confirmation );\n    } );", start)
text = text[:start] + '#include "worldgen_form.inc"\n' + text[end:]

if not output.exists() or output.read_text(encoding="utf-8") != text:
    output.write_text(text, encoding="utf-8")
