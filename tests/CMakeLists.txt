foreach(name shell_test layout_test switcher_test dock_test file_ops_test files_test wallpapers_test screen_test skal_test session_test)
    qt_add_executable(${name} ${name}.cpp)
    target_link_libraries(${name} PRIVATE nexit-core Qt6::Test)
    add_test(NAME ${name} COMMAND ${name})
    set_tests_properties(${name} PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)
endforeach()
target_sources(switcher_test PRIVATE ../src/ui/window_switcher.cpp ../src/ui/window_switcher.h)
target_sources(dock_test PRIVATE ../src/ui/dock_model.cpp ../src/ui/dock_model.h)
target_sources(files_test PRIVATE
    ../src/files/desktop_model.cpp ../src/files/desktop_model.h
    ../src/files/entry_list.cpp ../src/files/entry_list.h
    ../src/files/file_chooser.cpp ../src/files/file_chooser.h
    ../src/files/files_service.cpp ../src/files/files_service.h
    ../src/files/files_window.cpp ../src/files/files_window.h)
target_sources(wallpapers_test PRIVATE ../src/ui/wallpapers.cpp ../src/ui/wallpapers.h)
target_sources(skal_test PRIVATE
    ../src/skal/skal_keys.cpp ../src/skal/skal_keys.h
    ../src/skal/skal_service.cpp ../src/skal/skal_service.h
    ../src/skal/skal_session.cpp ../src/skal/skal_session.h
    ../src/skal/skal_settings.cpp ../src/skal/skal_settings.h
    ../src/skal/skal_window.cpp ../src/skal/skal_window.h)
target_link_libraries(skal_test PRIVATE Qt6::Network)
add_dependencies(skal_test skal)
target_compile_definitions(skal_test PRIVATE SKAL_COMMAND="$<TARGET_FILE:skal>")
target_sources(session_test PRIVATE
    ../src/session/session.cpp ../src/session/session.h
    ../src/files/desktop_model.cpp ../src/files/desktop_model.h
    ../src/files/entry_list.cpp ../src/files/entry_list.h
    ../src/files/file_chooser.cpp ../src/files/file_chooser.h
    ../src/files/files_service.cpp ../src/files/files_service.h
    ../src/files/files_window.cpp ../src/files/files_window.h)
