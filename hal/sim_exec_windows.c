/* sim_exec_windows.c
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

#include "sim_exec_windows.h"
#include <bcrypt.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

static void exec_error(const char *operation)
{
    fprintf(stderr, "Simulator %s failed (Windows error %lu)\n",
            operation, (unsigned long)GetLastError());
}

/* Restrict the executable directory to the current process user. Do not
 * inherit permissions from the temporary directory. The token SID is copied
 * into the ACL by AddAccessAllowedAceEx; the ACL must live through creation. */
static int private_directory(const wchar_t *path)
{
    HANDLE token = NULL;
    TOKEN_USER *user = NULL;
    ACL *acl = NULL;
    DWORD token_size = 0;
    DWORD acl_size;
    SECURITY_DESCRIPTOR descriptor;
    SECURITY_ATTRIBUTES attributes;
    int result = -1;

    if (!OpenProcessToken(GetCurrentProcess(), TOKEN_QUERY, &token))
        goto done;
    if (GetTokenInformation(token, TokenUser, NULL, 0, &token_size) ||
            GetLastError() != ERROR_INSUFFICIENT_BUFFER)
        goto done;
    user = (TOKEN_USER *)malloc(token_size);
    if (user == NULL) {
        SetLastError(ERROR_OUTOFMEMORY);
        goto done;
    }
    if (!GetTokenInformation(token, TokenUser, user, token_size, &token_size))
        goto done;
    acl_size = (DWORD)(sizeof(ACL) + sizeof(ACCESS_ALLOWED_ACE) - sizeof(DWORD)) +
        GetLengthSid(user->User.Sid);
    acl = (ACL *)malloc(acl_size);
    if (acl == NULL) {
        SetLastError(ERROR_OUTOFMEMORY);
        goto done;
    }
    if (!InitializeAcl(acl, acl_size, ACL_REVISION) ||
            !AddAccessAllowedAceEx(acl, ACL_REVISION,
                OBJECT_INHERIT_ACE | CONTAINER_INHERIT_ACE,
                FILE_ALL_ACCESS, user->User.Sid) ||
            !InitializeSecurityDescriptor(&descriptor, SECURITY_DESCRIPTOR_REVISION) ||
            !SetSecurityDescriptorDacl(&descriptor, TRUE, acl, FALSE) ||
            !SetSecurityDescriptorControl(&descriptor, SE_DACL_PROTECTED,
                SE_DACL_PROTECTED))
        goto done;
    attributes.nLength = sizeof(attributes);
    attributes.lpSecurityDescriptor = &descriptor;
    attributes.bInheritHandle = FALSE;
    if (CreateDirectoryW(path, &attributes))
        result = 0;
    else if (GetLastError() == ERROR_ALREADY_EXISTS)
        result = 1;

done:
    if (result < 0)
        exec_error("private executable directory creation");
    free(acl);
    free(user);
    if (token != NULL)
        CloseHandle(token);
    return result;
}

