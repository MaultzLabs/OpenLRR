add_library(openlrr_level_maps LevelMaps.cpp)
target_include_directories(openlrr_level_maps PUBLIC .)
target_link_libraries(openlrr_level_maps PUBLIC openlrr_asset)
target_compile_features(openlrr_level_maps PUBLIC cxx_std_20)
add_executable(openlrr_map_boot MapBoot.cpp)
target_link_libraries(openlrr_map_boot PRIVATE openlrr_level_maps)
if(BUILD_TESTING)
    add_executable(openlrr_level_map_test LevelMapsTest.cpp)
    target_link_libraries(openlrr_level_map_test PRIVATE openlrr_level_maps)
    add_test(NAME openlrr_level_maps COMMAND openlrr_level_map_test)
    add_test(NAME openlrr_map_boot_smoke COMMAND "${CMAKE_COMMAND}"
        "-DFIXTURE=$<TARGET_FILE:openlrr_level_map_test>"
        "-DBOOT=$<TARGET_FILE:openlrr_map_boot>"
        -P "${CMAKE_CURRENT_SOURCE_DIR}/BootSmoke.cmake")
endif()
