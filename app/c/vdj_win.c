#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef UNICODE
#define UNICODE
#endif
#ifndef _UNICODE
#define _UNICODE
#endif
#ifndef COBJMACROS
#define COBJMACROS
#endif

#include <windows.h>
#include <tlhelp32.h>
#include <limits.h>
#include <objbase.h>
#include <shellapi.h>
#include <shlobj.h>
#include <shobjidl.h>
#include <stdbool.h>
#include <stdint.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <wchar.h>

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
        if ((dtype == DRIVE_FIXED ||
             dtype == DRIVE_REMOVABLE ||
             dtype == DRIVE_REMOTE ||
             dtype == DRIVE_RAMDISK) &&
            GetFileAttributesW(root) != INVALID_FILE_ATTRIBUTES) {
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

typedef struct {
    bool need_uninit;
    bool ok;
} vdj_com_scope_t;

static vdj_com_scope_t vdj_com_enter(void) {
    vdj_com_scope_t scope = { false, false };
    HRESULT hr = CoInitializeEx(NULL, COINIT_APARTMENTTHREADED | COINIT_DISABLE_OLE1DDE);
    if (SUCCEEDED(hr)) {
        scope.need_uninit = true;
        scope.ok = true;
    } else if (hr == RPC_E_CHANGED_MODE) {
        scope.need_uninit = false;
        scope.ok = true;
    }
    return scope;
}

static void vdj_com_leave(vdj_com_scope_t scope) {
    if (scope.need_uninit) {
        CoUninitialize();
    }
}

static wchar_t *vdj_utf8_to_wide(const uint8_t *ptr, uint64_t len) {
    if (ptr == NULL || len == 0u || len > (uint64_t)INT_MAX) {
        return NULL;
    }
    if (memchr(ptr, 0, (size_t)len) != NULL) {
        return NULL;
    }
    int wlen = MultiByteToWideChar(CP_UTF8, 0u, (const char *)ptr, (int)len, NULL, 0);
    if (wlen <= 0 || (size_t)wlen >= SIZE_MAX / sizeof(wchar_t)) {
        return NULL;
    }
    wchar_t *buf = (wchar_t *)malloc(((size_t)wlen + 1u) * sizeof(wchar_t));
    if (buf == NULL) {
        return NULL;
    }
    int got = MultiByteToWideChar(CP_UTF8, 0u, (const char *)ptr, (int)len, buf, wlen);
    if (got != wlen) {
        free(buf);
        return NULL;
    }
    buf[wlen] = L'\0';
    return buf;
}

static bool vdj_wide_to_utf8_buf(const wchar_t *wstr, uint8_t *out, uint64_t out_cap, uint64_t *out_len) {
    if (out_len != NULL) {
        *out_len = 0u;
    }
    if (wstr == NULL || out == NULL || out_cap == 0u || out_len == NULL) {
        return false;
    }
    size_t wlen = wcslen(wstr);
    if (wlen == 0u || wlen > (size_t)INT_MAX) {
        return false;
    }
    int needed = WideCharToMultiByte(CP_UTF8, 0u, wstr, (int)wlen, NULL, 0, NULL, NULL);
    if (needed <= 0 || (uint64_t)needed > out_cap) {
        return false;
    }
    int written = WideCharToMultiByte(CP_UTF8, 0u, wstr, (int)wlen, (char *)out, needed, NULL, NULL);
    if (written != needed) {
        return false;
    }
    *out_len = (uint64_t)written;
    return true;
}

int32_t vdj_win_pick_folder(
    const uint8_t *title,
    uint64_t title_len,
    uint8_t *out,
    uint64_t out_cap,
    uint64_t *out_len
) {
    if (out_len != NULL) {
        *out_len = 0u;
    }
    if (out == NULL || out_cap == 0u || out_len == NULL) {
        return -1;
    }

    vdj_com_scope_t com = vdj_com_enter();
    if (!com.ok) {
        return -1;
    }

    int32_t status = -1;
    wchar_t *wtitle = vdj_utf8_to_wide(title, title_len);
    IFileOpenDialog *dlg = NULL;
    IShellItem *item = NULL;
    PWSTR wpath = NULL;

    HRESULT hr = CoCreateInstance(
        &CLSID_FileOpenDialog,
        NULL,
        CLSCTX_INPROC_SERVER,
        &IID_IFileOpenDialog,
        (void **)&dlg
    );
    if (FAILED(hr) || dlg == NULL) {
        goto cleanup;
    }

    DWORD opts = 0u;
    if (FAILED(IFileOpenDialog_GetOptions(dlg, &opts))) {
        goto cleanup;
    }
    opts |= FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM | FOS_NOCHANGEDIR | FOS_PATHMUSTEXIST;
    if (FAILED(IFileOpenDialog_SetOptions(dlg, opts))) {
        goto cleanup;
    }
    if (wtitle != NULL) {
        (void)IFileOpenDialog_SetTitle(dlg, wtitle);
    }

    hr = IFileOpenDialog_Show(dlg, NULL);
    if (hr == HRESULT_FROM_WIN32(ERROR_CANCELLED)) {
        status = 1;
        goto cleanup;
    }
    if (FAILED(hr)) {
        goto cleanup;
    }

    hr = IFileOpenDialog_GetResult(dlg, &item);
    if (FAILED(hr) || item == NULL) {
        goto cleanup;
    }
    hr = IShellItem_GetDisplayName(item, SIGDN_FILESYSPATH, &wpath);
    if (FAILED(hr) || wpath == NULL) {
        goto cleanup;
    }
    if (vdj_wide_to_utf8_buf(wpath, out, out_cap, out_len)) {
        status = 0;
    }

cleanup:
    if (wpath != NULL) {
        CoTaskMemFree(wpath);
    }
    if (item != NULL) {
        IShellItem_Release(item);
    }
    if (dlg != NULL) {
        IFileOpenDialog_Release(dlg);
    }
    free(wtitle);
    vdj_com_leave(com);
    return status;
}

int32_t vdj_win_save_report(
    const uint8_t *title,
    uint64_t title_len,
    const uint8_t *default_name,
    uint64_t default_name_len,
    uint8_t *out,
    uint64_t out_cap,
    uint64_t *out_len
) {
    if (out_len != NULL) {
        *out_len = 0u;
    }
    if (out == NULL || out_cap == 0u || out_len == NULL) {
        return -1;
    }

    vdj_com_scope_t com = vdj_com_enter();
    if (!com.ok) {
        return -1;
    }

    int32_t status = -1;
    wchar_t *wtitle = vdj_utf8_to_wide(title, title_len);
    wchar_t *wname = vdj_utf8_to_wide(default_name, default_name_len);
    IFileSaveDialog *dlg = NULL;
    IShellItem *item = NULL;
    PWSTR wpath = NULL;

    HRESULT hr = CoCreateInstance(
        &CLSID_FileSaveDialog,
        NULL,
        CLSCTX_INPROC_SERVER,
        &IID_IFileSaveDialog,
        (void **)&dlg
    );
    if (FAILED(hr) || dlg == NULL) {
        goto cleanup;
    }

    DWORD opts = 0u;
    if (FAILED(IFileSaveDialog_GetOptions(dlg, &opts))) {
        goto cleanup;
    }
    opts |= FOS_FORCEFILESYSTEM | FOS_NOCHANGEDIR | FOS_PATHMUSTEXIST | FOS_OVERWRITEPROMPT;
    if (FAILED(IFileSaveDialog_SetOptions(dlg, opts))) {
        goto cleanup;
    }
    if (wtitle != NULL) {
        (void)IFileSaveDialog_SetTitle(dlg, wtitle);
    }
    if (wname != NULL) {
        (void)IFileSaveDialog_SetFileName(dlg, wname);
    }

    const COMDLG_FILTERSPEC filters[2] = {
        { L"CSV Report (*.csv)", L"*.csv" },
        { L"Text Report (*.txt)", L"*.txt" },
    };
    if (FAILED(IFileSaveDialog_SetFileTypes(dlg, 2u, filters))) {
        goto cleanup;
    }
    (void)IFileSaveDialog_SetDefaultExtension(dlg, L"csv");

    hr = IFileSaveDialog_Show(dlg, NULL);
    if (hr == HRESULT_FROM_WIN32(ERROR_CANCELLED)) {
        status = 1;
        goto cleanup;
    }
    if (FAILED(hr)) {
        goto cleanup;
    }

    hr = IFileSaveDialog_GetResult(dlg, &item);
    if (FAILED(hr) || item == NULL) {
        goto cleanup;
    }
    hr = IShellItem_GetDisplayName(item, SIGDN_FILESYSPATH, &wpath);
    if (FAILED(hr) || wpath == NULL) {
        goto cleanup;
    }
    if (vdj_wide_to_utf8_buf(wpath, out, out_cap, out_len)) {
        status = 0;
    }

cleanup:
    if (wpath != NULL) {
        CoTaskMemFree(wpath);
    }
    if (item != NULL) {
        IShellItem_Release(item);
    }
    if (dlg != NULL) {
        IFileSaveDialog_Release(dlg);
    }
    free(wname);
    free(wtitle);
    vdj_com_leave(com);
    return status;
}

int32_t vdj_win_reveal_path(const uint8_t *path, uint64_t path_len) {
    wchar_t *wpath = vdj_utf8_to_wide(path, path_len);
    if (wpath == NULL) {
        return -1;
    }
    for (size_t i = 0u; wpath[i] != L'\0'; i++) {
        if (wpath[i] == L'/') {
            wpath[i] = L'\\';
        }
    }

    DWORD attrs = GetFileAttributesW(wpath);
    if (attrs != INVALID_FILE_ATTRIBUTES && (attrs & FILE_ATTRIBUTE_DIRECTORY) != 0u) {
        HINSTANCE res = ShellExecuteW(NULL, L"open", wpath, NULL, NULL, SW_SHOWNORMAL);
        free(wpath);
        return ((INT_PTR)res > 32) ? 0 : -1;
    }

    vdj_com_scope_t com = vdj_com_enter();
    if (!com.ok) {
        free(wpath);
        return -1;
    }
    PIDLIST_ABSOLUTE pidl = ILCreateFromPathW(wpath);
    free(wpath);
    if (pidl == NULL) {
        vdj_com_leave(com);
        return -1;
    }
    HRESULT hr = SHOpenFolderAndSelectItems(pidl, 0u, NULL, 0u);
    ILFree(pidl);
    vdj_com_leave(com);
    return SUCCEEDED(hr) ? 0 : -1;
}
