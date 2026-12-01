#!/usr/bin/env python3
"""Generate the desktop main-menu layout fix without editing the upstream checkout."""
import sys
from pathlib import Path

source, output = map(Path, sys.argv[1:])
text = source.read_text(encoding="utf-8")


def replace_between(start, end, replacement, search_from=0):
    global text
    first = text.index(start, search_from)
    last = text.index(end, first + len(start))
    text = text[:first] + replacement + text[last:]


def replace_exact(old, new):
    global text
    if text.count(old) != 1:
        raise RuntimeError(f"{source}: expected one main-menu anchor: {old!r}")
    text = text.replace(old, new, 1)


replace_between(
    "//CJK characters have a width of 2, etc\nstatic int utf8_width_notags",
    "void main_menu::display_sub_menu(",
    """// Unicode 17 letters in Han, Hiragana, Katakana, Hangul and Bopomofo,
// plus ideographic zero and the two kana prolonged sound marks.
static bool is_cjk_menu_letter( uint32_t cp )
{
    static constexpr std::pair<uint32_t, uint32_t> ranges[] = {
        { 0x1100, 0x11FF }, { 0x3005, 0x3005 }, { 0x3007, 0x3007 }, { 0x303B, 0x303B },
        { 0x3041, 0x3096 }, { 0x309D, 0x309F }, { 0x30A1, 0x30FA }, { 0x30FC, 0x30FF },
        { 0x3105, 0x312F }, { 0x3131, 0x318E }, { 0x31A0, 0x31BF }, { 0x31F0, 0x31FF },
        { 0x3400, 0x4DBF }, { 0x4E00, 0x9FFF }, { 0xA960, 0xA97C }, { 0xAC00, 0xD7A3 },
        { 0xD7B0, 0xD7C6 }, { 0xD7CB, 0xD7FB }, { 0xF900, 0xFA6D }, { 0xFA70, 0xFAD9 },
        { 0xFF66, 0xFF9D }, { 0xFFA0, 0xFFBE }, { 0xFFC2, 0xFFC7 }, { 0xFFCA, 0xFFCF },
        { 0xFFD2, 0xFFD7 }, { 0xFFDA, 0xFFDC }, { 0x16FE3, 0x16FE3 }, { 0x16FF2, 0x16FF3 },
        { 0x1AFF0, 0x1AFF3 }, { 0x1AFF5, 0x1AFFB }, { 0x1AFFD, 0x1AFFE }, { 0x1B000, 0x1B122 },
        { 0x1B132, 0x1B132 }, { 0x1B150, 0x1B152 }, { 0x1B155, 0x1B155 }, { 0x1B164, 0x1B167 },
        { 0x20000, 0x2A6DF }, { 0x2A700, 0x2B81D }, { 0x2B820, 0x2CEAD }, { 0x2CEB0, 0x2EBE0 },
        { 0x2EBF0, 0x2EE5D }, { 0x2F800, 0x2FA1D }, { 0x30000, 0x3134A }, { 0x31350, 0x33479 },
    };
    for( const auto &range : ranges ) {
        if( cp <= range.second ) {
            return cp >= range.first;
        }
    }
    return false;
}

static std::string spaced_shortcut_label( const std::string &text )
{
    if( text.empty() || text[0] != '<' ) {
        return text;
    }
    const size_t marker_end = text.find( '>' );
    if( marker_end == std::string::npos ) {
        return text;
    }
    const size_t shortcut_begin = 1;
    const size_t shortcut_end = std::min( text.find( '|' ), marker_end );
    if( shortcut_end <= shortcut_begin ) {
        return text;
    }
    const std::string shortcut = text.substr( shortcut_begin, shortcut_end - shortcut_begin );
    if( shortcut.size() != 1 ) {
        return text;
    }
    const char key = shortcut[0];
    if( !( ( key >= 'A' && key <= 'Z' ) || ( key >= 'a' && key <= 'z' ) ) ) {
        return text;
    }

    const size_t label_start = marker_end + 1;
    const size_t first_plain = text.find_first_not_of( ' ', label_start );
    if( first_plain == std::string::npos ) {
        return text;
    }
    const char *ptr = text.c_str() + first_plain;
    int length = static_cast<int>( text.size() - first_plain );
    if( !is_cjk_menu_letter( UTF8_getch( &ptr, &length ) ) ) {
        return text;
    }
    return text.substr( 0, label_start ) + " " + text.substr( first_plain );
}

static std::string spaced_shortcut_text( const nc_color shortcut_color, const std::string &text )
{
    return shortcut_text( shortcut_color, spaced_shortcut_label( text ) );
}

std::vector<int> main_menu::print_menu_items( const catacurses::window &w_in,
        const std::vector<std::string> &vItems,
        size_t iSel, point offset, int spacing, bool main )
{
    const point win_origin( getbegx( w_in ), getbegy( w_in ) );
    const int available_width = std::max( 1, getmaxx( w_in ) - offset.x * 2 );
    // A gap wider than this between neighbouring buttons reads as a hole rather
    // than as separation; whatever is left over goes to the group's outer edges.
    const int max_gap = 4;
    struct menu_row {
        size_t begin;
        size_t end;
        int width;
    };
    std::vector<menu_row> rows;
    std::vector<std::string> labels;
    std::vector<int> widths;
    std::vector<int> starts;
    for( size_t i = 0; i < vItems.size(); ++i ) {
        const std::string item = shortcut_text( iSel == i ? hilite( c_yellow ) : c_yellow,
                                                spaced_shortcut_label( vItems[i] ) );
        nc_color color = iSel == i ? hilite( c_white ) : c_white;
#ifdef MP_ENABLED
        if( main && iSel != i && i == static_cast<size_t>( getopt( main_menu_opts::COOP ) ) ) {
            color = c_light_green;
        }
#endif
        labels.push_back( string_format( main ? "[ %s ]" : "[%s]", colorize( item, color ) ) );
        const int width = std::min( available_width, utf8_width( labels.back(), true ) );
        widths.push_back( width );
        if( rows.empty() || rows.back().width + spacing + width > available_width ) {
            rows.push_back( { i, i + 1, width } );
        } else {
            rows.back().end = i + 1;
            rows.back().width += spacing + width;
        }
    }

    // Keep the bottom menu row in place. Wrap whole buttons upwards on narrow screens.
    int y = offset.y + 1 - static_cast<int>( rows.size() );
    for( const menu_row &row : rows ) {
        const int count = static_cast<int>( row.end - row.begin );
        const int extra = available_width - row.width;
        // One row of buttons spreads up to the gap ceiling and is then centred;
        // wrapped rows keep the base spacing and centre each row on its own.
        int gap = spacing;
        if( rows.size() == 1 && count > 1 ) {
            gap += std::clamp( extra / ( count - 1 ), 0, std::max( 0, max_gap - spacing ) );
        }
        const int group_width = row.width + ( gap - spacing ) * ( count - 1 );
        int x = offset.x + std::max( 0, ( available_width - group_width ) / 2 );
        for( size_t i = row.begin; i < row.end; ++i ) {
            starts.push_back( x );
            trim_and_print( w_in, point( x, y ), widths[i], c_white, labels[i] );
            if( main ) {
                const point first = win_origin + point( x, y );
                main_menu_button_map.emplace_back(
                    inclusive_rectangle<point>( first, first + point( widths[i] - 1, 0 ) ),
                    static_cast<int>( i ) );
            }
            x += widths[i] + gap;
        }
        ++y;
    }
    return starts;
}

""",
)

