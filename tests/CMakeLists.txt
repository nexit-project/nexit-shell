foreach(name shell_test layout_test switcher_test dock_test file_ops_test files_test)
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
    ../src/files/files_service.cpp ../src/files/files_service.h
    ../src/files/files_window.cpp ../src/files/files_window.h)
