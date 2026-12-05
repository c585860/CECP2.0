#pragma once

#include <cstdint>
#include <optional>
#include <string>
#include <vector>

struct uilist;
namespace ccb_bridge {
// All staging functions run on the CCB worker. The host only reads a completed
// snapshot matching its terminal generation, including a suspended page.
void stage_creator_body(uint32_t root, const uilist *menu, std::string body);
void stage_creator_list(uint32_t root, const uilist &menu, const std::vector<int> &filtered,
                        const std::string &category);
struct CreatorFrame {
    bool active = false;
    uint32_t dialog = 0;
    std::string page;

    bool operator!=(const CreatorFrame &other) const {
        return active != other.active || dialog != other.dialog || page != other.page;
    }
};
CreatorFrame current_creator_view(uint32_t front);
struct CreatorSession {
    explicit CreatorSession(bool enabled);
    ~CreatorSession();
};
struct CreatorCommand { std::string action; int index; int tab; uint64_t generation; };
std::optional<CreatorCommand> take_creator_command();
bool browse_creator_row(uilist &menu, int row);
void queue_creator_list_action(const uilist *menu, std::string action);
std::string take_creator_list_action(const uilist *menu);
}
