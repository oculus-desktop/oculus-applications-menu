/* SPDX-License-Identifier: GPL-3.0-or-later */
// What typing finds, and what choosing a result does.

namespace SearchTest {
    Slingshot.Backend.SynapseSearch synapse;

    Gee.List<Synapse.Match> search (string text) {
        Gee.List<Synapse.Match>? found = null;
        bool done = false;
        synapse.search.begin (text, null, (obj, res) => {
            found = synapse.search.end (res);
            done = true;
        });
        Fixtures.spin_until (() => done);
        assert_nonnull (found);
        return found;
    }

    Synapse.Match? titled (Gee.List<Synapse.Match> matches, string title) {
        foreach (var match in matches) {
            if (match.title == title) {
                return match;
            }
        }
        return null;
    }

    Synapse.Match result (string text, string title) {
        Synapse.Match? match = null;
        Fixtures.spin_until (() => (match = titled (search (text), title)) != null);
        return match;
    }

    void test_apps () {
        // By name, keyword, description, generic name and command line
        foreach (var query in new string[] { "paint", "canvas", "pictures", "record paint.desktop" }) {
            result (query, "Paint");
        }
        result ("board", "Chess");
        assert_null (titled (search ("paint"), "Chess"));

        Fixtures.forget_calls ();
        result ("drawing", "New Drawing").execute (null);
        Fixtures.spin_until (() => Fixtures.ran ("new-drawing"));

        var paint = result ("paint", "Paint");
        var actions = Slingshot.Backend.SynapseSearch.find_actions_for_match (paint);
        assert_nonnull (titled (actions, "Run in Terminal"));
        titled (actions, "Run").execute_with_target (paint);
        Fixtures.spin_until (() => Fixtures.ran ("paint.desktop"));

        var app = new Slingshot.Backend.App.from_synapse_match (paint);
        assert_cmpstr (app.desktop_id, CompareOperator.EQ, "paint.desktop");
        Fixtures.forget_calls ();
        assert_true (app.launch ());
        Fixtures.spin_until (() => Fixtures.ran ("paint.desktop"));
    }

    void test_commands () {
        Fixtures.forget_calls ();
        var command = result ("greet the world", "Execute 'greet the world'");
        assert_true (new Slingshot.Backend.App.from_synapse_match (command).launch ());
        Fixtures.spin_until (() => Fixtures.ran ("greet the world"));

        // A command that was run is offered again from its beginning
        result ("greet th", "Execute 'greet the world'");

        // Never offer to delete things
        assert_null (titled (search ("rm -rf things"), "Execute 'rm -rf things'"));
    }

    void test_web_and_software () {
        Fixtures.forget_calls ();
        result ("example.org", "Open example.org in Fake Browser").execute (null);
        Fixtures.spin_until (() => Fixtures.ran ("browser:example.org") || Fixtures.ran ("browser:http://example.org")
            || Fixtures.ran ("browser:file://" + Environment.get_current_dir () + "/example.org"));

        result ("blender", "Search for blender in Fake Store").execute (null);
        Fixtures.spin_until (() => Fixtures.ran ("store:appstream://blender"));
    }

    void test_bookmarks () {
        DirUtils.create_with_parents (Fixtures.root + "/home/projects", 0700);
        DirUtils.create_with_parents (Fixtures.root + "/home/.secret", 0700);
        Fixtures.put (Fixtures.root + "/home/.config/gtk-3.0/bookmarks",
            "\nfile://%s/home/.secret Vault\nfile://%s/home/projects Workshop\n".printf (Fixtures.root, Fixtures.root));

        var bookmark = result ("worksh", "Open Workshop in Fake Files");
        assert_cmpstr (bookmark.icon_name, CompareOperator.EQ, "folder");
        Fixtures.forget_calls ();
        bookmark.execute (null);
        Fixtures.spin_until (() => Fixtures.ran ("com.oculusdesktop.files:file://%s/home/projects".printf (Fixtures.root))
            || Fixtures.ran ("com.oculusdesktop.files:%s/home/projects".printf (Fixtures.root)));

        // Hidden folders are not offered
        assert_null (titled (search ("vault"), "Open Vault in Fake Files"));

        var home = result ("home", "Open Home in Fake Files");
        assert_cmpstr (home.icon_name, CompareOperator.EQ, "user-home");
    }

