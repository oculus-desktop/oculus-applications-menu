// -*- Mode: vala; indent-tabs-mode: nil; tab-width: 4 -*-
//
//  Copyright (C) 2011-2012 Giulio Collura
//
//  This program is free software: you can redistribute it and/or modify
//  it under the terms of the GNU General Public License as published by
//  the Free Software Foundation, either version 3 of the License, or
//  (at your option) any later version.
//
//  This program is distributed in the hope that it will be useful,
//  but WITHOUT ANY WARRANTY; without even the implied warranty of
//  MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
//  GNU General Public License for more details.
//
//  You should have received a copy of the GNU General Public License
//  along with this program.  If not, see <http://www.gnu.org/licenses/>.
//

namespace Slingshot.Backend {

    public class SynapseSearch : Object {

        private static Type[] plugins = {
            typeof (Synapse.CalculatorPlugin),
            typeof (Synapse.ConverterPlugin),
            typeof (Synapse.CommandPlugin),
            typeof (Synapse.DesktopFilePlugin),
            typeof (Synapse.SwitchboardPlugin),
            typeof (Synapse.SystemManagementPlugin),
            typeof (Synapse.WindowsPlugin),
            typeof (Synapse.LinkPlugin),
            typeof (Synapse.AppcenterPlugin),
            typeof (Synapse.FileBookmarkPlugin),
            typeof (Synapse.LocalSearchPlugin)
        };

        private static Synapse.DataSink? sink = null;
        private static Gee.HashMap<string,Gdk.Pixbuf> favicon_cache;

        Cancellable? current_search = null;

        public SynapseSearch () {

            if (sink == null) {
                sink = new Synapse.DataSink ();
                foreach (var plugin in plugins) {
                    sink.register_static_plugin (plugin);
                }

                favicon_cache = new Gee.HashMap<string,Gdk.Pixbuf> ();
            }
        }

        public async Gee.List<Synapse.Match>? search (string text, Synapse.SearchProvider? provider = null) {

            // What the last keystroke asked for is of no more use, to anyone
            if (current_search != null) {
                current_search.cancel ();
            }

            var cancellable = new Cancellable ();
            current_search = cancellable;

            if (provider == null)
                provider = sink;

            var results = new Synapse.ResultSet ();

            try {
                var matches = yield provider.search (text, Synapse.QueryFlags.ALL, results, cancellable);
                return cancellable.is_cancelled () ? null : matches;
            } catch (Synapse.SearchError.SEARCH_CANCELLED e) {
                debug ("Search for a text since changed");
            } catch (Error e) {
                warning (e.message);
            }

            return null;
        }

        public static Gee.List<Synapse.Match> find_actions_for_match (Synapse.Match match) {
            return sink.find_actions_for_match (match, null, Synapse.QueryFlags.ALL);
        }

        /* The icon of a match that names a file, read without waiting for the disk */
        public static async Gdk.Pixbuf? load_pathicon_for_match (Synapse.Match match, int size) {
            try {
                // All of it first: decoders want the whole picture, and a slow disk hands it over in pieces
                uint8[] contents;
                yield File.new_for_path (match.icon_name).load_contents_async (null, out contents, null);
                var stream = new MemoryInputStream.from_data (contents);
                return yield new Gdk.Pixbuf.from_stream_at_scale_async (stream, size, size, true);
            } catch (Error e) {
                if (!(e is IOError.NOT_FOUND)) {
                    warning (e.message);
                }
            }

            return null;
        }
    }
}
