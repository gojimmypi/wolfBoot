/* sim_flash_windows.h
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

#ifndef WOLFBOOT_SIM_FLASH_WINDOWS_H
#define WOLFBOOT_SIM_FLASH_WINDOWS_H

#include <stddef.h>
#include <stdint.h>
#ifndef NOMINMAX
#define NOMINMAX
#endif
#include <windows.h>

/* Private simulator interface. Initialize the structure to zero before use. */
struct sim_flash_mapping {
    uint8_t *base;
    size_t size;
    HANDLE file;
};

int sim_flash_map(struct sim_flash_mapping *flash, const wchar_t *path);
int sim_flash_contains(const struct sim_flash_mapping *flash, size_t offset,
                       size_t length);
int sim_flash_flush(const struct sim_flash_mapping *flash);
int sim_flash_unmap(struct sim_flash_mapping *flash);

#endif /* WOLFBOOT_SIM_FLASH_WINDOWS_H */
