/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop Project
 */

/* How often things were used in the last four weeks, from the desktop's activity log (oculus-activity). Without the
 * service, or with history off, nothing is ranked. */
namespace Synapse {
    public struct ActivityPopular {
        public string url;
        public uint count;
    }

    [DBus (name = "com.oculusdesktop.Activity1")]
    public interface ActivityLog : Object {
        private const int64 FOUR_WEEKS = 28 * 24 * 60 * 60;
        private const uint LIMIT = 256;

        public abstract async ActivityPopular[] get_popular (string kind, int64 since, uint limit) throws Error;

        /* Something was recorded or forgotten */
        public signal void changed ();

        /* Asking may start the service, which takes as long as it takes */
        public static async ActivityLog? connect_service () {
            try {
                return yield Bus.get_proxy<ActivityLog> (BusType.SESSION, "com.oculusdesktop.Activity1",
                                                         "/com/oculusdesktop/Activity1",
                                                         DBusProxyFlags.DO_NOT_LOAD_PROPERTIES);
            } catch (Error e) {
                warning ("No activity log: %s", e.message);
                return null;
            }
        }

        /* A weight from 0 to 1 for each address of one kind, the most used highest */
        public static async void load_popularity (ActivityLog log, string kind, Gee.Map<string, float?> into) {
            try {
                var since = new DateTime.now_utc ().to_unix () - FOUR_WEEKS;
                var popular = yield log.get_popular (kind, since, LIMIT);
                for (int i = 0; i < popular.length; i++) {
                    into[popular[i].url] = 1.0f / Math.powf (i + 1, 0.5f);
                }
            } catch (Error e) {
                debug ("No activity of kind %s: %s", kind, e.message);
            }
        }
    }
}
