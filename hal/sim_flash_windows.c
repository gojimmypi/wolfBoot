/* sim_flash_windows.c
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

#include "sim_flash_windows.h"
#include <stdio.h>

static void sim_flash_error(const char *operation, DWORD error)
{
    fprintf(stderr, "Simulator %s failed (Windows error %lu)\n",
            operation, (unsigned long)error);
}

int sim_flash_map(struct sim_flash_mapping *flash, const wchar_t *path)
{
    HANDLE file;
    HANDLE mapping;
    LARGE_INTEGER size;
    uint8_t *base;
    DWORD error;

    if (flash == NULL || path == NULL || flash->base != NULL ||
            flash->file != NULL)
        return -1;

    /* The bootloader and its test application use the same flash file. */
    file = CreateFileW(path, GENERIC_READ | GENERIC_WRITE,
            FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING,
            FILE_ATTRIBUTE_NORMAL, NULL);
    if (file == INVALID_HANDLE_VALUE) {
        sim_flash_error("CreateFileW", GetLastError());
        return -1;
    }

    if (!GetFileSizeEx(file, &size)) {
        sim_flash_error("GetFileSizeEx", GetLastError());
        CloseHandle(file);
        return -1;
    }
    if (size.QuadPart <= 0 || (uint64_t)size.QuadPart > SIZE_MAX) {
        fprintf(stderr, "Simulator invalid flash file size\n");
        CloseHandle(file);
        return -1;
    }

    mapping = CreateFileMappingW(file, NULL, PAGE_READWRITE, 0, 0, NULL);
    if (mapping == NULL) {
        sim_flash_error("CreateFileMappingW", GetLastError());
        CloseHandle(file);
        return -1;
    }

    /* target.h derives partition addresses from the runtime mapping base. */
    base = (uint8_t *)MapViewOfFile(mapping, FILE_MAP_WRITE, 0, 0, 0);
    if (base == NULL) {
        error = GetLastError();
        CloseHandle(mapping);
        CloseHandle(file);
        sim_flash_error("MapViewOfFile", error);
        return -1;
    }
    if (!CloseHandle(mapping)) {
        sim_flash_error("CloseHandle mapping", GetLastError());
        UnmapViewOfFile(base);
        CloseHandle(file);
        return -1;
    }

    flash->base = base;
    flash->size = (size_t)size.QuadPart;
    flash->file = file;
    return 0;
}

int sim_flash_contains(const struct sim_flash_mapping *flash, size_t offset,
                       size_t length)
{
    if (flash == NULL || flash->base == NULL || offset > flash->size)
        return 0;
    return length <= flash->size - offset;
}

int sim_flash_flush(const struct sim_flash_mapping *flash)
{
    if (flash == NULL || flash->base == NULL || flash->file == NULL)
        return -1;
    if (!FlushViewOfFile(flash->base, flash->size)) {
        sim_flash_error("FlushViewOfFile", GetLastError());
        return -1;
    }
    if (!FlushFileBuffers(flash->file)) {
        sim_flash_error("FlushFileBuffers", GetLastError());
        return -1;
    }
    return 0;
}

int sim_flash_unmap(struct sim_flash_mapping *flash)
{
    int ret = 0;

    if (flash == NULL)
        return -1;
    if (flash->base != NULL && !UnmapViewOfFile(flash->base)) {
        sim_flash_error("UnmapViewOfFile", GetLastError());
        ret = -1;
    }
    if (flash->file != NULL && !CloseHandle(flash->file)) {
        sim_flash_error("CloseHandle", GetLastError());
        ret = -1;
    }
    flash->base = NULL;
    flash->size = 0;
    flash->file = NULL;
    return ret;
}
