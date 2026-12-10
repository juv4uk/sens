# G1 · збирання Godot-розширення.
# СТАН: NOT_VERIFIED — не запускалося (немає cmake/g++/godot).
#
# Потрібно:
#   - godot-cpp 10.0.0-stable (окремий checkout, шлях через GODOT_CPP_PATH)
#   - зібраний libsens_embed.a: cargo build -p sens-embed --release
cmake_minimum_required(VERSION 3.22)
project(sens_godot LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

if(NOT DEFINED GODOT_CPP_PATH)
    message(FATAL_ERROR "Вкажіть -DGODOT_CPP_PATH=<тека godot-cpp>")
endif()

add_subdirectory(${GODOT_CPP_PATH} godot-cpp)

# Каталог із заголовком і статичною бібліотекою sens-embed.
if(NOT DEFINED SENS_EMBED_DIR)
    set(SENS_EMBED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../../../crates/sens-embed")
endif()
if(NOT DEFINED SENS_EMBED_LIB)
    set(SENS_EMBED_LIB "${CMAKE_CURRENT_SOURCE_DIR}/../../../target/release/libsens_embed.a")
endif()

add_library(sens_godot SHARED register_types.cpp)

target_include_directories(sens_godot PRIVATE
    ${SENS_EMBED_DIR}/include
    ${CMAKE_CURRENT_SOURCE_DIR})

target_link_libraries(sens_godot PRIVATE godot-cpp ${SENS_EMBED_LIB})

# Godot вимагає .so без префікса lib і з точним ім'ям із .gdextension.
set_target_properties(sens_godot PROPERTIES
    PREFIX ""
    OUTPUT_NAME "libsens_godot")
