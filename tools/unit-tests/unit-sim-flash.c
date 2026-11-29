/* unit-sim-flash.c
 *
 * Copyright (C) 2026 wolfSSL Inc.
 *
 * This file is part of wolfBoot.
 *
 * wolfBoot is free software; you can redistribute it and/or modify
 * it under the terms of the GNU General Public License as published by
 * the Free Software Foundation; either version 3 of the License, or
 * (at your option) any later version.
 *
 * wolfBoot is distributed in the hope that it will be useful,
 * but WITHOUT ANY WARRANTY; without even the implied warranty of
 * MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
 * GNU General Public License for more details.
 *
 * You should have received a copy of the GNU General Public License
 * along with this program; if not, write to the Free Software
 * Foundation, Inc., 51 Franklin Street, Fifth Floor, Boston, MA 02110-1335, USA
 */

/* Exercise the real simulator HAL without linking or launching firmware. */
#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <target.h>
#include "hal.h"
#include "wolfboot/wolfboot.h"

extern char **main_argv;
extern int main_argc;

#define CHECK(expr) do { \
    if (!(expr)) { \
        fprintf(stderr, "Flash test failed at line %d: %s\n", __LINE__, #expr); \
        return 1; \
    } \
} while (0)

int main(int argc, char **argv)
{
    uintptr_t address;
    size_t size;
    uint8_t value = (uint8_t)~FLASH_BYTE_ERASED;
    const uint8_t *flash;

    if (argc < 2)
        return 1;
    if (strcmp(argv[1], "geometry") == 0) {
        size = WOLFBOOT_PARTITION_UPDATE_ADDRESS + WOLFBOOT_PARTITION_UPDATE_SIZE;
        if (size < WOLFBOOT_PARTITION_BOOT_ADDRESS + WOLFBOOT_PARTITION_SIZE)
            size = WOLFBOOT_PARTITION_BOOT_ADDRESS + WOLFBOOT_PARTITION_SIZE;
#ifndef DISABLE_BACKUP
        if (size < WOLFBOOT_PARTITION_SWAP_ADDRESS + WOLFBOOT_SECTOR_SIZE)
            size = WOLFBOOT_PARTITION_SWAP_ADDRESS + WOLFBOOT_SECTOR_SIZE;
#endif
        printf("%zu %zu %u %u\n", size,
            (size_t)WOLFBOOT_PARTITION_BOOT_ADDRESS,
            (unsigned)WOLFBOOT_SECTOR_SIZE, (unsigned)FLASH_BYTE_ERASED);
        return 0;
    }

    main_argc = argc;
    main_argv = argv;
    hal_init();
    address = WOLFBOOT_PARTITION_BOOT_ADDRESS;
    flash = (const uint8_t *)address;

    if (strcmp(argv[1], "init") == 0) {
        CHECK(flash[0] == FLASH_BYTE_ERASED);
        CHECK(hal_flash_write(address, &value, 1) != 0);
        CHECK(hal_flash_erase(address, WOLFBOOT_SECTOR_SIZE) != 0);
        hal_flash_unlock();
        CHECK(hal_flash_erase(address, WOLFBOOT_SECTOR_SIZE) == 0);
        CHECK(hal_flash_write(address, &value, 1) == 0);
#ifdef NVM_FLASH_WRITEONCE
        CHECK(hal_flash_write(address, &value, 1) != 0);
#endif
#ifdef _WIN32
        CHECK(hal_flash_write((uintptr_t)sim_ram_base - 1, &value, 1) != 0);
        CHECK(hal_flash_erase(address, -1) != 0);
        CHECK(hal_flash_write(address, &value, -1) != 0);
        CHECK(hal_flash_write(UINTPTR_MAX, &value, 1) != 0);
#endif
        hal_flash_lock();
        CHECK(flash[0] == value);
    } else if (strcmp(argv[1], "verify") == 0) {
        CHECK(flash[0] == value);
        CHECK(flash[1] == FLASH_BYTE_ERASED);
        hal_flash_unlock();
        CHECK(hal_flash_erase(address, WOLFBOOT_SECTOR_SIZE) == 0);
        hal_flash_lock();
        CHECK(flash[0] == FLASH_BYTE_ERASED);
    } else if (strcmp(argv[1], "powerfail") == 0) {
        hal_flash_unlock();
        hal_flash_erase(address, WOLFBOOT_SECTOR_SIZE);
        /* Fault injection must terminate before returning here. */
        return 1;
    } else if (strcmp(argv[1], "verify_powerfail") == 0) {
        CHECK(flash[0] == 0xEE);
        CHECK(flash[WOLFBOOT_SECTOR_SIZE - 1] == 0xEE);
    } else if (strcmp(argv[1], "open") != 0) {
        return 1;
    }
    return 0;
}
