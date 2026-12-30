#include <stdint.h>

uint32_t vdj_win_mounted_drives(void) {
    // Non-Windows stub: report all letters unmounted unless a test injects PlatformProbe.Mock.
    return 0u;
}

int32_t vdj_win_is_vdj_running(void) {
    return 0;
}

int32_t vdj_win_attach_console_if_needed(void) {
    return 1;
}

int32_t vdj_win_pick_folder(
    const uint8_t *title,
    uint64_t title_len,
    uint8_t *out,
    uint64_t out_cap,
    uint64_t *out_len
) {
    (void)title;
    (void)title_len;
    (void)out;
    (void)out_cap;
    if (out_len != 0) {
        *out_len = 0u;
    }
    return 1;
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
    (void)title;
    (void)title_len;
    (void)default_name;
    (void)default_name_len;
    (void)out;
    (void)out_cap;
    if (out_len != 0) {
        *out_len = 0u;
    }
    return 1;
}

int32_t vdj_win_reveal_path(const uint8_t *path, uint64_t path_len) {
    (void)path;
    (void)path_len;
    return -1;
}
