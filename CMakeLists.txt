cmake_minimum_required(VERSION 3.20)

project(nsmbtool VERSION 0.1.0 LANGUAGES CXX)

include(GNUInstallDirs)

# Normalise install() destinations, so the portable layout's "." is taken as
# the prefix itself.
if (POLICY CMP0177)
	cmake_policy(SET CMP0177 NEW)
endif()

option(NSMBTOOL_BUILD_TESTS "Build unit tests" OFF)

# Windows releases are one flat directory: the exe with its schemas and docs
# beside it, which is what both the zip and the installer ship. Everywhere else
# follows the GNU layout, with the data files under share/nsmbtool.
option(NSMBTOOL_PORTABLE_LAYOUT "Install everything into one flat directory" ${WIN32})

if (NSMBTOOL_PORTABLE_LAYOUT)
	set(NSMBTOOL_INSTALL_BINDIR ".")
	set(NSMBTOOL_INSTALL_DATADIR ".")
else()
	set(NSMBTOOL_INSTALL_BINDIR "${CMAKE_INSTALL_BINDIR}")
	set(NSMBTOOL_INSTALL_DATADIR "${CMAKE_INSTALL_DATADIR}/${PROJECT_NAME}")
endif()

# yaml-cpp is the only library. It reads nsmbref.lock, and it is what will read
# NCPatcher's dumps when the generators land -- JSON is a subset of YAML 1.2, so
# one parser covers both and the two programs stay free of a shared dependency.
#
# Preferred from the system: a build-time download is unusable offline and
# unusable for distro packaging. NSMBTOOL_USE_SYSTEM_DEPS turns a missing dependency
# into a configure error instead of a silent fetch.
option(NSMBTOOL_USE_SYSTEM_DEPS "Require dependencies from the system, never fetch them" OFF)

if (NSMBTOOL_USE_SYSTEM_DEPS)
	find_package(yaml-cpp REQUIRED)
else()
	find_package(yaml-cpp QUIET)
endif()

if (NOT yaml-cpp_FOUND)
	message(STATUS "yaml-cpp not found on the system, fetching it")
	include(FetchContent)
	set(YAML_CPP_BUILD_TESTS OFF CACHE BOOL "" FORCE)
	set(YAML_CPP_BUILD_TOOLS OFF CACHE BOOL "" FORCE)
	set(YAML_CPP_FORMAT_SOURCE OFF CACHE BOOL "" FORCE)
	# Linked statically; its headers and library are not part of what ships.
	set(YAML_CPP_INSTALL OFF CACHE BOOL "" FORCE)
	FetchContent_Declare(yaml-cpp
		GIT_REPOSITORY "https://github.com/jbeder/yaml-cpp.git"
		GIT_TAG 0.8.0
		GIT_SHALLOW ON
	)
	set(CMAKE_POLICY_VERSION_MINIMUM 3.5)
	FetchContent_MakeAvailable(yaml-cpp)

	# 0.8.0's emitterutils.cpp names uint16_t without including <cstdint>, which
	# GCC 13 stopped pulling in transitively. The fetch is the fallback for
	# machines with no system package -- and the only path a MinGW cross-build
	# has -- so it has to build rather than being left to a future release.
	if (CMAKE_CXX_COMPILER_ID STREQUAL "GNU")
		target_compile_options(yaml-cpp PRIVATE -include cstdint)
	endif()
endif()

if (TARGET yaml-cpp::yaml-cpp)
	set(YAML_CPP_TARGET yaml-cpp::yaml-cpp)
else()
	set(YAML_CPP_TARGET yaml-cpp)
endif()

if (MINGW)
	set(CMAKE_EXE_LINKER_FLAGS "-static-libgcc -static-libstdc++ -static")
endif()

# Listed rather than globbed, so that the build does not depend on the state of
# the filesystem at configure time.
set(SOURCES
	source/main.cpp
	source/glue.cpp
	source/graph.cpp
	source/lockfile.cpp
	source/manifest.cpp
	source/log.cpp
	source/process.cpp
	source/project.cpp
	source/reference.cpp
	source/stamp.cpp
	source/store.cpp
	source/unicode.cpp
	source/xdelta.cpp
)

add_executable(nsmbtool ${SOURCES})

target_compile_features(nsmbtool PRIVATE cxx_std_20)
set_target_properties(nsmbtool PROPERTIES CXX_EXTENSIONS OFF)
target_link_libraries(nsmbtool PRIVATE ${YAML_CPP_TARGET})
target_compile_definitions(nsmbtool PRIVATE NSMBTOOL_VERSION="${PROJECT_VERSION}")

if (WIN32)
	# CommandLineToArgvW, which is how the arguments are recovered as UTF-16
	# before the ANSI code page has had a chance to mangle them.
	target_link_libraries(nsmbtool PRIVATE shell32)
endif()

if (MSVC)
	target_compile_options(nsmbtool PRIVATE /W4 /utf-8)
else()
	target_compile_options(nsmbtool PRIVATE -Wall -Wextra)
endif()

install(TARGETS nsmbtool RUNTIME DESTINATION "${NSMBTOOL_INSTALL_BINDIR}")
install(FILES
	"${PROJECT_SOURCE_DIR}/schema/leveldata.schema.json"
	"${PROJECT_SOURCE_DIR}/schema/stageobjects.schema.json"
	"${PROJECT_SOURCE_DIR}/LICENSE.txt"
	"${PROJECT_SOURCE_DIR}/README.md"
	DESTINATION "${NSMBTOOL_INSTALL_DATADIR}")