# The two leading columns belong to the selection marker, inside the content area.
replace_exact('#include "main_menu.h"', '#include "main_menu.h"\n#include "bridge_window_layout.hpp"')
replace_exact("    const int maximum_visible_items = std::max( 1, bottom_left.y - 1 );",
              """    const int left = 1 + ccb_bridge::short_menu_padding.x;
    const int top = 1 + ccb_bridge::short_menu_padding.y;
    const int maximum_visible_items = std::max( 1, bottom_left.y + 1 - 2 * top );""")
replace_exact("const int window_height = height + 2;", "const int window_height = height + 2 * top;")
replace_exact("    const int window_width = xlen + 4;", """    xlen = std::min( xlen, TERMX - 2 * left - 2 );
    const int window_width = 2 * left + xlen + 2;""")
replace_exact("const int row = y + 1;", "const int row = y + top;")
replace_exact("trim_and_print( w_sub, point( 1, row )", "trim_and_print( w_sub, point( left, row )")
replace_exact("top_left + point( 1, row )", "top_left + point( left, row )")
replace_exact("top_left + point( xlen + 2, row )", "top_left + point( left + xlen + 1, row )")
replace_exact("height, sub_opts.size(), point::south, c_white", "height, sub_opts.size(), point( 0, top ), c_white")
replace_exact("        opt.append( padding, ' ' );", "        opt.append( std::max( 0, padding ), ' ' );")

