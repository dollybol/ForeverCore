# Collection Points: first-kill points for dungeon and raid bosses, with an optional client add-on panel.
# Built by default; switched on at runtime with CollectionPoints.Enable = 1.

option(BUILD_COLLECTION_POINTS "Build the Collection Points module (boss first-kill points)" 1)
if(NOT BUILD_COLLECTION_POINTS)
  return()
endif()

add_library(collection-points STATIC
  ${CMAKE_CURRENT_SOURCE_DIR}/CollectionPointsScripts.cpp)

target_include_directories(collection-points
  PUBLIC
    ${CMAKE_CURRENT_SOURCE_DIR})

target_link_libraries(collection-points
  PRIVATE
    trinity-core-interface
  PUBLIC
    game-interface)

set_target_properties(collection-points
  PROPERTIES
    FOLDER "modules")

trinity_add_module(collection-points AddSC_collection_points
  CONFIGS
    ${CMAKE_CURRENT_SOURCE_DIR}/conf/collection_points.conf.dist)
