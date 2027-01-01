# ItemEnhance: enhancement scrolls used on gear to roll 1-3 random item bonus stats
# (replaces drop random suffixes). Built by default; switched on at runtime with ItemEnhance.Enable = 1.

option(BUILD_ITEM_ENHANCE "Build the ItemEnhance module (gear enhancement scrolls)" 1)
if(NOT BUILD_ITEM_ENHANCE)
  return()
endif()

add_library(item-enhance STATIC
  ${CMAKE_CURRENT_SOURCE_DIR}/ItemEnhanceScripts.cpp)

target_include_directories(item-enhance
  PUBLIC
    ${CMAKE_CURRENT_SOURCE_DIR})

target_link_libraries(item-enhance
  PRIVATE
    trinity-core-interface
  PUBLIC
    game-interface)

set_target_properties(item-enhance
  PROPERTIES
    FOLDER "modules")

trinity_add_module(item-enhance AddSC_item_enhance
  CONFIGS
    ${CMAKE_CURRENT_SOURCE_DIR}/conf/item_enhance.conf.dist)
