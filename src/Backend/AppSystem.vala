/*
 * Copyright 2011-2021 elementary, Inc. (https://elementary.io)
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

public class Slingshot.Backend.AppSystem : Object {
    /** The apps are first known, or are not what they were. */
    public signal void changed ();

    public Gee.HashMap<string, Gee.ArrayList<App>> apps { get; private set; default = null; }

    /** Whether the apps have been read yet. */
    public bool loaded { get; private set; default = false; }

    /** How often the list by name was put together. */
    public uint sorts { get; private set; default = 0; }

    private const int MENU_REFRESH_TIMEOUT_SECONDS = 3;
    private uint refresh_timeout_id = 0;

    private Gee.ArrayList<App> by_name = new Gee.ArrayList<App> ();
    private Gee.HashMap<string, App> by_id = new Gee.HashMap<string, App> ();
    // The apps showing something a sender asked for, so that the other senders cost nothing
    private Gee.HashMap<string, Gee.HashSet<App>> senders = new Gee.HashMap<string, Gee.HashSet<App>> ();
    private string signature = "";
    // What senders said of an app before the apps were read: by sender, then desktop id, then property
    private Gee.HashMap<string, Gee.HashMap<string, Gee.HashMap<string, Variant>>> early =
        new Gee.HashMap<string, Gee.HashMap<string, Gee.HashMap<string, Variant>>> ();

    private AppIndex index;

    private RelevancyService rl_service;

    private static WeakRef shared;

    /** The one the menu and the Home Screen show. */
    public static AppSystem get_default () {
        var system = (AppSystem?) shared.get ();
        if (system == null) {
            system = new AppSystem ();
            shared.set (system);
        }

        return system;
    }

    construct {
        rl_service = new RelevancyService ();
        rl_service.update_complete.connect (update_popularity);

        index = AppIndex.get_default ();
        index.changed.connect (queue_update_app_system);

        apps = new Gee.HashMap<string, Gee.ArrayList<App>> ();

        reload.begin ();
    }

    private void queue_update_app_system () {
        if (refresh_timeout_id != 0) {
            GLib.Source.remove (refresh_timeout_id);
            refresh_timeout_id = 0;
        }

        refresh_timeout_id = GLib.Timeout.add_seconds (MENU_REFRESH_TIMEOUT_SECONDS, () => {
            reload.begin ();
            refresh_timeout_id = 0;

            return GLib.Source.REMOVE;
        });
    }

    /** Reads the apps again if they may have changed, and says so only if they have. */
    public async void reload () {
        debug ("Updating Applications menu tree…");
        rl_service.refresh_popularity ();

        var infos = yield index.load ();
        var shown = new Gee.ArrayList<DesktopAppInfo> ();
        foreach (var desktop_app in infos) {
            if (!desktop_app.should_show () || AiSwitch.hides (desktop_app) || desktop_app.get_boolean ("Terminal")) {
                continue;
            }

            shown.add (desktop_app);
        }

        var latest = describe (shown);
        if (loaded && latest == signature) {
            return;
        }

        signature = latest;
        update_categories_index (shown);
        loaded = true;
        apply_early_entries ();
        changed ();
    }

    // Everything about the apps that is shown or acted on
    private static string describe (Gee.List<DesktopAppInfo> infos) {
        var lines = new Gee.ArrayList<string> ();
        foreach (var info in infos) {
            var icon = info.get_icon ();
            lines.add (string.joinv ("\t", {
                info.get_id (), info.get_filename () ?? "", info.get_display_name (), info.get_generic_name () ?? "",
                info.get_description () ?? "", info.get_commandline () ?? "", info.get_categories () ?? "",
                icon != null ? (icon.to_string () ?? "") : "", string.joinv (";", info.get_keywords ()),
                info.get_boolean ("PrefersNonDefaultGPU").to_string (), string.joinv (";", info.list_actions ())
            }));
        }

        lines.sort ();
        var text = new StringBuilder ();
        foreach (var line in lines) {
            text.append (line).append_c ('\n');
        }

        return text.str;
    }

    private void update_categories_index (Gee.List<DesktopAppInfo> infos) {
        var categories = new Gee.ArrayList<Category> ();

        categories.add (
            new Category (_("Accessories")) {
                included_categories = { "Utility" },
                // Accessibility spec must have either the Utility or Settings category, and we display an accessibility
                // submenu already for the ones that do not have Settings, so don't display accessibility applications here
                excluded_categories = { "Accessibility", "System" }
            }
        );

        categories.add (
            new Category (_("Universal Access")) {
                included_categories = { "Accessibility" },
                excluded_categories = { "Settings" },
                // Do not display OnBoard; it belongs to a11y plug
                excluded_applications = { "onboard.desktop" }
            }
        );

        categories.add (
            new Category (_("Programming")) {
                included_categories = { "Development" }
            }
        );

        categories.add (
            new Category (_("Education")) {
                included_categories = { "Education" },
                excluded_categories = { "Science" }
            }
        );

        categories.add (
            new Category (_("Science")) {
                included_categories = { "Science", "Education" }
            }
        );

        categories.add (
            new Category (_("Games")) {
                included_categories = { "Game" }
            }
        );

        categories.add (
            new Category (_("Graphics")) {
                included_categories = { "Graphics" }
            }
        );

        categories.add (
            new Category (_("Internet")) {
                included_categories = { "Network" }
            }
        );

        categories.add (
            new Category (_("Sound & Video")) {
                included_categories = { "AudioVideo" }
            }
        );

        categories.add (
            new Category (_("Office")) {
                included_categories = { "Office" }
            }
        );

        categories.add (
            new Category (_("System Tools")) {
                included_categories = { "System", "Administration" },
                excluded_categories = { "Game" },
                excluded_applications = { "htop.desktop" },
            }
        );

        var other_category =
            new Category (_("Other"), true) {
                excluded_categories = { "Core", "Screensaver", "Settings" },
                excluded_applications = { "htop.desktop", "onboard.desktop" }
            };

        foreach (var desktop_app in infos) {
            bool found_category = false;
            foreach (var category in categories) {
                if (category.add_app_if_matches (desktop_app)) {
                    found_category = true;
                }
            }

            if (!found_category) {
                other_category.add_app_if_matches (desktop_app);
            }
        }

        if (other_category.apps.size > 0) {
            categories.add (other_category);
        }

        apps.clear ();
        foreach (var cat in categories) {
            if (cat.apps.size > 0) {
                apps.set (cat.name, cat.apps);
            }
        }

        by_name = new Gee.ArrayList<App> ();
        by_id.clear ();
        senders.clear ();
        var execs = new Gee.HashSet<string> ();
        foreach (Gee.ArrayList<App> category in apps.values) {
            foreach (App app in category) {
                if (execs.add (app.exec)) {
                    by_name.add (app);
                    by_id[app.desktop_id] = app;
                }
            }
        }

        by_name.sort (sort_apps_by_name);
        sorts++;
    }

    private void update_popularity () {
        foreach (Gee.ArrayList<App> category in apps.values)
            foreach (App app in category)
                app.popularity = rl_service.get_app_popularity (app.desktop_id);
    }

    /** Every app once, in alphabetical order. */
    public Gee.List<App> get_apps_by_name () {
        return by_name.read_only_view;
    }

    public void update_launcher_entry (string sender_name, Variant parameters) {
        // Kept at once, so that a sender that leaves again is forgotten along with it
        if (!loaded) {
            keep_early_entry (sender_name, parameters);
            return;
        }

        // Wait to let further update requests come in to catch the case where one application
        // sends out multiple LauncherEntry-updates with different application-uris, e.g. Nautilus
        Idle.add (() => {
            string app_uri;
            VariantIter prop_iter;
            parameters.get ("(sa{sv})", out app_uri, out prop_iter);

            if (app_uri.has_prefix ("application://")) {
                apply_entry (sender_name, app_uri.substring ("application://".length), prop_iter);
            }

            return Source.REMOVE;
        });
    }

    private void apply_entry (string sender_name, string desktop_id, VariantIter prop_iter) {
        var app = by_id[desktop_id];
        if (app != null) {
            if (!senders.has_key (sender_name)) {
                senders[sender_name] = new Gee.HashSet<App> ();
            }

            senders[sender_name].add (app);
            app.perform_unity_update (sender_name, prop_iter);
        }
    }

    // An update names only what it changes, so the latest of each property is kept
    private void keep_early_entry (string sender_name, Variant parameters) {
        string app_uri;
        VariantIter prop_iter;
        parameters.get ("(sa{sv})", out app_uri, out prop_iter);
        if (!app_uri.has_prefix ("application://")) {
            return;
        }

        var desktop_id = app_uri.substring ("application://".length);
        if (!early.has_key (sender_name)) {
            early[sender_name] = new Gee.HashMap<string, Gee.HashMap<string, Variant>> ();
        }

        if (!early[sender_name].has_key (desktop_id)) {
            early[sender_name][desktop_id] = new Gee.HashMap<string, Variant> ();
        }

        string key;
        Variant value;
        while (prop_iter.next ("{sv}", out key, out value)) {
            early[sender_name][desktop_id][key] = value;
        }
    }

    private void apply_early_entries () {
        foreach (var sender in early.entries) {
            foreach (var entry in sender.value.entries) {
                var properties = new VariantBuilder (new VariantType ("a{sv}"));
                foreach (var property in entry.value.entries) {
                    properties.add ("{sv}", property.key, property.value);
                }

                var latest = properties.end ();
                apply_entry (sender.key, entry.key, latest.iterator ());
            }
        }

        early.clear ();
    }

    public void remove_launcher_entry (string sender_name) {
        // Every name that leaves the bus comes through here, and hardly any of them ever sent anything
        early.unset (sender_name);
        Gee.HashSet<App> sent;
        if (senders.unset (sender_name, out sent)) {
            foreach (var app in sent) {
                app.remove_launcher_entry (sender_name);
            }
        }
    }

    private static int sort_apps_by_name (Backend.App a, Backend.App b) {
        return a.name.collate (b.name);
    }
}
