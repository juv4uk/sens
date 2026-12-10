# G1 · збирання Godot-розширення (CMake, godot-cpp ≥ 10).
cmake_minimum_required(VERSION 3.22)
project(sens_godot LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

if(NOT DEFINED GODOT_CPP_PATH)
    message(FATAL_ERROR "Вкажіть -DGODOT_CPP_PATH=<тека godot-cpp>")
endif()

add_subdirectory(${GODOT_CPP_PATH} godot-cpp)

if(NOT DEFINED SENS_EMBED_DIR)
    set(SENS_EMBED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../crates/sens-embed")
endif()
if(NOT DEFINED SENS_EMBED_LIB)
    set(SENS_EMBED_LIB "${CMAKE_CURRENT_SOURCE_DIR}/../../../target/release/libsens_embed.a")
endif()

add_library(sens_godot SHARED sens_runner.cpp register_types.cpp)

target_include_directories(sens_godot PRIVATE
    ${SENS_EMBED_DIR}/include
    ${CMAKE_CURRENT_SOURCE_DIR})

target_link_libraries(sens_godot PRIVATE godot-cpp ${SENS_EMBED_LIB})

# Godot вимагає .so без префікса lib.
set_target_properties(sens_godot PROPERTIES
    PREFIX ""
    OUTPUT_NAME "libsens_godot")