install(DIRECTORY "${PROJECT_SOURCE_DIR}/docs/"
	DESTINATION "${NSMBTOOL_INSTALL_DATADIR}/docs"
	FILES_MATCHING PATTERN "*.md")

# Packaging =================================================================

set(CPACK_PACKAGE_NAME "${PROJECT_NAME}")
set(CPACK_PACKAGE_VENDOR "TheGameratorT")
set(CPACK_PACKAGE_DESCRIPTION_SUMMARY "NSMB-specific companion to NCPatcher")
set(CPACK_PACKAGE_HOMEPAGE_URL "https://github.com/TheGameratorT/nsmbtool")
set(CPACK_RESOURCE_FILE_LICENSE "${PROJECT_SOURCE_DIR}/LICENSE.txt")
set(CPACK_PACKAGE_INSTALL_DIRECTORY "${PROJECT_NAME}")
set(CPACK_STRIP_FILES ON)
set(CPACK_ARCHIVE_COMPONENT_INSTALL OFF)
set(CPACK_INCLUDE_TOPLEVEL_DIRECTORY ON)

set(CPACK_DEBIAN_PACKAGE_MAINTAINER "TheGameratorT")
set(CPACK_DEBIAN_PACKAGE_SECTION "devel")
set(CPACK_DEBIAN_PACKAGE_SHLIBDEPS ON)
# Every `reference` command runs it.
set(CPACK_DEBIAN_PACKAGE_DEPENDS "git")
set(CPACK_RPM_PACKAGE_LICENSE "GPL-3.0")
set(CPACK_RPM_PACKAGE_GROUP "Development/Tools")
set(CPACK_RPM_PACKAGE_REQUIRES "git")

if (WIN32)
	set(CPACK_GENERATOR "ZIP")
else()
	set(CPACK_GENERATOR "TGZ")
endif()

include(CPack)

# The Windows installer is built from a portable install staged in the build
# dir, so it ships exactly what the release zip does.
if (WIN32 AND NSMBTOOL_PORTABLE_LAYOUT)
	set(NSMBTOOL_INSTALLER_STAGE "${CMAKE_BINARY_DIR}/installer-stage")
	add_custom_target(installer
		COMMAND ${CMAKE_COMMAND} -E rm -rf "${NSMBTOOL_INSTALLER_STAGE}"
		COMMAND ${CMAKE_COMMAND} --install "${CMAKE_BINARY_DIR}"
			--config $<CONFIG> --prefix "${NSMBTOOL_INSTALLER_STAGE}"
		COMMAND ${CMAKE_COMMAND}
			-DBINARY_DIR=${CMAKE_BINARY_DIR}
			-DSOURCE_DIR=${PROJECT_SOURCE_DIR}
			-DSTAGE_DIR=${NSMBTOOL_INSTALLER_STAGE}
			-DAPP_VERSION=${PROJECT_VERSION}
			-P "${PROJECT_SOURCE_DIR}/installer/build_installer.cmake"
		DEPENDS nsmbtool
		COMMENT "Building Windows installer with NSIS"
		VERBATIM)
endif()

# Tests =====================================================================

if (NSMBTOOL_BUILD_TESTS)
	enable_testing()

	# The store and reference tests drive the real git, in a scratch store and a
	# scratch repository, because the interesting failures here are all in what
	# git actually does -- a mocked git would only confirm that the arguments
	# were spelled the way the mock expected.
	add_executable(lockfile_test
		tests/lockfile_test.cpp
		source/lockfile.cpp
		source/log.cpp
		source/unicode.cpp
	)
	target_compile_features(lockfile_test PRIVATE cxx_std_20)
	target_link_libraries(lockfile_test PRIVATE ${YAML_CPP_TARGET})
	add_test(NAME lockfile COMMAND lockfile_test)

	add_executable(project_test
		tests/project_test.cpp
		source/lockfile.cpp
		source/log.cpp
		source/process.cpp
		source/project.cpp
		source/unicode.cpp
	)
	target_compile_features(project_test PRIVATE cxx_std_20)
	target_link_libraries(project_test PRIVATE ${YAML_CPP_TARGET})
	add_test(NAME project COMMAND project_test)

	add_executable(process_test
		tests/process_test.cpp
		source/process.cpp
		source/unicode.cpp
	)
	target_compile_features(process_test PRIVATE cxx_std_20)
	if (WIN32)
		target_link_libraries(process_test PRIVATE shell32)
	endif()
	add_test(NAME process COMMAND process_test)

	add_executable(glue_test
		tests/glue_test.cpp
		source/glue.cpp
		source/graph.cpp
		source/log.cpp
		source/manifest.cpp
		source/unicode.cpp
	)
	target_compile_features(glue_test PRIVATE cxx_std_20)
	target_link_libraries(glue_test PRIVATE ${YAML_CPP_TARGET})
	add_test(NAME glue COMMAND glue_test)

	add_executable(store_test
		tests/store_test.cpp
		source/lockfile.cpp
		source/log.cpp
		source/process.cpp
		source/store.cpp
		source/unicode.cpp
	)
	target_compile_features(store_test PRIVATE cxx_std_20)
	target_link_libraries(store_test PRIVATE ${YAML_CPP_TARGET})
	add_test(NAME store COMMAND store_test)
endif()
