sources = files(
    'Indicator.vala',
    'SlingshotView.vala',
    'Utils.vala',

    'Home/Arrangement.vala',
    'Home/DesktopShell.vala',
    'Home/DragItem.vala',
    'Home/FolderButton.vala',
    'Home/FolderPanel.vala',
    'Home/Layout.vala',
    'Home/HomeController.vala',
    'Home/HomeView.vala',
    'Home/HomeWindow.vala',

    'Backend/AppCenter.vala',
    'Backend/AiSwitch.vala',
    'Backend/AppIndex.vala',
    'Backend/AppSystem.vala',
    'Backend/App.vala',
    'Backend/Category.vala',
    'Backend/DBusService.vala',
    'Backend/Dock.vala',
    'Backend/RelevancyService.vala',
    'Backend/SynapseSearch.vala',
    'Backend/GpuPreference.vala',
    'Backend/SwitcherooControl.vala',
    'Backend/Unity.vala',

    'Views/CategoryView.vala',
    'Views/GridView.vala',
    'Views/SearchView.vala',

    'Widgets/AppButton.vala',
    'Widgets/AppListRow.vala',
    'Widgets/RasterIcon.vala',
    'Widgets/Switcher.vala',
    'Widgets/SearchItem.vala',
    'Widgets/PageChecker.vala',
    'Widgets/OpenWindows.vala',

    'synapse-core/Actions/TerminalRunnerAction.vala',
    'synapse-core/Actions/RunnerAction.vala',
    'synapse-core/Actions/CommonAction.vala',
    'synapse-core/Actions/BaseAction.vala',
    'synapse-core/Interfaces/ItemProvider.vala',
    'synapse-core/Interfaces/Configurable.vala',
    'synapse-core/Interfaces/Activatable.vala',
    'synapse-core/Interfaces/ActionProvider.vala',
    'synapse-core/Matches/UriMatch.vala',
    'synapse-core/Matches/TextMatch.vala',
    'synapse-core/Matches/SearchMatch.vala',
    'synapse-core/Matches/Match.vala',
    'synapse-core/Matches/DefaultMatch.vala',
    'synapse-core/Matches/ApplicationMatch.vala',
    'synapse-core/config-service.vala',
    'synapse-core/data-sink.vala',
    'synapse-core/dbus-service.vala',
    'synapse-core/desktop-file-service.vala',
    'synapse-core/query.vala',
    'synapse-core/relevancy-service.vala',
    'synapse-core/activity-log.vala',
    'synapse-core/relevancy-backend-activity.vala',
    'synapse-core/result-set.vala',
    'synapse-core/utils.vala',

    'synapse-plugins/worker-link.vala',
    'synapse-plugins/converter-plugin/converter-plugin.vala',
    'synapse-plugins/converter-plugin/converter-plugin-backend.vala',
    'synapse-plugins/converter-plugin/converter-data.vala',
    'synapse-plugins/calculator-plugin/calculator-plugin.vala',
    'synapse-plugins/calculator-plugin/calculator-plugin-backend.vala',
    'synapse-plugins/command-plugin.vala',
    'synapse-plugins/desktop-file-plugin.vala',
    'synapse-plugins/file-bookmarks-plugin.vala',
    'synapse-plugins/switchboard-plugin.vala',
    'synapse-plugins/system-managment.vala',
    'synapse-plugins/windows-plugin.vala',
    'synapse-plugins/link-plugin.vala',
    'synapse-plugins/appcenter-plugin.vala',
    'synapse-plugins/localsearch-plugin.vala',
)

dependencies = [
    gtk_layer_shell_dep,
    glib_dep,
    gobject_dep,
    gio_dep,
    gio_unix_dep,
    granite_dep,
    gee_dep,
    gtk_dep,
    json_glib_dep,
    wingpanel_dep,
    adwaita_dep,
    math_dep,
    posix_dep,
    tinysparql_dep,
    desktop_shell_dep,
]

wingpanel_indicatorsdir = wingpanel_dep.get_variable('indicatorsdir', pkgconfig_define: ['libdir', libdir])

c_args = [
    '-DHANDY_USE_UNSTABLE_API',
]

shared_module(
    meson.project_name(),
    sources,
    asresources,
    config_file,
    dependencies: dependencies,
    c_args : c_args,
    install: true,
    install_dir: wingpanel_indicatorsdir
)

switchboard_helper = executable(
    'switchboard-plugin',
    'synapse-plugins/switchboard-plugin/plugin.vala',
    config_file,
    dependencies: [
        glib_dep,
        gobject_dep,
        gio_dep,
        gio_unix_dep,
        switchboard_dep,
        gee_dep,
    ],
    install: true,
    install_dir: pluginsdir
)

subdir ('test')
