cmake_minimum_required(VERSION 3.24)
project(vise_youtube_web CXX)

set(CMAKE_CXX_STANDARD 20)
set(CMAKE_CXX_STANDARD_REQUIRED ON)

# SDK VISE : déposer les headers (vise.h, vise.hpp) dans native/vise-sdk/
# ou passer -DVISE_SDK_INCLUDE=<chemin> à la configuration.
find_path(VISE_SDK_INCLUDE vise.h
  HINTS ${CMAKE_CURRENT_SOURCE_DIR}/vise-sdk
  PATH_SUFFIXES include sdk/include)

add_library(vise_youtube_web SHARED vise_youtube_web.cpp)
target_include_directories(vise_youtube_web PRIVATE ${VISE_SDK_INCLUDE})
target_link_libraries(vise_youtube_web PRIVATE d3d12 dxgi)
set_target_properties(vise_youtube_web PROPERTIES
  PREFIX ""
  SUFFIX ".asi")
