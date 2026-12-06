# Imports the prebuilt ivf2 (2.0) libraries from an external ivf2 checkout (IVF2_DIR) as
# ivf2::ivf2 (everything except ivfmusic) and ivf2::ivfmusic, with the same short aliases
# as ivf2's package (ivf2::core, ivf2::ui, ivf2::math, ivf2::music). Build ivf2 itself first,
# in its own tree, with the same configurations you build this project in:
#   cmake --preset vs
#   cmake --build --preset vs-debug / vs-release
#
# Expects
#   - headers in ${IVF2_DIR}/include and the generated <ivf/config.h> in ${IVF2_BUILD_DIR}/include,
#   - libraries in ${IVF2_BUILD_DIR}/lib/<Config> (multi-config generators) or
#     ${IVF2_BUILD_DIR}/lib (single-config), named ivf2_<short name> (ivf2_core, ivf2_ui,
#     ivf2_math, ivf2_music), Debug libraries with a 'd' postfix,
#   - runtime data (shaders/, fonts/) in ${IVF2_DIR}/data.

set(IVF2_DIR "${PROJECT_SOURCE_DIR}/../ivf2" CACHE PATH "Path to the ivf2 source tree")
get_filename_component(IVF2_DIR "${IVF2_DIR}" ABSOLUTE)
if(NOT EXISTS "${IVF2_DIR}/include/ivf/gl.h")
    message(FATAL_ERROR "ivf2 not found at '${IVF2_DIR}'. Set -DIVF2_DIR=<path to ivf2>.")
endif()

set(IVF2_BUILD_DIR "${IVF2_DIR}/build/vs" CACHE PATH "ivf2 build tree (build/<preset>) holding lib/ and include/ivf/config.h")
get_filename_component(IVF2_BUILD_DIR "${IVF2_BUILD_DIR}" ABSOLUTE)
if(NOT EXISTS "${IVF2_BUILD_DIR}/include/ivf/config.h")
    message(FATAL_ERROR "ivf2 build tree not found at '${IVF2_BUILD_DIR}' (no include/ivf/config.h). "
        "Configure and build ivf2 first, or set -DIVF2_BUILD_DIR=<ivf2>/build/<preset>.")
endif()

find_package(OpenGL REQUIRED)
find_package(Threads REQUIRED)
find_package(glfw3 CONFIG REQUIRED)
find_package(glad CONFIG REQUIRED)   # OpenGL loader, from vcpkg since ivf2 2.0
find_package(glm CONFIG REQUIRED)
find_package(imgui CONFIG REQUIRED)
find_package(nlohmann_json CONFIG REQUIRED)

# Optional features ivf2 was built with (IVF2_WITH_*), read from the generated config.h.
# Their libraries are private to the static ivf library but must be linked into applications.
file(READ "${IVF2_BUILD_DIR}/include/ivf/config.h" _ivf2_config_h)
set(_ivf_deps)
if(_ivf2_config_h MATCHES "#define IVF2_HAS_ASSIMP 1")
    find_package(assimp CONFIG REQUIRED)
    list(APPEND _ivf_deps assimp::assimp)
endif()
if(_ivf2_config_h MATCHES "#define IVF2_HAS_FREETYPE 1")
    find_package(Freetype REQUIRED)
    list(APPEND _ivf_deps Freetype::Freetype)
endif()
if(_ivf2_config_h MATCHES "#define IVF2_HAS_MIDI 1")
    find_package(RtMidi CONFIG REQUIRED)
    list(APPEND _ivf_deps RtMidi::rtmidi)
endif()
set(_ivfui_deps)
if(_ivf2_config_h MATCHES "#define IVF2_HAS_IMPLOT 1")
    find_package(implot CONFIG REQUIRED)
    list(APPEND _ivfui_deps implot::implot)
endif()

