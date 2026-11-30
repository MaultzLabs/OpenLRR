cmake_minimum_required(VERSION 3.20)
project(OpenLRRPortable LANGUAGES C CXX)
include(CTest)
option(OPENLRR_SANITIZE "Enable AddressSanitizer and UndefinedBehaviorSanitizer" OFF)
if(OPENLRR_SANITIZE)
    if(NOT CMAKE_CXX_COMPILER_ID MATCHES "^(AppleClang|Clang|GNU)$")
        message(FATAL_ERROR "OPENLRR_SANITIZE requires Clang or GCC")
    endif()
    add_compile_options(-fsanitize=address,undefined -fno-omit-frame-pointer)
    add_link_options(-fsanitize=address,undefined)
    # Avoid Linux PIE/ASan shadow mapping collisions in constrained runners.
    if(CMAKE_SYSTEM_NAME STREQUAL "Linux")
        add_compile_options(-fno-pie)
        add_link_options(-no-pie)
    endif()
endif()
# Each independently reviewed workstream provides its own target and tests.
foreach(module IN ITEMS core asset level terrain construction ai vehicles missions platform audio sim)
    if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/${module}/CMakeLists.txt")
        add_subdirectory(${module})
    endif()
endforeach()
if(BUILD_TESTING)
    foreach(test_name IN ITEMS power_grid_test ptl_tests terrain_texture_test
                               terrain_coordinates_test terrain_geometry_test terrain_state_test
                               terrain_wall_test terrain_water_uv_test terrain_atlas_test terrain_selection_test)
        if(EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/tests/${test_name}.cpp")
            add_executable(${test_name} "tests/${test_name}.cpp")
            target_compile_features(${test_name} PRIVATE cxx_std_20)
            target_include_directories(${test_name} PRIVATE include)
            add_test(NAME openlrr_${test_name} COMMAND ${test_name})
        endif()
    endforeach()
    find_package(Python3 3.9 COMPONENTS Interpreter REQUIRED)
    add_test(NAME openlrr_function_board
        COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/tools/function_board.py" --check)
    add_test(NAME openlrr_live_dashboard
        COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/tools/build_progress.py" --check)
    add_test(NAME openlrr_recovery_comparison
        COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/tools/compare_recovery.py" --check)
    add_test(NAME openlrr_function_board_parser
        COMMAND "${Python3_EXECUTABLE}" "${CMAKE_CURRENT_SOURCE_DIR}/tests/test_function_board.py")
endif()
