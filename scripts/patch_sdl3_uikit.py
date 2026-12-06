#!/usr/bin/env python3
"""Patch SDL3's UIKit backend for Amethyst's shared surface/context/input bridge.

The launcher owns the GameSurfaceView, the GL/Metal context and the touch
input plumbing. When LWJGL 3.4+ asks SDL3 to create a window, SDL3 would
normally create its own UIWindow and EAGL context. This script rewires the
SDL3 UIKit backend so that it reuses the launcher's surface instead, by
resolving the following symbols from the flat namespace:

    pojavSDL_getSurfaceView / pojavSDL_getDrawableSize / pojavSDL_setWindow
    pojavSDL_getMetalLayer
    pojavSDL_GL_{CreateContext,MakeCurrent,LoadLibrary,SwapWindow,
                 DestroyContext,GetProcAddress}

The symbols are exported by Natives/sdl_bridge.m (visibility("default")) and
resolved with dlsym(RTLD_DEFAULT, ...), so libSDL3.dylib does not gain a hard
link dependency on the application executable.

Every edit is guarded by a marker and the script is safe to run repeatedly.
"""

import sys
from pathlib import Path

MARKER = "AMETHYST_SDL3_IOS_PATCH_BEGIN"

REPO_ROOT = Path(__file__).resolve().parent.parent
UIKIT_DIR = REPO_ROOT / "depends" / "SDL3" / "src" / "video" / "uikit"
SDL_CORE_FILE = REPO_ROOT / "depends" / "SDL3" / "src" / "SDL.c"

WINDOW_HELPERS = r'''/* AMETHYST_SDL3_IOS_PATCH_BEGIN */
/*
 * Amethyst/Pojav bridge: reuse the launcher's GameSurfaceView instead of
 * creating a standalone SDL UIWindow. All symbols are resolved at runtime.
 */
#include <dlfcn.h>

typedef void *(*pojav_sdl_get_view_fn)(void);
typedef void (*pojav_sdl_get_size_fn)(int *width, int *height);
typedef void (*pojav_sdl_set_window_fn)(void *window);

static pojav_sdl_get_view_fn pojav_sdl_get_view(void)
{
    static pojav_sdl_get_view_fn fn;
    static int resolved;
    if (!resolved) {
        resolved = 1;
        fn = (pojav_sdl_get_view_fn)dlsym(RTLD_DEFAULT, "pojavSDL_getSurfaceView");
    }
    return fn;
}

static pojav_sdl_get_size_fn pojav_sdl_get_size(void)
{
    static pojav_sdl_get_size_fn fn;
    static int resolved;
    if (!resolved) {
        resolved = 1;
        fn = (pojav_sdl_get_size_fn)dlsym(RTLD_DEFAULT, "pojavSDL_getDrawableSize");
    }
    return fn;
}

static pojav_sdl_set_window_fn pojav_sdl_set_window(void)
{
    static pojav_sdl_set_window_fn fn;
    static int resolved;
    if (!resolved) {
        resolved = 1;
        fn = (pojav_sdl_set_window_fn)dlsym(RTLD_DEFAULT, "pojavSDL_setWindow");
    }
    return fn;
}
/* AMETHYST_SDL3_IOS_PATCH_END */
'''

