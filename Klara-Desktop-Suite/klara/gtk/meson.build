# The menus of GTK 3 programs, if libdbusmenu-gtk3 is here. GTK looks for it
# in GTK_PATH; the version in the path keeps GTK 2 programs from loading it.
gtk_deps = [dependency('gtk+-3.0', required: false), dependency('gtk+-wayland-3.0', required: false),
  dependency('dbusmenu-gtk3-0.4', required: false), dependency('dbusmenu-glib-0.4', required: false),
  dependency('gmodule-2.0', required: false)]
have_gtk_menus = true
foreach d : gtk_deps
  have_gtk_menus = have_gtk_menus and d.found()
endforeach
summary('Menus of GTK 3 programs', have_gtk_menus, bool_yn: true)
if have_gtk_menus
  shared_module('klaramenus', 'klaramenus.c',
    custom_target(input: '../protocols/appmenu.xml', output: 'appmenu-client-protocol.h',
      command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']),
    custom_target(input: '../protocols/appmenu.xml', output: 'appmenu-client-protocol.c',
      command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']),
    dependencies: gtk_deps + [wayland_client])
endif
