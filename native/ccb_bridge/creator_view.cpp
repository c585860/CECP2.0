#include "creator_view.hpp"
#include "bridge_state.hpp"
#include "uilist.h"
#include "json.h"
#include "output.h"
#include <cstring>
#include <sstream>
#include <unordered_set>
#include <utility>

namespace ccb_bridge {
namespace {
uint32_t page_root = 0, list_root = 0;
bool session_active = false;
std::unordered_set<uint32_t> creator_list_roots;
const uilist *page_menu = nullptr, *list_menu = nullptr;
std::string page_json, list_json;
std::deque<CreatorCommand> pending;
const uilist *input_menu = nullptr;
std::string list_action;
struct Row {
    int index;
    std::string text, note;
    bool applied, enabled;
};
std::vector<Row> cached_rows;
std::string cached_filter, cached_category;
size_t cached_total = 0;
}

void stage_creator_body(uint32_t root, const uilist *menu, std::string body) {
    page_root = root;
    page_menu = menu;
    page_json = std::move(body);
}

void stage_creator_list(uint32_t root, const uilist &menu, const std::vector<int> &filtered,
                        const std::string &category) {
    list_root = root;
    creator_list_roots.insert(root);
    bool changed = list_menu != &menu || cached_rows.size() != filtered.size() ||
                   cached_total != menu.entries.size() || cached_filter != menu.filter || cached_category != category;
    for (size_t i = 0; !changed && i < filtered.size(); ++i) {
        const auto &prev = cached_rows[i];
        const auto &e = menu.entries[filtered[i]];
        changed = prev.index != filtered[i] || prev.text != e.txt || prev.note != e.ctxt ||
                  prev.applied != !e.extratxt.txt.empty() || prev.enabled != e.enabled;
    }
    if (!changed) return;
    list_menu = &menu;
    cached_total = menu.entries.size();
    cached_filter = menu.filter;
    cached_category = category;
    cached_rows.clear();
    cached_rows.reserve(filtered.size());
    std::ostringstream stream;
    JsonOut out(stream);
    out.start_object();
    out.member("total", menu.entries.size());
    out.member("category", category);
    out.member("filter", menu.filter);
    out.member("rows");
    out.start_array();
    for (int index : filtered) {
        const auto &entry = menu.entries[index];
        cached_rows.push_back({index, entry.txt, entry.ctxt, !entry.extratxt.txt.empty(), entry.enabled});
        out.start_array();
        out.write(index);
        out.write(remove_color_tags(entry.txt));
        out.write(!entry.extratxt.txt.empty());
        out.write(entry.enabled);
        out.write(remove_color_tags(entry.ctxt));
        out.end_array();
    }
    out.end_array();
    out.end_object();
    list_json = stream.str();
}

CreatorFrame current_creator_view(uint32_t front) {
    if (!session_active) return {};
    if (page_root && (front == page_root || (page_menu && front == list_root)) &&
        (!page_menu || page_menu == list_menu)) {
        return {true, 0, "[" + page_json + "," + (page_menu ? list_json : "{}") + "]"};
    }
    // During a tab change ImGui can submit the outgoing list and the incoming
    // page on different frames. Only a separate window may cover the last page.
    const auto dialog = page_root && front != page_root && !creator_list_roots.count(front) ? front : 0;
    return {true, dialog, {}};
}

CreatorSession::CreatorSession(bool enabled) { session_active = enabled; }

CreatorSession::~CreatorSession() {
    session_active = false;
    creator_list_roots.clear();
    page_root = list_root = 0;
    page_menu = list_menu = nullptr;
    page_json.clear();
    list_json.clear();
    input_menu = nullptr;
    list_action.clear();
    std::lock_guard<std::mutex> lock(state().snap_mtx);
    pending.clear();
}

void queue_creator_list_action(const uilist *menu, std::string action) {
    input_menu = menu;
    list_action = std::move(action);
}

std::string take_creator_list_action(const uilist *menu) {
    if (input_menu != menu) return {};
    input_menu = nullptr;
    return std::exchange(list_action, {});
}

std::optional<CreatorCommand> take_creator_command() {
    std::lock_guard<std::mutex> lock(state().snap_mtx);
    while (!pending.empty()) {
        auto cmd = std::move(pending.front());
        pending.pop_front();
        if (cmd.generation == state().published_term.header.generation) return cmd;
    }
    return std::nullopt;
}

bool browse_creator_row(uilist &menu, int row) {
    if (&menu != list_menu || row < 0 || static_cast<size_t>(row) >= cached_rows.size()) return false;
    const int index = cached_rows[row].index;
    if (index < 0 || static_cast<size_t>(index) >= menu.entries.size()) return false;
    if (!menu.entries[index].enabled && !menu.hilight_disabled) return false;
    // Native scrolling may skip disabled rows. Only the clicked entry may be activated.
    menu.scrollby(uilist::scroll_amount::abs(row));
    return menu.selected == index;
}

extern "C" CCB_API int ccb_copy_creator_v2(uint64_t gen, char *dst, int capacity, int *active, uint32_t *dialog) {
    auto &st = state();
    std::lock_guard<std::mutex> lock(st.snap_mtx);
    if (gen != st.published_term.header.generation) return -1;
    if (active) *active = st.published_creator.active;
    if (dialog) *dialog = st.published_creator.dialog;
    const auto &s = st.published_creator.page;
    if (s.empty()) return 0;
    const int required = static_cast<int>(s.size() + 1);
    if (dst && capacity >= required) std::memcpy(dst, s.c_str(), required);
    return required;
}

extern "C" CCB_API int ccb_copy_creator_v1(uint64_t gen, char *dst, int capacity) {
    const int size = ccb_copy_creator_v2(gen, dst, capacity, nullptr, nullptr);
    return size < 0 ? 0 : size;
}

extern "C" CCB_API void ccb_creator_action_v1(uint64_t gen, int tab, const char *action, int index) {
    auto &st = state();
    std::lock_guard<std::mutex> lock(st.snap_mtx);
    if (gen == st.published_term.header.generation && !st.published_creator.page.empty() && action) {
        pending.push_back({action, index, tab, gen});
    }
}
}