WINDOW_CREATE_BODY = r'''
        /* AMETHYST_SDL3_IOS_PATCH_BEGIN */
        {
            pojav_sdl_get_view_fn pojavGetView = pojav_sdl_get_view();
            if (pojavGetView != NULL) {
                UIView *pojavView = (__bridge UIView *)pojavGetView();
                if (pojavView != NULL) {
                    SDL_UIKitWindowData *pojavData = [[SDL_UIKitWindowData alloc] init];
                    if (!pojavData) {
                        return SDL_OutOfMemory();
                    }
                    window->internal = (SDL_WindowData *)CFBridgingRetain(pojavData);
                    pojavData.uiwindow = pojavView.window;

                    int pojavWidth = 0;
                    int pojavHeight = 0;
                    pojav_sdl_get_size_fn pojavGetSize = pojav_sdl_get_size();
                    if (pojavGetSize != NULL) {
                        pojavGetSize(&pojavWidth, &pojavHeight);
                    }
                    if (pojavWidth <= 0) {
                        pojavWidth = (int)pojavView.bounds.size.width;
                    }
                    if (pojavHeight <= 0) {
                        pojavHeight = (int)pojavView.bounds.size.height;
                    }
                    window->w = pojavWidth;
                    window->h = pojavHeight;

                    SDL_PropertiesID pojavProps = SDL_GetWindowProperties(window);
                    SDL_SetPointerProperty(pojavProps, SDL_PROP_WINDOW_UIKIT_WINDOW_POINTER, (__bridge void *)pojavData.uiwindow);

                    pojav_sdl_set_window_fn pojavSetWindow = pojav_sdl_set_window();
                    if (pojavSetWindow != NULL) {
                        pojavSetWindow(window);
                    }
                    return true;
                }
            }
        }
        /* AMETHYST_SDL3_IOS_PATCH_END */
'''

WINDOW_PIXEL_SIZE_BODY = r'''        /* AMETHYST_SDL3_IOS_PATCH_BEGIN */
        {
            pojav_sdl_get_size_fn pojavGetSize = pojav_sdl_get_size();
            if (pojavGetSize != NULL) {
                int pojavW = 0;
                int pojavH = 0;
                pojavGetSize(&pojavW, &pojavH);
                if (pojavW > 0 && pojavH > 0) {
                    if (w != NULL) {
                        *w = pojavW;
                    }
                    if (h != NULL) {
                        *h = pojavH;
                    }
                    return;
                }
            }
        }
        /* AMETHYST_SDL3_IOS_PATCH_END */
'''

DESTROY_GUARD_MARKER = "AMETHYST_SDL3_IOS_DESTROY_GUARD_BEGIN"

DESTROY_GUARD_BODY = r'''            /* AMETHYST_SDL3_IOS_DESTROY_GUARD_BEGIN */
            /* Bridge windows reuse the launcher's UIWindow and never create a
             * view controller of their own. Do not detach or hide the
             * launcher's window when SDL tears the game window down. */
            if (data.viewcontroller == nil) {
                CFRelease(window->internal);
                window->internal = NULL;
                return;
            }
            /* AMETHYST_SDL3_IOS_DESTROY_GUARD_END */
'''

DESTROY_GUARD_ANCHOR = (
    "            SDL_UIKitWindowData *data = (__bridge SDL_UIKitWindowData *)window->internal;\n"
    "            NSArray *views = nil;\n"
)

GL_HELPERS = r'''/* AMETHYST_SDL3_IOS_PATCH_BEGIN */
/*
 * Amethyst/Pojav bridge: forward EAGL context management to the launcher's
 * egl_bridge.m, which already owns the renderer and the drawable.
 */
#include <dlfcn.h>

typedef void *(*pojav_sdl_gl_getproc_fn)(void *device, const char *proc);
typedef bool (*pojav_sdl_gl_makecurrent_fn)(void *device, void *window, void *context);
typedef bool (*pojav_sdl_gl_loadlibrary_fn)(void *device, const char *path);
typedef void (*pojav_sdl_gl_swapwindow_fn)(void *device, void *window);
typedef void *(*pojav_sdl_gl_createcontext_fn)(void *device, void *window);
typedef bool (*pojav_sdl_gl_destroycontext_fn)(void *device, void *context);

static void *pojav_sdl_gl_lookup(const char *name)
{
    return dlsym(RTLD_DEFAULT, name);
}
/* AMETHYST_SDL3_IOS_PATCH_END */
'''

