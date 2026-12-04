# Offer the in-tree libpng to consumers that use find_package(PNG).
#
# 3rdParty/libpng builds libpng from source and exposes it only as the
# png_static / PNG::PNG targets. CMake's bundled FindPNG searches the sysroot,
# where there is no libpng on OHOS, so SDL3_image silently drops its PNG
# backend -- which the engine needs for both loading ui_art/*.png and saving
# screenshots.

if(TARGET PNG::PNG)
  set(PNG_FOUND TRUE)
  set(PNG_LIBRARIES PNG::PNG)
  set(PNG_LIBRARY PNG::PNG)

  foreach(_png_include_var PNG_INCLUDE_DIR PNG_PNG_INCLUDE_DIR)
    if(NOT ${_png_include_var})
      get_target_property(_png_includes PNG::PNG INTERFACE_INCLUDE_DIRECTORIES)
      if(_png_includes)
        list(GET _png_includes 0 _png_include)
        set(${_png_include_var} "${_png_include}")
      endif()
    endif()
  endforeach()

  if(NOT PNG_VERSION_STRING AND DEFINED libpng_VERSION)
    set(PNG_VERSION_STRING "${libpng_VERSION}")
  endif()

  set(PNG_FOUND "${PNG_FOUND}" CACHE BOOL "in-tree libpng" FORCE)
  return()
endif()

include("${CMAKE_ROOT}/Modules/FindPNG.cmake")
