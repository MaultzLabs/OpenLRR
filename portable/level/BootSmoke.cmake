# Synthetic inputs only; no user installation or save is touched.
execute_process(COMMAND "${FIXTURE}" "${CMAKE_CURRENT_BINARY_DIR}/MapBootSmoke0.wad"
    "${CMAKE_CURRENT_BINARY_DIR}/MapBootSmoke1.wad" RESULT_VARIABLE fixture_result)
if(NOT fixture_result STREQUAL "0")
    message(FATAL_ERROR "Synthetic MAP/WAD fixture failed: ${fixture_result}")
endif()
execute_process(COMMAND "${BOOT}" Level01 "${CMAKE_CURRENT_BINARY_DIR}/MapBootSmoke0.wad"
    "${CMAKE_CURRENT_BINARY_DIR}/MapBootSmoke1.wad" RESULT_VARIABLE boot_result OUTPUT_VARIABLE summary)
if(NOT boot_result STREQUAL "0" OR NOT summary MATCHES "^Level01: 2x1 playable tiles; 1 exposed, 1 resource markers")
    message(FATAL_ERROR "Synthetic Level01 CLI failed: ${boot_result}, ${summary}")
endif()
file(REMOVE "${CMAKE_CURRENT_BINARY_DIR}/MapBootSmoke0.wad" "${CMAKE_CURRENT_BINARY_DIR}/MapBootSmoke1.wad")
