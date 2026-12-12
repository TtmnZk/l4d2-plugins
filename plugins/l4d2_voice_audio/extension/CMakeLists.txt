cmake_minimum_required(VERSION 3.16)
project(voice_audio LANGUAGES C CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_C_STANDARD 11)

set(DEPS_ROOT "${CMAKE_CURRENT_SOURCE_DIR}/../deps" CACHE PATH "Path to dependencies directory")
set(HL2SDK_L4D2 "${DEPS_ROOT}/hl2sdk-l4d2" CACHE PATH "Path to hl2sdk-l4d2")
set(MMSOURCE "${DEPS_ROOT}/mmsource" CACHE PATH "Path to metamod-source")
set(SOURCEMOD "${DEPS_ROOT}/sourcemod" CACHE PATH "Path to sourcemod")
set(FAAD2_DIR "${DEPS_ROOT}/faad2" CACHE PATH "Path to faad2")

if(NOT EXISTS "${HL2SDK_L4D2}/public/eiface.h")
    message(FATAL_ERROR "HL2SDK_L4D2 not found at: ${HL2SDK_L4D2}")
endif()
if(NOT EXISTS "${MMSOURCE}/core/ISmmPlugin.h")
    message(FATAL_ERROR "MMSOURCE not found at: ${MMSOURCE}")
endif()
if(NOT EXISTS "${SOURCEMOD}/public/smsdk_ext.h")
    message(FATAL_ERROR "SOURCEMOD not found at: ${SOURCEMOD}")
endif()
if(NOT EXISTS "${FAAD2_DIR}/CMakeLists.txt")
    message(FATAL_ERROR "FAAD2 not found at: ${FAAD2_DIR}")
endif()

set(CMAKE_POSITION_INDEPENDENT_CODE ON)
if(MSVC)
    set(CMAKE_MSVC_RUNTIME_LIBRARY "MultiThreaded")
elseif(NOT WIN32)
    set(CMAKE_C_FLAGS "${CMAKE_C_FLAGS} -m32 -fPIC")
    set(CMAKE_CXX_FLAGS "${CMAKE_CXX_FLAGS} -m32 -fPIC")
endif()

set(BUILD_SHARED_LIBS OFF CACHE BOOL "" FORCE)
set(FAAD_BUNDLED_MODE ON CACHE BOOL "" FORCE)
set(FAAD_BUILD_CLI OFF CACHE BOOL "" FORCE)
add_subdirectory("${FAAD2_DIR}" faad2_build EXCLUDE_FROM_ALL)

if(POLICY CMP0135)
    cmake_policy(SET CMP0135 NEW)
endif()
include(FetchContent)
FetchContent_Declare(speexdsp
    URL https://downloads.xiph.org/releases/speex/speexdsp-1.2.1.tar.gz
    URL_HASH SHA256=8c777343e4a6399569c72abc38a95b24db56882c83dbdb6c6424a5f4aeb54d3d
)
FetchContent_MakeAvailable(speexdsp)
add_library(voice_resampler STATIC "${speexdsp_SOURCE_DIR}/libspeexdsp/resample.c")
target_include_directories(voice_resampler PUBLIC "${speexdsp_SOURCE_DIR}/include/speex")
target_compile_definitions(voice_resampler PUBLIC OUTSIDE_SPEEX RANDOM_PREFIX=voiceaudio PRIVATE FLOATING_POINT)

if(WIN32)
    set(BUILD_CURL_EXE OFF CACHE BOOL "" FORCE)
    set(BUILD_STATIC_LIBS ON CACHE BOOL "" FORCE)
    set(CURL_USE_SCHANNEL ON CACHE BOOL "" FORCE)
    set(CURL_STATIC_CRT ON CACHE BOOL "" FORCE)
    set(BUILD_TESTING OFF CACHE BOOL "" FORCE)
    set(BUILD_EXAMPLES OFF CACHE BOOL "" FORCE)
    set(BUILD_LIBCURL_DOCS OFF CACHE BOOL "" FORCE)
    set(BUILD_MISC_DOCS OFF CACHE BOOL "" FORCE)
    set(CURL_USE_LIBPSL OFF CACHE BOOL "" FORCE)
    set(CURL_ZLIB OFF CACHE BOOL "" FORCE)
    FetchContent_Declare(curl
        URL https://curl.se/download/curl-8.24.0.tar.gz
        URL_HASH SHA256=879678355aba249bff88332d297dae28c606dbd435720faa52d166c2abf15ef4
    )
    FetchContent_MakeAvailable(curl)
endif()

set(EXTENSION_SOURCES
    extension.cpp
    audio_streamer.cpp
    audio_decoder.cpp
    bilibili_resolver.cpp
    roll_resolver.cpp
    http_fetcher.cpp
    voice_encoder.cpp
    stb_vorbis_wrapper.c
    "${SOURCEMOD}/public/smsdk_ext.cpp"
)

if(EXISTS "${HL2SDK_L4D2}/tier1/bitbuf.cpp")
    list(APPEND EXTENSION_SOURCES "${HL2SDK_L4D2}/tier1/bitbuf.cpp")
endif()
if(EXISTS "${HL2SDK_L4D2}/tier1/newbitbuf.cpp")
    list(APPEND EXTENSION_SOURCES "${HL2SDK_L4D2}/tier1/newbitbuf.cpp")
endif()

add_library(voice_audio SHARED ${EXTENSION_SOURCES})

target_link_libraries(voice_audio PRIVATE voice_resampler)
set_target_properties(voice_audio PROPERTIES
    SKIP_BUILD_RPATH TRUE
    PREFIX ""
    OUTPUT_NAME "voice_audio.ext.2.l4d2"
)

