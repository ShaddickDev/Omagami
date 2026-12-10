cmake_minimum_required(VERSION 3.21)
project(omagami VERSION 1.2.0 LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
  set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 REQUIRED COMPONENTS Core Gui OpenGL Network Qml Quick QuickControls2 DBus Test)
find_package(LayerShellQt REQUIRED)

# Everything but main.cpp, shared by the app and the tests, so each source
# compiles once and a new file in src/ needs no line here.
file(GLOB omagami_sources CONFIGURE_DEPENDS src/*.cpp src/*.h)
list(REMOVE_ITEM omagami_sources ${CMAKE_SOURCE_DIR}/src/main.cpp)
add_library(omagami_core STATIC ${omagami_sources})
target_include_directories(omagami_core PUBLIC src)
target_link_libraries(omagami_core PUBLIC
  Qt6::Core Qt6::Gui Qt6::OpenGL Qt6::Network Qt6::Qml Qt6::Quick Qt6::QuickControls2 Qt6::DBus
  LayerShellQt::Interface)
target_compile_options(omagami_core PUBLIC -Wall -Wextra)

add_executable(omagami src/main.cpp src/resources.qrc)
target_link_libraries(omagami PRIVATE omagami_core LayerShellQt::Interface)

# The tests load the real Main.qml, so they carry the resources too.
# bin/install-app turns the tests off: they are for development, not installs.
option(OMAGAMI_BUILD_TESTS "Build the test suite" ON)
if(OMAGAMI_BUILD_TESTS)
  enable_testing()
  add_executable(omagami_tests tests/omagami_tests.cpp src/resources.qrc)
  target_link_libraries(omagami_tests PRIVATE omagami_core Qt6::Test)
  add_test(NAME omagami_tests COMMAND omagami_tests)
  find_program(NODE_EXECUTABLE node)
  if(NODE_EXECUTABLE)
    add_test(NAME spotlight_model COMMAND ${NODE_EXECUTABLE} ${CMAKE_SOURCE_DIR}/tests/spotlight.test.js)
  endif()
  set_tests_properties(omagami_tests PROPERTIES ENVIRONMENT QT_QPA_PLATFORM=offscreen)
endif()

# `cmake --install build --prefix ~/.local` puts the app in the launcher
# before it is packaged; a package installs the same files under /usr.
include(GNUInstallDirs)
install(TARGETS omagami RUNTIME DESTINATION ${CMAKE_INSTALL_BINDIR})
install(FILES share/omagami.desktop DESTINATION ${CMAKE_INSTALL_DATADIR}/applications)
install(FILES share/hyprland.lua DESTINATION ${CMAKE_INSTALL_DATADIR}/omagami)
install(PROGRAMS share/omagami-sync-hook share/omagami-dock-takeover share/omagami-wallpaper-colors share/omagami-desktop-style DESTINATION ${CMAKE_INSTALL_DATADIR}/omagami)
install(PROGRAMS share/browser-theme/omagami-browser-theme share/browser-theme/omagami-browser-theme-sync share/browser-theme/install-browser-theme DESTINATION ${CMAKE_INSTALL_DATADIR}/omagami/browser-theme)
install(FILES share/omagami.svg DESTINATION ${CMAKE_INSTALL_DATADIR}/omagami)
install(FILES share/theme/omagami-prism/colors.toml share/theme/omagami-prism/omagami-wallpaper share/theme/omagami-prism/screensaver.txt DESTINATION ${CMAKE_INSTALL_DATADIR}/omagami/theme/omagami-prism)
install(FILES share/icons/papercraft/omagami.svg.tpl DESTINATION ${CMAKE_INSTALL_DATADIR}/omagami/icons/papercraft)
install(FILES share/icons/arcade/omagami.svg.tpl DESTINATION ${CMAKE_INSTALL_DATADIR}/omagami/icons/arcade)
install(DIRECTORY share/shell-plugin DESTINATION ${CMAKE_INSTALL_DATADIR}/omagami)
install(DIRECTORY share/shell-widget DESTINATION ${CMAKE_INSTALL_DATADIR}/omagami)
install(DIRECTORY share/spotlight DESTINATION ${CMAKE_INSTALL_DATADIR}/omagami)
install(DIRECTORY share/dock DESTINATION ${CMAKE_INSTALL_DATADIR}/omagami)
install(CODE "
  set(_hicolor \"\$ENV{DESTDIR}\${CMAKE_INSTALL_PREFIX}/${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps/omagami.svg\")
  if(NOT IS_SYMLINK \"\${_hicolor}\")
    file(INSTALL \"${CMAKE_SOURCE_DIR}/share/omagami.svg\"
      DESTINATION \"\$ENV{DESTDIR}\${CMAKE_INSTALL_PREFIX}/${CMAKE_INSTALL_DATADIR}/icons/hicolor/scalable/apps\")
  endif()
")
install(FILES LICENSE DESTINATION ${CMAKE_INSTALL_DATADIR}/licenses/omagami)

# The desktop keeps its IPC anchor on systems without Hyprland development headers.
find_package(PkgConfig QUIET)
if(PkgConfig_FOUND)
  pkg_check_modules(HYPRLAND QUIET IMPORTED_TARGET hyprland>=0.57.2)
  pkg_check_modules(HYPRLUA QUIET IMPORTED_TARGET lua)
  if(HYPRLAND_FOUND AND HYPRLUA_FOUND)
    add_library(omagami-hyprland MODULE hyprland/snap-anchor.cpp)
    set_target_properties(omagami-hyprland PROPERTIES PREFIX "" CXX_STANDARD 23 CXX_STANDARD_REQUIRED ON)
    target_compile_options(omagami-hyprland PRIVATE -fno-gnu-unique)
    target_link_libraries(omagami-hyprland PRIVATE PkgConfig::HYPRLAND PkgConfig::HYPRLUA)
    # Hyprland keeps this file mapped while it runs: writing over it in place
    # (as install(TARGETS) does) would crash the compositor. A copy renamed
    # into place leaves the running one untouched until the next load.
    install(CODE "
      set(_dir \"\$ENV{DESTDIR}\${CMAKE_INSTALL_PREFIX}/${CMAKE_INSTALL_DATADIR}/omagami\")
      set(_dest \"\${_dir}/omagami-hyprland.so\")
      file(MAKE_DIRECTORY \"\${_dir}\")
      file(SHA256 \"$<TARGET_FILE:omagami-hyprland>\" _new)
      set(_old \"\")
      if(EXISTS \"\${_dest}\")
        file(SHA256 \"\${_dest}\" _old)
      endif()
      if(_new STREQUAL _old)
        message(STATUS \"Up-to-date: \${_dest}\")
      else()
        message(STATUS \"Installing: \${_dest}\")
        file(COPY_FILE \"$<TARGET_FILE:omagami-hyprland>\" \"\${_dest}.new\")
        file(RENAME \"\${_dest}.new\" \"\${_dest}\")
      endif()
    ")
  endif()
endif()
