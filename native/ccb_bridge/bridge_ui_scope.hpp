#pragma once

#include <algorithm>
#include <cmath>

// Records which uilist instance is currently being queried so the generated
// uilist bridge can give one specific menu its own geometry without matching
// translated titles or entry text.
//
// Both bridge patches are compiled into ccb_bridge.dll and run on the CCB
// worker thread, so a thread-local scope is enough.

namespace ccb_bridge {

enum class UiScopeKind : int {
    None = 0,
    MainMenu = 1,
};

struct UiScopeState {
    const void *instance = nullptr;
    UiScopeKind kind = UiScopeKind::None;
};

inline thread_local UiScopeState ui_scope_state;

class UilistScope {
    public:
        UilistScope( const void *instance, const UiScopeKind kind ) : previous_( ui_scope_state ) {
            if( instance != nullptr ) {
                ui_scope_state.instance = instance;
                ui_scope_state.kind = kind;
            }
        }

        ~UilistScope() {
            ui_scope_state = previous_;
        }

        UilistScope( const UilistScope & ) = delete;
        UilistScope &operator=( const UilistScope & ) = delete;

    private:
        UiScopeState previous_;
};

// True when `instance` is the uilist currently inside a matching scope.
inline bool uilist_scope_matches( const void *instance, const UiScopeKind kind ) {
    return instance != nullptr && ui_scope_state.instance == instance &&
           ui_scope_state.kind == kind;
}

// Card that surrounds this menu's content: two half-width cells on the left and
// on the right, one line above the title and one below the last entry.
constexpr int UI_SCOPE_SIDE_PADDING = 2;
constexpr int UI_SCOPE_LINE_PADDING = 1;

inline float main_menu_extra_x( float cell_width, float window_padding ) {
    // ImTui already leaves a rounded cell between the window edge and its work area.
    return std::max( 0.0f, UI_SCOPE_SIDE_PADDING * cell_width - std::ceil( window_padding ) );
}

} // namespace ccb_bridge
