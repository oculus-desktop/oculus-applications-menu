/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2019-2025 elementary, Inc. (https://elementary.io)
 *                         2011-2012 Giulio Collura
 */

public class Slingshot.Widgets.AppButton : Gtk.Button {
    public signal void app_launched ();

    public Backend.App app { get; construct; }

    public int icon_size { get; construct; }
    /** The menu closes when an icon is dragged off it, to get out of the way; the Home Screen stays. */
    public bool dismiss_on_drag { get; set; default = true; }
    /** Items to show above the app's own in its context menu. */
    public GLib.MenuModel? extra_menu { get; set; default = null; }
    public Gtk.DragSource drag_source { get; private set; }
    private Gtk.Label badge;
    private Gtk.Image image;

    public AppButton (Backend.App app, int icon_size = 64) {
        Object (app: app, icon_size: icon_size);
    }

    construct {
        has_frame = false;
        add_css_class ("home-app");
        tooltip_text = app.description;

        var app_label = new Gtk.Label (app.name) {
            halign = CENTER,
            ellipsize = END,
            justify = CENTER,
            lines = 2,
            max_width_chars = 16,
            width_chars = 16,
            wrap_mode = WORD_CHAR
        };

        var icon = app.icon;
        unowned var theme = Gtk.IconTheme.get_for_display (Gdk.Display.get_default ());
        if (icon == null || theme.lookup_by_gicon (icon, icon_size, icon_size, get_direction (), 0) == null) {
            icon = new ThemedIcon ("application-default-icon");
        }

        image = new Gtk.Image () {
            margin_top = 9,
            margin_end = 6,
            margin_start = 6,
            pixel_size = icon_size
        };

        RasterIcon.show (image, icon);

        badge = new Gtk.Label ("!") {
            halign = END,
            valign = START,
            visible = false
        };
        badge.add_css_class (Granite.STYLE_CLASS_BADGE);

        var overlay = new Gtk.Overlay () {
            child = image,
            halign = CENTER
        };
        overlay.add_overlay (badge);

        var box = new Gtk.Box (VERTICAL, 6) {
            halign = CENTER,
            hexpand = true,
            vexpand = true
        };
        box.append (overlay);
        box.append (app_label);

        child = box;

        /* Methods, not closures: the app outlives its buttons and would keep every one of them, and a closure
         * holding the button's own controllers ties the two together for good */
        app.launched.connect (on_app_launched);

        this.clicked.connect (launch_app);

        var click_controller = new Gtk.GestureClick () {
            button = 0,
            exclusive = true
        };
        click_controller.pressed.connect (on_pressed);

        var menu_key_controller = new Gtk.EventControllerKey ();
        menu_key_controller.key_released.connect (on_key_released);

        drag_source = new Gtk.DragSource () {
            actions = COPY,
            content = new Gdk.ContentProvider.union (Utils.drag_content (launcher_uri ()))
        };
        drag_source.drag_begin.connect (on_drag_begin);
        // Closing the menu takes the icon off screen, which would end the drag, so wait until it is over
        drag_source.drag_end.connect (on_drag_end);

        add_controller (click_controller);
        add_controller (menu_key_controller);
        add_controller (drag_source);

        app.notify["current-count"].connect (update_badge_count);
        app.notify["count-visible"].connect (update_badge_visibility);

        update_badge_count ();

        app.notify["icon"].connect (update_icon);
    }

    /** Lets the Home Screen's own tiles take this one, as well as the Dock. */
    public void set_drag_item (Home.DragItem item) {
        Gdk.ContentProvider[] content = { new Gdk.ContentProvider.for_value (item) };
        foreach (var provider in Utils.drag_content (launcher_uri ())) {
            content += provider;
        }

        drag_source.content = new Gdk.ContentProvider.union (content);
    }

    private void update_icon () {
        RasterIcon.show (image, app.icon);
    }

    private void on_app_launched () {
        app_launched ();
    }

    private void on_pressed (Gtk.GestureClick click_controller, int n_press, double x, double y) {
        var sequence = click_controller.get_current_sequence ();
        var event = click_controller.get_last_event (sequence);

        if (event.triggers_context_menu ()) {
            var context_menu = open_context_menu ();
            context_menu.halign = START;

            Utils.menu_popup_at_pointer (context_menu, x, y);

            click_controller.set_state (CLAIMED);
            click_controller.reset ();
        }
    }

    private void on_key_released (uint keyval, uint keycode, Gdk.ModifierType state) {
        var mods = state & Gtk.accelerator_get_default_mod_mask ();
        switch (keyval) {
            case Gdk.Key.F10:
                if (mods == Gdk.ModifierType.SHIFT_MASK) {
                    Utils.menu_popup_on_keypress (open_context_menu ());
                }
                break;
            case Gdk.Key.Menu:
            case Gdk.Key.MenuKB:
                Utils.menu_popup_on_keypress (open_context_menu ());
                break;
            default:
                return;
        }
    }

    private void on_drag_end () {
        if (dismiss_on_drag) {
            app_launched ();
        }
    }

    private string launcher_uri () {
        return File.new_for_path (app.desktop_path).get_uri ();
    }

    private void on_drag_begin () {
        // The Home Screen's icons are carried by their middle; the menu's small one trails the pointer
        var size = dismiss_on_drag ? 32 : icon_size;
        var hotspot = dismiss_on_drag ? 0 : icon_size / 2;
        drag_source.set_icon (
            Gtk.IconTheme.get_for_display (Gdk.Display.get_default ()).lookup_by_gicon (
                app.icon, size, scale_factor, get_direction (), PRELOAD
            ), hotspot, hotspot
        );
    }

    private Gtk.PopoverMenu open_context_menu () {
        var menu = app.get_context_menu (this, extra_menu);
        // Icons are redrawn when rearranged, so don't leave menus behind on them
        menu.closed.connect (Utils.unparent_once_closed);
        return menu;
    }

    public void launch_app () {
        app.launch ();
    }

    private void update_badge_count () {
        if (app.current_count > 999) {
            badge.label = "999+";
        } else {
            badge.label = "%lld".printf (app.current_count);
        }

        update_badge_visibility ();
    }

    private void update_badge_visibility () {
        var count_visible = app.count_visible && app.current_count > 0;
        badge.visible = count_visible;
    }
}