# Imports one prebuilt ivf2 library as ivf2::<lib> and ivf2::<short>, linking <deps...>.
# The library file is ivf2_<short> (ivf2_cored in Debug).
function(_ivf2_import_library lib short)
    set(_file ivf2_${short})
    find_library(_ivf2_${lib}_release NAMES ${_file}
        PATHS "${IVF2_BUILD_DIR}/lib/Release" "${IVF2_BUILD_DIR}/lib" NO_DEFAULT_PATH NO_CACHE)
    find_library(_ivf2_${lib}_debug NAMES ${_file}d
        PATHS "${IVF2_BUILD_DIR}/lib/Debug" "${IVF2_BUILD_DIR}/lib" NO_DEFAULT_PATH NO_CACHE)

    if(NOT _ivf2_${lib}_release AND NOT _ivf2_${lib}_debug)
        message(FATAL_ERROR "ivf2 library '${_file}' not found under ${IVF2_BUILD_DIR}/lib. Build ivf2 2.0 first.")
    endif()

    add_library(ivf2::${lib} STATIC IMPORTED GLOBAL)
    add_library(ivf2::${short} ALIAS ivf2::${lib})
    if(_ivf2_${lib}_release)
        set_property(TARGET ivf2::${lib} APPEND PROPERTY IMPORTED_CONFIGURATIONS RELEASE)
        set_target_properties(ivf2::${lib} PROPERTIES IMPORTED_LOCATION_RELEASE "${_ivf2_${lib}_release}")
    else()
        message(WARNING "ivf2 Release library '${_file}' not found; Release builds will fail to link.")
    endif()
    if(_ivf2_${lib}_debug)
        set_property(TARGET ivf2::${lib} APPEND PROPERTY IMPORTED_CONFIGURATIONS DEBUG)
        set_target_properties(ivf2::${lib} PROPERTIES IMPORTED_LOCATION_DEBUG "${_ivf2_${lib}_debug}")
    else()
        message(WARNING "ivf2 Debug library '${_file}' not found; Debug builds will fail to link.")
    endif()
    set_target_properties(ivf2::${lib} PROPERTIES
        MAP_IMPORTED_CONFIG_RELWITHDEBINFO Release
        MAP_IMPORTED_CONFIG_MINSIZEREL Release
        INTERFACE_LINK_LIBRARIES "${ARGN}"
        INTERFACE_INCLUDE_DIRECTORIES "${IVF2_DIR}/include;${IVF2_BUILD_DIR}/include"
        INTERFACE_COMPILE_FEATURES cxx_std_23
        INTERFACE_COMPILE_DEFINITIONS "$<$<AND:$<CONFIG:Debug>,$<NOT:$<CXX_COMPILER_ID:MSVC>>>:_DEBUG>"
    )
endfunction()

# Same targets and dependencies as ivf2's exported package (ivf2Targets.cmake)
_ivf2_import_library(ivfmath math glm::glm)
_ivf2_import_library(ivf core glad::glad ivf2::ivfmath OpenGL::GL
    imgui::imgui nlohmann_json::nlohmann_json Threads::Threads ${_ivf_deps})
_ivf2_import_library(ivfui ui ivf2::ivf glfw imgui::imgui ${_ivfui_deps})

add_library(ivf2 INTERFACE)
add_library(ivf2::ivf2 ALIAS ivf2)
target_link_libraries(ivf2 INTERFACE ivf2::ivfui ivf2::ivf ivf2::ivfmath)

# ivfmusic: scenes driven by a song (GLFWMusicSceneWindow, Automation, Score). The Renoise
# reader inside it needs miniz and pugixml when ivf2 was built with IVF2_WITH_RENOISE.
find_package(miniz CONFIG QUIET)
find_package(pugixml CONFIG QUIET)
set(_ivfmusic_deps ivf2::ivfui nlohmann_json::nlohmann_json)
if(TARGET miniz::miniz AND TARGET pugixml::pugixml)
    list(APPEND _ivfmusic_deps miniz::miniz pugixml::pugixml)
endif()
_ivf2_import_library(ivfmusic music ${_ivfmusic_deps})

# ivf2_copy_runtime_files() and ivfmusic_add_executable() from the ivf2 tree; the
# runtime data (shaders/, fonts/) is copied from ivf2's data/ directory.
set(IVF2_RUNTIME_DATA_DIR "${IVF2_DIR}/data")
include("${IVF2_DIR}/cmake/ivf2Helpers.cmake")
include("${IVF2_DIR}/cmake/ivfmusic.cmake")
