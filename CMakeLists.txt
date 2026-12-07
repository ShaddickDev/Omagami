cmake_minimum_required(VERSION 3.21)
project(omasee LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui Network Qml Quick QuickControls2 DBus Test)
find_package(LayerShellQt REQUIRED)

# Everything but main.cpp, shared by the app and the tests, so each source
# compiles once and a new file in src/ needs no line here.
file(GLOB omasee_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM omasee_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(omasee_core STATIC ${omasee_sources})
target_include_directories(omasee_core PUBLIC src)
target_link_libraries(omasee_core PUBLIC
  Qt6::Core Qt6::Gui Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus)
target_compile_options(omasee_core PUBLIC -Wall -Wextra)

add_executable(omasee src/main.cpp src/resources.qrc)
target_link_libraries(omasee PRIVATE omasee_core LayerShellQt::Interface)

# The tests load the real Main.qml, so they carry the resources too.
enable_testing()
add_executable(omasee_tests tests/omasee_tests.cpp src/resources.qrc)
target_link_libraries(omasee_tests PRIVATE omasee_core Qt6::Test)
add_test(NAME omasee_tests COMMAND omasee_tests)
set_tests_properties(omasee_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)

# `cmake --install build --prefix ~/.local` puts the app in the launcher
# before it is packaged; a package installs the same files under /usr.
include(GNUInstallDirs)
install(TARGETS omasee RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/omasee.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/hyprland.lua DESTINATION ${CMAKE_INSTALL_DATADIR}/omasee)
install(PROGRAMS share/omasee-sync-hook DESTINATION ${CMAKE_INSTALL_DATADIR}/omasee)
install(FILES share/omasee.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/omasee)
install(FILES share/icons/papercraft/omasee.svg.tpl DESTINATION ${CMAKE_INSTALL_DATADIR}/omasee/icons/papercraft)
install(FILES share/icons/arcade/omasee.svg.tpl DESTINATION ${CMAKE_INSTALL_DATADIR}/omasee/icons/arcade)
install(DIRECTORY share/shell-plugin DESTINATION ${CMAKE_INSTALL_DATADIR}/omasee)
install(DIRECTORY share/shell-widget DESTINATION ${CMAKE_INSTALL_DATADIR}/omasee)
install(CODE "
  set(_hicolor \"\$ENV{DESTDIR}\${CMAKE_INSTALL_PREFIX}/${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps/omasee.svg\")
  if(NOT IS_SYMLINK \"\${_hicolor}\")
    file(INSTALL \"${CMAKE_SOURCE_DIR}/share/omasee.svg\"
      DESTINATION \"\$ENV{DESTDIR}\${CMAKE_INSTALL_PREFIX}/${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps\")
  endif()
")
install(FILES LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/omasee)

# The desktop keeps its IPC anchor on systems without Hyprland development headers.
find_package(PkgConfig QUIET)
if(PkgConfig_FOUND)
  pkg_check_modules(HYPRLAND QUIET IMPORTED_TARGET hyprland>=0.57.2)
  pkg_check_modules(HYPRLUA QUIET IMPORTED_TARGET lua)
  if(HYPRLAND_FOUND AND HYPRLUA_FOUND)
    add_library(omasee-hyprland MODULE hyprland/snap-anchor.cpp)
    set_target_properties(omasee-hyprland PROPERTIES PREFIX "" CXX_STANDARD 23 CXX_STANDARD_REQUIRED ON)
    target_compile_options(omasee-hyprland PRIVATE -fno-gnu-unique)
    target_link_libraries(omasee-hyprland PRIVATE PkgConfig::HYPRLAND PkgConfig::HYPRLUA)
    install(TARGETS omasee-hyprland LIBRARY DESTINATION ${CMAKE_INSTALL_DATADIR}/omasee)
  endif()
endif()
