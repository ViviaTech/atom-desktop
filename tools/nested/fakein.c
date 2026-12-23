// Pointer and keys for the NESTED KWin of tools/nested/run.sh only (refuses any other compositor:
// WAYLAND_DISPLAY must be atom-spike-*). Uses KWin's fake-input protocol, allowed there by
// KWIN_WAYLAND_NO_PERMISSION_CHECKS.
// usage: fakein move X Y | click [left|right|middle] (move first) | press | release | drag X1 Y1 X2 Y2 | glide X1 Y1 X2 Y2 MS | key CODE | keydown CODE | keyup CODE | type TEXT | wait MS | wheel N | stream (evdev events from stdin, "TYPE CODE VALUE" a line: what bin/pad.py would press) ...
#include <wayland-client.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <linux/input-event-codes.h>
#include "fake-input.h"
static struct org_kde_kwin_fake_input *fi;
static void reg(void *d, struct wl_registry *r, uint32_t name, const char *iface, uint32_t v) {
    if (!strcmp(iface, "org_kde_kwin_fake_input")) fi = wl_registry_bind(r, name, &org_kde_kwin_fake_input_interface, v < 4 ? v : 4);
}
static void unreg(void *d, struct wl_registry *r, uint32_t n) {}
static const struct wl_registry_listener rl = { reg, unreg };
static int keycode(char c, int *shift) {
    static const char *row = "abcdefghijklmnopqrstuvwxyz";
    static const int codes[] = {KEY_A,KEY_B,KEY_C,KEY_D,KEY_E,KEY_F,KEY_G,KEY_H,KEY_I,KEY_J,KEY_K,KEY_L,KEY_M,KEY_N,KEY_O,KEY_P,KEY_Q,KEY_R,KEY_S,KEY_T,KEY_U,KEY_V,KEY_W,KEY_X,KEY_Y,KEY_Z};
    *shift = 0;
    if (c >= 'A' && c <= 'Z') { *shift = 1; c = c - 'A' + 'a'; }
    const char *p = strchr(row, c); if (p && c) return codes[p - row];
    if (c == ' ') return KEY_SPACE; if (c >= '1' && c <= '9') return KEY_1 + (c - '1'); if (c == '0') return KEY_0;
    return 0;
}
static void key(struct wl_display *dpy, int code, int down) { org_kde_kwin_fake_input_keyboard_key(fi, code, down); wl_display_roundtrip(dpy); usleep(15000); }
int main(int argc, char **argv) {
    const char *w = getenv("WAYLAND_DISPLAY");
    if (!w || strncmp(w, "atom-spike-", 11)) { fprintf(stderr, "fakein: only for a nested atom-spike-* compositor\n"); return 2; }
    struct wl_display *dpy = wl_display_connect(NULL); if (!dpy) return 1;
    struct wl_registry *r = wl_display_get_registry(dpy); wl_registry_add_listener(r, &rl, NULL); wl_display_roundtrip(dpy);
    if (!fi) { fprintf(stderr, "no fake input\n"); return 1; }
    org_kde_kwin_fake_input_authenticate(fi, "fakein", "nested test"); wl_display_roundtrip(dpy);
    for (int i = 1; i < argc; i++) {
        if (!strcmp(argv[i], "move") && i + 2 < argc) {
            // a 1 px detour first: KWin drops a move to where the pointer already is, and only re-picks the
            // surface under the pointer on motion, so a click right after could go to a stale surface
            double x = atof(argv[i+1]), y = atof(argv[i+2]);
            org_kde_kwin_fake_input_pointer_motion_absolute(fi, wl_fixed_from_double(x + 1), wl_fixed_from_double(y));
            wl_display_roundtrip(dpy); usleep(16000);
            org_kde_kwin_fake_input_pointer_motion_absolute(fi, wl_fixed_from_double(x), wl_fixed_from_double(y));
            wl_display_roundtrip(dpy); usleep(16000);
            i += 2;
        }
        else if (!strcmp(argv[i], "click")) { int b = BTN_LEFT; if (i + 1 < argc && !strcmp(argv[i+1], "right")) { b = BTN_RIGHT; i++; } else if (i + 1 < argc && !strcmp(argv[i+1], "middle")) { b = BTN_MIDDLE; i++; } else if (i + 1 < argc && !strcmp(argv[i+1], "left")) i++;
            org_kde_kwin_fake_input_button(fi, b, 1); wl_display_roundtrip(dpy); usleep(30000); org_kde_kwin_fake_input_button(fi, b, 0); }
        else if (!strcmp(argv[i], "key") && i + 1 < argc) { int c = atoi(argv[++i]); key(dpy, c, 1); key(dpy, c, 0); }
        else if (!strcmp(argv[i], "keydown") && i + 1 < argc) { key(dpy, atoi(argv[++i]), 1); }      // (held until keyup: a hold)
        else if (!strcmp(argv[i], "keyup") && i + 1 < argc) { key(dpy, atoi(argv[++i]), 0); }
        else if (!strcmp(argv[i], "press")) { org_kde_kwin_fake_input_button(fi, BTN_LEFT, 1); wl_display_roundtrip(dpy); }
        else if (!strcmp(argv[i], "release")) { org_kde_kwin_fake_input_button(fi, BTN_LEFT, 0); wl_display_roundtrip(dpy); }
        else if (!strcmp(argv[i], "type") && i + 1 < argc) { for (const char *s = argv[++i]; *s; s++) { int sh, c = keycode(*s, &sh); if (!c) continue; if (sh) key(dpy, KEY_LEFTSHIFT, 1); key(dpy, c, 1); key(dpy, c, 0); if (sh) key(dpy, KEY_LEFTSHIFT, 0); } }
        else if (!strcmp(argv[i], "drag") && i + 4 < argc) {     // press at X1 Y1, glide to X2 Y2 (a finger's pace), let go
            double x1 = atof(argv[i+1]), y1 = atof(argv[i+2]), x2 = atof(argv[i+3]), y2 = atof(argv[i+4]);
            org_kde_kwin_fake_input_pointer_motion_absolute(fi, wl_fixed_from_double(x1 + 1), wl_fixed_from_double(y1)); wl_display_roundtrip(dpy); usleep(16000);
            org_kde_kwin_fake_input_pointer_motion_absolute(fi, wl_fixed_from_double(x1), wl_fixed_from_double(y1)); wl_display_roundtrip(dpy); usleep(16000);
            org_kde_kwin_fake_input_button(fi, BTN_LEFT, 1); wl_display_roundtrip(dpy); usleep(30000);
            for (int k = 1; k <= 20; k++) {
                org_kde_kwin_fake_input_pointer_motion_absolute(fi, wl_fixed_from_double(x1 + (x2 - x1) * k / 20), wl_fixed_from_double(y1 + (y2 - y1) * k / 20));
                wl_display_roundtrip(dpy); usleep(16000);
            }
            usleep(60000);      // held still before letting go: a drag, not a flick
            org_kde_kwin_fake_input_button(fi, BTN_LEFT, 0);
            i += 4;
        }
        else if (!strcmp(argv[i], "glide") && i + 5 < argc) {    // the pointer from X1 Y1 to X2 Y2 in MS, no button (a hand on its way)
            double x1 = atof(argv[i+1]), y1 = atof(argv[i+2]), x2 = atof(argv[i+3]), y2 = atof(argv[i+4]);
            int ms = atoi(argv[i+5]), n = ms / 8 > 2 ? ms / 8 : 2;
            for (int k = 0; k <= n; k++) {
                org_kde_kwin_fake_input_pointer_motion_absolute(fi, wl_fixed_from_double(x1 + (x2 - x1) * k / n), wl_fixed_from_double(y1 + (y2 - y1) * k / n));
                wl_display_roundtrip(dpy); usleep(ms * 1000 / n);
            }
            i += 5;
        }
        else if (!strcmp(argv[i], "wheel") && i + 1 < argc) { org_kde_kwin_fake_input_axis(fi, 0, wl_fixed_from_double(atof(argv[++i]))); }
        else if (!strcmp(argv[i], "stream")) {
            char line[64]; int type, code, value;
            while (fgets(line, sizeof line, stdin)) {
                if (sscanf(line, "%d %d %d", &type, &code, &value) != 3) continue;
                if (type == EV_KEY && code >= BTN_MISC && code < KEY_OK) org_kde_kwin_fake_input_button(fi, code, value);
                else if (type == EV_KEY) org_kde_kwin_fake_input_keyboard_key(fi, code, value);
                else if (type == EV_REL && code <= REL_Y) org_kde_kwin_fake_input_pointer_motion(fi, wl_fixed_from_int(code == REL_X ? value : 0), wl_fixed_from_int(code == REL_Y ? value : 0));
                else if (type == EV_REL && code == REL_WHEEL) org_kde_kwin_fake_input_axis(fi, 0, wl_fixed_from_int(-15 * value));
                else continue;
                wl_display_roundtrip(dpy);
            }
        }
        else if (!strcmp(argv[i], "wait") && i + 1 < argc) { wl_display_roundtrip(dpy); usleep(atoi(argv[++i]) * 1000); }
        wl_display_roundtrip(dpy);
    }
    wl_display_disconnect(dpy); return 0;
}
