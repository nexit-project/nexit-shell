foreach(name shell_test layout_test switcher_test dock_test wallpapers_test session_test search_test login_test)
    qt_add_executable(${name} ${name}.cpp)
    target_link_libraries(${name} PRIVATE nexit-core Qt6::Test)
    add_test(NAME ${name} COMMAND ${name})
    set_tests_properties(${name} PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)
endforeach()
target_sources(switcher_test PRIVATE ../src/ui/window_switcher.cpp ../src/ui/window_switcher.h)
target_sources(dock_test PRIVATE ../src/ui/dock_model.cpp ../src/ui/dock_model.h)
target_sources(wallpapers_test PRIVATE ../src/ui/wallpapers.cpp ../src/ui/wallpapers.h)
target_sources(session_test PRIVATE
    ../src/session/account.cpp ../src/session/account.h
    ../src/session/login_link.cpp ../src/session/login_link.h
    ../src/session/session.cpp ../src/session/session.h)
target_sources(search_test PRIVATE
    ../src/search/clipboard_history.cpp ../src/search/clipboard_history.h
    ../src/search/search.cpp ../src/search/search.h)
target_sources(login_test PRIVATE
    ../src/session/account.cpp ../src/session/account.h
    ../src/session/greeter.cpp ../src/session/greeter.h
    ../src/session/login_link.cpp ../src/session/login_link.h)
target_link_libraries(search_test PRIVATE Qt6::Quick)
