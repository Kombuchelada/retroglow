cmake_minimum_required(VERSION 3.19)

# The version is the engine's, so the two can't disagree.
file(STRINGS "${CMAKE_CURRENT_SOURCE_DIR}/../engine/Cargo.toml" version_line REGEX "^version = " LIMIT_COUNT 1)
string(REGEX REPLACE "^version = \"(.*)\"$" "\\1" retroglow_version "${version_line}")
project(retroglow VERSION ${retroglow_version} LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_AUTOMOC ON)
set(CMAKE_AUTORCC ON)
if(NOT CMAKE_BUILD_TYPE)
    set(CMAKE_BUILD_TYPE Release)
endif()

find_package(Qt6 6.2 REQUIRED COMPONENTS Widgets)

# Everything but main(), so the tests build the same window the program does.
add_library(retroglow-window STATIC src/engine.cpp src/lines.cpp src/window.cpp)
target_include_directories(retroglow-window PUBLIC src)
target_link_libraries(retroglow-window PUBLIC Qt6::Widgets)
target_compile_options(retroglow-window PUBLIC -Wall -Wextra -Wpedantic -Werror)
target_compile_definitions(retroglow-window PUBLIC QT_NO_CAST_FROM_ASCII QT_NO_CAST_TO_ASCII)

add_executable(retroglow src/main.cpp resources/resources.qrc)
target_link_libraries(retroglow PRIVATE retroglow-window)
target_compile_definitions(retroglow PRIVATE RETROGLOW_VERSION="${PROJECT_VERSION}")
install(TARGETS retroglow RUNTIME DESTINATION bin)

option(RETROGLOW_TESTS "Build the window's tests" ON)
if(RETROGLOW_TESTS)
    enable_testing()
    find_package(Qt6 6.2 REQUIRED COMPONENTS Test)
    foreach(test lines_test window_test)
        add_executable(${test} tests/${test}.cpp)
        target_link_libraries(${test} PRIVATE retroglow-window Qt6::Test)
        target_compile_definitions(${test} PRIVATE ENGINE_LINES="${CMAKE_CURRENT_SOURCE_DIR}/../docs/engine-lines.txt")
        add_test(NAME ${test} COMMAND ${test})
        # No display is needed, and none is used when there is one.
        set_tests_properties(${test} PROPERTIES ENVIRONMENT "QT_QPA_PLATFORM=offscreen")
    endforeach()
endif()
