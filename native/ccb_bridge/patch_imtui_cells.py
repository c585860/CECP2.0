"""Align rasterized text and widget fills with ImGui's terminal hit rectangles."""
import sys
from pathlib import Path

source, output = map(Path, sys.argv[1:])
text = source.read_text(encoding="utf-8")


def edit(old, new):
    global text
    if text.count(old) != 1:
        raise RuntimeError(f"{source}: could not match {old!r} exactly once")
    text = text.replace(old, new)


if source.stem == "imtui-impl-text":
    # The ImTui fork emits glyph quads covering [column, column + 1].
    # Decode unclipped positions; the following clip test rejects offscreen text.
    start = text.index("                            float x = ((pos0.x")
    end = text.index("                            if (xx < clip_rect.x", start)
    edit(text[start:end], """                            const auto& v0 = cmd_list->VtxBuffer[vidx0].pos;
                            const auto& v1 = cmd_list->VtxBuffer[vidx1].pos;
                            const auto& v2 = cmd_list->VtxBuffer[vidx2].pos;
                            const int xx = static_cast<int>(std::floor(
                                (v0.x + v1.x + v2.x + ppos0.x + ppos1.x + ppos2.x) / 6.0f));
                            const int yy = static_cast<int>(std::floor(
                                (v0.y + v1.y + v2.y + ppos0.y + ppos1.y + ppos2.y) / 6.0f + 0.5f));
""")
    edit("                    float lastCharX = -10000.0f;\n                    float lastCharY = -10000.0f;", "")
    edit("if (xx < clip_rect.x ||", "if (xx < 0 || yy < 0 || xx >= screen.nx || yy >= screen.ny || xx < clip_rect.x ||")
elif source.stem == "imgui":
    edit("    p_min += ImVec2(1.0, 0.0);\n", "")
    edit("        pad_r += button_sz + style.ItemInnerSpacing.x;\n    }\n    if (has_collapse_button && style.WindowMenuButtonPosition == ImGuiDir_Right)",
         "        pad_r += 2.0f + button_sz + style.ItemInnerSpacing.x;\n    }\n    if (has_collapse_button && style.WindowMenuButtonPosition == ImGuiDir_Right)")
elif source.stem == "imgui_widgets":
    # A terminal title's [X] is three columns wide and one row high.
    edit("    const ImRect bb(pos, pos + ImVec2(g.FontSize, g.FontSize));\n    ImRect bb_interact = bb;",
         """    ImRect bb(pos, pos + ImVec2(g.FontSize, g.FontSize));
    const bool title_close = id == window->GetID("#CLOSE");
    if (title_close)
        bb.Min.x -= 2.0f;
    ImRect bb_interact = bb;""")
    edit('AddText(bb.GetCenter() + ImVec2(-2.0f, -cross_extent), cross_col, "[X]")',
         'AddText(title_close ? bb.Min : bb.GetCenter() + ImVec2(-2.0f, -cross_extent), cross_col, "[X]")')
    edit("    final_bb_max += ImVec2(0.5f, 0.0f);", "    // The text renderer consumes the same half-open rectangle as ButtonBehavior.")
    edit("        frame_p_max.x += 0.5f;", "        // Keep checkbox hit testing and filling on the same columns.")
else:
    raise ValueError(source)

if not output.exists() or text != output.read_text(encoding="utf-8"):
    output.write_text(text, encoding="utf-8")
