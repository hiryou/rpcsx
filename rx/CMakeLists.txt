project(rx)

find_package(Git)

set(GIT_DATE 0)
set(GIT_REV 0)
set(GIT_DIRTY 1)
set(GIT_BRANCH Unknown)

add_library(${PROJECT_NAME} OBJECT
    src/debug.cpp
    src/die.cpp
    src/FileLock.cpp
    src/hexdump.cpp
    src/mem.cpp
    src/SharedAtomic.cpp
    src/SharedCV.cpp
    src/SharedMutex.cpp
    src/Version.cpp
)

target_include_directories(${PROJECT_NAME}
PUBLIC
    include

PRIVATE
    include/${PROJECT_NAME}
)

target_link_libraries(${PROJECT_NAME} PUBLIC fmt::fmt)

if (Git_FOUND)
    execute_process(
        COMMAND ${GIT_EXECUTABLE} log --date=format:%Y%m%d --pretty=format:%cd -n 1
        WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
        RESULT_VARIABLE GIT_DATE_STATUS
        OUTPUT_VARIABLE GIT_DATE
        OUTPUT_STRIP_TRAILING_WHITESPACE
        ERROR_QUIET)

    execute_process(
        COMMAND ${GIT_EXECUTABLE} log --pretty=format:%h -n 1
        WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
        RESULT_VARIABLE GIT_REV_STATUS
        OUTPUT_VARIABLE GIT_REV
        OUTPUT_STRIP_TRAILING_WHITESPACE
        ERROR_QUIET)

    execute_process(
        COMMAND ${GIT_EXECUTABLE} diff --quiet --exit-code
        WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
        RESULT_VARIABLE GIT_DIRTY_STATUS
        ERROR_QUIET)

    execute_process(
        COMMAND ${GIT_EXECUTABLE} rev-parse --abbrev-ref HEAD
        WORKING_DIRECTORY "${CMAKE_CURRENT_SOURCE_DIR}"
        RESULT_VARIABLE GIT_BRANCH_STATUS
        OUTPUT_VARIABLE GIT_BRANCH
        OUTPUT_STRIP_TRAILING_WHITESPACE
        ERROR_QUIET)

    string(STRIP "${GIT_DATE}" GIT_DATE)
    string(STRIP "${GIT_REV}" GIT_REV)
    string(STRIP "${GIT_BRANCH}" GIT_BRANCH)
    string(LENGTH "${GIT_DATE}" GIT_DATE_LEN)
    string(LENGTH "${GIT_REV}" GIT_REV_LEN)

    if (GIT_DATE_STATUS EQUAL 0 AND GIT_REV_STATUS EQUAL 0 AND GIT_BRANCH_STATUS EQUAL 0
        AND GIT_DATE_LEN GREATER_EQUAL 8 AND GIT_REV_LEN GREATER_EQUAL 7)
        string(SUBSTRING "${GIT_DATE}" 0 8 GIT_DATE)
        string(SUBSTRING "${GIT_REV}" 0 7 GIT_REV)

        if (GIT_DIRTY_STATUS EQUAL 0)
            set(GIT_DIRTY 0)
        else()
            set(GIT_DIRTY 1)
        endif()
    else()
        message(STATUS "rx: git metadata unavailable, using fallback version fields")
        set(GIT_DATE 0)
        set(GIT_REV 0)
        set(GIT_DIRTY 1)
        set(GIT_BRANCH Unknown)
    endif()
endif()

target_compile_definitions(${PROJECT_NAME} PRIVATE
    RX_RAW_VERSION=${GIT_DATE}
    RX_GIT_REV=0x${GIT_REV}
    RX_GIT_DIRTY=${GIT_DIRTY}
    RX_GIT_BRANCH=${GIT_BRANCH}
)


file(WRITE "${CMAKE_SOURCE_DIR}/.rx.version" "${GIT_DATE}-${RX_TAG}-${RX_TAG_VERSION}-${GIT_BRANCH}-${GIT_REV}-${GIT_DIRTY}")
