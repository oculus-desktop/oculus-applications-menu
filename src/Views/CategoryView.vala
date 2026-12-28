/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2019-2025 elementary, Inc. (https://elementary.io)
 *                         2011-2012 Giulio Collura
 */

public class Slingshot.Widgets.CategoryView : Granite.Bin {
    // How many rows are made at a time, the main loop turning in between
    private const int ROWS_AT_ONCE = 30;

    public Backend.AppSystem app_system { get; construct; }

    private Gtk.ListBox category_switcher;
    private Gtk.ListBox listbox;
    private Gtk.DragSource drag_source;
    private int rows_made = 0;
    private uint rows_idle = 0;

    public CategoryView (Backend.AppSystem app_system) {
        Object (app_system: app_system);
    }

    construct {
        hexpand = true;

        category_switcher = new Gtk.ListBox () {
            selection_mode = BROWSE,
            width_request = 120
        };
        category_switcher.set_sort_func ((Gtk.ListBoxSortFunc) category_sort_func);

        var scrolled_category = new Gtk.ScrolledWindow () {
            child = category_switcher,
            hscrollbar_policy = NEVER
        };
        scrolled_category.add_css_class (Granite.STYLE_CLASS_SIDEBAR);

        var separator = new Gtk.Separator (VERTICAL);

        listbox = new Gtk.ListBox () {
            hexpand = true,
            vexpand = true,
            selection_mode = BROWSE
        };
        listbox.set_filter_func ((Gtk.ListBoxFilterFunc) filter_function);

        var listbox_scrolled = new Gtk.ScrolledWindow () {
            child = listbox,
            hscrollbar_policy = NEVER
        };

        var container = new Gtk.Box (HORIZONTAL, 0) {
            hexpand = true
        };
        container.append (scrolled_category);
        container.append (listbox_scrolled);

        child = container;

        category_switcher.move_cursor.connect (move_cursor);

        // Methods, not closures: these are our own children's signals, and would keep us for good
        category_switcher.row_selected.connect (on_category_selected);

        listbox.move_cursor.connect (move_cursor);

        listbox.row_activated.connect (on_row_activated);

        var click_controller = new Gtk.GestureClick () {
            button = 0,
            exclusive = true
        };
        click_controller.pressed.connect (on_pressed);

        var listbox_key_controller = new Gtk.EventControllerKey ();
        listbox_key_controller.key_pressed.connect (on_key_press);
        listbox_key_controller.key_released.connect (on_key_released);

        drag_source = new Gtk.DragSource () {
            actions = COPY
        };
        drag_source.prepare.connect (on_drag_prepare);
        // Closing the menu takes the row off screen, which would end the drag, so wait until it is over
        drag_source.drag_end.connect (on_drag_end);

        listbox.add_controller (click_controller);
        listbox.add_controller (drag_source);
        listbox.add_controller (listbox_key_controller);

        var category_switcher_key_controller = new Gtk.EventControllerKey ();
        category_switcher_key_controller.key_pressed.connect (on_key_press);

        category_switcher.add_controller (category_switcher_key_controller);

        setup_sidebar ();
    }

    private void on_category_selected () {
        listbox.invalidate_filter ();
    }

    private void on_row_activated (Gtk.ListBoxRow row) {
        launch_row.begin ((AppListRow) row);
    }

    private async void launch_row (AppListRow row) {
        Idle.add (launch_row.callback);
        yield;
        row.launch ();
        Utils.dismiss_launcher (this);
    }

    private void on_pressed (Gtk.GestureClick click_controller, int n_press, double x, double y) {
        var sequence = click_controller.get_current_sequence ();
        var event = click_controller.get_last_event (sequence);
        var row = (AppListRow?) listbox.get_row_at_y ((int) y);

        if (row != null && event.triggers_context_menu ()) {
            var context_menu = open_context_menu (row.app, this);
            context_menu.halign = START;

            Utils.menu_popup_at_pointer (context_menu, x, y);

            click_controller.set_state (CLAIMED);
            click_controller.reset ();
        }
    }

    private void on_key_released (uint keyval, uint keycode, Gdk.ModifierType state) {
        var mods = state & Gtk.accelerator_get_default_mod_mask ();
        var row = (AppListRow?) listbox.get_selected_row ();
        var wanted = keyval == Gdk.Key.Menu || keyval == Gdk.Key.MenuKB
            || (keyval == Gdk.Key.F10 && mods == Gdk.ModifierType.SHIFT_MASK);
        if (row != null && wanted) {
            Utils.menu_popup_on_keypress (open_context_menu (row.app, row));
        }
    }

    private static Gtk.PopoverMenu open_context_menu (Backend.App app, Gtk.Widget parent) {
        var menu = app.get_context_menu (parent);
        menu.closed.connect (Utils.unparent_once_closed);
        return menu;
    }

    private Gdk.ContentProvider? on_drag_prepare (double x, double y) {
        var drag_item = (AppListRow) listbox.get_row_at_y ((int) y);
        if (drag_item == null) {
            return null;
        }

        drag_source.set_icon (
            Gtk.IconTheme.get_for_display (Gdk.Display.get_default ()).lookup_by_gicon (
                drag_item.app.icon,
                32,
                scale_factor,
                get_direction (),
                PRELOAD
            ), 0, 0
        );

        return new Gdk.ContentProvider.union (Utils.drag_content (File.new_for_path (drag_item.desktop_path).get_uri ()));
    }

    private void on_drag_end () {
        Utils.dismiss_launcher (this);
    }

    private static int category_sort_func (CategoryRow row1, CategoryRow row2) {
        return row1.cat_name.collate (row2.cat_name);
    }

    public void page_down () {
        category_switcher.move_cursor (DISPLAY_LINES, 1, false, true);
        focus_select_first_row ();
    }

    public void page_up () {
        category_switcher.move_cursor (DISPLAY_LINES, -1, false, true);
        focus_select_first_row ();
    }

    private void focus_select_first_row () {
        unowned Gtk.ListBoxRow? first_row = listbox.get_row_at_index (0);
        if (first_row != null) {
            first_row.grab_focus ();
            listbox.select_row (first_row);
        }
    }

    public void setup_sidebar () {
        CategoryRow? old_selected = (CategoryRow) category_switcher.get_selected_row ();

        category_switcher.remove_all ();
        listbox.remove_all ();

        // Fill the sidebar
        unowned Gtk.ListBoxRow? new_selected = null;
        foreach (string cat_name in app_system.apps.keys) {
            if (cat_name == "switchboard") {
                continue;
            }

            var row = new CategoryRow (cat_name);
            category_switcher.append (row);
            if (old_selected != null && old_selected.cat_name == cat_name) {
                new_selected = row;
            }
        }

        category_switcher.select_row (new_selected ?? category_switcher.get_row_at_index (0));

        if (rows_idle != 0) {
            Source.remove (rows_idle);
            rows_idle = 0;
        }

        rows_made = 0;
        if (make_rows ()) {
            rows_idle = Idle.add (make_rows);
        }
    }

    // Returns whether there are more to make
    private bool make_rows () {
        var apps = app_system.get_apps_by_name ();
        var end = int.min (rows_made + ROWS_AT_ONCE, apps.size);
        while (rows_made < end) {
            listbox.append (new AppListRow (apps[rows_made++]));
        }

        if (rows_made < apps.size) {
            return Source.CONTINUE;
        }

        rows_idle = 0;
        return Source.REMOVE;
    }

    [CCode (instance_pos = -1)]
    private bool filter_function (AppListRow row) {
        unowned CategoryRow category_row = (CategoryRow) category_switcher.get_selected_row ();
        if (category_row != null) {
            foreach (Backend.App app in app_system.apps[category_row.cat_name]) {
                if (row.app_id == app.desktop_id) {
                    return true;
                }
            }
        }

        return false;
    }

    private bool on_key_press (uint keyval, uint keycode, Gdk.ModifierType state) {
        switch (keyval) {
            case Gdk.Key.Page_Up:
            case Gdk.Key.KP_Page_Up:
                page_up ();
                return Gdk.EVENT_STOP;
            case Gdk.Key.Page_Down:
            case Gdk.Key.KP_Page_Down:
                page_down ();
                return Gdk.EVENT_STOP;
            case Gdk.Key.Home:
                category_switcher.move_cursor (PAGES, -1, false, true);
                focus_select_first_row ();
                return Gdk.EVENT_STOP;
            case Gdk.Key.End:
                category_switcher.move_cursor (PAGES, 1, false, true);
                focus_select_first_row ();
                return Gdk.EVENT_STOP;
            case Gdk.Key.KP_Up:
            case Gdk.Key.Up:
                if (state == Gdk.ModifierType.SHIFT_MASK) {
                    page_up ();
                    return Gdk.EVENT_STOP;
                }

                break;
            case Gdk.Key.KP_Down:
            case Gdk.Key.Down:
                if (state == Gdk.ModifierType.SHIFT_MASK) {
                    page_down ();
                    return Gdk.EVENT_STOP;
                }
                break;
        }

        return Gdk.EVENT_PROPAGATE;
    }

    private void move_cursor (Gtk.ListBox list_box, Gtk.MovementStep step, int count, bool extend, bool modify) {
        unowned var selected = list_box.get_selected_row ();
        if (step != DISPLAY_LINES || selected == null) {
            return;
        }

        // Move up to the searchbar
        if (selected == list_box.get_row_at_index (0) && count == -1) {
            move_focus (TAB_BACKWARD);
            return;
        }
    }

    private class CategoryRow : Gtk.ListBoxRow {
        public string cat_name { get; construct; }

        public CategoryRow (string cat_name) {
            Object (cat_name: cat_name);
        }

        construct {
            var label = new Gtk.Label (cat_name) {
                halign = START,
                margin_start = 3
            };

            child = label;
        }
    }
}
