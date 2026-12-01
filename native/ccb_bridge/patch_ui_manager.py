"""Capture CCB's actual redraw order, including retained curses adaptors."""
import sys
from pathlib import Path

source, output = map(Path, sys.argv[1:])
text = source.read_text(encoding="utf-8")


def insert_once(anchor, replacement):
    global text
    if text.count(anchor) != 1:
        raise ValueError(f"Could not locate UI stack hook in {source}: {anchor}")
    text = text.replace(anchor, replacement, 1)


anchor = '#include "ui_manager.h"'
insert_once(anchor, anchor + '\n#include "bridge_window_layers.hpp"')
anchor = '    ui_stack.emplace_back( *this );'
if text.count(anchor) != 3:
    raise ValueError(f"Could not locate the three adaptor constructors in {source}")
text = text.replace(anchor, anchor + '\n    ccb_bridge::register_window_adaptor( this );')
anchor = 'ui_adaptor::~ui_adaptor()\n{'
insert_once(anchor, anchor + '\n    ccb_bridge::forget_window_adaptor( this );')
anchor = '        // Redraw invalidated UIs.'
insert_once(anchor, '''        ccb_bridge::begin_window_pass();
        const auto record_adaptor = [](const ui_adaptor &ui, int first_submission) {
            const auto &r = ui.dimensions;
            ccb_bridge::record_window_adaptor( &ui, ui.is_imgui, ui.is_debug_message_ui,
                    r.p_min.x, r.p_min.y, r.p_max.x - r.p_min.x, r.p_max.y - r.p_min.y,
                    first_submission );
        };
''' + anchor)
anchor = '                ui.is_on_top = it == top_ui;'
insert_once(anchor, anchor + '\n                const int first_submission = ccb_bridge::submitted_window_count();')
anchor = '''                }
            }
            if( !restart_redrawing && cursor_pos.has_value() )'''
insert_once(anchor, '''                }
                record_adaptor( ui, first_submission );
            }
            if( !restart_redrawing && cursor_pos.has_value() )''')
anchor = '''        }
    } while( restart_redrawing );'''
insert_once(anchor, '''        } else if( !restart_redrawing ) {
            for( auto it = first_enabled; it != ui_stack_orig->end(); ++it ) {
                record_adaptor( it->get(), ccb_bridge::submitted_window_count() );
            }
        }
    } while( restart_redrawing );''')
if not output.exists() or output.read_text(encoding="utf-8") != text:
    output.write_text(text, encoding="utf-8")
