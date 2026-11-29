/* sim_exec_windows.h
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

#ifndef WOLFBOOT_SIM_EXEC_WINDOWS_H
#define WOLFBOOT_SIM_EXEC_WINDOWS_H

#include <stdint.h>
#include <windows.h>

/* Private simulator interface. The caller must supply the already verified
 * firmware payload, not a flash partition or an unverified executable path. */
int sim_exec_windows(const uint8_t *payload, uint32_t size, DWORD *status);

#endif /* WOLFBOOT_SIM_EXEC_WINDOWS_H */