    void test_windows () {
        // By title, or by the application's name, saying which workspace a window is on
        var photo = result ("holiday", "Holiday photo");
        assert_cmpstr (photo.description, CompareOperator.EQ, "Paint — Workspace 3");
        assert_cmpstr (result ("writer", "Quarterly report").description, CompareOperator.EQ, "Writer");
        // A window without a title goes by its application's name, next to the application itself
        var chess = 0;
        foreach (var match in search ("chess")) {
            if (match.title == "Chess") {
                chess++;
            }
        }
        assert_cmpint (chess, CompareOperator.EQ, 2);

        Fixtures.forget_calls ();
        photo.execute (null);
        Fixtures.spin_until (() => Fixtures.called ("focus 12"));
    }

    void test_files () {
        var file = result ("budget", "budget.txt");
        assert_cmpstr (file.description, CompareOperator.EQ, Fixtures.root + "/home");
        assert_cmpint (file.match_type, CompareOperator.EQ, Synapse.MatchType.GENERIC_URI);
        // Hidden files stay out
        assert_null (titled (search ("budget"), ".budget.swp"));
    }

    void test_settings_pages () {
        search ("x");
        var worker = "unix:abstract=/tmp/dbus-applications-menu-%u".printf ((uint) Posix.getpid ());
        DBusConnection? connection = null;
        bool sent = false;
        DBusConnection.new_for_address.begin (worker, DBusConnectionFlags.AUTHENTICATION_CLIENT, null, null, (obj, res) => {
            try {
                connection = DBusConnection.new_for_address.end (res);
            } catch (Error e) {
                error (e.message);
            }
            var plugs = new Variant.parsed (
                "([('Displays', 'preferences-desktop-display', 'display', @as []), " +
                "('Displays → Night Light', 'night-light-symbolic', 'display/night', ['Displays', 'Night Light'])],)"
            );
            connection.call.begin (
                null, "/io/elementary/applicationsmenu", "io.elementary.ApplicationsMenu.Switchboard", "SetPlugs",
                plugs, null, DBusCallFlags.NONE, -1, null, (o, r) => {
                    try {
                        connection.call.end (r);
                    } catch (Error e) {
                        error (e.message);
                    }
                    sent = true;
                }
            );
        });
        Fixtures.spin_until (() => sent);

        var page = result ("night", "Displays → Night Light");
        assert_cmpstr (page.description, CompareOperator.EQ, "Open Displays → Night Light settings");
        result ("displays", "Displays");

        Fixtures.forget_calls ();
        page.execute (null);
        Fixtures.spin_until (() => Fixtures.ran ("settings:settings://display/night"));
    }

    // The helper that reads the Settings pages: it sends them to whoever started it, then leaves
    void test_settings_helper () {
        var executable = Environment.get_variable ("SWITCHBOARD_HELPER");
        var server = new Synapse.WorkerLinkStandIn (Fixtures.root);
        try {
            var helper = new Subprocess (
                SubprocessFlags.STDERR_SILENCE, executable, "--dbus-address=" + server.address
            );
            bool exited = false;
            helper.wait_check_async.begin (null, (obj, res) => {
                try {
                    helper.wait_check_async.end (res);
                } catch (Error e) {
                    error (e.message);
                }
                exited = true;
            });
            Fixtures.spin_until (() => exited);
            assert_true (server.received);

            var without_address = new Subprocess (SubprocessFlags.STDERR_PIPE, executable);
            string errors;
            without_address.communicate_utf8 (null, null, null, out errors);
            assert_cmpint (without_address.get_exit_status (), CompareOperator.EQ, 1);
            assert_true ("--dbus-address argument is mandatory" in errors);

            var unknown = new Subprocess (SubprocessFlags.STDERR_PIPE, executable, "--nonsense");
            unknown.communicate_utf8 (null, null, null, out errors);
            assert_cmpint (unknown.get_exit_status (), CompareOperator.EQ, 1);
            assert_true ("--help" in errors);
        } catch (Error e) {
            error (e.message);
        }
    }

