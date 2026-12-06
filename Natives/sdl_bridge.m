#import "sdl_bridge.h"

#import "SurfaceViewController.h"
#import "glfw_keycodes.h"
#import "utils.h"

#include "ctxbridges/bridge_tbl.h"

#include <SDL3/SDL_events.h>

#include <dlfcn.h>
#include <math.h>
#include <string.h>

#define POJAV_SDL_TEXT_BUFFER_SIZE 64

/*
 * Entry points implemented in egl_bridge.m. They are not declared in a shared
 * header, so mirror their signatures here.
 */
extern void pojavSwapBuffers(void);
extern void pojavMakeCurrent(basic_render_window_t *window);
extern void *pojavCreateContext(basic_render_window_t *contextSrc);
extern void pojavSwapInterval(int interval);

/* GLFW keypad key codes (not present in glfw_keycodes.h). */
#define POJAV_GLFW_KEY_KP_0        320
#define POJAV_GLFW_KEY_KP_9        329
#define POJAV_GLFW_KEY_KP_DECIMAL  330
#define POJAV_GLFW_KEY_KP_DIVIDE   331
#define POJAV_GLFW_KEY_KP_MULTIPLY 332
#define POJAV_GLFW_KEY_KP_SUBTRACT 333
#define POJAV_GLFW_KEY_KP_ADD      334
#define POJAV_GLFW_KEY_KP_ENTER    335
#define POJAV_GLFW_KEY_KP_EQUAL    336

/* SDL3 is dlopen()ed by LWJGL after the app starts, so resolve its entry
 * points lazily from the flat namespace instead of linking against it. */
static void *pojavSDL_symbol(const char *name) {
    return dlsym(RTLD_DEFAULT, name);
}

static void *pojavSDL_window;
static SDL_MouseButtonFlags pojavSDL_buttonState;
static double pojavSDL_lastMouseX;
static double pojavSDL_lastMouseY;

static char pojavSDL_textBuffers[8][POJAV_SDL_TEXT_BUFFER_SIZE];
static int pojavSDL_textBufferIndex;

static SDL_WindowID pojavSDL_windowID(void) {
    if (pojavSDL_window == NULL) {
        return 0;
    }
    SDL_WindowID (*getWindowID)(void *) =
        (SDL_WindowID (*)(void *))pojavSDL_symbol("SDL_GetWindowID");
    if (getWindowID == NULL) {
        return 0;
    }
    return getWindowID(pojavSDL_window);
}

static void pojavSDL_push(SDL_Event *event) {
    bool (*pushEvent)(SDL_Event *) =
        (bool (*)(SDL_Event *))pojavSDL_symbol("SDL_PushEvent");
    if (pushEvent != NULL) {
        pushEvent(event);
    }
}

#pragma mark - Surface plumbing

void *pojavSDL_getSurfaceView(void) {
    return (__bridge void *)[SurfaceViewController surface];
}

void *pojavSDL_getMetalLayer(void) {
    UIView *view = [SurfaceViewController surface];
    if (view == NULL) {
        return NULL;
    }
    return (__bridge void *)view.layer;
}

void pojavSDL_getDrawableSize(int *width, int *height) {
    int w = 0;
    int h = 0;
    UIView *view = [SurfaceViewController surface];
    if (view != NULL) {
        CGRect bounds = view.bounds;
        CGFloat scale = view.contentScaleFactor;
        w = (int)lround(bounds.size.width * scale);
        h = (int)lround(bounds.size.height * scale);
    }
    if (w <= 0 && windowWidth > 0) {
        w = windowWidth;
    }
    if (h <= 0 && windowHeight > 0) {
        h = windowHeight;
    }
    if (width != NULL) {
        *width = w;
    }
    if (height != NULL) {
        *height = h;
    }
}

void pojavSDL_setWindow(void *sdlWindow) {
    pojavSDL_window = sdlWindow;
}

bool pojavSDL_isActive(void) {
    return pojavSDL_window != NULL && pojavSDL_symbol("SDL_PushEvent") != NULL;
}

#pragma mark - OpenGL context management

void *pojavSDL_GL_CreateContext(void *device, void *window) {
    (void) device;
    (void) window;
    return pojavCreateContext(NULL);
}

