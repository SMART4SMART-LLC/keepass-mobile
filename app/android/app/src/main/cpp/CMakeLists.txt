# Native key derivation library of the app (Argon2 and AES-KDF rounds).
cmake_minimum_required(VERSION 3.22.1)
project(kpmcrypto C)

add_library(kpmcrypto SHARED
    kpm_crypto.c
    argon2/src/argon2.c
    argon2/src/core.c
    argon2/src/encoding.c
    argon2/src/ref.c
    argon2/src/thread.c
    argon2/src/blake2/blake2b.c)

target_include_directories(kpmcrypto PRIVATE argon2/include argon2/src)
target_compile_options(kpmcrypto PRIVATE -O3 -fvisibility=hidden)
# 16 KB memory pages (required for Android 15 and later devices).
target_link_options(kpmcrypto PRIVATE "-Wl,-z,max-page-size=16384")
