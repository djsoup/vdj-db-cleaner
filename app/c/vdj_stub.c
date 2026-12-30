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
