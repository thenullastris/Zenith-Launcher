/*
 * iOS compatibility shim for LWJGL 3.4.3.
 *
 * LWJGL's macOS ObjC bindings (modules/lwjgl/core/src/generated/c/macos/
 * org_lwjgl_system_macosx_ObjCRuntime.c and the ObjC.kt template that
 * generates it) include <objc/objc-runtime.h>. That umbrella header only
 * exists in the macOS SDK; the iPhoneOS SDK ships the individual headers
 * (objc/runtime.h, objc/message.h, objc/NSObjCRuntime.h) instead, so the
 * generated source fails to compile with:
 *
 *   fatal error: 'objc/objc-runtime.h' file not found
 *
 * scripts/patch_lwjgl3_ios.py adds this directory to the include path of the
 * LWJGL native compile so the include resolves to the real iOS declarations.
 */

#ifndef AMETHYST_LWJGL_IOS_OBJC_RUNTIME_SHIM_H
#define AMETHYST_LWJGL_IOS_OBJC_RUNTIME_SHIM_H

#include <objc/runtime.h>
#include <objc/message.h>
#include <objc/NSObjCRuntime.h>

#endif /* AMETHYST_LWJGL_IOS_OBJC_RUNTIME_SHIM_H */
