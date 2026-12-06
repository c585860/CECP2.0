#include "bridge_state.hpp"
#include "bridge_window_layers.hpp"

#include "avatar.h"
#include "cached_options.h"
#include "cata_imgui.h"
#include "catacharset.h"
#include "cursesdef.h"
#include "game.h"
#include "input.h"
#include "input_replay.h"
#include "ui_manager.h"

#include <algorithm>
#include <chrono>
#include <iterator>
#include <stdexcept>

namespace {

std::chrono::steady_clock::time_point g_last_nonblock_publish{};

// Button release may reach the worker after the press has already closed a
// query. Keep that release out of the input context which just regained focus.
struct MousePress {
    bool held = false;
    bool rejected = false;
    uint32_t owner = 0;
};
thread_local MousePress press_owners[2];

bool discard_modal_mouse(const ccb_bridge::HostEvent &ev,
                         const std::vector<CcbTermWindow> &windows) {
    const auto blocker = std::find_if(windows.rbegin(), windows.rend(),
        [](const CcbTermWindow &w) { return w.blocking != 0; });
    const uint32_t owner = blocker == windows.rend() ? 0 : blocker->id;
    bool discard = false;
    if (owner) {
        discard = std::none_of(std::prev(blocker.base()), windows.end(), [&](const CcbTermWindow &w) {
            return w.owner_id == owner && w.accepts_input &&
                   ev.cell_x >= w.clip_x && ev.cell_x < w.clip_x + w.clip_w &&
                   ev.cell_y >= w.clip_y && ev.cell_y < w.clip_y + w.clip_h;
        });
    }
    if (ev.mouse_action >= CCB_MOUSE_LEFT_DOWN && ev.mouse_action <= CCB_MOUSE_RIGHT_UP) {
        auto &press = press_owners[ev.mouse_action >= CCB_MOUSE_RIGHT_DOWN ? 1 : 0];
        if (ev.mouse_action == CCB_MOUSE_LEFT_DOWN || ev.mouse_action == CCB_MOUSE_RIGHT_DOWN) {
            press = {true, discard, owner};
        } else {
            // Negative coordinates cancel a held button (focus loss or capture transfer).
            discard |= ev.cell_x < 0 || ev.cell_y < 0 ||
                       (press.held && (press.rejected || press.owner != owner));
            press = {};
        }
    }
    return discard;
}

input_event convert_host_event(const ccb_bridge::HostEvent &ev) {
    input_event out;
    if (ev.kind == ccb_bridge::HostEventKind::Mouse) {
        out.type = input_event_t::mouse;
        out.mouse_pos = point(ev.cell_x, ev.cell_y);
        switch (ev.mouse_action) {
            case CCB_MOUSE_LEFT_DOWN:  out.add_input(MouseInput::LeftButtonPressed); break;
            case CCB_MOUSE_LEFT_UP:    out.add_input(MouseInput::LeftButtonReleased); break;
            case CCB_MOUSE_RIGHT_DOWN: out.add_input(MouseInput::RightButtonPressed); break;
            case CCB_MOUSE_RIGHT_UP:   out.add_input(MouseInput::RightButtonReleased); break;
            case CCB_MOUSE_WHEEL_UP:   out.add_input(MouseInput::ScrollWheelUp); break;
            case CCB_MOUSE_WHEEL_DOWN: out.add_input(MouseInput::ScrollWheelDown); break;
            default:                   out.add_input(MouseInput::Move); break;
        }
        return out;
    }

    if (ev.kind == ccb_bridge::HostEventKind::ImeEdit) {
        out.type = input_event_t::keyboard_char;
        out.edit = ev.utf8_text;
        out.edit_refresh = true;
        return out;
    }

    if (ev.kind == ccb_bridge::HostEventKind::TextInput) {
        out.type = input_event_t::keyboard_char;
        out.text = ev.utf8_text;
        int k = ev.key_code;
        if (k == 0 && !ev.utf8_text.empty()) {
            const char *ptr = ev.utf8_text.c_str();
            int len = static_cast<int>(ev.utf8_text.size());
            const uint32_t cp = UTF8_getch(&ptr, &len);
            if (cp != UNKNOWN_UNICODE && cp != 0) {
                k = static_cast<int>(cp);
            }
        }
        if (k != 0) {
            out.add_input(k);
        }
        return out;
    }

    // CCB's `keyboard_char` events represent already-translated characters ('!', '@', 'A', '|', Ctrl+A..Z=1..26, KEY_BTAB)
    // and NEVER carry `keymod_t::shift/ctrl/alt` in `out.modifiers` (matching CCB's SDL keychar & curses backends).
    // Inserting `keymod_t::shift` here caused Shift+1 ('!') to become "SHIFT-!", breaking Safe Mode ('!') and all Shift bindings!
    out.type = input_event_t::keyboard_char;
    out.text = ev.utf8_text;

    int k = ev.key_code;
    if (k == 0 && !ev.utf8_text.empty()) {
        const char *ptr = ev.utf8_text.c_str();
        int len = static_cast<int>(ev.utf8_text.size());
        const uint32_t cp = UTF8_getch(&ptr, &len);
        k = (cp != UNKNOWN_UNICODE && cp != 0) ? static_cast<int>(cp) : static_cast<unsigned char>(ev.utf8_text[0]);
    }
    if (k != 0) {
        out.add_input(k);
    }
    return out;
}

} // namespace