VULKAN_HELPERS = r'''/* AMETHYST_SDL3_IOS_PATCH_BEGIN */
/*
 * Amethyst/Pojav bridge: use the launcher's CAMetalLayer for Vulkan surfaces
 * instead of creating a separate SDL Metal view.
 */
#include <dlfcn.h>

typedef void *(*pojav_sdl_get_metal_layer_fn)(void);

static pojav_sdl_get_metal_layer_fn pojav_sdl_get_metal_layer(void)
{
    static pojav_sdl_get_metal_layer_fn fn;
    static int resolved;
    if (!resolved) {
        resolved = 1;
        fn = (pojav_sdl_get_metal_layer_fn)dlsym(RTLD_DEFAULT, "pojavSDL_getMetalLayer");
    }
    return fn;
}
/* AMETHYST_SDL3_IOS_PATCH_END */
'''

VULKAN_CREATE_SURFACE_BODY = r'''    /* AMETHYST_SDL3_IOS_PATCH_BEGIN */
    {
        pojav_sdl_get_metal_layer_fn pojavGetLayer = pojav_sdl_get_metal_layer();
        if (pojavGetLayer != NULL) {
            CAMetalLayer *pojavLayer = (__bridge CAMetalLayer *)pojavGetLayer();
            if (pojavLayer != NULL && vkCreateMetalSurfaceEXT != NULL) {
                VkMetalSurfaceCreateInfoEXT pojavCreateInfo = {};
                pojavCreateInfo.sType = VK_STRUCTURE_TYPE_METAL_SURFACE_CREATE_INFO_EXT;
                pojavCreateInfo.pNext = NULL;
                pojavCreateInfo.flags = 0;
                pojavCreateInfo.pLayer = pojavLayer;
                result = vkCreateMetalSurfaceEXT(instance, &pojavCreateInfo, allocator, surface);
                if (result != VK_SUCCESS) {
                    return SDL_SetError("vkCreateMetalSurfaceEXT (Amethyst layer) failed: %s", SDL_Vulkan_GetResultString(result));
                }
                return true;
            }
        }
    }
    /* AMETHYST_SDL3_IOS_PATCH_END */
'''


def _inject(text, anchor, payload, where="after", context=""):
    if anchor not in text:
        raise SystemExit(
            "[patch_sdl3_uikit] anchor not found%s:\n%s" % (context, anchor)
        )
    if where == "after":
        return text.replace(anchor, anchor + payload, 1)
    return text.replace(anchor, payload + anchor, 1)


def patch_uikitwindow(path):
    text = path.read_text(encoding="utf-8")
    if MARKER in text:
        if DESTROY_GUARD_MARKER not in text:
            text = _inject(
                text,
                DESTROY_GUARD_ANCHOR,
                DESTROY_GUARD_BODY,
                context=" (UIKit_DestroyWindow)",
            )
            path.write_text(text, encoding="utf-8")
            print("[patch_sdl3_uikit] %s: added destroy guard" % path.name)
        else:
            print("[patch_sdl3_uikit] %s: already patched" % path.name)
        return False

    text = _inject(
        text,
        "#include <Foundation/Foundation.h>\n",
        "\n" + WINDOW_HELPERS,
        context=" (window helpers)",
    )
    text = _inject(
        text,
        "bool UIKit_CreateWindow(SDL_VideoDevice *_this, SDL_Window *window, SDL_PropertiesID create_props)\n{\n    @autoreleasepool {\n",
        WINDOW_CREATE_BODY,
        context=" (UIKit_CreateWindow)",
    )
    text = _inject(
        text,
        "void UIKit_GetWindowSizeInPixels(SDL_VideoDevice *_this, SDL_Window *window, int *w, int *h)\n{\n    @autoreleasepool {\n",
        WINDOW_PIXEL_SIZE_BODY,
        context=" (UIKit_GetWindowSizeInPixels)",
    )
    text = _inject(
        text,
        DESTROY_GUARD_ANCHOR,
        DESTROY_GUARD_BODY,
        context=" (UIKit_DestroyWindow)",
    )
    path.write_text(text, encoding="utf-8")
    print("[patch_sdl3_uikit] %s: patched" % path.name)
    return True


