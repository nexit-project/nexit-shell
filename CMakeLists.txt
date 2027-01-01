cmake_minimum_required(VERSION 3.28)
project(klara VERSION 0.0.30 LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 23)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_CXX_EXTENSIONS OFF)
set(CMAKE_RUNTIME_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/bin)

if(NOT CMAKE_CXX_COMPILER_ID MATCHES "Clang")
    message(FATAL_ERROR "Klara is built with LLVM: use a preset, or -DCMAKE_TOOLCHAIN_FILE=cmake/llvm.cmake")
endif()

find_package(Qt6 6.8 REQUIRED COMPONENTS Gui Network Qml Quick ShaderTools Svg)
find_package(Qt6 6.8 QUIET OPTIONAL_COMPONENTS Test WaylandCompositor Widgets)
qt_standard_project_setup(REQUIRES 6.8)

include(CTest)

# What the shell knows, without any UI.
qt_add_library(nexit-core STATIC
    src/core/app_entry.cpp src/core/app_entry.h
    src/core/desktop_entry.cpp src/core/desktop_entry.h
    src/core/layout.cpp src/core/layout.h
    src/core/menu.cpp src/core/menu.h
    src/core/shell_controller.cpp src/core/shell_controller.h
    src/core/simulated_shell.cpp src/core/simulated_shell.h
    src/core/types.cpp src/core/types.h
    src/files/disks.h
    src/files/file_entry.cpp src/files/file_entry.h
    src/files/file_ops.cpp src/files/file_ops.h
    src/files/open_with.cpp src/files/open_with.h
    src/files/places.cpp src/files/places.h
    src/files/task.h
    src/skal/char_width.cpp src/skal/char_width.h
    src/skal/pty.cpp src/skal/pty.h
    src/skal/screen.cpp src/skal/screen.h
)
target_include_directories(nexit-core PUBLIC src)
target_compile_options(nexit-core PUBLIC -Wall -Wextra -Wno-unused-parameter -Wno-missing-field-initializers)
target_link_libraries(nexit-core PUBLIC Qt6::Core Qt6::Gui Qt6::Qml)

# Disks come and go through Apple's DiskArbitration on nexit.
set(NEXIT_APPLE "" CACHE PATH "Apple's system layer of nexit; empty: built for another system")
if(NEXIT_APPLE)
    if(NOT EXISTS "${NEXIT_APPLE}/usr/include/DiskArbitration/DiskArbitration.h")
        message(FATAL_ERROR "NEXIT_APPLE is '${NEXIT_APPLE}', which has no DiskArbitration")
    endif()
    target_sources(nexit-core PRIVATE src/files/disks_arbitration.cpp)
    set_source_files_properties(src/files/disks_arbitration.cpp PROPERTIES
        COMPILE_OPTIONS "-idirafter${NEXIT_APPLE}/usr/include;-fblocks")
    target_link_directories(nexit-core PUBLIC ${NEXIT_APPLE}/usr/lib/system)
    target_link_options(nexit-core PUBLIC "LINKER:-rpath,/usr/lib/system" "LINKER:--allow-shlib-undefined")
    target_link_libraries(nexit-core PUBLIC DiskArbitration CoreFoundation system_dispatch system_blocks)
else()
    target_sources(nexit-core PRIVATE src/files/disks_none.cpp)
endif()

find_package(Qt6 QUIET OPTIONAL_COMPONENTS WaylandScannerTools)
option(KLARA_WAYLAND "Programs run in the windows" ${Qt6WaylandCompositor_FOUND})

