/*
 * Copyright 2019 elementary, Inc. (https://elementary.io)
 *           2013-2014 Akshay Shekher
 *           2011-2012 Giulio Collura
 *           2020-2021 Justin Haygood
 *
 * This program is free software; you can redistribute it and/or
 * modify it under the terms of the GNU General Public
 * License as published by the Free Software Foundation; either
 * version 3 of the License, or (at your option) any later version.
 *
 * This program is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the GNU
 * General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program. If not, see <http://www.gnu.org/licenses/>.
 */

public class Slingshot.Backend.App : Object {
    public signal void launched (App app);
    public signal void start_search (Synapse.SearchMatch search_match, Synapse.Match? target);

    public enum AppType {
        APP,
        COMMAND,
        SYNAPSE
    }

    private const string ACTION_GROUP_PREFIX = "app-actions";
    private const string ACTION_PREFIX = ACTION_GROUP_PREFIX + ".";
    private const string APP_ACTION = "action.%s";
    private const string PINNED_ACTION = "pinned";
    private const string SWITCHEROO_ACTION = "switcheroo";
    private const string UNINSTALL_ACTION = "uninstall";
    private const string VIEW_ACTION = "view-in-appcenter";

    public string name { get; construct set; }
    public string description { get; private set; default = ""; }
    public string desktop_id { get; construct set; }
    public string exec { get; private set; }
    public string[] keywords { get; private set;}
    public Icon icon { get; private set; default = new ThemedIcon ("application-default-icon"); }
    public double popularity { get; set; }
    public string desktop_path { get; private set; }
    /** The desktop file's own description, if it has one. */
    public string? comment { get; private set; default = null; }
    public DesktopAppInfo? app_info { get; private set; default = null; }
    public string categories { get; private set; }
    public string generic_name { get; private set; default = ""; }
    public bool prefers_default_gpu { get; private set; default = false; }
    public AppType app_type { get; private set; default = AppType.APP; }

    private string? unity_sender_name = null;
    public bool count_visible { get; private set; default = false; }
    public int64 current_count { get; private set; default = 0; }

    public Synapse.Match? match { get; private set; default = null; }
    public Synapse.Match? target { get; private set; default = null; }

    private Slingshot.Backend.SwitcherooControl switcheroo_control;
    private GLib.SimpleAction pinned_action;
    private GLib.SimpleAction uninstall_action;
    private GLib.SimpleAction view_action;

    private bool watching_dock = false;
    private bool watching_appcenter = false;
    private string appstream_comp_id = "";

    construct {
        switcheroo_control = new Slingshot.Backend.SwitcherooControl ();
        // Both ask a service that answers in its own time, so they are asked well before a launch needs them
        GpuPreference.get_default ();
    }

    public App (GLib.DesktopAppInfo info) {

        app_type = AppType.APP;
        app_info = info;
        comment = info.get_description ();

        name = info.get_display_name ();
        description = info.get_description () ?? name;
        exec = info.get_commandline ();
        desktop_id = info.get_id ();
        desktop_path = info.get_filename ();
        keywords = info.get_keywords ();
        categories = info.get_categories ();
        generic_name = info.get_generic_name ();
        prefers_default_gpu = !info.get_boolean ("PrefersNonDefaultGPU");

        var desktop_icon = info.get_icon ();
        if (desktop_icon != null) {
            icon = desktop_icon;
        }
    }

    public App.from_command (string command) {
        app_type = AppType.COMMAND;

        name = command;
        description = _("Run this command…");
        exec = command;
        desktop_id = command;
        icon = new ThemedIcon ("system-run");
    }

    public App.from_synapse_match (Synapse.Match match, Synapse.Match? target = null) {
        app_type = AppType.SYNAPSE;

        name = match.title;
        description = match.description;

        if (match.match_type == Synapse.MatchType.CONTACT && match.has_thumbnail) {
            var file = File.new_for_path (match.thumbnail_path);
            icon = new FileIcon (file);
        } else if (match.icon_name != null) {
            icon = new ThemedIcon (match.icon_name);
        }

        if (match is Synapse.ApplicationMatch) {

            var app_match = (Synapse.ApplicationMatch) match;

            var matched = app_match.app_info;

            this.desktop_id = matched.get_id ();

            if (matched is DesktopAppInfo) {
                var desktop_app_info = (DesktopAppInfo) matched;
                this.app_info = desktop_app_info;
                this.desktop_path = desktop_app_info.get_filename ();
                this.prefers_default_gpu = !desktop_app_info.get_boolean ("PrefersNonDefaultGPU");
            }
        }

        this.match = match;
        this.target = target;
    }

