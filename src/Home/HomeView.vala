/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/** The apps as they are drawn on the desktop: a search field over pages of icons. */
public class Slingshot.Home.HomeView : Gtk.Box, Slingshot.LauncherHost, Slingshot.UnityClient {
    private const int SEARCH_TOP = 56;
    private const int BOTTOM_SPACE = 136; // Room for the Dock and the page dots
    private const int RESULTS_WIDTH = 640;

    private const int PAGE_EDGE = 72; // How close to the side a drag turns the page
    private const int PAGE_DELAY = 700;

    public Arrangement arrangement { get; construct; }

    private int _icon_size = 96;
    public int icon_size {
        get { return _icon_size; }
        set {
            if (_icon_size != value) {
                _icon_size = value;
                rows = 0; // Force a new layout
                if (fit_width > 0) {
                    fit (fit_width, fit_height);
                }
            }
        }
    }

    private bool _show_search = true;
    public bool show_search {
        get { return _show_search; }
        set {
            _show_search = value;
            update_search_visibility ();
        }
    }

    private Gtk.SearchEntry search_entry;
    private Gtk.Stack stack;
    private Widgets.Grid grid;
    private Widgets.SearchView search_view;
    private Backend.SynapseSearch? synapse = null;
    private Gtk.PopoverMenu background_menu;
    private Gtk.Box content;
    private FolderPanel folder;
    private unowned Gtk.Widget? key_widget = null;
    private string? focus_id = null;
    private int turning = 0;
    private uint turn_timeout = 0;

    private int fit_width = 0;
    private int fit_height = 0;
    private int rows = 0;
    private int columns = 0;
    private int side_margin = 0;
    private uint layout_idle = 0;

    public HomeView (Arrangement arrangement) {
        Object (arrangement: arrangement);
    }

    construct {
        orientation = VERTICAL;

        search_entry = new Gtk.SearchEntry () {
            halign = CENTER,
            margin_top = SEARCH_TOP,
            width_request = 400,
            placeholder_text = _("Search Apps")
        };

        grid = new Widgets.Grid () {
            valign = START,
            allow_mouse_drag = false
        };

        search_view = new Widgets.SearchView () {
            halign = CENTER,
            valign = START,
            width_request = RESULTS_WIDTH,
            height_request = 480
        };
        search_view.add_css_class ("home-results");
        search_view.add_css_class (Granite.CssClass.CARD);
        // The window has no background of its own, so nothing else gives the results a text colour
        search_view.add_css_class (Granite.STYLE_CLASS_BACKGROUND);

        stack = new Gtk.Stack () {
            vexpand = true,
            hhomogeneous = false,
            transition_type = CROSSFADE,
            transition_duration = Granite.TRANSITION_DURATION_IN_PLACE
        };
        stack.add_named (grid, "grid");
        stack.add_named (search_view, "search");

        content = new Gtk.Box (VERTICAL, 32);
        content.append (search_entry);
        content.append (stack);

        folder = new FolderPanel (arrangement);
        /* Methods throughout rather than closures, which would keep the view for good, and with it the whole Home
         * Screen of a monitor that has been unplugged */
        folder.closed.connect (on_folder_closed);
        // The search field takes keys typed anywhere, which would take the folder's name too
        folder.notify["naming"].connect (on_folder_naming);

        var overlay = new Gtk.Overlay () {
            child = content,
            vexpand = true,
            hexpand = true
        };
        overlay.add_overlay (folder);
        append (overlay);

        setup_dropping ();

        search_entry.search_changed.connect (on_search_changed);
        search_entry.activate.connect (on_search_activate);
        search_entry.stop_search.connect (on_stop_search);

        var entry_keys = new Gtk.EventControllerKey ();
        entry_keys.key_pressed.connect (on_entry_key_pressed);
        search_entry.add_controller (entry_keys);

        search_view.start_search.connect (on_start_search);

        var keys = new Gtk.EventControllerKey ();
        keys.key_pressed.connect (on_key_pressed);
        add_controller (keys);

        setup_background_menu ();

        arrangement.changed.connect (on_arrangement_changed);
    }

    private void on_folder_closed () {
        content.can_focus = true;
        // Focus was in the folder; without it somewhere, keys reach nothing
        search_entry.grab_focus ();
        search_entry.set_position (-1);
    }

    private void on_folder_naming () {
        search_entry.set_key_capture_widget (folder.naming ? null : key_widget);
    }

    private void on_search_changed () {
        if (search_entry.text != "") {
            folder.close ();
        }

        update_search_visibility ();
        search.begin (search_entry.text);
    }

    private void on_search_activate () {
        if (stack.visible_child_name == "search") {
            search_view.activate_selection ();
        }
    }