# Keep menu-specific bindings while reusing the measured, scrollable modal.
replace_exact('#include "bridge_window_layout.hpp"', '#include "bridge_window_layout.hpp"\n#include "bridge_scrollable_text.hpp"')
replace_between("void main_menu::display_text(", "void main_menu::show_text(", "")
replace_between("    int selected = 0;", "\n}\n\nbool main_menu::start_tutorial()",
                """    input_context ctxt( "MAIN_MENU_TEXT", keyboard_mode::keychar );
    ccb_bridge::show_scrollable_text( [&]() {
        init_windows();
        const int width = std::min( TERMX, FULL_SCREEN_WIDTH + 2 * ccb_bridge::window_pad_x );
        const int height = std::min( TERMY, FULL_SCREEN_HEIGHT - clamp(
                                        FULL_SCREEN_HEIGHT - getmaxy( w_open ) + 4, 0, 4 ) +
                                        2 * ccb_bridge::window_pad_y );
        return catacurses::newwin( height, width, point( ( TERMX - width ) / 2, ( TERMY - height ) / 2 ) );
    }, title, text, ctxt, BORDER_COLOR );""", text.index("void main_menu::show_text("))

# The desktop submenus that carry shortcuts use the same key/label spacing as the
# main menu, so the highlighted key never touches the first stroke of the label.
for _items in ("vSettingsSubItems", "vOtherSubItems", "vCoopSubItems"):
    replace_exact(
        f"""                sub_opts.push_back( shortcut_text( clr, {_items}[i] ) );
                int len = utf8_width( shortcut_text( clr, {_items}[i] ), true );
""",
        f"""                sub_opts.push_back( spaced_shortcut_text( clr, {_items}[i] ) );
                int len = utf8_width( sub_opts.back(), true );
""",
    )
replace_exact(
    "                sub_opts.push_back( aligned_submenu_shortcut_text( clr, vNewGameSubItems[i] ) );",
    """                sub_opts.push_back( aligned_submenu_shortcut_text( clr,
                                    spaced_shortcut_label( vNewGameSubItems[i] ) ) );""",
)

replace_between(
    "    // The New UI flavor draws the interactive menu and separator through ImGui.",
    "#ifdef MP_ENABLED",
    "",
    text.index("void main_menu::print_menu("),
)

replace_between(
    "    if( !android_ui_mode::is_new_ui_build() ) {\n        int menu_length = 0;",
    "    } else {\n        wnoutrefresh( w_open );\n    }",
    """    if( !android_ui_mode::is_new_ui_build() ) {
        print_menu_items( w_open, vMenuItems, iSel, offset, 1, true );
        const int origin_y = catacurses::getbegy( w_open );
        if( !main_menu_button_map.empty() ) {
            const int first_row = main_menu_button_map.front().first.p_min.y;
            mvwhline( w_open, point( 1, first_row - origin_y - 1 ), c_white, LINE_OXOX,
                      window_width - 2 );
            wnoutrefresh( w_open );
            if( iSel >= 0 && static_cast<size_t>( iSel ) < main_menu_button_map.size() ) {
                const auto &button = main_menu_button_map[iSel].first;
                const int center_x = button.p_min.x + ( button.p_max.x - button.p_min.x ) / 2;
                // Use the same rectangle for hover, click and the submenu anchor.
                // Keep the entire submenu above all button rows.
                display_sub_menu( iSel, point( center_x, first_row - 2 ), sel_line );
            }
        } else {
            wnoutrefresh( w_open );
        }
""",
    text.index("void main_menu::print_menu("),
)

if not output.exists() or output.read_text(encoding="utf-8") != text:
    output.write_text(text, encoding="utf-8")