def patch_uikitopengles(path):
    text = path.read_text(encoding="utf-8")
    if MARKER in text:
        print("[patch_sdl3_uikit] %s: already patched" % path.name)
        return False

    text = _inject(
        text,
        "#include <dlfcn.h>\n",
        "\n" + GL_HELPERS,
        context=" (GL helpers)",
    )

    text = _inject(
        text,
        "SDL_FunctionPointer UIKit_GL_GetProcAddress(SDL_VideoDevice *_this, const char *proc)\n{\n",
        r'''    /* AMETHYST_SDL3_IOS_PATCH_BEGIN */
    {
        pojav_sdl_gl_getproc_fn pojavFn =
            (pojav_sdl_gl_getproc_fn)pojav_sdl_gl_lookup("pojavSDL_GL_GetProcAddress");
        if (pojavFn != NULL) {
            return (SDL_FunctionPointer)pojavFn(_this, proc);
        }
    }
    /* AMETHYST_SDL3_IOS_PATCH_END */
''',
        context=" (UIKit_GL_GetProcAddress)",
    )

    text = _inject(
        text,
        "bool UIKit_GL_MakeCurrent(SDL_VideoDevice *_this, SDL_Window *window, SDL_GLContext context)\n{\n",
        r'''    /* AMETHYST_SDL3_IOS_PATCH_BEGIN */
    {
        pojav_sdl_gl_makecurrent_fn pojavFn =
            (pojav_sdl_gl_makecurrent_fn)pojav_sdl_gl_lookup("pojavSDL_GL_MakeCurrent");
        if (pojavFn != NULL) {
            return pojavFn(_this, window, context);
        }
    }
    /* AMETHYST_SDL3_IOS_PATCH_END */
''',
        context=" (UIKit_GL_MakeCurrent)",
    )

    text = _inject(
        text,
        "bool UIKit_GL_LoadLibrary(SDL_VideoDevice *_this, const char *path)\n{\n",
        r'''    /* AMETHYST_SDL3_IOS_PATCH_BEGIN */
    {
        pojav_sdl_gl_loadlibrary_fn pojavFn =
            (pojav_sdl_gl_loadlibrary_fn)pojav_sdl_gl_lookup("pojavSDL_GL_LoadLibrary");
        if (pojavFn != NULL) {
            return pojavFn(_this, path);
        }
    }
    /* AMETHYST_SDL3_IOS_PATCH_END */
''',
        context=" (UIKit_GL_LoadLibrary)",
    )

    text = _inject(
        text,
        "bool UIKit_GL_SwapWindow(SDL_VideoDevice *_this, SDL_Window *window)\n{\n",
        r'''    /* AMETHYST_SDL3_IOS_PATCH_BEGIN */
    {
        pojav_sdl_gl_swapwindow_fn pojavFn =
            (pojav_sdl_gl_swapwindow_fn)pojav_sdl_gl_lookup("pojavSDL_GL_SwapWindow");
        if (pojavFn != NULL) {
            pojavFn(_this, window);
            return true;
        }
    }
    /* AMETHYST_SDL3_IOS_PATCH_END */
''',
        context=" (UIKit_GL_SwapWindow)",
    )

    text = _inject(
        text,
        "SDL_GLContext UIKit_GL_CreateContext(SDL_VideoDevice *_this, SDL_Window *window)\n{\n",
        r'''    /* AMETHYST_SDL3_IOS_PATCH_BEGIN */
    {
        pojav_sdl_gl_createcontext_fn pojavFn =
            (pojav_sdl_gl_createcontext_fn)pojav_sdl_gl_lookup("pojavSDL_GL_CreateContext");
        if (pojavFn != NULL) {
            return (SDL_GLContext)pojavFn(_this, window);
        }
    }
    /* AMETHYST_SDL3_IOS_PATCH_END */
''',
        context=" (UIKit_GL_CreateContext)",
    )

    text = _inject(
        text,
        "bool UIKit_GL_DestroyContext(SDL_VideoDevice *_this, SDL_GLContext context)\n{\n",
        r'''    /* AMETHYST_SDL3_IOS_PATCH_BEGIN */
    {
        pojav_sdl_gl_destroycontext_fn pojavFn =
            (pojav_sdl_gl_destroycontext_fn)pojav_sdl_gl_lookup("pojavSDL_GL_DestroyContext");
        if (pojavFn != NULL) {
            return pojavFn(_this, context);
        }
    }
    /* AMETHYST_SDL3_IOS_PATCH_END */
''',
        context=" (UIKit_GL_DestroyContext)",
    )

    path.write_text(text, encoding="utf-8")
    print("[patch_sdl3_uikit] %s: patched" % path.name)
    return True