target_include_directories(voice_audio PRIVATE
    "${CMAKE_CURRENT_SOURCE_DIR}"
    "${SOURCEMOD}/public"
    "${SOURCEMOD}/public/extensions"
    "${SOURCEMOD}/public/amtl/amtl"
    "${SOURCEMOD}/public/amtl"
    "${SOURCEMOD}/sourcepawn/include"
    "${MMSOURCE}/core"
    "${MMSOURCE}/core/sourcehook"
    "${HL2SDK_L4D2}/public"
    "${HL2SDK_L4D2}/public/engine"
    "${HL2SDK_L4D2}/public/tier0"
    "${HL2SDK_L4D2}/public/tier1"
    "${HL2SDK_L4D2}/public/mathlib"
)

target_compile_definitions(voice_audio PRIVATE
    SOURCE_ENGINE=9
    SOURCEMOD_BUILD
    HAVE_STDINT_H
    NO_HOOK_MALLOC
    NO_MALLOC_OVERRIDE
)

if(WIN32)
    target_compile_definitions(voice_audio PRIVATE
        _WINDOWS
        WIN32
        COMPILER_MSVC
        _CRT_SECURE_NO_WARNINGS
        _WINSOCK_DEPRECATED_NO_WARNINGS
        NOMINMAX
    )

    if(MSVC)
        target_compile_options(voice_audio PRIVATE /W3 /MT /EHsc /wd4996)
    endif()

    find_library(HL2_TIER0_LIB NAMES tier0 PATHS "${HL2SDK_L4D2}/lib/public" NO_DEFAULT_PATH)
    find_library(HL2_VSTDLIB_LIB NAMES vstdlib PATHS "${HL2SDK_L4D2}/lib/public" NO_DEFAULT_PATH)

    target_link_libraries(voice_audio PRIVATE
        faad
        CURL::libcurl_static
        ws2_32
    )
    if(HL2_TIER0_LIB)
        target_link_libraries(voice_audio PRIVATE "${HL2_TIER0_LIB}")
    endif()
    if(HL2_VSTDLIB_LIB)
        target_link_libraries(voice_audio PRIVATE "${HL2_VSTDLIB_LIB}")
    endif()
else()
    target_compile_definitions(voice_audio PRIVATE
        _LINUX
        LINUX
        POSIX
        GNUC
        COMPILER_GCC
        PLATFORM_LINUX
    )

    target_compile_options(voice_audio PRIVATE
        -m32
        -fPIC
        -Wall
        -Wno-unused-result
    )

    target_compile_options(voice_audio PRIVATE
        $<$<COMPILE_LANGUAGE:CXX>:-Wno-non-virtual-dtor -Wno-overloaded-virtual -Wno-delete-non-virtual-dtor -Wno-invalid-offsetof -fno-strict-aliasing>
    )

    target_link_options(voice_audio PRIVATE -m32)

    find_path(CURL_32_INCLUDE_DIR curl/curl.h
        PATHS /usr/include/i386-linux-gnu /usr/include
        NO_DEFAULT_PATH
    )
    find_library(CURL_32_LIBRARY NAMES curl libcurl.so.4
        PATHS /usr/lib/i386-linux-gnu /lib/i386-linux-gnu
        NO_DEFAULT_PATH
    )
    if(CURL_32_INCLUDE_DIR AND CURL_32_LIBRARY)
        set(CURL_INCLUDE_DIRS "${CURL_32_INCLUDE_DIR}")
        set(CURL_LIBRARIES "${CURL_32_LIBRARY}")
    else()
        find_package(CURL REQUIRED)
    endif()
    target_include_directories(voice_audio PRIVATE ${CURL_INCLUDE_DIRS})

    set(HL2_LINUX_LIB_DIR "${HL2SDK_L4D2}/lib/linux")
    target_link_directories(voice_audio PRIVATE "${HL2_LINUX_LIB_DIR}")

    if(EXISTS "${HL2_LINUX_LIB_DIR}/libtier0_srv.so")
        target_link_libraries(voice_audio PRIVATE "-l:libtier0_srv.so")
    elseif(EXISTS "${HL2_LINUX_LIB_DIR}/libtier0.so")
        target_link_libraries(voice_audio PRIVATE "-l:libtier0.so")
    endif()

    if(EXISTS "${HL2_LINUX_LIB_DIR}/libvstdlib_srv.so")
        target_link_libraries(voice_audio PRIVATE "-l:libvstdlib_srv.so")
    elseif(EXISTS "${HL2_LINUX_LIB_DIR}/libvstdlib.so")
        target_link_libraries(voice_audio PRIVATE "-l:libvstdlib.so")
    endif()

    target_link_libraries(voice_audio PRIVATE
        faad
        ${CURL_LIBRARIES}
        dl
        pthread
        m
    )
endif()

option(VOICE_AUDIO_TESTS "Build the offline audio regression test" OFF)
if(VOICE_AUDIO_TESTS)
    add_executable(voice_audio_tests tests/regression.cpp audio_decoder.cpp
        stb_vorbis_wrapper.c audio_streamer.cpp voice_encoder.cpp)
    target_include_directories(voice_audio_tests PRIVATE "${CMAKE_CURRENT_SOURCE_DIR}")
    target_link_libraries(voice_audio_tests PRIVATE voice_resampler faad)
    if(WIN32)
        target_compile_definitions(voice_audio_tests PRIVATE NOMINMAX _CRT_SECURE_NO_WARNINGS)
    else()
        target_link_libraries(voice_audio_tests PRIVATE dl pthread m)
    endif()
endif()
