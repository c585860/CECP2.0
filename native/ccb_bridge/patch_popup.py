#!/usr/bin/env python3
"""Generate the desktop confirmation and input windows from their upstream units."""

import sys
from pathlib import Path

source, output = map(Path, sys.argv[1:])
text = source.read_text(encoding="utf-8")


def edit(old, new):
    global text
    if text.count(old) != 1:
        raise RuntimeError(f"{source}: expected one anchor {old[:70]!r}")
    text = text.replace(old, new)


def replace_section(start, end, body):
    left = text.index(start)
    edit(text[left:text.index(end, left + len(start))], body)


header = f'#include "{source.stem}.h"\n'
edit(header, header + '\n#include "bridge_window_layers.hpp"\n#include "bridge_window_layout.hpp"\n')

if source.stem == "cata_imgui":
    # Begin locks the root's layout and clip rectangles. End the style override
    # immediately afterwards so embedded panels and other windows use their own.
    edit("    if( ImGui::Begin( id.c_str(), &is_open, window_flags ) ) {",
         """    const auto padding = ccb_bridge::get_window_padding( this );
    const bool compact = padding.x != ccb_bridge::window_pad_x || padding.y != ccb_bridge::window_pad_y;
    if( compact ) {
        ImGui::PushStyleVar( ImGuiStyleVar_WindowPadding, ImVec2( padding.x, padding.y ) );
    }
    const bool visible = ImGui::Begin( id.c_str(), &is_open, window_flags );
    if( compact ) {
        ImGui::PopStyleVar();
    }
    if( visible ) {""")
    edit("cataimgui::window::~window()\n{", "cataimgui::window::~window()\n{\n    ccb_bridge::set_window_padding( this, ccb_bridge::standard_padding );")
elif source.stem == "popup":
    replace_section("class query_popup_impl :", "query_popup::query_popup()",
                    '#include "query_popup_layout.inc"\n\n')
    replace_section("std::vector<std::vector<std::string>> query_popup_impl::fold_query(",
                    "void query_popup::invalidate_ui()", "")
    edit("    std::shared_ptr<query_popup_impl> impl = create_or_get_impl();",
         "    std::shared_ptr<query_popup_impl> impl = create_or_get_impl();\n"
         "    ccb_bridge::ModalScope modal_scope( impl.get() );")
    # New key labels may resize the outer frame as well as its button rows.
    edit("            impl->on_resized();", "            impl->mark_resized();")
    edit('    if( anykey ) {\n        ctxt.register_action( "ANY_INPUT" );', '''
    if( impl->can_scroll_body() ) {
        ctxt.register_action( "PAGE_UP" );
        ctxt.register_action( "PAGE_DOWN" );
        ctxt.register_action( "SCROLL_UP" );
        ctxt.register_action( "SCROLL_DOWN" );
    }
    if( anykey ) {
        ctxt.register_action( "ANY_INPUT" );'''.lstrip("\n"))
    edit("    if( cancel && res.action == \"QUIT\" ) {", '''
    if( impl->can_scroll_body() ) {
        const bool page = res.action == "PAGE_UP" || res.action == "PAGE_DOWN";
        if( page || res.action == "SCROLL_UP" || res.action == "SCROLL_DOWN" ) {
            const int sign = res.action == "PAGE_UP" || res.action == "SCROLL_UP" ? -1 : 1;
            impl->scroll_body( sign * ( page ? impl->page_lines() : 1 ) );
            res.wait_input = true;
            return res;
        }
    }
    if( cancel && res.action == "QUIT" ) {'''.lstrip("\n"))
elif source.stem == "input_popup":
    edit('    ctxt = input_context( "STRING_INPUT", keyboard_mode::keychar );',
         '    ccb_bridge::set_window_padding( this, ccb_bridge::short_dialog_padding );\n'
         '    ctxt = input_context( "STRING_INPUT", keyboard_mode::keychar );')
    edit("    description = desc;", """    description = desc;
    ccb_bridge::set_window_padding( this, desc.empty() ? ccb_bridge::short_dialog_padding :
                                   ccb_bridge::standard_padding );
    mark_resized();""")
    for hook, statement in (
        ("void input_popup::draw_controls()", "ccb_bridge::identify_window( this );"),
        ("std::string string_input_popup_imgui::query()", "ccb_bridge::ModalScope modal_scope( this );"),
        ("T number_input_popup<T>::query()", "ccb_bridge::ModalScope modal_scope( this );"),
    ):
        anchor = hook + "\n{\n"
        edit(anchor, anchor + "    " + statement + "\n")
elif source.stem == "string_input_popup":
    edit("    int ch = 0;", "    ccb_bridge::ModalScope modal_scope( ui.get() );\n    int ch = 0;")
    replace_section("void string_input_popup::create_window()", "void string_input_popup::create_context()",
                    '#include "string_input_layout.inc"\n\n')
    edit("point( i, pos_y++ )", "point( 0, pos_y++ )")
    edit("    if( !custom_window && desc_view_ptr ) {\n        desc_view_ptr->draw( _desc_color );",
         "    if( !custom_window && description_height > 0 ) {\n"
         "        if( desc_view_ptr ) {\n            desc_view_ptr->draw( _desc_color );\n        }")
    # Screen resize rebuilds the input region while the same query is running.
    old = "    const int scrmax = std::max( 0, _endx - _startx );\n"
    edit(old, "")
    edit("        // starts scrolling when", "        " + old.strip() + "\n        // starts scrolling when")
else:
    raise ValueError(f"Unsupported input {source}")

if not output.exists() or text != output.read_text(encoding="utf-8"):
    output.write_text(text, encoding="utf-8")