    string copied () {
        var clipboard = Gdk.Display.get_default ().get_clipboard ();
        string? text = null;
        bool done = false;
        clipboard.read_text_async.begin (null, (obj, res) => {
            try {
                text = clipboard.read_text_async.end (res);
            } catch (Error e) {
                error (e.message);
            }
            done = true;
        });
        Fixtures.spin_until (() => done);
        return text;
    }

    // A sum or a conversion is shown as its answer, and choosing it copies that
    void test_sums () {
        result ("6*7", "42").execute (null);
        assert_cmpstr (copied (), CompareOperator.EQ, "42");

        Synapse.Match? converted = null;
        foreach (var match in search ("km=>m")) {
            if (match.title.has_prefix ("1000 (")) {
                converted = match;
            }
        }
        assert_nonnull (converted);
        converted.execute (null);
        assert_cmpstr (copied (), CompareOperator.EQ, "1000");
    }

    // Only the last of two searches in a row answers
    void test_superseded () {
        Gee.List<Synapse.Match>? first = null;
        Gee.List<Synapse.Match>? second = null;
        int done = 0;
        synapse.search.begin ("pai", null, (obj, res) => {
            first = synapse.search.end (res);
            done++;
        });
        synapse.search.begin ("chess", null, (obj, res) => {
            second = synapse.search.end (res);
            done++;
        });
        Fixtures.spin_until (() => done == 2);
        assert_null (first);
        assert_nonnull (second);
    }

    public void register () {
        synapse = new Slingshot.Backend.SynapseSearch ();
        var suite = new TestSuite ("search");
        suite.add (new TestCase (
            "apps", Fixtures.case_up, (fixture) => test_apps (), Fixtures.case_down
        ));
        suite.add (new TestCase (
            "superseded", Fixtures.case_up, (fixture) => test_superseded (), Fixtures.case_down
        ));
        suite.add (new TestCase (
            "commands", Fixtures.case_up, (fixture) => test_commands (), Fixtures.case_down
        ));
        suite.add (new TestCase (
            "web-and-software", Fixtures.case_up, (fixture) => test_web_and_software (), Fixtures.case_down
        ));
        suite.add (new TestCase (
            "bookmarks", Fixtures.case_up, (fixture) => test_bookmarks (), Fixtures.case_down
        ));
        suite.add (new TestCase (
            "windows", Fixtures.case_up, (fixture) => test_windows (), Fixtures.case_down
        ));
        suite.add (new TestCase (
            "files", Fixtures.case_up, (fixture) => test_files (), Fixtures.case_down
        ));
        suite.add (new TestCase (
            "settings-pages", Fixtures.case_up, (fixture) => test_settings_pages (), Fixtures.case_down
        ));
        suite.add (new TestCase (
            "settings-helper", Fixtures.case_up, (fixture) => test_settings_helper (), Fixtures.case_down
        ));
        suite.add (new TestCase (
            "sums", Fixtures.case_up, (fixture) => test_sums (), Fixtures.case_down
        ));
        TestSuite.get_root ().add_suite ((owned) suite);
    }
}

/** A stand-in for the launcher's end of the helper's private connection. */
public class Synapse.WorkerLinkStandIn : Object {
    public string address;
    public bool received = false;
    private DBusServer server;
    private Pages pages;

    [DBus (name = "io.elementary.ApplicationsMenu.Switchboard")]
    public class Pages : Object {
        internal unowned WorkerLinkStandIn owner;
        public void set_plugs (Synapse.PlugInfo[] plugs) throws Error {
            owner.received = true;
        }
    }

    public WorkerLinkStandIn (string dir) {
        try {
            pages = new Pages ();
            pages.owner = this;
            server = new DBusServer.sync ("unix:path=" + dir + "/helper.socket", DBusServerFlags.NONE, DBus.generate_guid ());
            address = server.client_address;
            server.new_connection.connect ((connection) => {
                try {
                    connection.register_object ("/io/elementary/applicationsmenu", pages);
                } catch (Error e) {
                    error (e.message);
                }
                connection.ref ();
                return true;
            });
            server.start ();
        } catch (Error e) {
            error (e.message);
        }
    }
}
