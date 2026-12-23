cmake_minimum_required(VERSION 3.22)
project(sens_godot_g1_cpp LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

if(NOT DEFINED GODOT_CPP_PATH)
    message(FATAL_ERROR "Set -DGODOT_CPP_PATH=/path/to/godot-cpp")
endif()

if(NOT DEFINED SENS_EMBED_STATIC_LIB)
    get_filename_component(REPOSITORY_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../../.." ABSOLUTE)
    set(SENS_EMBED_STATIC_LIB "${REPOSITORY_ROOT}/target/release/libsens_embed.a")
endif()

get_filename_component(REPOSITORY_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../../.." ABSOLUTE)
if(NOT EXISTS "${SENS_EMBED_STATIC_LIB}")
    message(FATAL_ERROR "SENS embedding static library not found: ${SENS_EMBED_STATIC_LIB}")
endif()

add_subdirectory("${GODOT_CPP_PATH}" godot-cpp)

find_package(Threads REQUIRED)

add_library(sens_godot_g1 SHARED
    src/register_types.cpp
    src/sens_physical_runner.cpp
)

target_include_directories(sens_godot_g1 PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}/include"
    "${REPOSITORY_ROOT}/crates/sens-embed/include"
)

target_link_libraries(sens_godot_g1 PRIVATE
    godot-cpp
    "${SENS_EMBED_STATIC_LIB}"
    Threads::Threads
    ${CMAKE_DL_LIBS}
    m
    rt
    util
)

set_target_properties(sens_godot_g1 PROPERTIES
    PREFIX ""
    OUTPUT_NAME "libsens_godot_g1"
)
