### --------------------------------------------------------------------
### libFuzzer targets: one executable per fuzz_*.cpp
### --------------------------------------------------------------------

enable_testing ()

file (GLOB TEXMACS_FUZZ_SRCS "${CMAKE_CURRENT_SOURCE_DIR}/fuzz_*.cpp")

foreach (_src ${TEXMACS_FUZZ_SRCS})
  get_filename_component (_name ${_src} NAME_WE)
  add_executable (${_name} ${_src} $<TARGET_OBJECTS:texmacs_body>)
  target_include_directories (${_name} PRIVATE
    ${TeXmacs_Include_Dirs} ${CMAKE_CURRENT_SOURCE_DIR})
  target_compile_options (${_name} PRIVATE
    -include ${CMAKE_BINARY_DIR}/src/System/config.h)
  target_compile_definitions (${_name} PRIVATE
    TEXMACS_FUZZ_DATA_DIR="${TEXMACS_SOURCE_DIR}/TeXmacs")
  target_link_libraries (${_name} PRIVATE ${TeXmacs_Libraries})
  target_link_options (${_name} PRIVATE -fsanitize=fuzzer)
  set_target_properties (${_name} PROPERTIES
    RUNTIME_OUTPUT_DIRECTORY "${CMAKE_BINARY_DIR}/fuzz")
  list (APPEND TEXMACS_FUZZ_TARGETS ${_name})

  # ctest replays the seeds and every saved regression input once, so a fixed
  # crash stays fixed without running the fuzzer itself.
  string (REGEX REPLACE "^fuzz_" "" _short ${_name})
  set (_inputs "")
  foreach (_dir seeds regressions)
    if (IS_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}/${_dir}/${_short}")
      list (APPEND _inputs "${CMAKE_CURRENT_SOURCE_DIR}/${_dir}/${_short}")
    endif ()
  endforeach ()
  if (_inputs)
    add_test (NAME ${_name}_regressions
      COMMAND ${_name} -runs=0 -close_fd_mask=1 ${_inputs})
    set_tests_properties (${_name}_regressions PROPERTIES TIMEOUT 120)
  endif ()
endforeach ()

add_custom_target (fuzz DEPENDS ${TEXMACS_FUZZ_TARGETS})