bool pojavSDL_GL_MakeCurrent(void *device, void *window, void *context) {
    (void) device;
    (void) window;
    pojavMakeCurrent((basic_render_window_t *) context);
    return true;
}

bool pojavSDL_GL_LoadLibrary(void *device, const char *path) {
    (void) device;
    (void) path;
    /* Renderers are preloaded by egl_bridge/pojavInitOpenGL. */
    return true;
}

void pojavSDL_GL_SwapWindow(void *device, void *window) {
    (void) device;
    (void) window;
    pojavSwapBuffers();
}

bool pojavSDL_GL_DestroyContext(void *device, void *context) {
    (void) device;
    (void) context;
    /* Contexts are owned by the ctxbridge for the process lifetime. */
    return true;
}

void *pojavSDL_GL_GetProcAddress(void *device, const char *proc) {
    (void) device;
    return dlsym(RTLD_DEFAULT, proc);
}

bool pojavSDL_GL_SetSwapInterval(void *device, int interval) {
    (void) device;
    pojavSwapInterval(interval);
    return true;
}

#pragma mark - GLFW -> SDL translation

static SDL_Keymod pojavSDL_modFromGLFW(int mods) {
    SDL_Keymod result = SDL_KMOD_NONE;
    if (mods & 0x01) result = (SDL_Keymod)(result | SDL_KMOD_SHIFT);
    if (mods & 0x02) result = (SDL_Keymod)(result | SDL_KMOD_CTRL);
    if (mods & 0x04) result = (SDL_Keymod)(result | SDL_KMOD_ALT);
    if (mods & 0x08) result = (SDL_Keymod)(result | SDL_KMOD_GUI);
    if (mods & 0x10) result = (SDL_Keymod)(result | SDL_KMOD_CAPS);
    if (mods & 0x20) result = (SDL_Keymod)(result | SDL_KMOD_NUM);
    return result;
}

