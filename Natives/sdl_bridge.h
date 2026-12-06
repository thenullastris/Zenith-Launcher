#pragma once

#import <UIKit/UIKit.h>

#include <stdbool.h>
#include <stdint.h>

/*
 * Bridge between the Pojav/Amethyst UIKit surface and SDL3.
 *
 * LWJGL 3.4+ uses SDL3 for windowing. SDL3's UIKit video backend creates its
 * own UIView/UIWindow, which would sit on top of (or instead of) Amethyst's
 * GameSurfaceView. The patched SDL3 (see scripts/patch_sdl3_uikit.py) resolves
 * these symbols with dlsym(RTLD_DEFAULT, ...) so that the existing surface,
 * Metal layer, OpenGL context and input plumbing are reused instead.
 *
 * Every symbol is exported with default visibility because SDL3 resolves them
 * from the flat namespace at runtime.
 */

#ifdef __cplusplus
extern "C" {
#endif

#define POJAV_SDL_EXPORT __attribute__((visibility("default")))

/* Surface / drawable / window plumbing */
POJAV_SDL_EXPORT void *pojavSDL_getSurfaceView(void);
POJAV_SDL_EXPORT void *pojavSDL_getMetalLayer(void);
POJAV_SDL_EXPORT void pojavSDL_getDrawableSize(int *width, int *height);
POJAV_SDL_EXPORT void pojavSDL_setWindow(void *sdlWindow);

/* OpenGL context management (forwarded to egl_bridge.m) */
POJAV_SDL_EXPORT void *pojavSDL_GL_CreateContext(void *device, void *window);
POJAV_SDL_EXPORT bool pojavSDL_GL_MakeCurrent(void *device, void *window, void *context);
POJAV_SDL_EXPORT bool pojavSDL_GL_LoadLibrary(void *device, const char *path);
POJAV_SDL_EXPORT void pojavSDL_GL_SwapWindow(void *device, void *window);
POJAV_SDL_EXPORT bool pojavSDL_GL_DestroyContext(void *device, void *context);
POJAV_SDL_EXPORT void *pojavSDL_GL_GetProcAddress(void *device, const char *proc);
POJAV_SDL_EXPORT bool pojavSDL_GL_SetSwapInterval(void *device, int interval);

/* Whether SDL3 owns the active window (used by input_bridge_v3.m) */
POJAV_SDL_EXPORT bool pojavSDL_isActive(void);

/* Input forwarders: GLFW callbacks -> SDL_Event */
POJAV_SDL_EXPORT void pojavSDL_sendChar(uint32_t codepoint);
POJAV_SDL_EXPORT void pojavSDL_sendCharMods(uint32_t codepoint, int mods);
POJAV_SDL_EXPORT void pojavSDL_sendCursorPos(double x, double y);
POJAV_SDL_EXPORT void pojavSDL_sendKey(int key, int scancode, int action, int mods);
POJAV_SDL_EXPORT void pojavSDL_sendMouseButton(int button, int action, int mods);
POJAV_SDL_EXPORT void pojavSDL_sendScreenSize(int width, int height);
POJAV_SDL_EXPORT void pojavSDL_sendScroll(double xoffset, double yoffset);

#ifdef __cplusplus
}
#endif
