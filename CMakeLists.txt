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
    src/core/json_file.h
    src/core/layout.cpp src/core/layout.h
    src/core/match.cpp src/core/match.h
    src/core/menu.cpp src/core/menu.h
    src/core/shell_controller.cpp src/core/shell_controller.h
    src/core/simulated_shell.cpp src/core/simulated_shell.h
    src/core/task.h
    src/core/types.cpp src/core/types.h
)
target_include_directories(nexit-core PUBLIC src)
target_compile_options(nexit-core PUBLIC -Wall -Wextra -Wno-unused-parameter -Wno-missing-field-initializers)
target_link_libraries(nexit-core PUBLIC Qt6::Core Qt6::Gui Qt6::Qml)

find_package(Qt6 QUIET OPTIONAL_COMPONENTS WaylandScannerTools)
option(KLARA_WAYLAND "Programs run in the windows" ${Qt6WaylandCompositor_FOUND})

# The executable is the QML module "Klara".
file(GLOB qml_files RELATIVE ${CMAKE_SOURCE_DIR} CONFIGURE_DEPENDS qml/*.qml)
if(NOT KLARA_WAYLAND)
    list(REMOVE_ITEM qml_files qml/ClientSurface.qml qml/DesktopSurface.qml qml/DragIcon.qml)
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
        src/search/clipboard_history.cpp src/search/clipboard_history.h
        src/search/search.cpp src/search/search.h
        src/session/account.cpp src/session/account.h
        src/session/greeter.cpp src/session/greeter.h
        src/session/login_link.cpp src/session/login_link.h
        src/session/session.cpp src/session/session.h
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
target_include_directories(klara PRIVATE src src/app src/core src/search src/session src/ui)
target_compile_definitions(klara PRIVATE KLARA_VERSION="${PROJECT_VERSION}"
    KLARA_SOURCE_WALLPAPERS="${CMAKE_SOURCE_DIR}/assets/wallpapers")
target_link_libraries(klara PRIVATE nexit-core Qt6::Network Qt6::Quick Qt6::Svg)

if(KLARA_WAYLAND)
    find_package(Qt6 REQUIRED COMPONENTS WaylandCompositor WaylandScannerTools)
    target_sources(klara PRIVATE
        src/wayland/client.cpp src/wayland/client.h
        src/wayland/client_style.cpp src/wayland/client_style.h
        src/wayland/compositor.cpp src/wayland/compositor.h
        src/wayland/decorations.cpp src/wayland/decorations.h
        src/wayland/desktop_apps.cpp src/wayland/desktop_apps.h
        src/wayland/programs.cpp src/wayland/programs.h
        src/wayland/wayland_shell.cpp src/wayland/wayland_shell.h
    )
    qt_generate_wayland_protocol_server_sources(klara PRIVATE_CODE FILES
        ${CMAKE_SOURCE_DIR}/protocols/nexit-desktop-v1.xml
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

# The look of Qt programs. Qt looks for the folder "styles" in QT_PLUGIN_PATH.
if(TARGET Qt6::Widgets)
    qt_add_library(klarastyle6 MODULE src/style/klarastyle.cpp)
    target_compile_definitions(klarastyle6 PRIVATE QT_PLUGIN)
    target_link_libraries(klarastyle6 PRIVATE Qt6::Widgets)
    set_target_properties(klarastyle6 PROPERTIES PREFIX "" LIBRARY_OUTPUT_DIRECTORY ${CMAKE_BINARY_DIR}/plugins/styles)
endif()

include(GNUInstallDirs)
install(TARGETS klara RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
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
