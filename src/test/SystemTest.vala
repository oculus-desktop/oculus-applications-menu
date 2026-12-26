/* SPDX-License-Identifier: GPL-3.0-or-later */
// Power and session actions, the graphics card an app gets, and what an app's context menu does.

namespace SystemTest {
    Synapse.Match? action (Synapse.SystemManagementPlugin plugin, string query) {
        Synapse.ResultSet? results = null;
        bool done = false;
        plugin.search.begin (Synapse.Query (0, query, Synapse.QueryFlags.ALL), (obj, res) => {
            try {
                results = plugin.search.end (res);
            } catch (Error e) {
                error (e.message);
            }
            done = true;
        });
        Fixtures.spin_until (() => done);
        var found = results.get_sorted_list ();
        return found.is_empty ? null : found[0];
    }

    void run (Synapse.SystemManagementPlugin plugin, string query, string expected) {
        var match = action (plugin, query);
        assert_nonnull (match);
        match.execute (null);
        Fixtures.spin_until (() => Fixtures.called (expected));
    }

    void test_system_actions () {
        var plugin = new Synapse.SystemManagementPlugin ();
        // Logind fails to say whether it can hibernate, and UPower says yes
        Fixtures.spin_until (() => action (plugin, "hibernate") != null);
        // Logind says no to restarting, and no bootc is installed
        assert_null (action (plugin, "restart"));
        if (!FileUtils.test ("/usr/bin/bootc", FileTest.IS_EXECUTABLE)) {
            assert_null (action (plugin, "upgrade"));
        }
        assert_cmpstr (action (plugin, "turn off").title, CompareOperator.EQ, "Shut Down");

        run (plugin, "lock", "lock");
        run (plugin, "logout", "log out");
        run (plugin, "suspend", "logind suspend");
        run (plugin, "hibernate", "logind hibernate");
        run (plugin, "shutdown", "logind power off");

        // When logind refuses, the older services are asked
        Fixtures.forget_calls ();
        Fakes.logind.broken = true;
        run (plugin, "shutdown", "consolekit stop");
        run (plugin, "hibernate", "upower hibernate");
        assert_true (Fixtures.called ("upower about to sleep"));
        run (plugin, "suspend", "upower suspend");
        assert_false (Fixtures.called ("logind suspend"));

        Fakes.logind.reboot_answer = "fail";
        var second = new Synapse.SystemManagementPlugin ();
        Fixtures.spin_until (() => action (second, "reboot") != null);
        run (second, "reboot", "consolekit restart");

        Fakes.logind.broken = false;
        run (second, "reboot", "logind reboot");
        Fakes.logind.reboot_answer = "no";
    }

    Slingshot.Backend.App paint () {
        return new Slingshot.Backend.App (new DesktopAppInfo ("paint.desktop"));
    }

    void test_graphics_card () {
        var preference = Slingshot.Backend.GpuPreference.get_default ();
        var settings = new Settings ("io.elementary.settings-daemon.graphics");
        assert_cmpstr (preference.get_choice ("paint"), CompareOperator.EQ, "default");
        assert_true (preference.use_default_gpu ("paint", false));
        assert_false (preference.use_default_gpu ("paint", true));

        var changes = 0;
        var handler = preference.changed.connect (() => changes++);
        settings.set_value ("app-gpu", new Variant.parsed ("{'paint': ('discrete', 'integrated')}"));
        Fixtures.spin_until (() => changes > 0);
        assert_false (preference.use_default_gpu ("paint", false));

        Fixtures.forget_calls ();
        assert_true (paint ().launch ());
        Fixtures.spin_until (() => Fixtures.ran ("paint.desktop on discrete"));

        // On battery the other choice applies
        Fakes.set_on_battery (true);
        Fixtures.spin_until (() => preference.on_battery);
        assert_cmpstr (preference.get_choice ("paint"), CompareOperator.EQ, "integrated");
        assert_true (paint ().launch ());
        Fixtures.spin_until (() => Fixtures.ran ("paint.desktop on integrated"));

        Fakes.set_on_battery (false);
        Fixtures.spin_until (() => !preference.on_battery);
        preference.disconnect (handler);
        settings.reset ("app-gpu");

        var switcheroo = new Slingshot.Backend.SwitcherooControl ();
        assert_cmpstr (switcheroo.get_gpu_name (true), CompareOperator.EQ, "Intel");
        assert_cmpstr (switcheroo.get_gpu_name (false), CompareOperator.EQ, "NVIDIA");
    }