    private void on_stop_search () {
        search_entry.text = "";
    }

    private bool on_entry_key_pressed (uint keyval, uint keycode, Gdk.ModifierType state) {
        if (keyval == Gdk.Key.Down) {
            search_entry.move_focus (TAB_FORWARD);
            return Gdk.EVENT_STOP;
        }

        return Gdk.EVENT_PROPAGATE;
    }

    private void on_start_search (Synapse.SearchMatch match, Synapse.Match? target) {
        search.begin (search_entry.text, match, target);
    }

    private void on_app_launched () {
        Utils.dismiss_launcher (this);
    }

    /** Typing anywhere on the Home Screen starts a search. */
    public void capture_keys (Gtk.Widget widget) {
        key_widget = widget;
        search_entry.set_key_capture_widget (widget);
    }

    public void dismiss () {
        background_menu.popdown ();
        folder.close ();
        search_entry.text = "";
        stack.visible_child_name = "grid";
        update_search_visibility ();
    }

    public void update_launcher_entry (string sender_name, Variant parameters, bool is_retry = false) {
        arrangement.app_system.update_launcher_entry (sender_name, parameters);
    }

    public void remove_launcher_entry (string sender_name) {
        arrangement.app_system.remove_launcher_entry (sender_name);
    }

    private void update_search_visibility () {
        // Transparent rather than hidden, so it still receives the keys it captures
        search_entry.opacity = show_search || search_entry.text != "" ? 1 : 0;
        search_entry.can_target = search_entry.opacity > 0;
    }

    private bool on_key_pressed (uint keyval, uint keycode, Gdk.ModifierType state) {
        switch (keyval) {
            case Gdk.Key.Escape:
                if (folder.folder_id != null) {
                    folder.close ();
                } else {
                    dismiss ();
                }

                return Gdk.EVENT_STOP;
            case Gdk.Key.Page_Up:
                grid.previous_page ();
                return Gdk.EVENT_STOP;
            case Gdk.Key.Page_Down:
                grid.next_page ();
                return Gdk.EVENT_STOP;
        }

        return Gdk.EVENT_PROPAGATE;
    }

    /** Lays the grid out for the size of the monitor. */
    public void fit (int width, int height) {
        fit_width = width;
        fit_height = height;

        // As many cells as fit, keeping air around them
        var cell_width = icon_size + 80;
        var cell_height = icon_size + 64;
        var new_columns = ((width - width / 8) / cell_width).clamp (3, 8);
        var new_rows = ((height - SEARCH_TOP - 72 - BOTTOM_SPACE) / cell_height).clamp (2, 6);
        var new_margin = int.max (12, (width - new_columns * cell_width) / 2);

        if ((new_rows != rows || new_columns != columns || new_margin != side_margin) && layout_idle == 0) {
            rows = new_rows;
            columns = new_columns;
            side_margin = new_margin;

            // Widgets can't be rebuilt while being allocated
            layout_idle = Idle.add (() => {
                layout_idle = 0;
                populate ();
                return Source.REMOVE;
            });
        }
    }

    private void on_arrangement_changed () {
        populate ();
        if (folder.folder_id != null && !folder.rebuild (icon_size)) {
            folder.close ();
        }
    }

    private void populate () {
        if (rows == 0) {
            return;
        }

        grid.rows = rows;
        grid.columns = columns;
        grid.icon_size = icon_size;
        grid.side_margin = side_margin;
        grid.height_request = rows * (icon_size + 64) + 48;

        var entries = arrangement.entries ();
        var page = grid.current_page;
        var focus_index = -1;
        for (int i = 0; focus_id != null && i < entries.size; i++) {
            if (focus_id in entries[i].ids) {
                focus_index = i;
                page = i / (rows * columns);
            }
        }

        // That page is built before this returns, so its tile can be focused
        Gtk.Widget? focus_tile = null;
        grid.populate_tiles (entries.size, (index) => {
            var tile = make_tile (entries[(int) index]);
            if ((int) index == focus_index) {
                focus_tile = tile;
            }

            return tile;
        }, page);

        if (focus_tile != null) {
            focus_tile.grab_focus ();
            focus_id = null;
        }
    }