static SDL_Scancode pojavSDL_scancodeFromGLFW(int key) {
    if (key >= GLFW_KEY_A && key <= GLFW_KEY_Z) {
        return (SDL_Scancode)(SDL_SCANCODE_A + (key - GLFW_KEY_A));
    }
    if (key >= GLFW_KEY_1 && key <= GLFW_KEY_9) {
        return (SDL_Scancode)(SDL_SCANCODE_1 + (key - GLFW_KEY_1));
    }
    if (key == GLFW_KEY_0) {
        return SDL_SCANCODE_0;
    }
    if (key >= GLFW_KEY_F1 && key <= GLFW_KEY_F12) {
        return (SDL_Scancode)(SDL_SCANCODE_F1 + (key - GLFW_KEY_F1));
    }
    if (key >= POJAV_GLFW_KEY_KP_0 && key <= POJAV_GLFW_KEY_KP_9) {
        return (SDL_Scancode)(SDL_SCANCODE_KP_0 + (key - POJAV_GLFW_KEY_KP_0));
    }

    switch (key) {
        case GLFW_KEY_SPACE: return SDL_SCANCODE_SPACE;
        case GLFW_KEY_APOSTROPHE: return SDL_SCANCODE_APOSTROPHE;
        case GLFW_KEY_COMMA: return SDL_SCANCODE_COMMA;
        case GLFW_KEY_MINUS: return SDL_SCANCODE_MINUS;
        case GLFW_KEY_PERIOD: return SDL_SCANCODE_PERIOD;
        case GLFW_KEY_SLASH: return SDL_SCANCODE_SLASH;
        case GLFW_KEY_SEMICOLON: return SDL_SCANCODE_SEMICOLON;
        case GLFW_KEY_EQUAL: return SDL_SCANCODE_EQUALS;
        case GLFW_KEY_LEFT_BRACKET: return SDL_SCANCODE_LEFTBRACKET;
        case GLFW_KEY_BACKSLASH: return SDL_SCANCODE_BACKSLASH;
        case GLFW_KEY_RIGHT_BRACKET: return SDL_SCANCODE_RIGHTBRACKET;
        case GLFW_KEY_GRAVE_ACCENT: return SDL_SCANCODE_GRAVE;
        case GLFW_KEY_ESCAPE: return SDL_SCANCODE_ESCAPE;
        case GLFW_KEY_ENTER: return SDL_SCANCODE_RETURN;
        case GLFW_KEY_TAB: return SDL_SCANCODE_TAB;
        case GLFW_KEY_BACKSPACE: return SDL_SCANCODE_BACKSPACE;
        case GLFW_KEY_INSERT: return SDL_SCANCODE_INSERT;
        case GLFW_KEY_DELETE: return SDL_SCANCODE_DELETE;
        case GLFW_KEY_DPAD_RIGHT: return SDL_SCANCODE_RIGHT;
        case GLFW_KEY_DPAD_LEFT: return SDL_SCANCODE_LEFT;
        case GLFW_KEY_DPAD_DOWN: return SDL_SCANCODE_DOWN;
        case GLFW_KEY_DPAD_UP: return SDL_SCANCODE_UP;
        case GLFW_KEY_PAGE_UP: return SDL_SCANCODE_PAGEUP;
        case GLFW_KEY_PAGE_DOWN: return SDL_SCANCODE_PAGEDOWN;
        case GLFW_KEY_HOME: return SDL_SCANCODE_HOME;
        case GLFW_KEY_END: return SDL_SCANCODE_END;
        case GLFW_KEY_CAPS_LOCK: return SDL_SCANCODE_CAPSLOCK;
        case GLFW_KEY_SCROLL_LOCK: return SDL_SCANCODE_SCROLLLOCK;
        case GLFW_KEY_NUM_LOCK: return SDL_SCANCODE_NUMLOCKCLEAR;
        case GLFW_KEY_PRINT_SCREEN: return SDL_SCANCODE_PRINTSCREEN;
        case GLFW_KEY_PAUSE: return SDL_SCANCODE_PAUSE;
        case GLFW_KEY_LEFT_SHIFT: return SDL_SCANCODE_LSHIFT;
        case GLFW_KEY_LEFT_CONTROL: return SDL_SCANCODE_LCTRL;
        case GLFW_KEY_LEFT_ALT: return SDL_SCANCODE_LALT;
        case GLFW_KEY_LEFT_SUPER: return SDL_SCANCODE_LGUI;
        case GLFW_KEY_RIGHT_SHIFT: return SDL_SCANCODE_RSHIFT;
        case GLFW_KEY_RIGHT_CONTROL: return SDL_SCANCODE_RCTRL;
        case GLFW_KEY_RIGHT_ALT: return SDL_SCANCODE_RALT;
        case GLFW_KEY_RIGHT_SUPER: return SDL_SCANCODE_RGUI;
        case GLFW_KEY_MENU: return SDL_SCANCODE_APPLICATION;
        case POJAV_GLFW_KEY_KP_DECIMAL: return SDL_SCANCODE_KP_PERIOD;
        case POJAV_GLFW_KEY_KP_DIVIDE: return SDL_SCANCODE_KP_DIVIDE;
        case POJAV_GLFW_KEY_KP_MULTIPLY: return SDL_SCANCODE_KP_MULTIPLY;
        case POJAV_GLFW_KEY_KP_SUBTRACT: return SDL_SCANCODE_KP_MINUS;
        case POJAV_GLFW_KEY_KP_ADD: return SDL_SCANCODE_KP_PLUS;
        case POJAV_GLFW_KEY_KP_ENTER: return SDL_SCANCODE_KP_ENTER;
        case POJAV_GLFW_KEY_KP_EQUAL: return SDL_SCANCODE_KP_EQUALS;
        default: break;
    }
    return SDL_SCANCODE_UNKNOWN;
}

