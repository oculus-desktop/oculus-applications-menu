calculator_plugin_test = executable(
    meson.project_name() + 'calculator-test',
    'CalculatorPluginTest.vala',
    meson.project_source_root() + '/src/synapse-plugins/calculator-plugin/calculator-plugin-backend.vala',
    dependencies: [
        glib_dep,
        gio_dep,
        gio_unix_dep,
    ]
)
converter_plugin_test = executable(
    meson.project_name() + 'converter-test',
    'ConverterPluginTest.vala',
    meson.project_source_root() + '/src/synapse-plugins/converter-plugin/converter-plugin-backend.vala',
    meson.project_source_root() + '/src/synapse-plugins/converter-plugin/converter-data.vala',
    dependencies: [
        glib_dep,
        gio_dep,
        gio_unix_dep,
    ]
)

test('Calculator Plugin core test', calculator_plugin_test)
test('Converter Plugin core test', converter_plugin_test)
home_layout_test = executable(
    meson.project_name() + 'home-layout-test',
    'HomeLayoutTest.vala',
    meson.project_source_root() + '/src/Home/Layout.vala',
    dependencies: [
        glib_dep,
        gobject_dep,
        gee_dep,
    ]
)
test('Home Screen layout test', home_layout_test)

# The whole launcher, driven over desktop files of its own. Built only for `meson test`
test_schemas = custom_target('test-schemas',
    input: meson.project_source_root() / 'data' / 'io.elementary.desktop.wingpanel.applications-menu.gschema.xml',
    output: 'gschemas.compiled',
    command: [find_program('glib-compile-schemas'), '--targetdir=@OUTDIR@', meson.project_source_root() / 'data'],
    build_by_default: false
)

test('Launcher and Home Screen',
    executable(
        meson.project_name() + 'launcher-test',
        'LauncherTest.vala', sources, asresources, config_file,
        dependencies: dependencies,
        c_args: c_args,
        build_by_default: false
    ),
    depends: test_schemas,
    env: [
        'GSETTINGS_SCHEMA_DIR=' + meson.current_build_dir(),
        'GSETTINGS_BACKEND=memory',
        'DBUS_SYSTEM_BUS_ADDRESS=unix:path=/nonexistent',
        'LANGUAGE=C'
    ]
)
