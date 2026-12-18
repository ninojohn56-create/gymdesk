cmake_minimum_required(VERSION 3.21)
project(gymdesk LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Sql Qml Quick QuickControls2 SerialPort Svg Test)

# Everything but main.cpp, shared by the app and the tests, so each source
# compiles once and a new file in src/ needs no line here.
file(GLOB gymdesk_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM gymdesk_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(gymdesk_core STATIC ${gymdesk_sources})
target_include_directories(gymdesk_core PUBLIC src)
target_link_libraries(gymdesk_core PUBLIC
  Qt6::Core Qt6::Gui Qt6::Network Qt6::Sql Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::SerialPort Qt6::Svg)
if(MSVC)
  target_compile_options(gymdesk_core PUBLIC /W4 /utf-8)
else()
  target_compile_options(gymdesk_core PUBLIC -Wall -Wextra)
endif()

add_executable(gymdesk src/main.cpp src/resources.qrc)
target_link_libraries(gymdesk PRIVATE gymdesk_core)
if(WIN32)
  configure_file(share/gymdesk.rc.in ${CMAKE_CURRENT_BINARY_DIR}/gymdesk.rc @ONLY)
  target_sources(gymdesk PRIVATE ${CMAKE_CURRENT_BINARY_DIR}/gymdesk.rc)
  set_target_properties(gymdesk PROPERTIES WIN32_EXECUTABLE TRUE)
endif()

# The tests load the real Main.qml, so they carry the resources too.
enable_testing()
add_executable(gymdesk_tests tests/gymdesk_tests.cpp src/resources.qrc)
target_link_libraries(gymdesk_tests PRIVATE gymdesk_core Qt6::Test)
target_compile_definitions(gymdesk_tests PRIVATE GYMDESK_SOURCE_DIR="${CMAKE_SOURCE_DIR}")
add_test(NAME gymdesk_tests COMMAND gymdesk_tests)
set_tests_properties(gymdesk_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)

# `cmake --install build --prefix ~/.local` puts the app in the launcher
# before it is packaged; a package installs the same files under /usr.
include(GNUInstallDirs)
install(TARGETS gymdesk RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/gymdesk.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/gymdesk.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps)
install(FILES LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/gymdesk)
