/*
 * SPDX-License-Identifier: GPL-2.0-or-later
 * Oculus Desktop downstream (oculus/launcher-extras): not for elementary upstream.
 * Removal condition: elementary ships its own indexed file search in Slingshot.
 */

namespace Synapse {
    /**
     * File name search backed by the user's localsearch (tinysparql) index.
     * Only files localsearch already indexes are returned, so the user's indexing
     * settings (folders, privacy) decide what can ever show up here.
     */
    public class LocalSearchPlugin : Object, Activatable, ItemProvider {
        private const string MINER_NAME = "org.freedesktop.Tracker3.Miner.Files";
        private const int MAX_HITS = 6;
        private const int FETCH_LIMIT = 16; // the index can list one file more than once
        private const int MIN_QUERY_LENGTH = 3;

        public bool enabled { get; set; default = true; }

        public void activate () { }
        public void deactivate () { }

        public class Result : Synapse.Match, Synapse.UriMatch {
            public int default_relevancy { get; set; default = 0; }
            public string uri { get; set; }
            public Synapse.QueryFlags file_type { get; set; default = Synapse.QueryFlags.FILES; }
            public string mime_type { get; set; default = ""; }

            public Result (string uri, string name, string? mime) {
                var file = File.new_for_uri (uri);
                var parent = file.get_parent ();
                var content_type = mime ?? "application/octet-stream";
                var icon_name = "text-x-generic";
                var themed = ContentType.get_icon (content_type) as ThemedIcon;
                if (themed != null) {
                    // First name the icon theme really has (e.g. text-plain is missing, text-x-generic is not)
                    var theme = Gtk.IconTheme.get_for_display (Gdk.Display.get_default ());
                    foreach (unowned var candidate in themed.get_names ()) {
                        if (theme.has_icon (candidate)) {
                            icon_name = candidate;
                            break;
                        }
                    }
                }

                Object (
                    uri: uri,
                    title: name,
                    description: parent != null ? (parent.get_path () ?? parent.get_uri ()) : uri,
                    icon_name: icon_name,
                    match_type: MatchType.GENERIC_URI,
                    has_thumbnail: false,
                    mime_type: content_type
                );
            }

            public override void execute (Match? match) {
                try {
                    AppInfo.launch_default_for_uri (uri, null);
                } catch (Error e) {
                    warning ("Could not open %s: %s", uri, e.message);
                }
            }
        }

        static void register_plugin () {
            DataSink.PluginRegistry.get_default ().register_plugin (
                typeof (LocalSearchPlugin),
                "system-search",
                register_plugin,
                true // the miner lives on the session bus; get_connection () copes when it is absent
            );
        }

        static construct {
            register_plugin ();
        }

        private Tsparql.SparqlConnection? connection = null;

        private int64 retry_after = 0;

        private async Tsparql.SparqlConnection? get_connection () {
            if (connection == null && get_monotonic_time () >= retry_after) {
                try {
                    connection = yield Tsparql.SparqlConnection.bus_new_async (MINER_NAME, null, null, null);
                } catch (Error e) {
                    debug ("localsearch is not available: %s", e.message);
                    retry_after = get_monotonic_time () + 30 * TimeSpan.SECOND; // do not retry on every keystroke
                }
            }
            return connection;
        }

        public bool handles_query (Query query) {
            return QueryFlags.FILES in query.query_type;
        }

        public async ResultSet? search (Query q) throws SearchError {
            var text = q.query_string.strip ();
            if (text.length < MIN_QUERY_LENGTH) {
                return null;
            }

            var conn = yield get_connection ();
            q.check_cancellable ();
            if (conn == null) {
                return null;
            }

            var results = new ResultSet ();
            try {
                // The search text is bound as a parameter, never spliced into the query.
                var statement = conn.query_statement ("""
                    SELECT ?url ?name ?mime WHERE {
                        ?f a nfo:FileDataObject ;
                           nie:url ?url ;
                           nfo:fileName ?name .
                        OPTIONAL { ?f nie:mimeType ?mime }
                        FILTER (CONTAINS (LCASE (?name), LCASE (~text)))
                    }
                    ORDER BY DESC (nfo:fileLastAccessed (?f)) LIMIT ~limit
                """, q.cancellable);
                statement.bind_string ("text", text);
                statement.bind_int ("limit", FETCH_LIMIT);

                var cursor = yield statement.execute_async (q.cancellable);
                var rank = Match.Score.BELOW_AVERAGE;
                var seen = new Gee.HashSet<string> ();
                while (seen.size < MAX_HITS && yield cursor.next_async (q.cancellable)) {
                    var uri = cursor.get_string (0);
                    var name = cursor.get_string (1);
                    if (uri == null || name == null || name.has_prefix (".") || !seen.add (uri)) {
                        continue;
                    }
                    results.add (new Result (uri, name, cursor.get_string (2)), rank);
                    rank -= Match.Score.INCREMENT_MINOR;
                }
                cursor.close ();
            } catch (Error e) {
                if (!(e is IOError.CANCELLED)) {
                    debug ("localsearch query failed: %s", e.message);
                }
            }

            q.check_cancellable ();
            return results;
        }
    }
}