static int create_exec_directory(wchar_t path[MAX_PATH])
{
    static const wchar_t hex[] = L"0123456789abcdef";
    static const wchar_t prefix[] = L"wolfboot-pe-";
    wchar_t volume[MAX_PATH];
    wchar_t temp[MAX_PATH];
    DWORD length;
    DWORD flags;
    BYTE random[16];
    size_t offset;
    size_t i;
    int attempt;
    int result;

    length = GetTempPathW(MAX_PATH, temp);
    if (length == 0 || length >= MAX_PATH ||
            length + (sizeof(prefix) / sizeof(prefix[0])) +
                2 * sizeof(random) + 16 >= MAX_PATH) {
        fprintf(stderr, "Simulator temporary path is missing or too long\n");
        return -1;
    }
    /* Require a local volume that actually supports the restricted ACL. */
    if (!GetVolumePathNameW(temp, volume, MAX_PATH) ||
            GetDriveTypeW(volume) != DRIVE_FIXED ||
            !GetVolumeInformationW(volume, NULL, 0, NULL, NULL, &flags,
                NULL, 0) || !(flags & FILE_PERSISTENT_ACLS)) {
        fprintf(stderr, "Simulator temporary path requires a local ACL-capable volume\n");
        return -1;
    }
    /* GetTempPathW includes a trailing backslash; remove it for the attribute
     * query except for a drive root. Restore it before constructing paths. */
    if (length > 3 && temp[length - 1] == L'\\') {
        temp[length - 1] = L'\0';
        flags = GetFileAttributesW(temp);
        temp[length - 1] = L'\\';
    } else {
        flags = GetFileAttributesW(temp);
    }
    if (flags == INVALID_FILE_ATTRIBUTES || !(flags & FILE_ATTRIBUTE_DIRECTORY) ||
            (flags & FILE_ATTRIBUTE_REPARSE_POINT)) {
        fprintf(stderr, "Simulator temporary directory is invalid or a reparse point\n");
        return -1;
    }
    for (attempt = 0; attempt < 16; attempt++) {
        if (BCryptGenRandom(NULL, random, sizeof(random),
                BCRYPT_USE_SYSTEM_PREFERRED_RNG) != 0) {
            fprintf(stderr, "Simulator executable directory random generation failed\n");
            return -1;
        }
        memcpy(path, temp, length * sizeof(wchar_t));
        offset = length;
        memcpy(path + offset, prefix, sizeof(prefix) - sizeof(wchar_t));
        offset += sizeof(prefix) / sizeof(prefix[0]) - 1;
        for (i = 0; i < sizeof(random); i++) {
            path[offset++] = hex[random[i] >> 4];
            path[offset++] = hex[random[i] & 0x0f];
        }
        path[offset] = L'\0';
        result = private_directory(path);
        if (result <= 0)
            return result;
    }
    fprintf(stderr, "Simulator could not reserve a unique executable directory\n");
    return -1;
}

static int write_payload(HANDLE file, const uint8_t *payload, uint32_t size)
{
    DWORD written;
    uint32_t offset = 0;

    while (offset < size) {
        if (!WriteFile(file, payload + offset, size - offset, &written, NULL)) {
            exec_error("WriteFile executable");
            return -1;
        }
        if (written == 0 || written > size - offset) {
            fprintf(stderr, "Simulator incomplete executable write\n");
            return -1;
        }
        offset += written;
    }
    if (!FlushFileBuffers(file)) {
        exec_error("FlushFileBuffers executable");
        return -1;
    }
    return 0;
}

/* The writer must be closed for the Windows image loader. Keep a read-only
 * handle without write/delete sharing from the identity/readback check until
 * the child exits. The private directory limits access during the transition. */
static int check_payload(HANDLE file, const BY_HANDLE_FILE_INFORMATION *original,
                         const uint8_t *payload, uint32_t size)
{
    BY_HANDLE_FILE_INFORMATION info;
    LARGE_INTEGER length;
    uint8_t buffer[4096];
    uint32_t offset = 0;
    DWORD count;
    DWORD received;

    if (!GetFileInformationByHandle(file, &info) || !GetFileSizeEx(file, &length)) {
        exec_error("query executable");
        return -1;
    }
    if ((info.dwFileAttributes & (FILE_ATTRIBUTE_DIRECTORY | FILE_ATTRIBUTE_REPARSE_POINT)) ||
            info.nNumberOfLinks != 1 || length.QuadPart != size ||
            info.dwVolumeSerialNumber != original->dwVolumeSerialNumber ||
            info.nFileIndexHigh != original->nFileIndexHigh ||
            info.nFileIndexLow != original->nFileIndexLow) {
        fprintf(stderr, "Simulator executable identity or length changed\n");
        return -1;
    }
    while (offset < size) {
        count = size - offset;
        if (count > sizeof(buffer))
            count = (DWORD)sizeof(buffer);
        if (!ReadFile(file, buffer, count, &received, NULL)) {
            exec_error("ReadFile executable");
            return -1;
        }
        if (received != count || memcmp(buffer, payload + offset, count) != 0) {
            fprintf(stderr, "Simulator executable readback differs from authenticated payload\n");
            return -1;
        }
        offset += received;
    }
    return 0;
}

