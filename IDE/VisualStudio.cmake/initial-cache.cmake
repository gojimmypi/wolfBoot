# Initial cache settings for the wolfBoot Windows simulator.
# Load with cmake -C; CMakeCache.txt is generated locally.
# Compiler, SDK, Python, and generator instance are discovered locally.
# Existing cache entries and explicit -D overrides are not forced.

# wolfBoot configuration
set(ALLOW_DOWNGRADE "no" CACHE STRING "wolfBoot simulator configuration: ALLOW_DOWNGRADE")
set(ARCH "HOST" CACHE STRING "wolfBoot simulator configuration: ARCH")
set(BUILD_IMAGE "no" CACHE STRING "wolfBoot simulator configuration: BUILD_IMAGE")
set(BUILD_TEST_APPS "no" CACHE STRING "wolfBoot simulator configuration: BUILD_TEST_APPS")
set(CUSTOM_PARTITION_TRAILER "no" CACHE STRING "wolfBoot simulator configuration: CUSTOM_PARTITION_TRAILER")
set(DEBUG_UART "no" CACHE STRING "wolfBoot simulator configuration: DEBUG_UART")
set(DELTA_UPDATES "no" CACHE STRING "wolfBoot simulator configuration: DELTA_UPDATES")
set(DISABLE_BACKUP "no" CACHE STRING "wolfBoot simulator configuration: DISABLE_BACKUP")
set(ENCRYPT "no" CACHE STRING "wolfBoot simulator configuration: ENCRYPT")
set(ENCRYPT_WITH_AES128 "no" CACHE STRING "wolfBoot simulator configuration: ENCRYPT_WITH_AES128")
set(ENCRYPT_WITH_AES256 "no" CACHE STRING "wolfBoot simulator configuration: ENCRYPT_WITH_AES256")
set(ENCRYPT_WITH_CHACHA "no" CACHE STRING "wolfBoot simulator configuration: ENCRYPT_WITH_CHACHA")
set(EXT_FLASH "no" CACHE STRING "wolfBoot simulator configuration: EXT_FLASH")
set(FLAGS_HOME "no" CACHE STRING "wolfBoot simulator configuration: FLAGS_HOME")
set(HASH "SHA256" CACHE STRING "wolfBoot simulator configuration: HASH")
set(NO_ASM "no" CACHE STRING "wolfBoot simulator configuration: NO_ASM")
set(NO_MPU "no" CACHE STRING "wolfBoot simulator configuration: NO_MPU")
set(NO_XIP "no" CACHE STRING "wolfBoot simulator configuration: NO_XIP")
set(NVM_FLASH_WRITEONCE "yes" CACHE STRING "wolfBoot simulator configuration: NVM_FLASH_WRITEONCE")
set(OCTOSPI_FLASH "no" CACHE STRING "wolfBoot simulator configuration: OCTOSPI_FLASH")
set(PULL_LINKER_DEFINES "no" CACHE STRING "wolfBoot simulator configuration: PULL_LINKER_DEFINES")
set(QSPI_FLASH "no" CACHE STRING "wolfBoot simulator configuration: QSPI_FLASH")
set(RAM_CODE "no" CACHE STRING "wolfBoot simulator configuration: RAM_CODE")
set(SIGN "ED25519" CACHE STRING "wolfBoot simulator configuration: SIGN")
set(SPI_FLASH "no" CACHE STRING "wolfBoot simulator configuration: SPI_FLASH")
set(SPMATH "yes" CACHE STRING "wolfBoot simulator configuration: SPMATH")
set(SPMATHALL "no" CACHE STRING "wolfBoot simulator configuration: SPMATHALL")
set(UART_FLASH "no" CACHE STRING "wolfBoot simulator configuration: UART_FLASH")
set(WOLFBOOT_CONFIG_MODE "preset" CACHE STRING "wolfBoot simulator configuration: WOLFBOOT_CONFIG_MODE")
set(WOLFBOOT_HAS_BASE_PRESET "TRUE" CACHE BOOL "wolfBoot simulator configuration: WOLFBOOT_HAS_BASE_PRESET")
set(WOLFBOOT_PARTITION_BOOT_ADDRESS "0x08003000" CACHE STRING "wolfBoot simulator configuration: WOLFBOOT_PARTITION_BOOT_ADDRESS")
set(WOLFBOOT_PARTITION_SIZE "0x6400" CACHE STRING "wolfBoot simulator configuration: WOLFBOOT_PARTITION_SIZE")
set(WOLFBOOT_PARTITION_SWAP_ADDRESS "0x0800F800" CACHE STRING "wolfBoot simulator configuration: WOLFBOOT_PARTITION_SWAP_ADDRESS")
set(WOLFBOOT_PARTITION_UPDATE_ADDRESS "0x08009400" CACHE STRING "wolfBoot simulator configuration: WOLFBOOT_PARTITION_UPDATE_ADDRESS")
set(WOLFBOOT_ROOT "${CMAKE_SOURCE_DIR}" CACHE PATH "wolfBoot simulator configuration: WOLFBOOT_ROOT")
set(WOLFBOOT_SECTOR_SIZE "256" CACHE STRING "wolfBoot simulator configuration: WOLFBOOT_SECTOR_SIZE")
set(WOLFBOOT_SMALL_STACK "no" CACHE STRING "wolfBoot simulator configuration: WOLFBOOT_SMALL_STACK")
set(WOLFBOOT_TARGET "sim" CACHE STRING "wolfBoot simulator configuration: WOLFBOOT_TARGET")

# Build configuration
set(CMAKE_CONFIGURATION_TYPES "Debug;Release;MinSizeRel;RelWithDebInfo" CACHE STRING "wolfBoot simulator configuration: CMAKE_CONFIGURATION_TYPES")
set(CMAKE_VERBOSE_MAKEFILE "FALSE" CACHE BOOL "wolfBoot simulator configuration: CMAKE_VERBOSE_MAKEFILE")
set(CMAKE_INSTALL_PREFIX "${CMAKE_BINARY_DIR}/sbom-install" CACHE PATH "wolfBoot simulator configuration: CMAKE_INSTALL_PREFIX")

# Explicit project generation must not enable automatic regeneration.
set(CMAKE_SUPPRESS_REGENERATION ON CACHE BOOL "Disable automatic CMake regeneration")