    string labels (MenuModel model) {
        var text = "";
        for (int i = 0; i < model.get_n_items (); i++) {
            var label = model.get_item_attribute_value (i, "label", VariantType.STRING);
            if (label != null) {
                text += label.get_string () + "|";
            }
            var section = model.get_item_link (i, "section");
            if (section != null) {
                text += labels (section);
            }
        }
        return text;
    }

    void test_context_menu () {
        var dock = Slingshot.Backend.Dock.get_default ();
        var software = Slingshot.Backend.AppCenter.get_default ();
        Fixtures.spin_until (() => dock.dbus != null && software.dbus != null);

        var app = paint ();
        var launched = 0;
        app.launched.connect (() => launched++);
        var button = new Gtk.Button ();
        var window = new Gtk.Window () { child = button };
        window.present ();

        var menu = app.get_context_menu (button);
        var dual = !FileUtils.test ("/run/oculus/gpu-mode.json", FileTest.EXISTS);
        var expected = "New Drawing|%sKeep in _Dock|Uninstall|View in Software|"
            .printf (dual ? "Open with NVIDIA Graphics|" : "");
        assert_cmpstr (labels (menu.menu_model), CompareOperator.EQ, expected);

        Fixtures.forget_calls ();
        menu.activate_action_variant ("app-actions.action.new", null);
        Fixtures.spin_until (() => Fixtures.ran ("new-drawing"));

        if (dual) {
            menu.activate_action_variant ("app-actions.switcheroo", null);
            Fixtures.spin_until (() => Fixtures.ran ("paint.desktop on discrete"));
        }

        menu.activate_action_variant ("app-actions.pinned", null);
        Fixtures.spin_until (() => Fixtures.called ("dock add paint.desktop"));
        menu.activate_action_variant ("app-actions.pinned", null);
        Fixtures.spin_until (() => Fixtures.called ("dock remove paint.desktop"));

        // Uninstalling waits for Software to have named the component
        Fixtures.spin_until (() => {
            menu.activate_action_variant ("app-actions.uninstall", null);
            return Fixtures.called ("uninstall org.test.paint");
        });
        assert_cmpint (launched, CompareOperator.GE, 2);

        menu.activate_action_variant ("app-actions.view-in-appcenter", null);
        Fixtures.spin_until (() => Fixtures.ran ("store:appstream://org.test.paint"));

        menu.unparent ();
    }

    void test_commands () {
        Fixtures.forget_calls ();
        var command = new Slingshot.Backend.App.from_command ("greet from a command");
        assert_cmpstr (command.description, CompareOperator.EQ, "Run this command…");
        assert_true (command.launch ());
        Fixtures.spin_until (() => Fixtures.ran ("greet from a command"));
    }

    public void register () {
        var suite = new TestSuite ("system");
        suite.add (new TestCase (
            "actions", Fixtures.case_up, (fixture) => test_system_actions (), Fixtures.case_down
        ));
        suite.add (new TestCase (
            "graphics-card", Fixtures.case_up, (fixture) => test_graphics_card (), Fixtures.case_down
        ));
        suite.add (new TestCase (
            "context-menu", Fixtures.case_up, (fixture) => test_context_menu (), Fixtures.case_down
        ));
        suite.add (new TestCase (
            "commands", Fixtures.case_up, (fixture) => test_commands (), Fixtures.case_down
        ));
        TestSuite.get_root ().add_suite ((owned) suite);
    }
}