    public bool launch () {
        try {
            switch (app_type) {
                case AppType.COMMAND:
                    debug (@"Launching command: $name");
                    Process.spawn_command_line_async (exec);
                    break;
                case AppType.APP:
                    launched (this); // Emit launched signal

                    var context = Gdk.Display.get_default ().get_app_launch_context ();
                    context.set_timestamp (Gdk.CURRENT_TIME);
                    switcheroo_control.apply_gpu_environment (context, uses_default_gpu (), gpu_app_id ());

                    app_info.launch (null, context);

                    debug (@"Launching application: $name");
                    break;
                case AppType.SYNAPSE:
                    if (match.match_type == Synapse.MatchType.SEARCH) {
                        start_search (match as Synapse.SearchMatch, target);
                        return false;
                    } else {
                        if (target == null) {
                            var actions = Backend.SynapseSearch.find_actions_for_match (match);
                            if (actions.is_empty) {
                                warning ("Unable to find actions for match type '%s'", match.match_type.to_string ());
                                return false;
                            }

                            actions.get (0).execute_with_target (match);
                        } else {
                            match.execute_with_target (target);
                        }
                    }
                    break;
            }
        } catch (Error e) {
            warning ("Failed to launch %s: %s", name, exec);
        }

        return true;
    }

    public void perform_unity_update (string sender_name, VariantIter prop_iter) {
        unity_sender_name = sender_name;

        string prop_key;
        Variant prop_value;
        while (prop_iter.next ("{sv}", out prop_key, out prop_value)) {
            if (prop_key == "count") {
                current_count = prop_value.get_int64 ();
            } else if (prop_key == "count-visible") {
                count_visible = prop_value.get_boolean ();
            }
        }
    }

    public void remove_launcher_entry (string sender_name) {
        if (unity_sender_name == sender_name) {
            unity_sender_name = null;
            count_visible = false;
            current_count = 0;
        }
    }

    // Whether this app runs on the default (integrated) GPU right now: the user's choice for the current power
    // state, else the app's own PrefersNonDefaultGPU.
    private bool uses_default_gpu () {
        return GpuPreference.get_default ().use_default_gpu (gpu_app_id (), !prefers_default_gpu);
    }

    // The id the user's graphics choices are stored under (the Flatpak app id, without ".desktop")
    private string gpu_app_id () {
        var id = desktop_id ?? "";
        return id.has_suffix (".desktop") ? id.substring (0, id.length - ".desktop".length) : id;
    }

    public Gtk.PopoverMenu get_context_menu (Gtk.Widget parent, GLib.MenuModel? extra = null) {
        var actions_section = new GLib.Menu ();
        var shell_section = new GLib.Menu ();

        var action_group = new SimpleActionGroup ();

        foreach (unowned var action in app_info.list_actions ()) {
            var simple_action = new SimpleAction (APP_ACTION.printf (action), null);
            simple_action.activate.connect (() => {
                var context = Gdk.Display.get_default ().get_app_launch_context ();
                context.set_timestamp (Gdk.CURRENT_TIME);

                app_info.launch_action (action, context);
                launched (this);
            });
            action_group.add_action (simple_action);

            actions_section.append (
                app_info.get_action_name (action),
                ACTION_PREFIX + APP_ACTION.printf (action)
            );
        }

        if (switcheroo_control != null && switcheroo_control.has_dual_gpu) {
            // Offer the *other* graphics card than the one this app normally uses right now (power state and the
            // user's choice in System Settings → Applications), as a one-off.
            bool other_gpu_is_default = !uses_default_gpu ();

            var switcheroo_action = new SimpleAction (SWITCHEROO_ACTION, null);
            switcheroo_action.activate.connect (() => {
                try {
                    var context = Gdk.Display.get_default ().get_app_launch_context ();
                    context.set_timestamp (Gdk.CURRENT_TIME);

                    switcheroo_control.apply_gpu_environment (context, other_gpu_is_default, gpu_app_id ());

                    app_info.launch (null, context);
                    launched (this);
                } catch (Error e) {
                    warning ("Failed to launch %s: %s", name, e.message);
                }
            });
            action_group.add_action (switcheroo_action);

            actions_section.append (
                _("Open with %s Graphics").printf (switcheroo_control.get_gpu_name (other_gpu_is_default)),
                ACTION_PREFIX + SWITCHEROO_ACTION
            );
        }

        if (Environment.find_program_in_path ("com.oculusdesktop.dock") != null) {
            var dock = Backend.Dock.get_default ();

            // What was last heard from the dock; its answer to asking again arrives with the menu up
            pinned_action = new SimpleAction.stateful (
                PINNED_ACTION, null, new Variant.boolean (dock.is_pinned (desktop_id))
            );
            pinned_action.change_state.connect (pinned_action_change_state);

            action_group.add_action (pinned_action);

            shell_section.append (
                _("Keep in _Dock"),
                ACTION_PREFIX + PINNED_ACTION
            );

            if (!watching_dock) {
                watching_dock = true;
                dock.notify["dbus"].connect (on_dock_changed);
                dock.pinned_changed.connect (on_pinned_changed);
            }

            on_dock_changed ();
        }

        if (Environment.find_program_in_path ("com.oculusdesktop.software") != null) {
            uninstall_action = new SimpleAction (UNINSTALL_ACTION, null);
            uninstall_action.activate.connect (action_uninstall);

            view_action = new SimpleAction (VIEW_ACTION, null);
            view_action.activate.connect (open_in_appcenter);

            action_group.add_action (uninstall_action);
            action_group.add_action (view_action);

            shell_section.append (
                _("Uninstall"),
                ACTION_PREFIX + UNINSTALL_ACTION
            );

            shell_section.append (
                _("View in Software"),
                ACTION_PREFIX + VIEW_ACTION
            );

            if (!watching_appcenter) {
                watching_appcenter = true;
                Backend.AppCenter.get_default ().notify["dbus"].connect (on_appcenter_changed);
            }

            update_appcenter_actions ();
            if (appstream_comp_id == "") {
                on_appcenter_changed ();
            }
        }

        var model = new GLib.Menu ();
        if (extra != null) {
            model.append_section (null, extra);
        }

        model.append_section (null, actions_section);
        model.append_section (null, shell_section);

        var context_menu = new Gtk.PopoverMenu.from_model (model) {
            has_arrow = false
        };
        context_menu.insert_action_group (ACTION_GROUP_PREFIX, action_group);
        context_menu.set_parent (parent);

        return context_menu;
    }