static HANDLE child_standard_handle(DWORD id)
{
    HANDLE source = GetStdHandle(id);
    HANDLE duplicate;
    SECURITY_ATTRIBUTES attributes;
    DWORD access;

    if (source != NULL && source != INVALID_HANDLE_VALUE) {
        if (DuplicateHandle(GetCurrentProcess(), source, GetCurrentProcess(),
                &duplicate, 0, TRUE, DUPLICATE_SAME_ACCESS))
            return duplicate;
        return INVALID_HANDLE_VALUE;
    }
    /* GUI/debugger launches can have no standard handles. Supply NUL for
     * those streams; never implicitly inherit arbitrary parent handles. */
    attributes.nLength = sizeof(attributes);
    attributes.lpSecurityDescriptor = NULL;
    attributes.bInheritHandle = TRUE;
    access = id == STD_INPUT_HANDLE ? GENERIC_READ : GENERIC_WRITE;
    return CreateFileW(L"NUL", access, FILE_SHARE_READ | FILE_SHARE_WRITE,
                       &attributes, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
}

static int launch_process(const wchar_t *path, DWORD *status)
{
    static const DWORD ids[] = {STD_INPUT_HANDLE, STD_OUTPUT_HANDLE, STD_ERROR_HANDLE};
    HANDLE streams[3] = {INVALID_HANDLE_VALUE, INVALID_HANDLE_VALUE, INVALID_HANDLE_VALUE};
    STARTUPINFOEXW startup = {0};
    PROCESS_INFORMATION process = {0};
    SIZE_T attribute_size = 0;
    int attributes_initialized = 0;
    const wchar_t *original = GetCommandLineW();
    wchar_t *command = NULL;
    size_t command_size;
    size_t i;
    int result = -1;

    if (original == NULL)
        return -1;
    /* Preserve the exact original Windows command line (including argv[0]),
     * as the POSIX simulator does with argv. lpApplicationName selects the
     * authenticated executable independently of that command line. */
    command_size = (wcslen(original) + 1) * sizeof(wchar_t);
    command = (wchar_t *)malloc(command_size);
    if (command == NULL) {
        fprintf(stderr, "Simulator command line allocation failed\n");
        goto done;
    }
    memcpy(command, original, command_size);
    for (i = 0; i < 3; i++) {
        streams[i] = child_standard_handle(ids[i]);
        if (streams[i] == INVALID_HANDLE_VALUE) {
            exec_error("duplicate child standard handle");
            goto done;
        }
    }
    startup.StartupInfo.cb = sizeof(startup);
    startup.StartupInfo.dwFlags = STARTF_USESTDHANDLES;
    startup.StartupInfo.hStdInput = streams[0];
    startup.StartupInfo.hStdOutput = streams[1];
    startup.StartupInfo.hStdError = streams[2];
    InitializeProcThreadAttributeList(NULL, 1, 0, &attribute_size);
    if (attribute_size == 0) {
        exec_error("query process attribute list");
        goto done;
    }
    startup.lpAttributeList = (LPPROC_THREAD_ATTRIBUTE_LIST)malloc(attribute_size);
    if (startup.lpAttributeList == NULL) {
        fprintf(stderr, "Simulator process attribute allocation failed\n");
        goto done;
    }
    if (!InitializeProcThreadAttributeList(startup.lpAttributeList, 1, 0,
            &attribute_size)) {
        exec_error("initialize process attribute list");
        goto done;
    }
    attributes_initialized = 1;
    if (!UpdateProcThreadAttribute(startup.lpAttributeList, 0,
            PROC_THREAD_ATTRIBUTE_HANDLE_LIST, streams, sizeof(streams),
            NULL, NULL)) {
        exec_error("restrict inherited handles");
        goto done;
    }
    fflush(NULL);
    /* TRUE is required for the explicit handle allowlist, not unrestricted
     * inheritance. Preserve the working directory for the flash mapping. */
    if (!CreateProcessW(path, command, NULL, NULL, TRUE,
            EXTENDED_STARTUPINFO_PRESENT, NULL, NULL,
            &startup.StartupInfo, &process)) {
        exec_error("CreateProcessW authenticated executable");
        goto done;
    }
    if (WaitForSingleObject(process.hProcess, INFINITE) != WAIT_OBJECT_0 ||
            !GetExitCodeProcess(process.hProcess, status)) {
        exec_error("wait for authenticated executable");
        goto done;
    }
    result = 0;

done:
    if (process.hThread != NULL)
        CloseHandle(process.hThread);
    if (process.hProcess != NULL)
        CloseHandle(process.hProcess);
    if (attributes_initialized)
        DeleteProcThreadAttributeList(startup.lpAttributeList);
    free(startup.lpAttributeList);
    for (i = 0; i < 3; i++) {
        if (streams[i] != INVALID_HANDLE_VALUE)
            CloseHandle(streams[i]);
    }
    free(command);
    return result;
}

int sim_exec_windows(const uint8_t *payload, uint32_t size, DWORD *status)
{
    static const wchar_t filename[] = L"\\firmware.exe";
    wchar_t directory[MAX_PATH];
    wchar_t path[MAX_PATH];
    HANDLE dir_handle = INVALID_HANDLE_VALUE;
    HANDLE file = INVALID_HANDLE_VALUE;
    BY_HANDLE_FILE_INFORMATION dir_info;
    BY_HANDLE_FILE_INFORMATION file_info;
    size_t directory_length;
    int file_created = 0;
    int result = -1;

    if (payload == NULL || size < 2 || status == NULL ||
            payload[0] != 'M' || payload[1] != 'Z') {
        fprintf(stderr, "Simulator authenticated payload is not a PE executable\n");
        return -1;
    }
    if (create_exec_directory(directory) != 0)
        return -1;
    directory_length = wcslen(directory);
    memcpy(path, directory, directory_length * sizeof(wchar_t));
    memcpy(path + directory_length, filename, sizeof(filename));

    /* Hold the private directory open without delete sharing. Reject a
     * reparse point instead of following it. The host temp root is trusted. */
    dir_handle = CreateFileW(directory, FILE_READ_ATTRIBUTES,
        FILE_SHARE_READ | FILE_SHARE_WRITE, NULL, OPEN_EXISTING,
        FILE_FLAG_BACKUP_SEMANTICS | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    if (dir_handle == INVALID_HANDLE_VALUE ||
            !GetFileInformationByHandle(dir_handle, &dir_info)) {
        exec_error("open private executable directory");
        goto done;
    }
    if (!(dir_info.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) ||
            (dir_info.dwFileAttributes & FILE_ATTRIBUTE_REPARSE_POINT)) {
        fprintf(stderr, "Simulator private executable directory changed\n");
        goto done;
    }
    file = CreateFileW(path, GENERIC_WRITE | FILE_READ_ATTRIBUTES, 0, NULL,
        CREATE_NEW, FILE_ATTRIBUTE_NORMAL | FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    if (file == INVALID_HANDLE_VALUE) {
        exec_error("create authenticated executable");
        goto done;
    }
    file_created = 1;
    if (!GetFileInformationByHandle(file, &file_info)) {
        exec_error("query new executable identity");
        goto done;
    }
    if (write_payload(file, payload, size) != 0)
        goto done;
    if (!CloseHandle(file)) {
        exec_error("close executable writer");
        goto done;
    }
    file = CreateFileW(path, GENERIC_READ, FILE_SHARE_READ, NULL,
        OPEN_EXISTING, FILE_FLAG_OPEN_REPARSE_POINT, NULL);
    if (file == INVALID_HANDLE_VALUE) {
        exec_error("open authenticated executable read-only");
        goto done;
    }
    if (check_payload(file, &file_info, payload, size) != 0)
        goto done;
    result = launch_process(path, status);

done:
    if (file != INVALID_HANDLE_VALUE)
        CloseHandle(file);
    if (file_created && !DeleteFileW(path)) {
        exec_error("remove temporary executable");
        result = -1;
    }
    if (dir_handle != INVALID_HANDLE_VALUE)
        CloseHandle(dir_handle);
    if (!RemoveDirectoryW(directory)) {
        exec_error("remove private executable directory");
        result = -1;
    }
    return result;
}
