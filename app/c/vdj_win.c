#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif

#include <windows.h>
#include <tlhelp32.h>
#include <stdint.h>
#include <stdio.h>

static wchar_t vdj_ascii_lower_w(wchar_t c) {
    if (c >= L'A' && c <= L'Z') {
        return (wchar_t)(c + (L'a' - L'A'));
    }
    return c;
}

static int vdj_ieq_ascii_w(const wchar_t *a, const wchar_t *b) {
    for (;;) {
        wchar_t ca = vdj_ascii_lower_w(*a++);
        wchar_t cb = vdj_ascii_lower_w(*b++);
        if (ca != cb) {
            return 0;
        }
        if (ca == L'\0') {
            return 1;
        }
    }
}

static int vdj_is_target_process(const wchar_t *exe_name) {
    return vdj_ieq_ascii_w(exe_name, L"virtualdj.exe") ||
           vdj_ieq_ascii_w(exe_name, L"virtualdj8.exe") ||
           vdj_ieq_ascii_w(exe_name, L"virtualdj_64.exe");
}

uint32_t vdj_win_mounted_drives(void) {
    DWORD raw_mask = GetLogicalDrives();
    uint32_t out_mask = 0u;
    for (uint32_t i = 0u; i < 26u; i++) {
        if ((raw_mask & (1u << i)) == 0u) {
            continue;
        }
        wchar_t root[4];
        root[0] = (wchar_t)(L'A' + i);
        root[1] = L':';
        root[2] = L'\\';
        root[3] = L'\0';
        UINT dtype = GetDriveTypeW(root);
        if (dtype == DRIVE_FIXED ||
            dtype == DRIVE_REMOVABLE ||
            dtype == DRIVE_REMOTE ||
            dtype == DRIVE_RAMDISK) {
            out_mask |= (1u << i);
        }
    }
    return out_mask;
}

int32_t vdj_win_is_vdj_running(void) {
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0u);
    if (snap == INVALID_HANDLE_VALUE) {
        return 0;
    }
    PROCESSENTRY32W pe;
    pe.dwSize = (DWORD)sizeof(pe);
    int32_t found = 0;
    if (Process32FirstW(snap, &pe)) {
        do {
            if (vdj_is_target_process(pe.szExeFile)) {
                found = 1;
                break;
            }
        } while (Process32NextW(snap, &pe));
    }
    CloseHandle(snap);
    return found;
}

int32_t vdj_win_attach_console_if_needed(void) {
    HANDLE hout = GetStdHandle(STD_OUTPUT_HANDLE);
    HANDLE herr = GetStdHandle(STD_ERROR_HANDLE);
    int has_out = (hout != NULL && hout != INVALID_HANDLE_VALUE);
    int has_err = (herr != NULL && herr != INVALID_HANDLE_VALUE);
    if (has_out && has_err) {
        return 1;
    }
    if (!AttachConsole(ATTACH_PARENT_PROCESS)) {
        return 0;
    }
    FILE *fp_out = NULL;
    FILE *fp_err = NULL;
    if (!has_out) {
        HANDLE con_out = CreateFileW(
            L"CONOUT$",
            GENERIC_WRITE | GENERIC_READ,
            FILE_SHARE_WRITE | FILE_SHARE_READ,
            NULL,
            OPEN_EXISTING,
            0,
            NULL
        );
        if (con_out != INVALID_HANDLE_VALUE) {
            SetStdHandle(STD_OUTPUT_HANDLE, con_out);
        }
        (void)freopen_s(&fp_out, "CONOUT$", "w", stdout);
    }
    if (!has_err) {
        HANDLE con_err = CreateFileW(
            L"CONOUT$",
            GENERIC_WRITE | GENERIC_READ,
            FILE_SHARE_WRITE | FILE_SHARE_READ,
            NULL,
            OPEN_EXISTING,
            0,
            NULL
        );
        if (con_err != INVALID_HANDLE_VALUE) {
            SetStdHandle(STD_ERROR_HANDLE, con_err);
        }
        (void)freopen_s(&fp_err, "CONOUT$", "w", stderr);
    }
    return 1;
}
