package net.kdt.pojavlaunch.uikit;

import java.io.*;
import java.lang.reflect.*;
import java.util.jar.*;
import net.kdt.pojavlaunch.utils.MCOptionUtils;
import net.kdt.pojavlaunch.*;

public class UIKit {
    public static final int ACTION_DOWN = 0;
    public static final int ACTION_UP = 1;
    public static final int ACTION_MOVE = 2;
    public static final int ACTION_MOVE_MOTION = 3;

    private static int guiScale;

    private static void patch_FlatLAF_setLinux() {
        String osName = System.getProperty("os.name");
        System.setProperty("os.name", "Linux");
        try {
            Class<?> clazz = ClassLoader.getSystemClassLoader().loadClass("com.formdev.flatlaf.util.SystemInfo");
            // trigger static init
            clazz.getField("isMacOS").get(null);
        } catch (Throwable e) {
            System.out.println("Skipped patch_FlatLAF_setLinux");
            //e.printStackTrace();
        }
        System.setProperty("os.name", osName);
    }

    public static void callback_JavaGUIViewController_launchJarFile(final String filepath, String[] args) throws Throwable {
        // Launch the JAR file
        String mainClassName = null;

        JarFile jarfile = new JarFile(filepath);
        String mainClass = jarfile.getManifest().getMainAttributes().getValue("Main-Class");
        jarfile.close();
        if (mainClass == null) {
            throw new IllegalArgumentException("no main manifest attribute, in \"" + filepath + "\"");
        }

        // LabyMod Installer uses FlatLAF which has some macOS-specific codes, so we make it think it's running on Linux.
        patch_FlatLAF_setLinux();

        Class<?> clazz = ClassLoader.getSystemClassLoader().loadClass(mainClass);
        Method method = clazz.getMethod("main", String[].class);
        method.invoke(null, new Object[]{args});
    }

    public static void updateMCGuiScale() {
        MCOptionUtils.load();
        String str = MCOptionUtils.get("guiScale");
        guiScale = (str == null ? 0 :Integer.parseInt(str));

        int windowWidth = 0;
        int windowHeight = 0;
        try {
            // GLFW is only present when the bundled lwjgl.jar is on the
            // classpath. When LWJGL 3.4+ JARs are used instead, GLFW may not
            // be available, so fall back to the managed screen size.
            Class<?> glfwClass = Class.forName("org.lwjgl.glfw.GLFW");
            windowWidth = glfwClass.getField("mGLFWWindowWidth").getInt(null);
            windowHeight = glfwClass.getField("mGLFWWindowHeight").getInt(null);
        } catch (Throwable t) {
            String[] managedSize = System.getProperty("cacio.managed.screensize", "0x0").split("x");
            try {
                windowWidth = Integer.parseInt(managedSize[0]);
                windowHeight = Integer.parseInt(managedSize[1]);
            } catch (Throwable ignored) {
                windowWidth = 0;
                windowHeight = 0;
            }
        }

        int scale = Math.max(Math.min(windowWidth / 320, windowHeight / 240), 1);
        if(scale < guiScale || guiScale == 0){
            guiScale = scale;
        }
        updateMCGuiScale(guiScale);
    }

    static {
        System.load(System.getenv("BUNDLE_PATH") + "/AngelAuraAmethyst");
    }


    // public static native void runOnUIThread(UIKitCallback callback);

    public static native void showError(String title, String message, boolean exitIfOk);

    private static native void updateMCGuiScale(int scale);
} 
