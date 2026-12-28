/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

namespace Synapse {
    public struct GalaWindow {
        public uint64 uid;
        public HashTable<string, Variant> properties;
    }

    [DBus (name = "com.oculusdesktop.gala.DesktopIntegration")]
    public interface GalaDesktopIntegration : Object {
        public const string UNIQUE_NAME = "com.oculusdesktop.gala.DesktopIntegration";
        public const string OBJECT_PATH = "/com/oculusdesktop/gala/DesktopIntegration";

        public abstract async GalaWindow[] get_windows () throws GLib.Error;
        public abstract async int get_active_workspace () throws GLib.Error;
        public abstract async void focus_window (uint64 uid) throws GLib.Error;
    }

    /**
     * Open windows as search results: typing part of a window's title or of its application's name offers to jump
     * to that window, wherever it is (another workspace included). Windows come from Gala's desktop interface, so
     * the plugin only does something where Gala is the window manager.
     */
    public class WindowsPlugin : Object, Activatable, ItemProvider {
        public bool enabled { get; set; default = true; }

        private static GalaDesktopIntegration? gala_proxy = null;

        /* One for everything that asks, made without holding up the panel: it follows Gala through restarts */
        public static async GalaDesktopIntegration gala () throws GLib.Error {
            if (gala_proxy == null || ((DBusProxy) gala_proxy).g_connection.is_closed ()) {
                gala_proxy = yield Bus.get_proxy (
                    BusType.SESSION, GalaDesktopIntegration.UNIQUE_NAME, GalaDesktopIntegration.OBJECT_PATH
                );
            }

            return gala_proxy;
        }

        public void activate () { }

        public void deactivate () { }

        public class WindowMatch : Synapse.Match {
            public uint64 uid { get; construct; }

            public WindowMatch (uint64 uid, string title, string description, string icon_name) {
                Object (
                    uid: uid,
                    title: title,
                    description: description,
                    icon_name: icon_name,
                    match_type: MatchType.ACTION,
                    has_thumbnail: false
                );
            }

            public override void execute (Match? match) {
                focus.begin ();
            }

            private async void focus () {
                try {
                    var proxy = yield gala ();
                    yield proxy.focus_window (uid);
                } catch (Error e) {
                    warning ("Couldn't focus window: %s", e.message);
                }
            }
        }

        static void register_plugin () {
            DataSink.PluginRegistry.get_default ().register_plugin (
                typeof (WindowsPlugin),
                "preferences-system-windows",
                register_plugin,
                // Whether Gala is there is only known when asking it; without it a search simply finds no windows
                true
            );
        }

        static construct {
            register_plugin ();
        }

        public async ResultSet? search (Query q) throws SearchError {
            if (!(QueryFlags.ACTIONS in q.query_type)) {
                return null;
            }

            var installed = Slingshot.Backend.AppIndex.get_default ();
            yield installed.load ();

            GalaWindow[] windows;
            int active_workspace = -1;
            try {
                var proxy = yield gala ();
                windows = yield proxy.get_windows ();
                active_workspace = yield proxy.get_active_workspace ();
            } catch (Error e) {
                debug ("No window list from Gala: %s", e.message);
                return null;
            }

            q.check_cancellable ();

            var matchers = Query.get_matchers_for_query (
                q.query_string,
                0,
                RegexCompileFlags.OPTIMIZE | RegexCompileFlags.CASELESS
            );

            var result = new ResultSet ();
            foreach (var window in windows) {
                var properties = window.properties;
                string title = properties.contains ("title") ? properties["title"].get_string () : "";
                string app_id = properties.contains ("app-id") ? properties["app-id"].get_string () : "";

                string app_name = app_id;
                string icon_name = "application-x-executable";
                var info = installed.lookup (app_id.has_suffix (".desktop") ? app_id : app_id + ".desktop");
                if (info != null) {
                    app_name = info.get_display_name ();
                    if (info.get_icon () != null) {
                        icon_name = info.get_icon ().to_string ();
                    }
                }

                foreach (var matcher in matchers) {
                    // The title is what you are looking for most of the time; the application name is the fallback
                    int score = -1;
                    if (title != "" && matcher.key.match (title)) {
                        score = matcher.value;
                    } else if (app_name != "" && matcher.key.match (app_name)) {
                        score = matcher.value - Match.Score.INCREMENT_SMALL;
                    }

                    if (score < 0) {
                        continue;
                    }

                    string description = app_name;
                    bool all_workspaces = properties.contains ("on-all-workspaces") && properties["on-all-workspaces"].get_boolean ();
                    if (!all_workspaces && properties.contains ("workspace-index")) {
                        int index = properties["workspace-index"].get_int32 ();
                        if (index != active_workspace) {
                            description = _("%s — Workspace %d").printf (app_name, index + 1);
                        }
                    }

                    // Windows that are open are what the user most likely means, so they rank above other matches
                    result.add (
                        new WindowMatch (window.uid, title != "" ? title : app_name, description, icon_name),
                        score + Match.Score.INCREMENT_LARGE
                    );
                    break;
                }
            }

            q.check_cancellable ();
            return result;
        }
    }
}
