#include "bridge_window_layers.hpp"
#include "bridge_state.hpp"
#include "bridge_window_layout.hpp"

#include "imtui/imtui-impl-text.h"
#include "imtui/imtui.h"
#include "imgui/imgui_internal.h"

#include <algorithm>
#include <cmath>
#include <cstring>
#include <unordered_map>
#include <utility>
#include <vector>

namespace {

struct AdaptorLayer {
    CcbTermWindow window;
    const void *parent_query;
    bool imgui;
    int first_begin, after_begin;
};

struct WindowLayer {
    CcbTermWindow window{};
    int order;
    bool imgui;
    bool opaque;
    std::vector<CcbTermCell> pixels;
};

std::vector<AdaptorLayer> adaptors;
std::vector<const void *> modal_owners;
std::unordered_map<const void *, const void *> adaptor_parents;
std::unordered_map<const void *, ImGuiID> modal_ids;
std::unordered_map<const void *, ccb_bridge::WindowPadding> compact_paddings;
std::vector<WindowLayer> layers;
std::vector<WindowLayer> previous_layers;
uint32_t front_root = 0;

bool modal_owner(const void *owner) {
    return std::find(modal_owners.begin(), modal_owners.end(), owner) != modal_owners.end();
}

} // namespace

namespace ccb_bridge {

void reset_window_layers() {
    layers.clear();
    previous_layers.clear();
    adaptors.clear();
    modal_ids.clear();
    compact_paddings.clear();
    front_root = 0;
}

void set_window_padding(const void *window, WindowPadding padding) {
    if (padding.x == standard_padding.x && padding.y == standard_padding.y) {
        compact_paddings.erase(window);
    } else {
        compact_paddings[window] = padding;
    }
}

WindowPadding get_window_padding(const void *window) {
    const auto it = compact_paddings.find(window);
    return it == compact_paddings.end() ? standard_padding : it->second;
}

ModalScope::ModalScope(const void *owner) : owner_(owner) {
    if (owner_) {
        modal_owners.push_back(owner_);
    }
}

ModalScope::~ModalScope() {
    if (owner_) {
        modal_owners.pop_back();
    }
}

void identify_window(const void *owner) {
    if (modal_owner(owner)) {
        modal_ids[owner] = ImGui::GetCurrentWindow()->RootWindow->ID;
    }
}

void register_window_adaptor(const void *adaptor) {
    if (!modal_owners.empty()) {
        adaptor_parents[adaptor] = modal_owners.back();
    }
}

void forget_window_adaptor(const void *adaptor) {
    adaptor_parents.erase(adaptor);
}

void begin_window_pass() {
    adaptors.clear();
    modal_ids.clear();
}

int submitted_window_count() {
    return GImGui ? GImGui->WindowsActiveCount : 0;
}

void record_window_adaptor(const void *owner, bool imgui, bool debug_dialog, int x, int y,
                           int w, int h, int first_submission) {
    CcbTermWindow info{};
    info.id = ImHashData(&owner, sizeof(owner));
    info.x = x;
    info.y = y;
    info.w = w;
    info.h = h;
    info.blocking = debug_dialog || modal_owner(owner);
    info.accepts_input = info.blocking;
    if (info.blocking) {
        modal_ids[owner] = info.id;
    }
    const auto parent = adaptor_parents.find(owner);
    adaptors.push_back({info, parent == adaptor_parents.end() ? nullptr : parent->second,
                        imgui, first_submission, submitted_window_count()});
}

uint32_t front_imgui_root() {
    return front_root;
}

static bool clip_to_screen(CcbTermWindow &w, int cols, int rows) {
    w.clip_x = std::clamp(w.x, 0, cols);
    w.clip_y = std::clamp(w.y, 0, rows);
    w.clip_w = std::clamp(w.x + w.w, w.clip_x, cols) - w.clip_x;
    w.clip_h = std::clamp(w.y + w.h, w.clip_y, rows) - w.clip_y;
    return w.clip_w > 0 && w.clip_h > 0;
}

static void sample_cells(WindowLayer &layer, const ImTui::TScreen &scr, const BridgeState &st) {
    const auto &w = layer.window;
    const int x0 = w.clip_x, y0 = w.clip_y;
    const int x1 = x0 + w.clip_w, y1 = y0 + w.clip_h;
    layer.pixels.resize(static_cast<size_t>(w.clip_h) * w.clip_w);
    for (int y = y0; y < y1; ++y) {
        const size_t dst_row = static_cast<size_t>(y - y0) * w.clip_w;
        const size_t src_row = static_cast<size_t>(y) * static_cast<size_t>(scr.nx);
        for (int x = x0; x < x1; ++x) {
            const ImTui::TCell &tc = scr.data[src_row + static_cast<size_t>(x)];
            CcbTermCell &dst = layer.pixels[dst_row + static_cast<size_t>(x - x0)];
            if (!layer.opaque && !tc.ch && !tc.bg) {
                dst = {};
                continue;
            }
            uint32_t cp = tc.ch;
            uint8_t cw = tc.chwidth;
            if (cp <= 32 || (cw == 2 && x + 1 >= x1)) {
                cp = ' ';
                cw = 1;
            }
            if (cw == 0) {
                cw = 1;
            }
            uint32_t fg_col = (tc.fg == 0 && cp > 32) ? st.palette_rgba(7) : st.palette_rgba(tc.fg);
            uint32_t bg_col = st.palette_rgba(tc.bg);
            if (cp > 32) {
                const int fr = static_cast<int>(fg_col & 0xFFu);
                const int fg8 = static_cast<int>((fg_col >> 8) & 0xFFu);
                const int fb = static_cast<int>((fg_col >> 16) & 0xFFu);
                const int br = static_cast<int>(bg_col & 0xFFu);
                const int bg8 = static_cast<int>((bg_col >> 8) & 0xFFu);
                const int bb = static_cast<int>((bg_col >> 16) & 0xFFu);
                const int fluma = (fr * 299 + fg8 * 587 + fb * 114) / 1000;
                const int bluma = (br * 299 + bg8 * 587 + bb * 114) / 1000;
                if (bluma > 180 && fluma > 155) {
                    fg_col = st.palette_rgba(0); // crisp black text on bright white/yellow/cyan button
                } else if (bluma < 35 && fluma < 35) {
                    fg_col = st.palette_rgba(7); // prevent invisible black-on-black text
                }
            }
            dst.codepoint = cp;
            dst.fg_rgba = fg_col;
            dst.bg_rgba = bg_col;
            dst.width = cw;
            dst.flags = CCB_CELL_IMGUI; // clears CCB_CELL_TERRAIN!
            dst.reserved = 0;

            if (cw == 2 && x + 1 < x1) {
                CcbTermCell &nxt = layer.pixels[dst_row + static_cast<size_t>(x + 1 - x0)];
                nxt.codepoint = 0;
                nxt.fg_rgba = dst.fg_rgba;
                nxt.bg_rgba = dst.bg_rgba;
                nxt.width = 0;
                nxt.flags = CCB_CELL_IMGUI | CCB_CELL_CONT;
                nxt.reserved = 0;
                ++x;
            }
        }
    }
}

// Rasterize each independent root with its children against a clean TScreen.
// The normal single-root case can directly reuse ImTui's completed raster.
void capture_window_layers(const BridgeState &st) {
    if (!GImGui || GImGui->WithinFrameScope || st.work_cols <= 0 || st.work_rows <= 0) {
        return;
    }
    previous_layers.clear();
    layers.swap(previous_layers);
    front_root = 0;
    ImDrawData *draw = ImGui::GetDrawData();
    const auto *bd = ImTui::ImTui_Impl_GetBackendData();
    std::vector<ImGuiWindow *> roots;
    std::unordered_map<const ImDrawList *, ImGuiWindow *> owners;
    if (draw && bd && bd->Screen.data) {
        for (ImGuiWindow *w : GImGui->Windows) {
            if (w->Active && !w->Hidden && !w->Collapsed && !w->IsFallbackWindow &&
                w->RootWindow == w && w->Size.x > 0 && w->Size.y > 0) {
                roots.push_back(w);
            }
        }
        if (roots.size() > 1) {
            for (ImGuiWindow *w : GImGui->Windows) {
                if (w->Active && !w->Hidden && !w->IsFallbackWindow) {
                    owners.emplace(w->DrawList, w->RootWindow);
                }
            }
        }
    }

    const auto is_blocker = [](const ImGuiWindow *root) {
        return (root->Flags & ImGuiWindowFlags_Modal) ||
               std::any_of(modal_ids.begin(), modal_ids.end(),
                           [&](const auto &p) { return p.second == root->ID; });
    };
    for (ImGuiWindow *root : roots) {
        WindowLayer layer{};
        auto &w = layer.window;
        w.id = root->ID;
        w.x = static_cast<int>(std::floor(root->Pos.x));
        w.y = static_cast<int>(std::floor(root->Pos.y));
        w.w = static_cast<int>(std::round(root->Pos.x + root->Size.x)) - w.x;
        w.h = static_cast<int>(std::round(root->Pos.y + root->Size.y)) - w.y;
        if (!clip_to_screen(w, std::min(bd->Screen.nx, st.work_cols),
                           std::min(bd->Screen.ny, st.work_rows))) {
            continue;
        }
        layer.order = static_cast<int>(adaptors.size());
        w.owner_id = root->RootWindowPopupTree ? root->RootWindowPopupTree->ID : root->ID;
        for (size_t i = 0; i < adaptors.size(); ++i) {
            const auto &a = adaptors[i];
            if (root->BeginOrderWithinContext >= a.first_begin &&
                root->BeginOrderWithinContext < a.after_begin) {
                layer.order = static_cast<int>(i);
                const auto parent = modal_ids.find(a.parent_query);
                if (parent != modal_ids.end()) {
                    w.owner_id = parent->second;
                } else if (root->Flags & ImGuiWindowFlags_Tooltip) {
                    // Tooltips are separate roots but are submitted by their
                    // parent's redraw callback, on this very adaptor.
                    for (const auto &other : layers) {
                        if (other.order == layer.order && other.window.blocking) {
                            w.owner_id = other.window.id;
                        }
                    }
                }
                break;
            }
        }
        w.blocking = is_blocker(root);
        if (root->Flags & (ImGuiWindowFlags_Popup | ImGuiWindowFlags_Tooltip)) {
            // A popup may open inside several BeginChild regions. Its popup-tree
            // root can be that child rather than the dialog which owns input.
            for (const ImGuiWindow *p = root->ParentWindowInBeginStack; p;
                 p = p->ParentWindowInBeginStack) {
                if (p->RootWindow && is_blocker(p->RootWindow)) {
                    w.owner_id = p->RootWindow->ID;
                    break;
                }
            }
        }
        if (w.blocking) {
            w.owner_id = w.id;
        }
        w.accepts_input = !(root->Flags & (ImGuiWindowFlags_NoMouseInputs | ImGuiWindowFlags_Tooltip));
        std::memset(w.title, 0, sizeof(w.title));
        if (root->Name && root->Name[0] != '\0') {
            const char *sep = std::strstr(root->Name, "##");
            size_t len = sep ? static_cast<size_t>(sep - root->Name) : std::strlen(root->Name);
            if (len >= sizeof(w.title)) {
                len = sizeof(w.title) - 1;
                while (len > 0 && (static_cast<unsigned char>(root->Name[len]) & 0xC0u) == 0x80u) {
                    --len;
                }
            }
            if (len > 0) {
                std::memcpy(w.title, root->Name, len);
                w.title[len] = '\0';
            }
        }
        layer.imgui = true;
        layer.opaque = w.blocking || !(root->Flags & ImGuiWindowFlags_NoBackground);
        w.border = layer.opaque && (w.w < st.work_cols || w.h < st.work_rows);

        if (roots.size() > 1) {
            ImDrawData group;
            group.DisplayPos = draw->DisplayPos;
            group.DisplaySize = draw->DisplaySize;
            group.FramebufferScale = draw->FramebufferScale;
            for (ImDrawList *list : draw->CmdLists) {
                const auto found = owners.find(list);
                if (found != owners.end() && found->second == root) {
                    group.CmdLists.push_back(list);
                }
            }
            group.CmdListsCount = group.CmdLists.Size;
            ImTui_ImplText_RenderDrawData(&group);
        }
        const auto previous = std::find_if(previous_layers.begin(), previous_layers.end(),
                [&](const WindowLayer &old) { return old.imgui && old.window.id == w.id; });
        if (previous != previous_layers.end()) {
            layer.pixels.swap(previous->pixels);
        }
        sample_cells(layer, bd->Screen, st);
        layers.push_back(std::move(layer));
    }

    // Curses adaptors already share a back buffer. Replay their rectangles when:
    //  - above lower ImTui roots, OR
    //  - a blocking curses dialog (ModalScope), OR
    //  - any active overlay curses panel stacked above the base UI (i > 0, e.g. Shift+V, Zone Manager Y, etc.)!
    int first_window = static_cast<int>(adaptors.size());
    for (const auto &layer : layers) {
        first_window = std::min(first_window, layer.order);
    }
    for (int i = 0; i < static_cast<int>(adaptors.size()); ++i) {
        const auto &a = adaptors[i];
        const bool is_curses_overlay = (!a.imgui && i > 0 && a.window.w > 0 && a.window.h > 0);
        if (a.imgui || (!is_curses_overlay && i <= first_window && !a.window.blocking)) {
            continue;
        }
        WindowLayer layer{};
        layer.window = a.window;
        if (is_curses_overlay && !a.window.blocking) {
            layer.window.accepts_input = 1;
            layer.window.border = (a.window.w < st.work_cols || a.window.h < st.work_rows) ? 1 : 0;
        }
        const auto parent = modal_ids.find(a.parent_query);
        layer.window.owner_id = a.window.blocking || parent == modal_ids.end() ?
                                a.window.id : parent->second;
        if (clip_to_screen(layer.window, st.work_cols, st.work_rows)) {
            layer.order = i;
            layer.opaque = true;
            layers.push_back(std::move(layer));
        }
    }
    std::stable_sort(layers.begin(), layers.end(), [](const auto &a, const auto &b) {
        return a.order < b.order;
    });
    for (auto it = layers.rbegin(); it != layers.rend(); ++it) {
        if (it->imgui && !it->window.accepts_input) {
            continue; // A tooltip does not own the keyboard or the recipe preview.
        }
        front_root = it->imgui ? it->window.id : 0;
        break;
    }
}

static void blank_clipped_half(CcbTermCell &cell) {
    cell.codepoint = ' ';
    cell.width = 1;
    cell.flags &= ~CCB_CELL_CONT;
}

void composite_window_layers(BridgeState &st) {
    st.work_windows.clear();
    if (!GImGui) {
        layers.clear();
        front_root = 0;
        return;
    }
    for (const auto &layer : layers) {
        const auto &w = layer.window;
        const int x1 = w.clip_x + w.clip_w;
        const int y1 = w.clip_y + w.clip_h;
        if (x1 > st.work_cols || y1 > st.work_rows) {
            continue; // A host resize precedes the first raster in the new grid.
        }
        if (layer.opaque) {
            st.work_windows.push_back(w);
        }
        for (int y = w.clip_y; y < y1; ++y) {
            const size_t offset = static_cast<size_t>(y) * st.work_cols + w.clip_x;
            auto *dst = st.work_cells.data() + offset;
            const auto *src = layer.imgui
                ? layer.pixels.data() + static_cast<size_t>(y - w.clip_y) * w.clip_w
                : st.curses_layer.data() + offset;
            if (layer.opaque) {
                if (w.clip_x && dst[-1].width == 2) {
                    blank_clipped_half(dst[-1]);
                }
                if (x1 < st.work_cols && (dst[w.clip_w].flags & CCB_CELL_CONT)) {
                    blank_clipped_half(dst[w.clip_w]);
                }
                std::copy_n(src, w.clip_w, dst);
                if (dst[0].flags & CCB_CELL_CONT) {
                    blank_clipped_half(dst[0]);
                }
                if (dst[w.clip_w - 1].width == 2) {
                    blank_clipped_half(dst[w.clip_w - 1]);
                }
            } else {
                for (int x = 0; x < w.clip_w; ++x) {
                    if (src[x].flags & CCB_CELL_IMGUI) {
                        dst[x] = src[x];
                    }
                }
            }
        }
    }
}

} // namespace ccb_bridge
