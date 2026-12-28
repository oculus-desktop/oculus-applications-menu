/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2019-2025 elementary, Inc. (https://elementary.io)
 *                         2011-2012 Giulio Collura
 */

public class Slingshot.SlingshotView : Granite.Bin, UnityClient {
    public Backend.AppSystem app_system;
    public Gtk.SearchEntry search_entry;
    public Gtk.Stack stack;

    private enum Modality {
        NORMAL_VIEW = 0,
        CATEGORY_VIEW = 1,
        SEARCH_VIEW
    }

    private Backend.SynapseSearch? synapse = null;
    private Gtk.Revealer view_selector_revealer;
    private Modality modality;
    private Widgets.Grid grid_view;
    // Made when first wanted
    private Widgets.SearchView? search_view = null;
    private Widgets.OpenWindows open_windows;
    private Widgets.CategoryView? category_view = null;
    // The apps changed while nothing was on screen
    private bool outdated = false;
    private bool populated = false;

    private static GLib.Settings settings { get; private set; default = null; }

    static construct {
        settings = new GLib.Settings ("io.elementary.desktop.wingpanel.applications-menu");
    }

    construct {
        app_system = Backend.AppSystem.get_default ();

        var grid_view_btn = new Gtk.ToggleButton () {
            action_name = "view.view-mode",
            action_target = new Variant.string ("grid"),
            icon_name = "view-grid-symbolic",
            tooltip_markup = Granite.markup_accel_tooltip ({"<Ctrl>1"}, _("View as Grid"))
        };

        var category_view_btn = new Gtk.ToggleButton () {
            action_name = "view.view-mode",
            action_target = new Variant.string ("category"),
            icon_name = "view-filter-symbolic",
            tooltip_markup = Granite.markup_accel_tooltip ({"<Ctrl>2"}, _("View by Category"))
        };

        var view_selector = new Granite.Box (HORIZONTAL, LINKED) {
            margin_end = 12
        };
        view_selector.append (grid_view_btn);
        view_selector.append (category_view_btn);

        view_selector_revealer = new Gtk.Revealer () {
            child = view_selector,
            transition_type = SLIDE_RIGHT,
            overflow = VISIBLE
        };

        search_entry = new Gtk.SearchEntry () {
            hexpand = true,
            placeholder_text = _("Search Apps")
        };

        var top_box = new Gtk.Box (HORIZONTAL, 0) {
            margin_start = 12,
            margin_end = 12
        };
        top_box.append (view_selector_revealer);
        top_box.append (search_entry);

        grid_view = new Widgets.Grid ();

        stack = new Gtk.Stack () {
            transition_duration = Granite.TRANSITION_DURATION_IN_PLACE,
            transition_type = Gtk.StackTransitionType.CROSSFADE
        };
        stack.add_named (grid_view, "normal");

        var container = new Gtk.Box (VERTICAL, 12) {
            margin_top = 12
        };
        open_windows = new Widgets.OpenWindows ();
        // Methods throughout rather than closures, which would keep the view for good
        open_windows.window_chosen.connect (on_window_chosen);

        container.append (top_box);
        container.append (open_windows);
        container.append (stack);

        child = container;

        var category_action = settings.create_action ("view-mode");

        var action_group = new SimpleActionGroup ();
        action_group.add_action (category_action);

        insert_action_group ("view", action_group);

        settings.changed["view-mode"].connect (on_view_mode_changed);

        search_entry.set_key_capture_widget (this);

        var key_controller = new Gtk.EventControllerKey ();
        key_controller.key_pressed.connect (on_key_press);

        add_controller (key_controller);

        var search_key_controller = new Gtk.EventControllerKey ();
        search_key_controller.key_pressed.connect (on_search_view_key_press);

        search_entry.add_controller (search_key_controller);

        // Showing a menu reverts the effect of the grab_device function.
        search_entry.search_changed.connect (on_search_changed);

        search_entry.activate.connect (search_entry_activated);

        // Auto-update applications grid
        app_system.changed.connect (on_apps_changed);
        if (app_system.loaded) {
            show_apps ();
        }

        /*
         * Migrate old gsettings
         *
         * We only have to migrate it if it's not set to the default (false)
         * Once we migrate, we don't want to do it again, so set it to default (true)
         */
        if (settings.get_boolean ("use-category")) {
            settings.set_boolean ("use-category", false);
            settings.set_string ("view-mode", "category");
        };
    }

    public override void map () {
        if (outdated) {
            show_apps ();
        }

        base.map ();
    }

    private void on_apps_changed () {
        // The first time they are wanted whether or not the menu is up, to be ready when it is
        if (populated && !get_mapped ()) {
            outdated = true;
        } else {
            show_apps ();
        }
    }

    private void show_apps () {
        outdated = false;
        populated = true;
        grid_view.populate (app_system);
        if (category_view != null) {
            category_view.setup_sidebar ();
        }
    }

    private void on_window_chosen () {
        var popover = (Gtk.Popover?) get_ancestor (typeof (Gtk.Popover));
        if (popover != null) {
            popover.popdown ();
        }
    }

    private void on_view_mode_changed () {
        set_modality ((Modality) settings.get_enum ("view-mode"));
    }

    private void on_search_changed () {
        if (modality != Modality.SEARCH_VIEW) {
            set_modality (Modality.SEARCH_VIEW);
        }

        search.begin (search_entry.text);
    }

    private void on_start_search (Synapse.SearchMatch match, Synapse.Match? target) {
        search.begin (search_entry.text, match, target);
    }

    private Widgets.SearchView get_search_view () {
        if (search_view == null) {
            search_view = new Widgets.SearchView ();
            search_view.start_search.connect (on_start_search);
            stack.add_named (search_view, "search");
        }

        return search_view;
    }

    private Backend.SynapseSearch get_synapse () {
        if (synapse == null) {
            synapse = new Backend.SynapseSearch ();
        }

        return synapse;
    }

    public void update_launcher_entry (string sender_name, GLib.Variant parameters, bool is_retry = false) {
        app_system.update_launcher_entry (sender_name, parameters);
    }

    public void remove_launcher_entry (string sender_name) {
        app_system.remove_launcher_entry (sender_name);
    }

    private void search_entry_activated () {
        if (modality != Modality.SEARCH_VIEW) {
            return;
        }

        get_search_view ().activate_selection ();
    }

    private bool on_search_view_key_press (uint keyval, uint keycode, Gdk.ModifierType state) {
        switch (keyval) {
            case Gdk.Key.Down:
                search_entry.move_focus (TAB_FORWARD);
                return Gdk.EVENT_STOP;

            case Gdk.Key.Escape:
                if (search_entry.text.length > 0) {
                    search_entry.text = "";
                } else {
                    ((Gtk.Popover) get_ancestor (typeof (Gtk.Popover))).popdown ();
                }

                return Gdk.EVENT_STOP;
        }

        return Gdk.EVENT_PROPAGATE;
    }

    private bool on_key_press (uint keyval, uint keycode, Gdk.ModifierType state) {
        if ((state & Gdk.ModifierType.CONTROL_MASK) != 0) {
            switch (keyval) {
                case Gdk.Key.@1:
                    settings.set_string ("view-mode", "grid");
                    return Gdk.EVENT_STOP;
                case Gdk.Key.@2:
                    settings.set_string ("view-mode", "category");
                    return Gdk.EVENT_STOP;
            }
        }

        if ((state & Gdk.ModifierType.ALT_MASK) != 0) {
            switch (keyval) {
                case Gdk.Key.F4:
                    ((Gtk.Popover) get_ancestor (typeof (Gtk.Popover))).popdown ();
                    return Gdk.EVENT_STOP;
            }

            if (modality == NORMAL_VIEW) {
                switch (keyval) {
                    case Gdk.Key.@0:
                        grid_view.set_page (0);
                        return Gdk.EVENT_STOP;

                    case Gdk.Key.@9:
                        grid_view.last_page ();
                        return Gdk.EVENT_STOP;

                    case Gdk.Key.@1:
                    case Gdk.Key.@2:
                    case Gdk.Key.@3:
                    case Gdk.Key.@4:
                    case Gdk.Key.@5:
                    case Gdk.Key.@6:
                    case Gdk.Key.@7:
                    case Gdk.Key.@8:
                        var key = Gdk.keyval_name (keyval).replace ("KP_", "");
                        grid_view.set_page (int.parse (key) - 1);

                        return Gdk.EVENT_STOP;
                }
            }
        }

        switch (keyval) {
            case Gdk.Key.Page_Up:
                if (modality == Modality.NORMAL_VIEW) {
                    grid_view.previous_page ();
                } else if (modality == Modality.CATEGORY_VIEW) {
                    category_view.page_up ();
                }
                break;

            case Gdk.Key.Page_Down:
                if (modality == Modality.NORMAL_VIEW) {
                    grid_view.next_page ();
                } else if (modality == Modality.CATEGORY_VIEW) {
                    category_view.page_down ();
                }
                break;

            case Gdk.Key.End:
                if (modality == Modality.NORMAL_VIEW) {
                    grid_view.last_page ();
                }

                break;
        }

        return Gdk.EVENT_PROPAGATE;
    }

    public void show_slingshot () {
        search_entry.text = "";
        search_entry.grab_focus ();

        // This is needed in order to not animate if the previous view was the search view.
        view_selector_revealer.transition_type = Gtk.RevealerTransitionType.NONE;
        stack.transition_type = Gtk.StackTransitionType.NONE;
        set_modality ((Modality) settings.get_enum ("view-mode"));
        view_selector_revealer.transition_type = Gtk.RevealerTransitionType.SLIDE_RIGHT;
        stack.transition_type = Gtk.StackTransitionType.CROSSFADE;

        open_windows.refresh ();

        // Have the search plugins ready before the first letter, once the menu is up
        Idle.add_full (Priority.LOW, () => {
            get_synapse ();
            return Source.REMOVE;
        });
    }

    private void set_modality (Modality new_modality) {
        modality = new_modality;

        switch (modality) {
            case Modality.NORMAL_VIEW:
                open_windows.show_if_any ();
                view_selector_revealer.set_reveal_child (true);
                stack.set_visible_child_name ("normal");
                break;

            case Modality.CATEGORY_VIEW:
                open_windows.show_if_any ();
                view_selector_revealer.set_reveal_child (true);
                if (category_view == null) {
                    category_view = new Widgets.CategoryView (app_system);
                    stack.add_named (category_view, "category");
                }

                stack.set_visible_child_name ("category");
                break;

            case Modality.SEARCH_VIEW:
                // Typed searches list matching windows among their results instead
                open_windows.reveal_child = false;
                view_selector_revealer.set_reveal_child (false);
                get_search_view ();
                stack.set_visible_child_name ("search");
                break;

        }
    }

    private async void search (string text, Synapse.SearchMatch? search_match = null,
        Synapse.Match? target = null) {

        var stripped = text.strip ();

        if (stripped == "") {
            // this code was making problems when selecting the currently searched text
            // and immediately replacing it. In that case two async searches would be
            // started and both requested switching from and to search view, which would
            // result in a Gtk error and the first letter of the new search not being
            // picked up. If we add an idle and recheck that the entry is indeed still
            // empty before switching, this problem is gone.
            Idle.add (() => {
                if (search_entry.text.strip () == "")
                    set_modality ((Modality) settings.get_enum ("view-mode"));
                return false;
            });
            return;
        }

        if (modality != Modality.SEARCH_VIEW)
            set_modality (Modality.SEARCH_VIEW);

        Gee.List<Synapse.Match> matches;

        if (search_match != null) {
            search_match.search_source = target;
            matches = yield get_synapse ().search (text, search_match);
        } else {
            matches = yield get_synapse ().search (text);
        }

        Idle.add (() => {
            // None when a later search took over
            if (matches != null && text == search_entry.text) {
                get_search_view ().set_results (matches, text);
            }
            return false;
        });
    }
}
