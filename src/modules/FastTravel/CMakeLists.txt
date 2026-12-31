# FastTravel: world-map flight point teleport for unlocked taxi nodes, priced like the flight master.
# Built by default; switched on at runtime with FastTravel.Enable = 1.

option(BUILD_FAST_TRAVEL "Build the FastTravel module (world map fast travel)" 1)
if(NOT BUILD_FAST_TRAVEL)
  return()
endif()

add_library(fast-travel STATIC
  ${CMAKE_CURRENT_SOURCE_DIR}/FastTravelScripts.cpp)

target_include_directories(fast-travel
  PUBLIC
    ${CMAKE_CURRENT_SOURCE_DIR})

target_link_libraries(fast-travel
  PRIVATE
    trinity-core-interface
  PUBLIC
    game-interface)

set_target_properties(fast-travel
  PROPERTIES
    FOLDER "modules")

trinity_add_module(fast-travel AddSC_fast_travel
  CONFIGS
    ${CMAKE_CURRENT_SOURCE_DIR}/conf/fast_travel.conf.dist)
