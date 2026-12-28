/*
 * Copyright 2011-2019 elementary, Inc. (https://elementary.io)
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public
 * License as published by the Free Software Foundation; either
 * version 2 of the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
 * General Public License for more details.
 *
 * You should have received a copy of the GNU General Public
 * License along with this program; if not, write to the
 * Free Software Foundation, Inc., 51 Franklin Street, Fifth Floor,
 * Boston, MA 02110-1301 USA.
 *
 * Authored by: Corentin Noël <corentin@elementary.io>
 *              Giulio Collura
 */

// The first entries of ResultType enum must match those of Synapse.MatchType so that a cast from
// Synapse.MatchType to ResultType is valid.
public enum Slingshot.Widgets.ResultType {
    UNKNOWN = 0,
    TEXT,
    CALCULATION,
    APPLICATION,
    BOOKMARK,
    GENERIC_URI,
    ACTION,
    SEARCH,
    APP_ACTIONS, // Extra entries from here
    CONTACT,
    INTERNET,
    SETTINGS,
    LINK,
    WINDOW;

    public unowned string to_string () {
        switch (this) {
            case TEXT:
                return _("Text");
            case CALCULATION:
                return _("Calculation");
            case APPLICATION:
                return _("Applications");
            case GENERIC_URI:
                return _("Files");
            case LINK:
            case ACTION:
                return _("Actions");
            case SEARCH:
                return _("Search");
            case CONTACT:
                return _("Contacts");
            case INTERNET:
                return _("Internet");
            case SETTINGS:
                return _("Settings");
            case WINDOW:
                return _("Open Windows");
            case APP_ACTIONS:
                return _("Application Actions");
            case BOOKMARK:
                return _("Bookmarks");
            default:
                return _("Other");
        }
    }
}

public class Slingshot.Widgets.SearchView : Granite.Bin {

    const int MAX_RESULTS = 10;

    public signal void start_search (Synapse.SearchMatch search_match, Synapse.Match? target);

    private Granite.Placeholder alert_view;
    private Gtk.ListBox list_box;
    private Gtk.DragSource drag_source;
    Gee.HashMap<ResultType, uint> limitator;

    construct {
        alert_view = new Granite.Placeholder ("") {
            icon = new ThemedIcon ("edit-find-symbolic"),
            description = _("Try changing search terms.")
        };

        // list box
        limitator = new Gee.HashMap<ResultType, uint> ();

        list_box = new Gtk.ListBox () {
            activate_on_single_click = true,
            selection_mode = BROWSE
        };
        // A method or a static function each time: a closure here would keep the view for good
        list_box.set_sort_func (update_sort);
        list_box.set_header_func (update_header);
        list_box.set_placeholder (alert_view);

        var scrolled_window = new Gtk.ScrolledWindow () {
            child = list_box,
            hscrollbar_policy = NEVER
        };

        child = scrolled_window;

        drag_source = new Gtk.DragSource () {
            actions = COPY
        };
        drag_source.prepare.connect (on_drag_prepare);

        // Closing the menu takes the row off screen, which would end the drag, so wait until it is over
        drag_source.drag_end.connect (dismiss);

        list_box.move_cursor.connect (move_cursor);

        list_box.row_activated.connect (on_row_activated);

        var click_controller = new Gtk.GestureClick () {
            button = 0,
            exclusive = true
        };
        click_controller.pressed.connect (on_pressed);

        var menu_key_controller = new Gtk.EventControllerKey ();
        menu_key_controller.key_released.connect (on_key_released);

        list_box.add_controller (click_controller);
        list_box.add_controller (drag_source);
        list_box.add_controller (menu_key_controller);
    }

    private void dismiss () {
        Utils.dismiss_launcher (this);
    }

    private Gdk.ContentProvider? on_drag_prepare (double x, double y) {
        var drag_item = (Slingshot.Widgets.SearchItem) list_box.get_row_at_y ((int) y);
        if (drag_item == null) {
            return null;
        }

        drag_source.set_icon (
            Gtk.IconTheme.get_for_display (Gdk.Display.get_default ()).lookup_by_gicon (
                RasterIcon.of (drag_item.image),
                32,
                scale_factor,
                get_direction (),
                PRELOAD
            ), 0, 0
        );

        return new Gdk.ContentProvider.union (Utils.drag_content (drag_item.app_uri));
    }

    private void on_row_activated (Gtk.ListBoxRow row) {
        activate_item.begin ((SearchItem) row);
    }

    private async void activate_item (SearchItem search_item) {
        Idle.add (activate_item.callback);
        yield;
        switch (search_item.result_type) {
            case ResultType.WINDOW:
            case ResultType.APP_ACTIONS:
            case ResultType.LINK:
            case ResultType.SETTINGS:
            case ResultType.BOOKMARK:
            case ResultType.GENERIC_URI:
            case ResultType.CALCULATION:
            case ResultType.TEXT:
                search_item.app.match.execute (null);
                break;
            default:
                search_item.app.launch ();
                break;
        }

        dismiss ();
    }

