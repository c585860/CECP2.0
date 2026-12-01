#include "bridge_state.hpp"
#include "bridge_craft_preview.hpp"
#include "bridge_window_layers.hpp"

#include "cata_imgui.h"
#include "cursesdef.h"
#include "input.h"
#include "output.h"

#include "imtui/imtui.h"
#include "imtui/imtui-impl-ncurses.h"
#include "imgui/imgui.h"
#include "imgui/imgui_internal.h"

#include <chrono>
#include <utility>
#include <vector>

namespace {

std::chrono::steady_clock::time_point g_last_imgui_frame = std::chrono::steady_clock::now();

ImGuiKey ccb_special_key_to_imgui(int c) {
    switch (c) {
        case KEY_DOWN:      return ImGuiKey_DownArrow;
        case KEY_UP:        return ImGuiKey_UpArrow;
        case KEY_LEFT:      return ImGuiKey_LeftArrow;
        case KEY_RIGHT:     return ImGuiKey_RightArrow;
        case KEY_HOME:      return ImGuiKey_Home;
        case KEY_END:       return ImGuiKey_End;
        case KEY_BACKSPACE: return ImGuiKey_Backspace;
        case 8:             return ImGuiKey_Backspace;
        case 127:           return ImGuiKey_Backspace;
        case KEY_DC:        return ImGuiKey_Delete;
        case KEY_PPAGE:     return ImGuiKey_PageUp;
        case KEY_NPAGE:     return ImGuiKey_PageDown;
        case KEY_ENTER:     return ImGuiKey_Enter;
        case '\n':          return ImGuiKey_Enter;
        case '\r':          return ImGuiKey_Enter;
        case '\t':          return ImGuiKey_Tab;
        case KEY_ESCAPE:    return ImGuiKey_Escape;
        default: break;
    }
    if (c >= KEY_F(1) && c <= KEY_F(12)) {
        return static_cast<ImGuiKey>(ImGuiKey_F1 + (c - KEY_F(1)));
    }
    return ImGuiKey_None;
}

} // namespace

void ImTui_ImplNcurses_Init(float /*fps_active*/, float /*fps_idle*/) {
    if (ImGui::GetIO().BackendPlatformUserData == nullptr) {
        ImGui::GetIO().BackendPlatformUserData = new ImTui::ImplImtui_Data();
    }
    ImGui::GetIO().DisplaySize = ImVec2(static_cast<float>(get_window_width()),
                                        static_cast<float>(get_window_height()));
    ImGui::GetIO().KeyRepeatDelay = 0.05f;
    ImGui::GetIO().KeyRepeatRate = 0.05f;
    g_last_imgui_frame = std::chrono::steady_clock::now();
}

void ImTui_ImplNcurses_Shutdown() {
    // ImTui_ImplText_Shutdown owns freeing ImplImtui_Data
    ccb_bridge::reset_window_layers();
}

bool ImTui_ImplNcurses_NewFrame(std::vector<std::pair<int, ImTui::mouse_event>> key_events) {
    ImGuiIO &io = ImGui::GetIO();
    io.DisplaySize = ImVec2(static_cast<float>(get_window_width()),
                            static_cast<float>(get_window_height()));

    const auto now = std::chrono::steady_clock::now();
    float dt = std::chrono::duration<float>(now - g_last_imgui_frame).count();
    g_last_imgui_frame = now;
    if (dt <= 0.0f || dt > 0.25f) {
        dt = 1.0f / 60.0f;
    }
    io.DeltaTime = dt;

    // Release one-shot keys from previous tick
    for (int k = static_cast<int>(ImGuiKey_NamedKey_BEGIN); k < static_cast<int>(ImGuiKey_NamedKey_END); ++k) {
        const ImGuiKey key = static_cast<ImGuiKey>(k);
        if (!ImGui::IsAliasKey(key) && ImGui::IsKeyDown(key)) {
            io.AddKeyEvent(key, false);
        }
    }

    bool had_input = false;
    for (const auto &ev : key_events) {
        const int c = ev.first;
        // KEY_MOUSE defined as 0x199 in cata_imgui.cpp under HEADLESS
        if (c == 0x199) {
            io.AddMousePosEvent(static_cast<float>(ev.second.x), static_cast<float>(ev.second.y));
            const unsigned long b = ev.second.bstate;
            if (b & 0x0002) io.AddMouseButtonEvent(0, true);
            if (b & 0x0001) io.AddMouseButtonEvent(0, false);
            if (b & 0x0800) io.AddMouseButtonEvent(1, true);
            if (b & 0x0400) io.AddMouseButtonEvent(1, false);
            if (b & (BUTTON4_PRESSED | BUTTON5_PRESSED)) {
                if (ccb_bridge::craft_preview_staging.owner_window != 0) {
                    // A CCB detail dialog is a separate root, not an ImGui modal.
                    // Keep a notch out of the picker beneath it, even at its edges.
                    ImGuiWindow *hovered = nullptr;
                    ImGui::FindHoveredWindowEx(ImVec2(ev.second.x, ev.second.y), false, &hovered, nullptr);
                    if (!hovered || hovered->RootWindow->ID != ccb_bridge::front_imgui_root()) {
                        continue;
                    }
                    // Mouse notches belong to the pane under this event. Touchpad
                    // momentum locking could otherwise reuse the previous pane.
                    GImGui->WheelingWindowReleaseTimer = 0.0f;
                }
                io.AddMouseWheelEvent(0.0f, (b & BUTTON4_PRESSED) ? 1.0f : -1.0f);
            }
            had_input = true;
            continue;
        }
        const ImGuiKey special = ccb_special_key_to_imgui(c);
        if (special != ImGuiKey_None) {
            io.AddKeyEvent(special, true);
            if (c == KEY_BTAB) {
                io.AddKeyEvent(ImGuiKey_LeftShift, true);
                io.AddKeyEvent(ImGuiKey_Tab, true);
            }
            had_input = true;
        } else if (c >= 32) {
            io.AddInputCharacter(static_cast<unsigned int>(c));
            had_input = true;
        }
    }
    return had_input;
}

void ImTui_ImplNcurses_DrawScreen(bool /*active*/) {
    auto &st = ccb_bridge::state();
    ccb_bridge::capture_window_layers(st);
    st.publish_frame();
}

void ImTui_ImplNcurses_UploadColorPair(short /*p*/, short /*f*/, short /*b*/) {}
void ImTui_ImplNcurses_SetAllocedPairCount(short /*p*/) {}

bool ImTui_ImplNcurses_ProcessEvent() {
    return true;
}
