set(ENV{PATH} "$ENV{PATH}:/opt/local/bin:/usr/local/bin:/opt/homebrew/bin")
file(GLOB GD_MACPORTS_FMT_PKGCONFIG_DIRS "/opt/local/lib/libfmt*/pkgconfig")
file(GLOB GD_MACPORTS_FMT_INCLUDE_DIRS "/opt/local/include/libfmt*")
target_include_directories(${GOLDENDICT} PRIVATE
        /opt/local/include /usr/local/include /opt/homebrew/include
        ${GD_MACPORTS_FMT_INCLUDE_DIRS})

list(PREPEND CMAKE_PREFIX_PATH "/opt/local")
foreach (fmt_pc_dir IN LISTS GD_MACPORTS_FMT_PKGCONFIG_DIRS)
    get_filename_component(fmt_prefix "${fmt_pc_dir}" DIRECTORY)
    list(APPEND CMAKE_PREFIX_PATH "${fmt_prefix}")
    set(ENV{PKG_CONFIG_PATH} "$ENV{PKG_CONFIG_PATH}:${fmt_pc_dir}")
endforeach ()
if (DEFINED ENV{PKG_CONFIG_PATH} AND NOT "$ENV{PKG_CONFIG_PATH}" STREQUAL "")
    set(ENV{PKG_CONFIG_PATH} "/opt/local/lib/pkgconfig:$ENV{PKG_CONFIG_PATH}")
else ()
    set(ENV{PKG_CONFIG_PATH} "/opt/local/lib/pkgconfig")
endif ()

find_library(CARBON_LIBRARY Carbon REQUIRED) # for accessibility API
find_library(APPKIT_LIBRARY AppKit REQUIRED) # for Dock and application activation policy
target_link_libraries(${GOLDENDICT} PRIVATE ${CARBON_LIBRARY} ${APPKIT_LIBRARY})

find_package(PkgConfig REQUIRED)

set(Optional_Pkgs "")
if (WITH_ZIM)
    list(APPEND Optional_Pkgs "libzim")
    # ICU4C comes from MacPorts and is not always pulled into the app bundle
    # by macdeployqt. Copy it explicitly before install names are rewritten.
    set(BREW_ICU_ADDITIONAL_DYLIBS
            "/opt/local/lib/libicudata.dylib"
            "/opt/local/lib/libicui18n.dylib"
            "/opt/local/lib/libicuuc.dylib")
endif ()
if (WITH_FFMPEG_PLAYER)
    list(APPEND Optional_Pkgs "libavcodec;libavformat;libavutil;libswresample")
    list(APPEND Optional_Pkgs "libsharpyuv;libwebp;libjxl_cms") # transitive dependencies that macdeployqt cannot find.
endif ()

pkg_check_modules(DEPS REQUIRED IMPORTED_TARGET
        hunspell
        liblzma
        lzo2
        opencc
        fmt
        tomlplusplus
        vorbis # .ogg
        vorbisfile
        xapian-core
        zlib
        ${Optional_Pkgs}
)

find_package(Iconv REQUIRED)
find_package(BZip2 REQUIRED)
target_link_libraries(${GOLDENDICT} PRIVATE PkgConfig::DEPS BZip2::BZip2 Iconv::Iconv)

if (WITH_EPWING_SUPPORT)
    # Use the bundled eb source (CMake build, no autotools) instead of a
    # system/brew-installed libeb. This avoids the autoconf/libtool version
    # mismatch failures on recent macOS runners and keeps the eb version in
    # sync with the Windows build.
    add_subdirectory(thirdparty/eb EXCLUDE_FROM_ALL)
    target_include_directories(${GOLDENDICT} PRIVATE
            thirdparty
            )
    target_link_libraries(${GOLDENDICT} PRIVATE eb)

    # `thirdparty/eb` is upstream C code from the autotools era: it mixes
    # `char` and `unsigned char` pointers and uses old-style function
    # definitions without prototypes. Clang warns about both by default, and
    # the macOS PR build enables CMAKE_COMPILE_WARNING_AS_ERROR, which turns
    # those warnings into hard errors. Keep -Werror for our own sources, but
    # not for this bundled third-party library.
    set_target_properties(eb PROPERTIES COMPILE_WARNING_AS_ERROR OFF)

    # `eb` is built with an `@rpath/libeb.dylib` install name. macdeployqt can
    # only resolve `@rpath/` against Qt's own library directories (the build
    # tree rpath is stripped on install), so such a dylib never reaches
    # Contents/Frameworks and epwing support is broken in the packaged app.
    # Reference it by its absolute build tree path instead, so macdeployqt
    # bundles it like any other third-party dylib (e.g. the Homebrew ones) and
    # rewrites the reference to `@executable_path/../Frameworks`.
    set_target_properties(eb PROPERTIES
            BUILD_WITH_INSTALL_NAME_DIR ON
            INSTALL_NAME_DIR "$<TARGET_FILE_DIR:eb>")
endif ()

