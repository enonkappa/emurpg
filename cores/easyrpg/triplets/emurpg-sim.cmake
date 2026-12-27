set(VCPKG_TARGET_ARCHITECTURE arm64)
set(VCPKG_CRT_LINKAGE dynamic)
set(VCPKG_LIBRARY_LINKAGE static)
set(VCPKG_CMAKE_SYSTEM_NAME iOS)
set(VCPKG_OSX_SYSROOT iphonesimulator)
set(VCPKG_OSX_DEPLOYMENT_TARGET 17.0)
set(VCPKG_BUILD_TYPE release)
# CMake makes each iOS program an app bundle, and the ports do not install
# those.
set(VCPKG_CMAKE_CONFIGURE_OPTIONS -DCMAKE_MACOSX_BUNDLE=OFF)
if(PORT STREQUAL "fluidsynth")
    # The app plays the sound itself.
    list(APPEND VCPKG_CMAKE_CONFIGURE_OPTIONS -Denable-coreaudio=OFF -Denable-coremidi=OFF)
endif()