    private Gtk.Button make_tile (Layout.Entry entry) {
        var id = entry.ids[0];
        var is_folder = entry.is_folder;
        Gtk.Button tile;

        if (is_folder) {
            var apps = new Gee.ArrayList<Backend.App> ();
            foreach (var app_id in entry.ids) {
                apps.add (arrangement.get_app (app_id));
            }

            tile = new FolderButton (entry.name, apps, icon_size);
            setup_folder_tile (this, tile, id);
        } else {
            var button = new Widgets.AppButton (arrangement.get_app (id), icon_size) {
                dismiss_on_drag = false
            };
            button.app_launched.connect (on_app_launched);
            tile = button;
        }

        if (!arrangement.editable) {
            return tile;
        }

        if (tile is Widgets.AppButton) {
            ((Widgets.AppButton) tile).set_drag_item (new DragItem (id, false));
        }

        setup_arranging (this, tile, entry);
        return tile;
    }

    /* Static, and holding the view and the tile only weakly: the handlers are the tile's to keep, the tile is the
     * view's, and a closure in a method would hold the view */
    private static void setup_arranging (HomeView view, Gtk.Button tile, Layout.Entry entry) {
        unowned var self = view;
        unowned var own = tile;
        var id = entry.ids[0];
        var ids = entry.ids;

        DragItem.add_target (tile, (item, x, out zone) => {
            // Folders don't go inside folders
            zone = DragItem.zone_for (own, x, !item.is_folder);
            if (item.id == id) {
                return false;
            }

            // Out of a folder and back onto it: only its middle would make sense, and that changes nothing
            return !(item.from_folder && item.id in ids);
        }, (item, zone) => {
            if (zone == INTO) {
                self.arrangement.combine (item.id, id);
            } else {
                self.arrangement.move (item.id, id, zone == AFTER, item.from_folder);
            }
        });

        // Ctrl and the arrows move an icon without a pointer
        var keys = new Gtk.EventControllerKey () {
            propagation_phase = CAPTURE
        };
        keys.key_pressed.connect ((keyval, keycode, state) => {
            if (!(Gdk.ModifierType.CONTROL_MASK in state)) {
                return Gdk.EVENT_PROPAGATE;
            }

            var forward = own.get_direction () == RTL ? -1 : 1;
            switch (keyval) {
                case Gdk.Key.Left:
                    self.move_by (id, -forward);
                    return Gdk.EVENT_STOP;
                case Gdk.Key.Right:
                    self.move_by (id, forward);
                    return Gdk.EVENT_STOP;
                case Gdk.Key.Up:
                    self.move_by (id, -self.columns);
                    return Gdk.EVENT_STOP;
                case Gdk.Key.Down:
                    self.move_by (id, self.columns);
                    return Gdk.EVENT_STOP;
            }

            return Gdk.EVENT_PROPAGATE;
        });
        tile.add_controller (keys);
    }

    private static void setup_folder_tile (HomeView view, Gtk.Button tile, string id) {
        unowned var self = view;
        tile.clicked.connect (() => self.open_folder (id));

        var actions = new SimpleActionGroup ();
        var open = new SimpleAction ("open", null);
        open.activate.connect (() => self.open_folder (id));
        actions.add_action (open);
        var rename = new SimpleAction ("rename", null);
        rename.activate.connect (() => {
            self.open_folder (id);
            self.folder.edit_name ();
        });
        actions.add_action (rename);
        var remove = new SimpleAction ("remove", null);
        remove.activate.connect (() => self.arrangement.dissolve (id));
        actions.add_action (remove);
        tile.insert_action_group ("tile", actions);

        var click = new Gtk.GestureClick () {
            button = Gdk.BUTTON_SECONDARY
        };
        click.pressed.connect (self.on_folder_menu);
        tile.add_controller (click);

        var source = new Gtk.DragSource () {
            actions = COPY,
            content = new Gdk.ContentProvider.for_value (new DragItem (id, true))
        };
        source.drag_begin.connect ((drag_source, drag) => {
            var folder_tile = drag_source.widget;
            drag_source.set_icon (
                new Gtk.WidgetPaintable (folder_tile), folder_tile.get_width () / 2, folder_tile.get_height () / 2
            );
        });
        tile.add_controller (source);
    }

    private void on_folder_menu (Gtk.GestureClick click, int n_press, double x, double y) {
        var model = new Menu ();
        model.append (_("Open"), "tile.open");
        model.append (_("Rename Folder…"), "tile.rename");
        model.append (_("Remove Folder"), "tile.remove");

        var menu = new Gtk.PopoverMenu.from_model (model) {
            has_arrow = false,
            halign = START
        };
        menu.set_parent (click.widget);
        menu.closed.connect (Utils.unparent_once_closed);
        Utils.menu_popup_at_pointer (menu, x, y);
        click.set_state (CLAIMED);
    }

    private void open_folder (string id) {
        content.can_focus = false;
        folder.open (id, icon_size, int.max (icon_size + 80, fit_height - 280));
    }