static SDL_Keycode pojavSDL_keycodeFromGLFW(int key) {
    /* Printable ASCII: GLFW uses uppercase for letters, SDL3 uses lowercase. */
    if (key >= GLFW_KEY_A && key <= GLFW_KEY_Z) {
        return (SDL_Keycode)(key + ('a' - 'A'));
    }
    if (key >= 0x20 && key <= 0x7E) {
        return (SDL_Keycode)key;
    }

    switch (key) {
        case GLFW_KEY_ESCAPE: return SDLK_ESCAPE;
        case GLFW_KEY_ENTER: return SDLK_RETURN;
        case GLFW_KEY_TAB: return SDLK_TAB;
        case GLFW_KEY_BACKSPACE: return SDLK_BACKSPACE;
        case GLFW_KEY_INSERT: return SDLK_INSERT;
        case GLFW_KEY_DELETE: return SDLK_DELETE;
        case GLFW_KEY_DPAD_RIGHT: return SDLK_RIGHT;
        case GLFW_KEY_DPAD_LEFT: return SDLK_LEFT;
        case GLFW_KEY_DPAD_DOWN: return SDLK_DOWN;
        case GLFW_KEY_DPAD_UP: return SDLK_UP;
        case GLFW_KEY_PAGE_UP: return SDLK_PAGEUP;
        case GLFW_KEY_PAGE_DOWN: return SDLK_PAGEDOWN;
        case GLFW_KEY_HOME: return SDLK_HOME;
        case GLFW_KEY_END: return SDLK_END;
        case GLFW_KEY_CAPS_LOCK: return SDLK_CAPSLOCK;
        case GLFW_KEY_SCROLL_LOCK: return SDLK_SCROLLLOCK;
        case GLFW_KEY_NUM_LOCK: return SDLK_NUMLOCKCLEAR;
        case GLFW_KEY_PRINT_SCREEN: return SDLK_PRINTSCREEN;
        case GLFW_KEY_PAUSE: return SDLK_PAUSE;
        case GLFW_KEY_LEFT_SHIFT: return SDLK_LSHIFT;
        case GLFW_KEY_LEFT_CONTROL: return SDLK_LCTRL;
        case GLFW_KEY_LEFT_ALT: return SDLK_LALT;
        case GLFW_KEY_LEFT_SUPER: return SDLK_LGUI;
        case GLFW_KEY_RIGHT_SHIFT: return SDLK_RSHIFT;
        case GLFW_KEY_RIGHT_CONTROL: return SDLK_RCTRL;
        case GLFW_KEY_RIGHT_ALT: return SDLK_RALT;
        case GLFW_KEY_RIGHT_SUPER: return SDLK_RGUI;
        case GLFW_KEY_MENU: return SDLK_APPLICATION;
        default: break;
    }

    if (key >= GLFW_KEY_F1 && key <= GLFW_KEY_F12) {
        return (SDL_Keycode)(SDLK_F1 + (key - GLFW_KEY_F1));
    }
    if (key >= POJAV_GLFW_KEY_KP_0 && key <= POJAV_GLFW_KEY_KP_9) {
        return (SDL_Keycode)(SDLK_KP_0 + (key - POJAV_GLFW_KEY_KP_0));
    }

    return SDLK_UNKNOWN;
}

static uint8_t pojavSDL_buttonFromGLFW(int button) {
    switch (button) {
        case 0: return SDL_BUTTON_LEFT;
        case 1: return SDL_BUTTON_RIGHT;
        case 2: return SDL_BUTTON_MIDDLE;
        case 3: return SDL_BUTTON_X1;
        case 4: return SDL_BUTTON_X2;
        default: return (uint8_t)(button + 1);
    }
}

static size_t pojavSDL_encodeUTF8(uint32_t codepoint, char *out) {
    if (codepoint <= 0x7F) {
        out[0] = (char)codepoint;
        return 1;
    }
    if (codepoint <= 0x7FF) {
        out[0] = (char)(0xC0 | (codepoint >> 6));
        out[1] = (char)(0x80 | (codepoint & 0x3F));
        return 2;
    }
    if (codepoint <= 0xFFFF) {
        out[0] = (char)(0xE0 | (codepoint >> 12));
        out[1] = (char)(0x80 | ((codepoint >> 6) & 0x3F));
        out[2] = (char)(0x80 | (codepoint & 0x3F));
        return 3;
    }
    out[0] = (char)(0xF0 | (codepoint >> 18));
    out[1] = (char)(0x80 | ((codepoint >> 12) & 0x3F));
    out[2] = (char)(0x80 | ((codepoint >> 6) & 0x3F));
    out[3] = (char)(0x80 | (codepoint & 0x3F));
    return 4;
}

#pragma mark - Input forwarders

