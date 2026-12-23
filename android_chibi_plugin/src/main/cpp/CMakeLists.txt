# 酔虎詩に遊ぶ (Suiko_uta_ni_asobu) — Android JNI CMakeLists.txt
# Pure C++17 + zlib (Android NDK 標準) のみで libsuiko_chibi_tts.so をビルドする
cmake_minimum_required(VERSION 3.18.1)
project(suiko_chibi_tts LANGUAGES CXX)

set(CMAKE_CXX_STANDARD 17)
set(CMAKE_CXX_STANDARD_REQUIRED ON)
set(CMAKE_POSITION_INDEPENDENT_CODE ON)

set(CHIBI_CPP_DIR "${CMAKE_CURRENT_SOURCE_DIR}/chibi_cpp")

add_library(suiko_chibi_tts SHARED
    chibi_jni.cpp
    "${CHIBI_CPP_DIR}/src/text.cpp"
    "${CHIBI_CPP_DIR}/src/model_loader.cpp"
    "${CHIBI_CPP_DIR}/src/kernels.cpp"
    "${CHIBI_CPP_DIR}/src/nn_ops.cpp"
    "${CHIBI_CPP_DIR}/src/attention.cpp"
    "${CHIBI_CPP_DIR}/src/engine.cpp"
    "${CHIBI_CPP_DIR}/src/vocoder.cpp"
)

target_include_directories(suiko_chibi_tts PRIVATE
    "${CHIBI_CPP_DIR}/include"
)

# -ffp-contract=off で決定論的演算を維持（Chibi-TTS_cpp 公式フラグ準拠）
target_compile_options(suiko_chibi_tts PRIVATE
    -O3
    -ffp-contract=off
    -fvisibility=hidden
)

# Android NDK 標準の zlib (-lz) と Android ログ (-llog) のみリンク
target_link_libraries(suiko_chibi_tts PRIVATE
    z
    log
)
