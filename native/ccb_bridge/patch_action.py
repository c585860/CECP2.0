#!/usr/bin/env python3
"""Expose the active CCB adjacent-target prompt and tag the main menu uilist without
modifying the upstream checkout."""

import sys
from pathlib import Path

source, output = map(Path, sys.argv[1:])
text = source.read_text(encoding="utf-8")
anchor = '#include "action.h"\n'
prompt = "    const std::optional<tripoint_bub_ms> chosen = choose_adjacent( pos, message, allow_vertical );"
menu_anchor = """    uilist menu;
    menu.settext( title );
    menu.entries = entries;
    menu.query();
    return menu.ret;
"""
scoped_menu = """    uilist menu;
    menu.settext( title );
    menu.entries = entries;
    {
        // gameplay.main_menu reuses this generic helper; tag the query on desktop too so
        // the generated uilist bridge can apply the main menu's inner padding.
        const ccb_bridge::UilistScope bridge_scope(
            hud_scene_id == "gameplay.main_menu" ? &menu : nullptr,
            ccb_bridge::UiScopeKind::MainMenu );
        menu.query();
    }
    return menu.ret;
"""
if text.count(anchor) != 1 or text.count(prompt) != 1:
    raise RuntimeError(f"Cannot locate adjacent-target prompt in {source}")
if text.count(menu_anchor) != 1:
    raise RuntimeError(f"Cannot locate the shared uilist query in {source}")

text = text.replace(anchor, anchor + '#include "bridge_adjacent_targets.hpp"\n'
                            '#include "bridge_ui_scope.hpp"\n')
text = text.replace(prompt, "    const ccb_bridge::AdjacentTargetScope bridge_targets( valid );\n" + prompt)
text = text.replace(menu_anchor, scoped_menu)
if not output.exists() or output.read_text(encoding="utf-8") != text:
    output.write_text(text, encoding="utf-8")