void pojavSDL_sendChar(uint32_t codepoint) {
    char *buffer = pojavSDL_textBuffers[pojavSDL_textBufferIndex];
    pojavSDL_textBufferIndex = (pojavSDL_textBufferIndex + 1) % 8;

    size_t length = pojavSDL_encodeUTF8(codepoint, buffer);
    buffer[length] = '\0';

    SDL_Event event;
    SDL_zero(event);
    event.type = SDL_EVENT_TEXT_INPUT;
    event.text.windowID = pojavSDL_windowID();
    event.text.text = buffer;
    pojavSDL_push(&event);
}

void pojavSDL_sendCharMods(uint32_t codepoint, int mods) {
    (void) mods;
    pojavSDL_sendChar(codepoint);
}

void pojavSDL_sendCursorPos(double x, double y) {
    SDL_Event event;
    SDL_zero(event);
    event.type = SDL_EVENT_MOUSE_MOTION;
    event.motion.windowID = pojavSDL_windowID();
    event.motion.which = 0;
    event.motion.state = pojavSDL_buttonState;
    event.motion.x = (float)x;
    event.motion.y = (float)y;
    event.motion.xrel = (float)(x - pojavSDL_lastMouseX);
    event.motion.yrel = (float)(y - pojavSDL_lastMouseY);
    pojavSDL_lastMouseX = x;
    pojavSDL_lastMouseY = y;
    pojavSDL_push(&event);
}

void pojavSDL_sendKey(int key, int scancode, int action, int mods) {
    (void) scancode;

    SDL_Event event;
    SDL_zero(event);
    event.type = (action == 0) ? SDL_EVENT_KEY_UP : SDL_EVENT_KEY_DOWN;
    event.key.windowID = pojavSDL_windowID();
    event.key.which = 0;
    event.key.scancode = pojavSDL_scancodeFromGLFW(key);
    event.key.key = pojavSDL_keycodeFromGLFW(key);
    event.key.mod = pojavSDL_modFromGLFW(mods);
    event.key.down = (action != 0);
    event.key.repeat = (action == 2);
    pojavSDL_push(&event);
}

void pojavSDL_sendMouseButton(int button, int action, int mods) {
    (void) mods;

    uint8_t sdlButton = pojavSDL_buttonFromGLFW(button);
    if (action == 0) {
        pojavSDL_buttonState &= ~SDL_BUTTON_MASK(sdlButton);
    } else {
        pojavSDL_buttonState |= SDL_BUTTON_MASK(sdlButton);
    }

    SDL_Event event;
    SDL_zero(event);
    event.type = (action == 0) ? SDL_EVENT_MOUSE_BUTTON_UP : SDL_EVENT_MOUSE_BUTTON_DOWN;
    event.button.windowID = pojavSDL_windowID();
    event.button.which = 0;
    event.button.button = sdlButton;
    event.button.down = (action != 0);
    event.button.clicks = 1;
    event.button.x = (float)cursorX;
    event.button.y = (float)cursorY;
    pojavSDL_push(&event);
}

void pojavSDL_sendScreenSize(int width, int height) {
    SDL_Event event;
    SDL_zero(event);
    event.type = SDL_EVENT_WINDOW_RESIZED;
    event.window.windowID = pojavSDL_windowID();
    event.window.data1 = width;
    event.window.data2 = height;
    pojavSDL_push(&event);

    SDL_zero(event);
    event.type = SDL_EVENT_WINDOW_PIXEL_SIZE_CHANGED;
    event.window.windowID = pojavSDL_windowID();
    event.window.data1 = width;
    event.window.data2 = height;
    pojavSDL_push(&event);
}

void pojavSDL_sendScroll(double xoffset, double yoffset) {
    SDL_Event event;
    SDL_zero(event);
    event.type = SDL_EVENT_MOUSE_WHEEL;
    event.wheel.windowID = pojavSDL_windowID();
    event.wheel.which = 0;
    event.wheel.x = (float)xoffset;
    event.wheel.y = (float)yoffset;
    event.wheel.direction = SDL_MOUSEWHEEL_NORMAL;
    event.wheel.mouse_x = (float)cursorX;
    event.wheel.mouse_y = (float)cursorY;
    pojavSDL_push(&event);
}