    private void action_uninstall () {
        var appcenter = Backend.AppCenter.get_default ();
        if (appcenter.dbus == null || appstream_comp_id == "") {
            return;
        }

        launched (this);

        appcenter.dbus.uninstall.begin (appstream_comp_id, (obj, res) => {
            try {
                appcenter.dbus.uninstall.end (res);
            } catch (GLib.Error e) {
                warning (e.message);
            }
        });
    }

    private void open_in_appcenter () {
        AppInfo.launch_default_for_uri_async.begin ("appstream://" + appstream_comp_id, null, null, (obj, res) => {
            try {
                AppInfo.launch_default_for_uri_async.end (res);
            } catch (Error error) {
                var message_dialog = new Granite.MessageDialog.with_image_from_icon_name (
                    "Unable to open %s in Software".printf (app_info.get_display_name ()),
                    "",
                    "dialog-error",
                    Gtk.ButtonsType.CLOSE
                );
                message_dialog.show_error_details (error.message);
                message_dialog.response.connect (message_dialog.destroy);
                message_dialog.present ();
            } finally {
                launched (this);
            }
        });
    }

    private void on_appcenter_changed () {
        find_component.begin ();
    }

    private async void find_component () {
        unowned var appcenter = Backend.AppCenter.get_default ();
        var proxy = appcenter.dbus;
        var found = "";
        if (proxy != null) {
            try {
                found = yield proxy.get_component_from_desktop_id (desktop_id);
            } catch (GLib.Error e) {
                warning (e.message);
            }
        }

        // Software may have gone, or come back, while it was answering
        if (proxy == appcenter.dbus) {
            appstream_comp_id = found;
            update_appcenter_actions ();
        }
    }

    private void update_appcenter_actions () {
        if (uninstall_action != null) {
            uninstall_action.set_enabled (appstream_comp_id != "");
            view_action.set_enabled (appstream_comp_id != "");
        }
    }

    private void on_dock_changed () {
        unowned var dock = Backend.Dock.get_default ();
        pinned_action.set_enabled (dock.dbus != null);
        on_pinned_changed ();
        dock.refresh.begin ();
    }

    private void on_pinned_changed () {
        // Set, not changed: that would tell the dock what it has just told us
        pinned_action.set_state (new Variant.boolean (Backend.Dock.get_default ().is_pinned (desktop_id)));
    }

    private void pinned_action_change_state (Variant? value) {
        pinned_action.set_state (value);
        Backend.Dock.get_default ().set_pinned.begin (desktop_id, value.get_boolean ());
    }
}