    // Moves the icon that many places along the grid
    private void move_by (string id, int offset) {
        var entries = arrangement.entries ();
        for (int i = 0; i < entries.size; i++) {
            if (id in entries[i].ids) {
                var target = (i + offset).clamp (0, entries.size - 1);
                if (target != i) {
                    focus_id = id;
                    arrangement.move (id, entries[target].ids[0], offset > 0);
                }

                return;
            }
        }
    }

    private void setup_dropping () {
        // A drop in the empty space after the last icon goes to the end. Gaps on the other pages ignore it.
        var target = new Gtk.DropTarget (typeof (DragItem), COPY);
        target.drop.connect (on_drop_in_space);
        grid.add_controller (target);

        // Holding a drag at the side turns the page
        var motion = new Gtk.DropControllerMotion ();
        motion.motion.connect (on_drag_motion);
        motion.leave.connect (on_drag_leave);
        add_controller (motion);
    }

    private bool on_drop_in_space (Value value, double x, double y) {
        if (grid.current_page != grid.page_count - 1) {
            return false;
        }

        move_to_end.begin ((DragItem) value.get_object ());
        return true;
    }

    // Later: the grid mustn't be redrawn while GTK is still delivering the drop
    private async void move_to_end (DragItem item) {
        Idle.add (move_to_end.callback);
        yield;
        arrangement.move_to_end (item.id, item.from_folder);
    }

    private void on_drag_motion (double x, double y) {
        var direction = x < PAGE_EDGE ? -1 : (x > get_width () - PAGE_EDGE ? 1 : 0);
        if (get_direction () == RTL) {
            direction = -direction;
        }

        turn_pages (direction);
    }

    private void on_drag_leave () {
        turn_pages (0);
    }

    public override void unroot () {
        turn_pages (0);
        base.unroot ();
    }

    private void turn_pages (int direction) {
        if (direction == turning) {
            return;
        }

        turning = direction;
        if (turn_timeout != 0) {
            Source.remove (turn_timeout);
            turn_timeout = 0;
        }

        if (direction == 0) {
            return;
        }

        turn_timeout = Timeout.add (PAGE_DELAY, turn_again);
    }

    private bool turn_again () {
        if (turning < 0) {
            grid.previous_page ();
        } else {
            grid.next_page ();
        }

        return Source.CONTINUE;
    }

    private async void search (string text, Synapse.SearchMatch? search_match = null, Synapse.Match? target = null) {
        if (text.strip () == "") {
            stack.visible_child_name = "grid";
            return;
        }

        stack.visible_child_name = "search";

        if (synapse == null) {
            synapse = new Backend.SynapseSearch ();
        }

        Gee.List<Synapse.Match> matches;
        if (search_match != null) {
            search_match.search_source = target;
            matches = yield synapse.search (text, search_match);
        } else {
            matches = yield synapse.search (text);
        }

        if (matches != null && text == search_entry.text) {
            search_view.set_results (matches, text);
        }
    }

    // The window covers the wallpaper, so it offers what the wallpaper's own menu does
    private void setup_background_menu () {
        var actions = new SimpleActionGroup ();
        var open_uri = new SimpleAction ("open-uri", VariantType.STRING);
        open_uri.activate.connect (on_open_uri);
        actions.add_action (open_uri);
        insert_action_group ("home", actions);

        var top = new Menu ();
        top.append (_("Change Wallpaper…"), "home.open-uri::settings://desktop/appearance/wallpaper");
        top.append (_("Display Settings…"), "home.open-uri::settings://display");
        top.append (_("Home Screen Settings…"), "home.open-uri::settings://desktop/applications");

        var bottom = new Menu ();
        bottom.append (_("System Settings…"), "home.open-uri::settings://");

        var model = new Menu ();
        model.append_section (null, top);
        model.append_section (null, bottom);

        background_menu = new Gtk.PopoverMenu.from_model (model) {
            has_arrow = false,
            halign = START
        };
        background_menu.set_parent (this);

        var click = new Gtk.GestureClick () {
            button = Gdk.BUTTON_SECONDARY
        };
        click.pressed.connect (on_background_pressed);
        add_controller (click);
    }

    private static void on_open_uri (SimpleAction action, Variant? parameter) {
        var uri = parameter.get_string ();
        try {
            AppInfo.launch_default_for_uri (uri, Gdk.Display.get_default ().get_app_launch_context ());
        } catch (Error e) {
            warning ("Couldn't open %s: %s", uri, e.message);
        }
    }

    private void on_background_pressed (Gtk.GestureClick click, int n_press, double x, double y) {
        Utils.menu_popup_at_pointer (background_menu, x, y);
        click.set_state (CLAIMED);
    }

    ~HomeView () {
        background_menu.unparent ();
    }
}