    private void on_pressed (Gtk.GestureClick click_controller, int n_press, double x, double y) {
        var search_item = (SearchItem) list_box.get_selected_row ();

        var sequence = click_controller.get_current_sequence ();
        var event = click_controller.get_last_event (sequence);

        if (search_item != null && event.triggers_context_menu ()) {
            var context_menu = open_context_menu (search_item);
            if (context_menu != null) {
                Utils.menu_popup_at_pointer (context_menu, x, y);
            }

            click_controller.set_state (CLAIMED);
            click_controller.reset ();
        }
    }

    private void on_key_released (uint keyval, uint keycode, Gdk.ModifierType state) {
        var search_item = (SearchItem) list_box.get_selected_row ();

        var mods = state & Gtk.accelerator_get_default_mod_mask ();
        var wanted = keyval == Gdk.Key.Menu || keyval == Gdk.Key.MenuKB
            || (keyval == Gdk.Key.F10 && mods == Gdk.ModifierType.SHIFT_MASK);
        if (search_item != null && wanted) {
            var context_menu = open_context_menu (search_item);
            if (context_menu != null) {
                Utils.menu_popup_on_keypress (context_menu);
            }
        }
    }

    private static Gtk.Popover? open_context_menu (SearchItem item) {
        var menu = item.create_context_menu ();
        if (menu != null) {
            menu.closed.connect (Utils.unparent_once_closed);
        }

        return menu;
    }

    private void on_start_search (Synapse.SearchMatch search_match, Synapse.Match? target) {
        start_search (search_match, target);
    }

    private void on_launched (Backend.App app) {
        dismiss ();
    }

    private void move_cursor (Gtk.MovementStep step, int count) {
        unowned var selected = list_box.get_selected_row ();
        if (step != DISPLAY_LINES || selected == null) {
            return;
        }

        // Move up to the searchbar
        if (selected == list_box.get_row_at_index (0) && count == -1) {
            move_focus (TAB_BACKWARD);
            return;
        }

        // Wrap to the searchbar
        if (list_box.get_row_at_index (selected.get_index () + count) == null) {
            list_box.select_row (list_box.get_row_at_index (0));
            move_focus (TAB_FORWARD);
        }
    }

    public void set_results (Gee.List<Synapse.Match> matches, string search_term) {
        clear ();
        if (matches.size > 0) {
            foreach (var match in matches) {
                Backend.App app = new Backend.App.from_synapse_match (match);
                ResultType result_type = (ResultType) match.match_type;
                if (match is Synapse.DesktopFilePlugin.ActionMatch) {
                    result_type = ResultType.APP_ACTIONS;
                } else if (match is Synapse.WindowsPlugin.WindowMatch) {
                    result_type = ResultType.WINDOW;
                } else if (match is Synapse.SwitchboardObject) {
                    result_type = ResultType.SETTINGS;
                } else if (match is Synapse.LinkPlugin.Result) {
                    result_type = ResultType.INTERNET;
                } else if (match is Synapse.FileBookmarkPlugin.Result) {
                    result_type = ResultType.BOOKMARK;
                }

                if (result_type == ResultType.UNKNOWN) {
                    var actions = Backend.SynapseSearch.find_actions_for_match (match);
                    foreach (var action in actions) {
                        app = new Backend.App.from_synapse_match (action, match);
                        create_item (app, search_term, (ResultType) app.match.match_type);
                    }

                    continue;
                }

                create_item (app, search_term, result_type);
            }

        } else {
            alert_view.title = _("No Results for “%s”").printf (search_term);
        }


        weak Gtk.ListBoxRow? first = list_box.get_row_at_index (0);
        if (first != null) {
            list_box.select_row (first);
        }
    }

    private void create_item (Backend.App app, string search_term, ResultType result_type) {
        if (limitator.has_key (result_type)) {
            var amount = limitator.get (result_type);
            if (amount >= MAX_RESULTS) {
                return;
            } else {
                limitator.set (result_type, amount + 1);
            }
        } else {
            limitator.set (result_type, 1);
        }

        var search_item = new SearchItem (app, search_term, result_type);
        app.start_search.connect (on_start_search);

        app.launched.connect (on_launched);

        list_box.append (search_item);
    }

    public void clear () {
        limitator.clear ();
        list_box.remove_all ();
    }

    public void activate_selection () {
        var selection = list_box.get_selected_row ();
        if (selection != null) {
            list_box.row_activated (selection);
        }
    }

    private static int update_sort (Gtk.ListBoxRow row1, Gtk.ListBoxRow row2) {
        var item1 = row1 as SearchItem;
        var item2 = row2 as SearchItem;
        if (item1.result_type != item2.result_type) {
            // Open windows come first: they are what you most likely mean
            if (item1.result_type == ResultType.WINDOW) {
                return -1;
            } else if (item2.result_type == ResultType.WINDOW) {
                return 1;
            }

            return item1.result_type - item2.result_type;
        }

        return 0;
    }

    private static void update_header (Gtk.ListBoxRow list_row, Gtk.ListBoxRow? list_before) {
        var row = (SearchItem) list_row;
        var before = (SearchItem?) list_before;
        if (before != null && before.result_type == row.result_type) {
            row.set_header (null);
            return;
        }

        var header = new Granite.HeaderLabel (row.result_type.to_string ());

        row.set_header (header);
    }
}
