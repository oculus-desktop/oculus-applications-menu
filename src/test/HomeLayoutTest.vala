/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2026 Oculus Desktop
 */

private const string[] APPS = { "a", "b", "c", "d", "e" };

private Slingshot.Home.Layout fresh () {
    var layout = new Slingshot.Home.Layout ();
    layout.load (new Variant.array (new VariantType ("(sas)"), {}));
    layout.set_available (APPS);
    return layout;
}

// "a b Games(c d) e"
private string show (Slingshot.Home.Layout layout) {
    string[] parts = {};
    foreach (var entry in layout.visible ()) {
        var ids = new string[0];
        foreach (var id in entry.ids) {
            ids += id;
        }

        var joined = string.joinv (" ", ids);
        parts += entry.is_folder ? "%s(%s)".printf (entry.name, joined) : joined;
    }

    return string.joinv (" ", parts);
}

private void expect (Slingshot.Home.Layout layout, string expected) {
    var got = show (layout);
    if (got != expected) {
        Test.message ("expected \"%s\", got \"%s\"", expected, got);
        Test.fail ();
    }
}

// Each case that starts from the five apps gets a layout of its own
private Slingshot.Home.Layout? arranged = null;

private void layout_up (void* fixture) {
    arranged = fresh ();
}

private void layout_down (void* fixture) {
    arranged = null;
}

public static int main (string[] args) {
    Test.init (ref args);

    Test.add_func ("/home-layout/by-name-until-arranged", () => {
        var layout = new Slingshot.Home.Layout ();
        layout.load (new Variant.array (new VariantType ("(sas)"), {}));
        layout.set_available ({ "b", "c" });
        layout.set_available ({ "a", "b", "c" });
        expect (layout, "a b c");
        assert_false (layout.customized);
    });

    var fresh_layout = new TestSuite ("home-layout-fresh");
    fresh_layout.add (new TestCase ("move", layout_up, (fixture) => {
        unowned var layout = arranged;
        assert_true (layout.move ("e", "b", false));
        expect (layout, "a e b c d");
        assert_true (layout.move ("a", "c", true));
        expect (layout, "e b c a d");
        assert_true (layout.move_to_end ("e"));
        expect (layout, "b c a d e");
        assert_false (layout.move ("b", "b", true));
        assert_true (layout.customized);
    }, layout_down));

    fresh_layout.add (new TestCase ("new-apps-go-last", layout_up, (fixture) => {
        unowned var layout = arranged;
        layout.move ("e", "a", false);
        assert_true (layout.set_available ({ "aa", "a", "b", "c", "d", "e" }));
        expect (layout, "e a b c d aa");
    }, layout_down));

    fresh_layout.add (new TestCase ("missing-app-keeps-its-place", layout_up, (fixture) => {
        unowned var layout = arranged;
        layout.move ("d", "a", true);
        layout.set_available ({ "a", "b", "c", "e" });
        expect (layout, "a b c e");
        layout.move ("e", "a", false);
        layout.set_available (APPS);
        expect (layout, "e a d b c");
    }, layout_down));

    fresh_layout.add (new TestCase ("folders", layout_up, (fixture) => {
        unowned var layout = arranged;
        assert_true (layout.combine ("d", "c", "Games"));
        expect (layout, "a b Games(c d) e");
        assert_true (layout.combine ("a", "c", "ignored"));
        expect (layout, "b Games(c d a) e");
        assert_false (layout.combine ("a", "d", "ignored"));
        assert_true (layout.move_in_folder ("a", "c", false));
        expect (layout, "b Games(a c d) e");
        assert_true (layout.rename ("a", "  Play "));
        assert_false (layout.rename ("a", " "));
        expect (layout, "b Play(a c d) e");
        assert_true (layout.move_out ("c"));
        expect (layout, "b Play(a d) c e");
        // A folder moves whole
        assert_true (layout.move ("a", "e", true));
        expect (layout, "b c e Play(a d)");
        // An app dragged out of it moves alone
        assert_true (layout.move ("d", "b", false, true));
        expect (layout, "d b c e Play(a)");
        assert_true (layout.move_out ("a"));
        expect (layout, "d b c e a");
    }, layout_down));

    fresh_layout.add (new TestCase ("dissolve", layout_up, (fixture) => {
        unowned var layout = arranged;
        layout.combine ("e", "b", "Tools");
        assert_true (layout.dissolve ("b"));
        expect (layout, "a b e c d");
    }, layout_down));

    fresh_layout.add (new TestCase ("combine-out-of-a-folder", layout_up, (fixture) => {
        unowned var layout = arranged;
        layout.combine ("b", "a", "One");
        assert_true (layout.combine ("b", "c", "Two"));
        expect (layout, "One(a) Two(c b) d e");
    }, layout_down));

    fresh_layout.add (new TestCase ("saved-and-loaded", layout_up, (fixture) => {
        unowned var layout = arranged;
        layout.combine ("d", "b", "Games");
        layout.move ("e", "a", false);

        var other = new Slingshot.Home.Layout ();
        other.load (layout.save ());
        other.set_available (APPS);
        expect (other, "e a Games(b d) c");
        assert_true (other.customized);

        // Hand-edited settings with an app listed twice
        other.load (Variant.parse (new VariantType ("a(sas)"), "[('', ['a']), ('F', ['a', 'b'])]"));
        expect (other, "a F(b) c d e");
    }, layout_down));

    TestSuite.get_root ().add_suite ((owned) fresh_layout);
    return Test.run ();
}
