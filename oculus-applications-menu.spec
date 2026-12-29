
Name:           oculus-applications-menu
Version:        27.0
Release:        %autorelease -b 19
Summary:        Applications menu of the panel
License:        GPL-2.0-or-later AND GPL-3.0-or-later AND LGPL-3.0-or-later
URL:            https://github.com/oculus-desktop/oculus-applications-menu
# This spec lives in the source repository; the archive is "git archive" of the released commit
Source0:        %{name}-%{version}.tar.gz

BuildRequires:  meson
BuildRequires:  gcc
BuildRequires:  vala
BuildRequires:  gettext
BuildRequires:  desktop-file-utils
BuildRequires:  libappstream-glib
BuildRequires:  sassc
BuildRequires:  git
BuildRequires:  pkgconfig(gee-0.8)
BuildRequires:  pkgconfig(gio-2.0)
BuildRequires:  pkgconfig(gio-unix-2.0)
BuildRequires:  pkgconfig(glib-2.0)
BuildRequires:  pkgconfig(gobject-2.0)
BuildRequires:  pkgconfig(granite-9)
BuildRequires:  pkgconfig(gtk4)
BuildRequires:  pkgconfig(gtk4-layer-shell-0)
BuildRequires:  pkgconfig(json-glib-1.0)
BuildRequires:  pkgconfig(libadwaita-1)
BuildRequires:  pkgconfig(orbylissettings)
BuildRequires:  pkgconfig(orbylispanel)
BuildRequires:  pkgconfig(tinysparql-3.0)
BuildRequires:  pkgconfig(gtk4-wayland)
BuildRequires:  pkgconfig(wayland-client)
BuildRequires:  pkgconfig(wayland-scanner)
Requires:       oculus-gala >= 27.0-21
Recommends:     localsearch
Requires:       bc
# Apps are ranked by use, from the activity log
Requires:       oculus-activity

BuildRequires:  dbus-daemon
BuildRequires:  xorg-x11-server-Xvfb

%description
The menu in the panel that finds and opens apps.

It originated at elementary OS
(https://github.com/elementary/applications-menu) and is now maintained by
Oculus Desktop.

%prep
%autosetup

%build
%meson 
%meson_build

%install
%meson_install
%find_lang slingshot

%check
# as the repositories' CI runs them: a virtual X display, no accessibility bus, software rendering
export LANG=C.UTF-8 NO_AT_BRIDGE=1 GTK_A11Y=none GSK_RENDERER=cairo GSETTINGS_BACKEND=memory GDK_BACKEND=x11
export XDG_RUNTIME_DIR="$(mktemp -d)"
# the tests that decode images need glycin's sandbox, which a build root cannot start; the calculator test depends on the build root's math backend
meson test -C %{_vpath_builddir} --list | grep -vE '(Calculator|Launcher)' | sed 's/^[^:]*://' | tr '\n' '\0' \
    | xargs -0 xvfb-run -a -s '-screen 0 1280x800x24' dbus-run-session -- meson test -C %{_vpath_builddir} --print-errorlogs --timeout-multiplier 3

%files -f slingshot.lang
%license COPYING
%{_libdir}/com.oculusdesktop.wingpanel.applications-menu/
%{_libdir}/orbylispanel/
%{_datadir}/glib-2.0/schemas/io.elementary.desktop.wingpanel.applications-menu.gschema.xml
%{_metainfodir}/com.oculusdesktop.wingpanel.applications-menu.metainfo.xml

%changelog
%autochangelog
