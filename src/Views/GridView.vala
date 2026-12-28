/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2019-2025 elementary, Inc. (https://elementary.io)
 *                         2011-2012 Giulio Collura
 */

public class Slingshot.Widgets.Grid : Gtk.Box {
    // The popover's layout; the Home Screen sets these to fit its monitor before populating
    public int rows { get; set; default = 3; }
    public int columns { get; set; default = 5; }
    public int icon_size { get; set; default = 64; }
    public int side_margin { get; set; default = 12; }

    private Adw.Carousel paginator;

    private uint _focused_column = 1;
    public uint focused_column {
        set {
            var target_column = value.clamp (1, this.columns);
            var target = get_widget_at (target_column, _focused_row);
            if (target != null && target is Gtk.Button) {
                _focused_column = target_column;
                target.grab_focus ();
            }
        }

        get {
            return _focused_column;
        }
    }

    private uint _focused_row = 1;
    public uint focused_row {
        set {
            var target_row = value.clamp (1, this.rows);
            var target = get_widget_at (_focused_column, target_row);
            if (target != null && target is Gtk.Button) {
                _focused_row = target_row;
                target.grab_focus ();
            }
        }

        get {
            return _focused_row;
        }
    }

    // The pages still to be filled: one is built at once, the rest as the main loop has time
    private TileFactory? factory = null;
    private uint tile_count = 0;
    private int page_tiles = 0;
    private bool[] filled = {};
    private uint fill_idle = 0;

    construct {
        paginator = new Adw.Carousel () {
            hexpand = true,
            vexpand = true
        };

        var page_switcher = new Widgets.Switcher () {
            carousel = paginator,
            halign = CENTER
        };

        orientation = VERTICAL;
        spacing = 24;
        margin_bottom = 12;
        append (paginator);
        append (page_switcher);

        can_focus = true;

        var focus_controller = new Gtk.EventControllerFocus ();
        focus_controller.enter.connect (refocus);
        focus_controller.leave.connect (on_focus_left);
        add_controller (focus_controller);

        paginator.page_changed.connect (on_page_changed);
    }

    private void on_focus_left () {
        _focused_column = 1;
        _focused_row = 1;
    }

    private void on_page_changed (uint page) {
        fill ((int) page);
        if (paginator.get_position () == 0 && _focused_column == 1) {
            return;
        }

        refocus ();
    }

    /** Makes the button for one place in the grid. */
    public delegate Gtk.Button TileFactory (uint index);

    /** Whether dragging with the mouse turns pages, which gets in the way of dragging the icons. */
    public bool allow_mouse_drag {
        set {
            paginator.allow_mouse_drag = value;
        }
    }

    public int page_count {
        get { return (int) paginator.n_pages; }
    }

    public int current_page {
        get { return (int) Math.round (paginator.get_position ()); }
    }

    public void populate (Backend.AppSystem app_system) {
        var apps = app_system.get_apps_by_name ();
        var list = new Gee.ArrayList<Backend.App> ();
        list.add_all (apps);
        populate_tiles (list.size, (index) => {
            var app_button = new Widgets.AppButton (list[(int) index], icon_size);
            app_button.app_launched.connect (dismiss);
            return app_button;
        });
    }

    private void dismiss () {
        Utils.dismiss_launcher (this);
    }

    /**
     * Fills the pages with `count` buttons and shows one of them, the first unless said otherwise. That page is
     * filled before this returns; `make` is let go of once the others are too.
     */
    public void populate_tiles (uint count, owned TileFactory make, int show_page = 0) {
        stop_filling ();
        while (paginator.n_pages > 0) {
            paginator.remove (paginator.get_nth_page (0));
        }

        page_tiles = rows * columns;
        tile_count = count;
        var pages = (int) ((count + page_tiles - 1) / page_tiles);
        filled = new bool[pages];
        for (int i = 0; i < pages; i++) {
            add_new_grid ();
        }

        if (pages == 0) {
            return;
        }

        factory = (owned) make;
        var shown = show_page.clamp (0, pages - 1);
        fill (shown);
        paginator.scroll_to (paginator.get_nth_page (shown), show_page == 0);

        if (factory != null) {
            fill_idle = Idle.add (fill_next);
        }
    }

    private void stop_filling () {
        if (fill_idle != 0) {
            Source.remove (fill_idle);
            fill_idle = 0;
        }

        factory = null;
    }

    private bool fill_next () {
        for (int page = 0; page < filled.length; page++) {
            if (!filled[page]) {
                fill (page);
                break;
            }
        }

        if (factory == null) {
            fill_idle = 0;
            return Source.REMOVE;
        }

        return Source.CONTINUE;
    }

    private void fill (int page) {
        if (factory == null || page < 0 || page >= filled.length || filled[page]) {
            return;
        }

        filled[page] = true;
        var grid = (Gtk.Grid) paginator.get_nth_page (page);
        var first = page * page_tiles;
        var width = page_tiles / rows;
        for (var row = 0; row < page_tiles / width; row++) {
            for (var column = 0; column < width; column++) {
                Gtk.Widget widget_to_attach;

                var index = first + (row * width) + column;
                if (index < tile_count) {
                    var button = factory (index);
                    var key_controller = new Gtk.EventControllerKey ();
                    key_controller.key_pressed.connect (on_key_press);
                    button.add_controller (key_controller);
                    widget_to_attach = button;
                } else {
                    // Fake grid in case there are not enough apps to fill the page
                    widget_to_attach = new Gtk.Grid ();
                }

                grid.attach (widget_to_attach, column, row);
            }
        }

        foreach (var done in filled) {
            if (!done) {
                return;
            }
        }

        factory = null;
    }

    private Gtk.Grid add_new_grid () {
        var grid = new Gtk.Grid () {
            hexpand = true,
            vexpand = true,
            row_homogeneous = true,
            column_homogeneous = true,
            margin_start = side_margin,
            margin_end = side_margin,
            row_spacing = 24,
            column_spacing = 0
        };

        paginator.append (grid);

        return grid;
    }

    private Gtk.Widget? get_widget_at (uint col, uint row) {
        if (col < 1 || col > columns || row < 1 || row > rows) {
            return null;
        } else {
            var page = (int) paginator.get_position ();
            fill (page);
            var grid = (Gtk.Grid) paginator.get_nth_page (page);
            return grid.get_child_at ((int) col - 1, (int) row - 1);
        }
    }

    // Refocus an AppButton after a focus out or page change
    private void refocus () {
        focused_row = focused_row;
        focused_column = focused_column;
    }

    private bool on_key_press (uint keyval, uint keycode, Gdk.ModifierType state) {
        switch (keyval) {
            case Gdk.Key.Home:
            case Gdk.Key.KP_Home:
                set_page (0);
                return Gdk.EVENT_STOP;

            case Gdk.Key.Left:
            case Gdk.Key.KP_Left:
                if (get_default_direction () == LTR) {
                    move_left (state);
                } else {
                    move_right (state);
                }

                return Gdk.EVENT_STOP;

            case Gdk.Key.Right:
            case Gdk.Key.KP_Right:
                if (get_default_direction () == LTR) {
                    move_right (state);
                } else {
                    move_left (state);
                }

                return Gdk.EVENT_STOP;

            case Gdk.Key.Up:
            case Gdk.Key.KP_Up:
                if (_focused_row == 1) {
                    break;
                } else {
                    focused_row--;
                    return Gdk.EVENT_STOP;
                }

            case Gdk.Key.Down:
            case Gdk.Key.KP_Down:
                focused_row++;
                return Gdk.EVENT_STOP;
        }

        return Gdk.EVENT_PROPAGATE;
    }

    private void move_left (Gdk.ModifierType state) {
        if ((state & Gdk.ModifierType.SHIFT_MASK) > 0) {
            previous_page ();
        } else if (focused_column == 1 && paginator.get_position () > 0) {
            previous_page ();
            focused_column = columns;
        } else {
            focused_column--;
        }
    }

    private void move_right (Gdk.ModifierType state) {
        if ((state & Gdk.ModifierType.SHIFT_MASK) > 0) {
            next_page ();
        } else if (focused_column == columns && paginator.get_position () < paginator.n_pages - 1) {
            next_page ();
            focused_column = 1;
        } else {
            focused_column++;
        }
    }

    public void next_page () {
        set_page ((int) paginator.get_position () + 1);
    }

    public void previous_page () {
        set_page ((int) paginator.get_position () - 1);
    }

    public void last_page () {
        if (paginator.n_pages > 0) {
            set_page (paginator.n_pages - 1);
        }
    }

    public void set_page (uint pos) {
        if (pos >= paginator.n_pages) {
            return;
        }

        fill ((int) pos);
        var grid = paginator.get_nth_page (pos);

        paginator.scroll_to (grid, true);
    }
}