def patch_uikitvulkan(path):
    text = path.read_text(encoding="utf-8")
    if MARKER in text:
        print("[patch_sdl3_uikit] %s: already patched" % path.name)
        return False

    text = _inject(
        text,
        "#include <dlfcn.h>\n",
        "\n" + VULKAN_HELPERS,
        context=" (Vulkan helpers)",
    )
    text = _inject(
        text,
        "    metalview = UIKit_Metal_CreateView(_this, window);\n",
        VULKAN_CREATE_SURFACE_BODY,
        where="before",
        context=" (UIKit_Vulkan_CreateSurface)",
    )
    path.write_text(text, encoding="utf-8")
    print("[patch_sdl3_uikit] %s: patched" % path.name)
    return True


MAIN_READY_MARKER = "AMETHYST_SDL3_MAIN_READY"


def patch_sdl_main_ready(path):
    """Make SDL_Init() work without SDL's own iOS main().

    On iOS, SDL_main.h defines SDL_MAIN_NEEDED, and src/SDL.c then starts with
    SDL_MainIsReady = false. SDL_InitSubSystem() refuses to run until
    SDL_SetMainReady() is called, failing with "Application didn't initialize
    properly, did you include SDL_main.h in the file containing your main()
    function?". Amethyst never uses SDL's main(): the JVM owns the process and
    LWJGL/Minecraft call SDL_Init() directly, and nobody calls
    SDL_SetMainReady(). Start with SDL_MainIsReady = true instead.
    """
    import re

    text = path.read_text(encoding="utf-8")
    if MAIN_READY_MARKER in text:
        print("[patch_sdl3_uikit] %s: main-ready already patched" % path.name)
        return False

    pattern = re.compile(r"static\s+bool\s+SDL_MainIsReady\s*=\s*false\s*;")
    if len(pattern.findall(text)) != 1:
        raise SystemExit(
            "[patch_sdl3_uikit] expected exactly one 'static bool SDL_MainIsReady = false;' in %s"
            % path
        )
    text = pattern.sub(
        "static bool SDL_MainIsReady = true; /* %s: Amethyst never uses SDL_main() */"
        % MAIN_READY_MARKER,
        text,
        count=1,
    )
    path.write_text(text, encoding="utf-8")
    print("[patch_sdl3_uikit] %s: main-ready patched" % path.name)
    return True


def main():
    if not UIKIT_DIR.is_dir():
        raise SystemExit(
            "[patch_sdl3_uikit] SDL3 sources not found at %s; clone them first." % UIKIT_DIR
        )

    patch_uikitwindow(UIKIT_DIR / "SDL_uikitwindow.m")
    patch_uikitopengles(UIKIT_DIR / "SDL_uikitopengles.m")
    patch_uikitvulkan(UIKIT_DIR / "SDL_uikitvulkan.m")
    if not SDL_CORE_FILE.is_file():
        raise SystemExit("[patch_sdl3_uikit] %s not found" % SDL_CORE_FILE)
    patch_sdl_main_ready(SDL_CORE_FILE)
    return 0


if __name__ == "__main__":
    sys.exit(main())
