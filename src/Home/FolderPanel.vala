/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

/** An open folder, over the dimmed Home Screen. */
public class Slingshot.Home.FolderPanel : Gtk.Box {
    private const int COLUMNS = 4;

    public signal void closed ();

    public Arrangement arrangement { get; construct; }
    /** The first app of the open folder, or null when no folder is open. */
    public string? folder_id { get; private set; default = null; }
    /** Whether the folder's name is being typed. */
    public bool naming { get; private set; default = false; }

    private Gtk.Box card;
    private Gtk.EditableLabel title;
    private Gtk.Grid grid;
    private Gtk.ScrolledWindow scrolled;
    // While an app is dragged out, the panel is out of the way but still holds the widget being dragged
    private bool dragged_out = false;

    public FolderPanel (Arrangement arrangement) {
        Object (arrangement: arrangement);
    }

    construct {
        orientation = VERTICAL;
        visible = false;
        add_css_class ("home-scrim");

        title = new Gtk.EditableLabel ("") {
            halign = CENTER,
            xalign = 0.5f
        };
        title.add_css_class ("home-folder-title");
        // Methods, not closures: these belong to our own children, and would keep us for good
        title.notify["editing"].connect (on_editing_changed);

        grid = new Gtk.Grid () {
            halign = CENTER,
            row_spacing = 18,
            column_homogeneous = true
        };

        scrolled = new Gtk.ScrolledWindow () {
            child = grid,
            hscrollbar_policy = NEVER,
            propagate_natural_height = true,
            propagate_natural_width = true
        };

        card = new Gtk.Box (VERTICAL, 18) {
            halign = CENTER,
            valign = CENTER,
            vexpand = true
        };
        card.add_css_class ("home-folder-card");
        card.append (title);
        card.append (scrolled);
        append (card);

        var outside = new Gtk.GestureClick () {
            button = 0
        };
        outside.released.connect (on_released);
        add_controller (outside);

        var leaving = new Gtk.DropControllerMotion ();
        leaving.leave.connect (on_drag_left);
        card.add_controller (leaving);
    }

    private void on_editing_changed () {
        naming = title.editing;
        if (!title.editing && folder_id != null) {
            arrangement.rename (folder_id, title.text);
        }
    }

    private void on_released (Gtk.GestureClick click, int n_press, double x, double y) {
        Graphene.Rect bounds;
        if (card.compute_bounds (this, out bounds) && !bounds.contains_point ({ (float) x, (float) y })) {
            close ();
        }
    }

    private void on_drag_left (Gtk.DropControllerMotion leaving) {
        var drop = leaving.get_drop ();
        if (folder_id != null && drop != null && drop.drag != null) {
            dragged_out = true;
            opacity = 0;
            can_target = false;
        }
    }

    public void open (string id, int icon_size, int max_height) {
        folder_id = id;
        scrolled.max_content_height = max_height;
        if (!rebuild (icon_size)) {
            close ();
            return;
        }

        opacity = 1;
        can_target = true;
        visible = true;
        grid.child_focus (TAB_FORWARD);
    }

    public void edit_name () {
        title.start_editing ();
    }

    public void close () {
        if (folder_id == null) {
            return;
        }

        if (title.editing) {
            title.stop_editing (true);
        }

        folder_id = null;
        dragged_out = false;
        visible = false;
        closed ();
    }

    /** Draws the folder again after a change. Returns false if it is gone. */
    public bool rebuild (int icon_size) {
        Layout.Entry? folder = null;
        foreach (var entry in arrangement.entries ()) {
            if (entry.is_folder && folder_id in entry.ids) {
                folder = entry;
            }
        }

        if (folder == null) {
            return false;
        }

        // Its first app may have been moved away or reordered; follow the folder
        folder_id = folder.ids[0];
        if (!title.editing) {
            title.text = folder.name;
        }

        Gtk.Widget? child;
        while ((child = grid.get_first_child ()) != null) {
            grid.remove (child);
        }

        var columns = int.min (COLUMNS, folder.ids.size);
        for (int i = 0; i < folder.ids.size; i++) {
            var app = arrangement.get_app (folder.ids[i]);
            var button = make_button (app, icon_size);
            grid.attach (button, i % columns, i / columns);
        }

        return true;
    }

    private Widgets.AppButton make_button (Backend.App app, int icon_size) {
        var id = app.desktop_id;

        var menu = new Menu ();
        menu.append (_("Move out of Folder"), "tile.move-out");
        menu.append (_("Rename Folder…"), "tile.rename");

        var button = new Widgets.AppButton (app, icon_size) {
            dismiss_on_drag = false,
            extra_menu = menu
        };
        button.app_launched.connect (on_app_launched);
        setup_button (this, button, id);

        return button;
    }

    // Static, and holding the panel and the button only weakly, as the button keeps these closures
    private static void setup_button (FolderPanel panel, Widgets.AppButton button, string id) {
        unowned var self = panel;
        unowned var own = button;

        var actions = new SimpleActionGroup ();
        var move_out = new SimpleAction ("move-out", null);
        move_out.activate.connect (() => self.arrangement.move_out (id));
        actions.add_action (move_out);
        var rename = new SimpleAction ("rename", null);
        rename.activate.connect (() => self.edit_name ());
        actions.add_action (rename);
        button.insert_action_group ("tile", actions);

        button.set_drag_item (new DragItem (id, false, true));
        button.drag_source.drag_end.connect (() => self.finish_drag ());
        button.drag_source.drag_cancel.connect (() => {
            self.finish_drag ();
            return false;
        });

        DragItem.add_target (button, (item, x, out zone) => {
            zone = DragItem.zone_for (own, x, false);
            return item.from_folder && item.id != id;
        }, (item, zone) => self.arrangement.move_in_folder (item.id, id, zone == AFTER));
    }

    private void on_app_launched () {
        Utils.dismiss_launcher (this);
    }

    private void finish_drag () {
        if (dragged_out) {
            close_later.begin ();
        }
    }

    private async void close_later () {
        Idle.add (close_later.callback);
        yield;
        close ();
    }
}