void input_manager::pump_events() {
    auto &st = ccb_bridge::state();
    if (st.shutdown_requested.load(std::memory_order_acquire)) {
        throw ccb_bridge::ShutdownException();
    }
    std::vector<ccb_bridge::HostEvent> resizes;
    {
        std::lock_guard<std::mutex> lk(st.input_mtx);
        while (!st.input_queue.empty()) {
            const auto ev = st.input_queue.front();
            st.input_queue.pop_front();
            if (ev.kind == ccb_bridge::HostEventKind::Shutdown) {
                throw ccb_bridge::ShutdownException();
            }
            if (ev.kind == ccb_bridge::HostEventKind::Resize) {
                resizes.push_back(ev);
            }
        }
    }
    for (const auto &r : resizes) {
        ccb_bridge::apply_host_resize(r.cols, r.rows);
    }
    previously_pressed_key = 0;
}

input_event input_manager::get_input_event(const keyboard_mode /*preferred_keyboard_mode*/) {
    if (input_replay::is_replaying()) {
        const input_event replayed = input_replay::next_event();
        previously_pressed_key = replayed.get_first_input();
        return replayed;
    }
    if (test_mode) {
        throw std::runtime_error("input_manager::get_input_event called in test mode");
    }

    auto &st = ccb_bridge::state();

    // Publish latest frame before waiting; during rapid 0ms activity polls (Wait/Sleep/Craft/Auto-Move),
    // throttle snapshots to ~30Hz so long waits stay smooth, animated, and responsive.
    if (input_timeout == 0) {
        const auto now = std::chrono::steady_clock::now();
        if (now - g_last_nonblock_publish >= std::chrono::milliseconds(33)) {
            g_last_nonblock_publish = now;
            st.publish_frame();
        }
    } else {
        st.publish_frame();
    }

    while (true) {
        if (st.shutdown_requested.load(std::memory_order_acquire)) {
            throw ccb_bridge::ShutdownException();
        }

        ccb_bridge::HostEvent ev{};
        bool got_event = false;
        {
            std::unique_lock<std::mutex> lk(st.input_mtx);
            auto ready = [&]() {
                return !st.input_queue.empty() || st.shutdown_requested.load(std::memory_order_acquire);
            };
            if (input_timeout == 0) {
                // Non-blocking poll (0ms): critical for Wait ('|'), Sleep ('$'), Craft, Read, Auto-Move!
                got_event = ready();
            } else if (input_timeout > 0) {
                got_event = st.input_cv.wait_for(lk, std::chrono::milliseconds(input_timeout), ready);
            } else {
                // input_timeout < 0 (-1): block cleanly until user input or resize arrives
                st.input_cv.wait(lk, ready);
                got_event = true;
            }
            if (st.shutdown_requested.load(std::memory_order_acquire)) {
                throw ccb_bridge::ShutdownException();
            }
            if (got_event && !st.input_queue.empty()) {
                ev = std::move(st.input_queue.front());
                st.input_queue.pop_front();
            } else {
                got_event = false;
            }
        }

        if (!got_event) {
            previously_pressed_key = 0;
            input_event timeout_ev;
            timeout_ev.type = input_event_t::timeout;
            input_replay::on_record(timeout_ev);
            return timeout_ev;
        }

        if (ev.kind == ccb_bridge::HostEventKind::Shutdown) {
            throw ccb_bridge::ShutdownException();
        }
        if (ev.kind == ccb_bridge::HostEventKind::Refresh3D) {
            st.publish_frame();
            if (input_timeout == 0) {
                previously_pressed_key = 0;
                input_event timeout_ev;
                timeout_ev.type = input_event_t::timeout;
                input_replay::on_record(timeout_ev);
                return timeout_ev;
            }
            continue;
        }
        if (ev.kind == ccb_bridge::HostEventKind::InvAction) {
            ccb_bridge::execute_inv_action(ev);
            st.force_world_refresh.store(true, std::memory_order_release);
            st.force_inv_refresh.store(true, std::memory_order_release);
            ui_manager::redraw();
            st.publish_frame();
            // Immediately yield back to game::do_turn() when an action starts an activity or consumes moves!
            const bool need_turn = (g != nullptr && (static_cast<bool>(get_avatar().activity) || get_avatar().get_moves() <= 0));
            if (input_timeout == 0 || need_turn) {
                previously_pressed_key = 0;
                input_event timeout_ev;
                timeout_ev.type = input_event_t::timeout;
                input_replay::on_record(timeout_ev);
                return timeout_ev;
            }
            continue;
        }
        if (ev.kind == ccb_bridge::HostEventKind::Resize) {
            ccb_bridge::apply_host_resize(ev.cols, ev.rows);
            if (input_timeout == 0) {
                // Don't loop indefinitely on 0ms polls after handling a resize
                previously_pressed_key = 0;
                input_event timeout_ev;
                timeout_ev.type = input_event_t::timeout;
                input_replay::on_record(timeout_ev);
                return timeout_ev;
            }
            continue;
        }

        if (ev.kind == ccb_bridge::HostEventKind::Mouse && discard_modal_mouse(ev, st.work_windows)) {
            // Clear ImGui hover/press state without delivering a game action.
            if (imclient && (ev.mouse_action == CCB_MOUSE_LEFT_UP ||
                             ev.mouse_action == CCB_MOUSE_RIGHT_UP || ev.mouse_action == CCB_MOUSE_MOVE)) {
                ev.cell_x = ev.cell_y = -1;
                auto cancelled = convert_host_event(ev);
                imclient->process_input(&cancelled);
            }
            continue;
        }
        input_event rval = convert_host_event(ev);
        // A curses dialog can sit above an ImGui parent. Feeding events to
        // that parent would also activate its focused or hovered controls.
        if (imclient && ccb_bridge::front_imgui_root()) {
            imclient->process_input(&rval);
        }
        previously_pressed_key = rval.get_first_input();
        input_replay::on_record(rval);
        return rval;
    }
}

void input_manager::set_timeout(const int delay) {
    input_timeout = delay;
}