# The executable is the QML module "Klara".
file(GLOB qml_files RELATIVE ${CMAKE_SOURCE_DIR} CONFIGURE_DEPENDS qml/*.qml)
if(NOT KLARA_WAYLAND)
    list(REMOVE_ITEM qml_files qml/ClientSurface.qml)
endif()
foreach(f IN LISTS qml_files)
    get_filename_component(name ${f} NAME)
    set_source_files_properties(${f} PROPERTIES QT_RESOURCE_ALIAS ${name})
endforeach()
set_source_files_properties(qml/Theme.qml qml/Stage.qml PROPERTIES QT_QML_SINGLETON_TYPE TRUE)

qt_add_executable(klara src/app/main.cpp)
qt_add_qml_module(klara
    URI Klara
    VERSION 1.0
    RESOURCE_PREFIX /qt/qml
    OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/qml/Klara
    QML_FILES ${qml_files}
    SOURCES
        src/app/dev_driver.cpp src/app/dev_driver.h
        src/app/sora.cpp src/app/sora.h
        src/files/desktop_model.cpp src/files/desktop_model.h
        src/files/entry_list.cpp src/files/entry_list.h
        src/files/file_chooser.cpp src/files/file_chooser.h
        src/files/files_service.cpp src/files/files_service.h
        src/files/files_window.cpp src/files/files_window.h
        src/files/text_head.cpp src/files/text_head.h
        src/session/session.cpp src/session/session.h
        src/skal/box_glyphs.cpp
        src/skal/skal_keys.cpp src/skal/skal_keys.h
        src/skal/skal_service.cpp src/skal/skal_service.h
        src/skal/skal_session.cpp src/skal/skal_session.h
        src/skal/skal_settings.cpp src/skal/skal_settings.h
        src/skal/skal_window.cpp src/skal/skal_window.h
        src/skal/terminal_item.cpp src/skal/terminal_item.h
        src/ui/dock_model.cpp src/ui/dock_model.h
        src/ui/funnel_item.cpp src/ui/funnel_item.h
        src/ui/glass.cpp src/ui/glass.h
        src/ui/icons.cpp src/ui/icons.h
        src/ui/spring.cpp src/ui/spring.h
        src/ui/wallpaper.cpp src/ui/wallpaper.h
        src/ui/wallpapers.cpp src/ui/wallpapers.h
        src/ui/window_model.cpp src/ui/window_model.h
        src/ui/window_switcher.cpp src/ui/window_switcher.h
)
# The generated registration includes headers by their bare name.
target_include_directories(klara PRIVATE src src/app src/core src/files src/session src/skal src/ui)
target_compile_definitions(klara PRIVATE KLARA_VERSION="${PROJECT_VERSION}"
    KLARA_SOURCE_WALLPAPERS="${CMAKE_SOURCE_DIR}/assets/wallpapers")
target_link_libraries(klara PRIVATE nexit-core Qt6::Network Qt6::Quick Qt6::Svg)

if(KLARA_WAYLAND)
    find_package(Qt6 REQUIRED COMPONENTS WaylandCompositor WaylandScannerTools)
    target_sources(klara PRIVATE
        src/wayland/client.cpp src/wayland/client.h
        src/wayland/client_style.cpp src/wayland/client_style.h
        src/wayland/decorations.cpp src/wayland/decorations.h
        src/wayland/desktop_apps.cpp src/wayland/desktop_apps.h
        src/wayland/wayland_shell.cpp src/wayland/wayland_shell.h
    )
    qt_generate_wayland_protocol_server_sources(klara PRIVATE_CODE FILES
        ${CMAKE_SOURCE_DIR}/protocols/server-decoration.xml
        ${CMAKE_SOURCE_DIR}/protocols/xdg-decoration-unstable-v1.xml)
    target_include_directories(klara PRIVATE src/wayland)
    target_compile_definitions(klara PRIVATE KLARA_WAYLAND KLARA_SOURCE_STYLE="${CMAKE_SOURCE_DIR}/style")
    target_link_libraries(klara PRIVATE Qt6::WaylandCompositor)
endif()

# 100es is what the vertex shaders of Qt Quick have on OpenGL ES, as on nexit.
qt_add_shaders(klara "shaders" PREFIX "/" GLSL "100es,300es,330" HLSL 50 MSL 12
    FILES shaders/blur.frag shaders/glass.frag shaders/roundclip.frag shaders/shadow.frag)
file(GLOB icons CONFIGURE_DEPENDS assets/icons/*.svg)
qt_add_resources(klara "icons" PREFIX "/icons" BASE assets/icons FILES ${icons})

file(GLOB fonts CONFIGURE_DEPENDS assets/fonts/*.ttf)
qt_add_resources(klara "fonts" PREFIX "/fonts" BASE assets/fonts FILES ${fonts})

# Opens a terminal window from a shell, and for programs that need one.
add_executable(skal src/skal/skal_command.cpp)

# The look of Qt programs. Qt looks for the folder "styles" in QT_PLUGIN_PATH.
if(TARGET Qt6::Widgets)
    qt_add_library(klarastyle6 MODULE src/style/klarastyle.cpp)
    target_compile_definitions(klarastyle6 PRIVATE QT_PLUGIN)
    target_link_libraries(klarastyle6 PRIVATE Qt6::Widgets)
    set_target_properties(klarastyle6 PROPERTIES PREFIX "" LIBRARY_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/plugins/styles)
endif()

include(GNUInstallDirs)
install(TARGETS klara skal RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(DIRECTORY style assets/wallpapers DESTINATION ${CMAKE_INSTALL_DATADIR}/klara)
# The service with which launchd starts it on nexit.
if(CMAKE_SYSTEM_NAME STREQUAL "FreeBSD" AND CMAKE_CROSSCOMPILING)
    install(FILES session/org.nexit.shell.plist DESTINATION /System/Library/LaunchDaemons)
endif()
if(TARGET klarastyle6)
    install(TARGETS klarastyle6 LIBRARY DESTINATION ${CMAKE_INSTALL_LIBDIR}/klara/plugins/styles)
endif()

if(BUILD_TESTING AND TARGET Qt6::Test)
    add_subdirectory(tests)
endif()
