// Loaded only by the desktop creator adapter. Keep semantic detail text before
// it is wrapped into terminal cells. Native dialogs and screen readers still
// receive the same ImGui draw calls.
namespace {
using creator_line = std::array<std::string, 3>; // kind, label/text, value/action
std::vector<creator_line> creator_lines;
bool collecting_creator_detail = false;
std::string creator_title;
int creator_scroll_steps = 0;
std::map<std::string, std::vector<std::string>> creator_summary_fields;
std::vector<std::pair<std::string, int>> creator_summary_skills;
const char *summary_field = nullptr;

// Capture the same localized values the native summary renders, after the
// game has applied profession/background bonuses and starting-world rules.
struct creator_summary_field {
    const char *previous = summary_field;
    explicit creator_summary_field( const char *key ) {
        if( collecting_creator_detail && cc_uistate.selected_tab == CHARCREATOR_SUMMARY ) summary_field = key;
    }
    ~creator_summary_field() { summary_field = previous; }
};

void creator_line_text( const std::string &s, nc_color color )
{
    if( !collecting_creator_detail || s.empty() ) return;
    const char *kind = color == c_cyan || color == c_light_cyan ? "accent" :
                       color == c_red || color == c_light_red ? "warning" :
                       color == c_green || color == c_light_green ? "green" : "text";
    const auto plain = remove_color_tags( s );
    creator_lines.push_back( { kind, plain, "" } );
    if( summary_field ) creator_summary_fields[summary_field].push_back( plain );
}

void creator_native_text( const std::string &s, const nc_color &color, float width = 0.0f )
{
    creator_line_text( s, color );
    cataimgui::draw_colored_text( s, color, width );
}

void creator_native_text( const std::string &s, float width = 0.0f )
{
    creator_line_text( s, c_light_gray );
    cataimgui::draw_colored_text( s, width );
}

// Emit a structured group once while preserving native drawing underneath.
struct creator_detail_group {
    bool previous;
    creator_detail_group( const char *kind, const std::string &label, const std::string &value ) :
        previous( collecting_creator_detail ) {
        if( previous ) creator_lines.push_back( { kind, remove_color_tags( label ), remove_color_tags( value ) } );
        collecting_creator_detail = false;
    }
    ~creator_detail_group() { collecting_creator_detail = previous; }
};
}
