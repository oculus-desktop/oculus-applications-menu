/*
 * SPDX-License-Identifier: GPL-3.0-or-later
 * SPDX-FileCopyrightText: 2025 elementary, Inc. (https://elementary.io)
 *                         2014 Corentin Noël <tintou@mailoo.org>
 *                         2011-2012 Giulio Collura
 */

public class Slingshot.Widgets.Switcher : Gtk.Box {
    private Adw.Carousel _carousel;
    public Adw.Carousel carousel {
        set {
            if (_carousel != null) {
                _carousel.notify["n-pages"].disconnect (update_pages);
            }

            _carousel = value;

            update_pages ();
            _carousel.notify["n-pages"].connect (update_pages);
        }
    }

    construct {
        spacing = 3;
        can_focus = false;
    }

    private void update_pages () {
        var wanted = (int) _carousel.n_pages;
        var dots = 0;
        for (var child = get_first_child (); child != null; child = child.get_next_sibling ()) {
            dots++;
        }

        for (; dots < wanted; dots++) {
            append (new PageChecker (_carousel, dots));
        }

        for (; dots > wanted; dots--) {
            remove (get_last_child ());
        }

        visible = wanted != 1;
    }
}
