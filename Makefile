SHELL := /bin/bash
.SHELLFLAGS = -ec
# Use `make VERBOSE=1` to print commands.
$(VERBOSE).SILENT:

# Prerequisite variables
SOURCEDIR   := $(shell printf "%q\n" "$(shell pwd)")
OUTPUTDIR   := $(SOURCEDIR)/artifacts
WORKINGDIR  := $(SOURCEDIR)/Natives/build
DETECTPLAT  := $(shell uname -s)
DETECTARCH  := $(shell uname -m)
VERSION     := 1.0
BRANCH      := $(shell git branch --show-current 2>/dev/null || echo "unknown")
COMMIT      := $(shell git rev-parse --short HEAD 2>/dev/null || echo "unknown")
PLATFORM    ?= 2

# LWJGL 3.4.3 native modules bundled for Minecraft 26.3+.
# The vma module's Kotlin templates import the vulkan templates, so the vulkan
# binding must stay enabled for template compilation and Java generation even
# though it does not produce a native library on iOS.
LWJGL343_MODULES           := core,opengl,stb,vma
LWJGL343_DISABLED_BINDINGS := assimp bgfx egl fmod freetype glfw harfbuzz hwloc jawt jemalloc ktx llvm lmdb lz4 meshoptimizer mimalloc msdfgen nanovg nfd nuklear odbc openal opencl opengles openxr opus par remotery renderdoc rpmalloc sdl shaderc spng spvc tinyexr tinyfd xxhash yoga zstd
LWJGL343_BINDING_FLAGS     := $(foreach b,$(LWJGL343_DISABLED_BINDINGS),-Dbinding.$(b)=false)

# Release vs Debug
RELEASE ?= 0

# Check if running on github runner
RUNNER ?= 0

# Check if slimmed should be built
SLIMMED ?= 0

# Check if slimmed should be built, and additionally skip normal build
SLIMMED_ONLY ?= 0

# If not in a GitHub repository, default to these
# so that compiling doesn't fail
ifeq (,$(BRANCH))
BRANCH := unknown
endif
ifeq (,$(COMMIT))
BRANCH := unknown
endif


# Team IDs and provisioning profile for the codesign function
# Default to -1 for check
# Currently requires a paid Apple Developer account, will fix later
SIGNING_TEAMID ?= -1
TEAMID ?= -1
PROVISIONING ?= -1

ifeq (1,$(RELEASE))
CMAKE_BUILD_TYPE := Release
else
CMAKE_BUILD_TYPE := Debug
endif


# Distinguish iOS from macOS, and *OS from others
ifeq ($(DETECTPLAT),Darwin)
OSVER       := $(shell sw_vers -productVersion | cut -b 1-2)
ifeq ($(shell sw_vers -productName),macOS)
IOS         := 0
SDKPATH     ?= $(shell xcrun --sdk iphoneos --show-sdk-path)
BOOTJDK     ?= $(shell /usr/libexec/java_home -v 1.8)/bin
$(warning Building on macOS.)
else
IOS         := 1
SDKPATH     ?= /usr/share/SDKs/iPhoneOS.sdk
BOOTJDK     ?= /usr/lib/jvm/java-8-openjdk/bin
ifeq ($(shell test "$(OSVER)" -gt 14; echo $$?),0)
PREFIX      ?= /var/jb/
else
PREFIX      ?= /
endif
$(warning Building on iOS. Note that all targets may not compile or require external components.)
endif
else ifeq ($(DETECTPLAT),Linux)
IOS         := 0
# SDKPATH presence is checked later
BOOTJDK     ?= /usr/bin
$(warning Building on Linux. Note that all targets may not compile or require external components.)
else
$(error This platform is not currently supported for building Angel Aura Amethyst.)
endif

# Define PLATFORM_NAME from PLATFORM
ifeq ($(PLATFORM),2)
PLATFORM_NAME := ios
$(warning Set PLATFORM to 2, which is equal to iOS.)
else ifeq ($(PLATFORM),3)
PLATFORM_NAME := tvos
$(warning Set PLATFORM to 3, which is equal to tvOS.)
else ifeq ($(PLATFORM),6)
PLATFORM_NAME := maccatalyst
$(warning Set PLATFORM to 6, which is equal to Mac Catalyst.)
else ifeq ($(PLATFORM),7)
PLATFORM_NAME := iossimulator
$(warning Set PLATFORM to 7, which is equal to iOS Simulator.)
else ifeq ($(PLATFORM),8)
PLATFORM_NAME := tvossimulator
$(warning Set PLATFORM to 8, which is equal to tvOS Simulator.)
else ifeq ($(PLATFORM),11)
PLATFORM_NAME := xros
$(warning Set PLATFORM to 11, which is equal to visionOS.)
else ifeq ($(PLATFORM),12)
PLATFORM_NAME := xrsimulator
$(warning Set PLATFORM to 12, which is equal to visionOS Simulator.)
else
$(error PLATFORM is not valid.)
endif

POJAV_BUNDLE_DIR      ?= $(OUTPUTDIR)/AngelAuraAmethyst.app
POJAV_JRE8_DIR        ?= $(SOURCEDIR)/depends/java-8-openjdk
POJAV_JRE17_DIR       ?= $(SOURCEDIR)/depends/java-17-openjdk
POJAV_JRE21_DIR       ?= $(SOURCEDIR)/depends/java-21-openjdk
POJAV_JRE25_DIR       ?= $(SOURCEDIR)/depends/java-25-openjdk

# Function to use later for checking dependencies
METHOD_DEPCHECK   = $(shell $(1) >/dev/null 2>&1 && echo 1)

# Function to modify Info.plist files
METHOD_INFOPLIST  =  \
	if [ '$(4)' = '0' ]; then \
		plutil -replace $(1) -string $(2) $(3); \
	else \
		plutil -value $(2) -key $(1) $(3); \
	fi

# Function to check directories
METHOD_DIRCHECK   = \
	if [ ! -d '$(1)' ]; then \
		mkdir -p $(1); \
	else \
		rm -rf $(1)/*; \
	fi
	
# Function to change the platform on Mach-O files.
# iOS = 2, tvOS = 3, iOS Simulator = 7, tvOS Simulator = 8, visionOS = 11, visionOS Simulator = 12
# https://github.com/apple-oss-distributions/xnu/blob/main/EXTERNAL_HEADERS/mach-o/loader.h
# TODO: Change Info.plist for visionOS 1.0
METHOD_CHANGE_PLAT = \
	if [ '$(1)' != '11' ] && [ '$(1)' != '12' ]; then \
		vtool -arch arm64 -set-build-version $(1) 14.0 16.0 -replace -output $(2) $(2); \
		ldid -S -M $(2); \
	else \
		vtool -arch arm64 -set-build-version $(1) 1.0 1.0 -replace -output $(2) $(2); \
	fi \
	
# Function to package the application
METHOD_PACKAGE = \
	if [ '$(TROLLSTORE_JIT_ENT)' == '1' ]; then \
		IPA_SUFFIX="-trollstore.tipa"; \
	else \
		IPA_SUFFIX=".ipa"; \
	fi; \
	if [ '$(SLIMMED_ONLY)' = '0' ]; then \
		zip --symlinks -r $(OUTPUTDIR)/com.thenullastris.zenithlauncher-$(VERSION)-$(PLATFORM_NAME)$$IPA_SUFFIX Payload; \
	fi; \
	if [ '$(SLIMMED)' = '1' ] || [ '$(SLIMMED_ONLY)' = '1' ]; then \
		zip --symlinks -r $(OUTPUTDIR)/com.thenullastris.zenithlauncher.slimmed-$(VERSION)-$(PLATFORM_NAME)$$IPA_SUFFIX Payload --exclude='Payload/AngelAuraAmethyst.app/java_runtimes/*'; \
	fi

# Function to download and unpack Java runtimes.
METHOD_JAVA_UNPACK = \
	cd $(SOURCEDIR)/depends; \
	if [ ! -f "java-$(1)-openjdk/release" ] && [ ! -f "$(ls jre$(1)-*.tar.xz)" ]; then \
		if [ "$(RUNNER)" != "1" ]; then \
			wget '$(2)' -q --show-progress -O jre$(1)-ios-aarch64.zip; \
			unzip jre$(1)-ios-aarch64.zip && rm jre$(1)-ios-aarch64.zip; \
		fi; \
		mkdir -p java-$(1)-openjdk; \
		tar xvf jre$(1)-*.tar.xz -C java-$(1)-openjdk; \
	fi
# Function to codesign binaries.
METHOD_CODESIGN = \
	codesign --remove-signature $(2); \
	codesign -f -s $(1) --generate-entitlement-der --entitlements entitlements.codesign.xml $(2); \
	printf 'File: '; printf $(2); printf ', Codesigned with team: '; printf $(1); printf '\n'

# Function to run code when finding Mach-O files.
METHOD_MACHO = \
	for file in $$(find $(1)); do \
		if [[ "$$(file $$file)" == *"Mach-O"* ]]; then \
			$(2); \
		fi; \
	done

# Make sure everything is already available for use. Error if they require something
ifneq ($(call METHOD_DEPCHECK,cmake --version),1)
$(error You need to install cmake)
endif

ifneq ($(call METHOD_DEPCHECK,$(BOOTJDK)/javac -version),1)
$(error You need to install JDK 8)
endif

ifeq ($(IOS),0)
ifeq ($(filter 1.8.0,$(shell $(BOOTJDK)/javac -version &> javaver.txt && cat javaver.txt | cut -b 7-11 && rm -rf javaver.txt)),)
$(error You need to install JDK 8)
endif
endif

ifneq ($(call METHOD_DEPCHECK,ldid),1)
$(error You need to install ldid)
endif

ifneq ($(call METHOD_DEPCHECK,wget --version),1)
$(error You need to install wget)
endif

ifeq ($(DETECTPLAT),Linux)
ifneq ($(call METHOD_DEPCHECK,lld),1)
$(error You need to install lld)
endif
endif

ifneq ($(filter sysctl,$(shell sysctl -n hw.logicalcpu)),)
ifneq ($(call METHOD_DEPCHECK,nproc --version),1)
ifneq ($(call METHOD_DEPCHECK,gnproc --version),1)
$(warning Unable to determine number of threads, defaulting to 2.)
JOBS   ?= 2
else
JOBS   ?= $(shell gnproc)
endif
else
JOBS   ?= $(shell nproc)
endif
else
JOBS   ?= $(shell sysctl -n hw.logicalcpu)
endif

ifndef SDKPATH
$(error You need to specify SDKPATH to the path of iPhoneOS.sdk. The SDK version should be 14.0 or newer.)
endif

all: clean native java jre assets payload package dsym

help:
	echo 'Makefile to compile Angel Aura Amethyst'
	echo ''
	echo 'Usage:'
	echo '    make                                Makes everything under all'
	echo '    make help                           Displays this message'
	echo '    make all                            Builds the entire app'
	echo '    make native                         Builds the native app'
	echo '    make java                           Builds the Java app'
	echo '    make jre                            Downloads/unpacks the iOS JREs'
	echo '    make assets                         Compiles Assets.xcassets'
	echo '    make payload                        Makes Payload/AngelAuraAmethyst.app'
	echo '    make package                        Builds ipa of Angel Aura Amethyst'
	echo '    make deploy                         Copies files to local iDevice'
	echo '    make dsym                           Generate debug symbol files'
	echo '    make clean                          Cleans build directories'
	echo '    make check                          Dump all variables for checking'

check:
	$(foreach v, \
		$(shell echo "$(filter-out METHOD_% .% MAKEFILE_LIST MAKEFLAGS CURDIR,$(.VARIABLES))" | tr ' ' '\n' | sort), \
		$(if $(filter file,$(origin $(v))), \
		$(info $(shell printf "%-20s" "$(v)") = $(value $(v)))) \
	)

native: dep_mg dep_jna dep_sdl3
	echo '[Amethyst v$(VERSION)] native - start'
	mkdir -p $(WORKINGDIR)
	cd $(WORKINGDIR) && cmake \
		-DCMAKE_BUILD_TYPE=$(CMAKE_BUILD_TYPE) \
		-DCMAKE_CROSSCOMPILING=true \
		-DCMAKE_SYSTEM_NAME=Darwin \
		-DCMAKE_SYSTEM_PROCESSOR=aarch64 \
		-DCMAKE_OSX_SYSROOT="$(SDKPATH)" \
		-DCMAKE_OSX_ARCHITECTURES=arm64 \
		-DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 \
		-DCMAKE_C_FLAGS="-arch arm64" \
		-DCONFIG_BRANCH="$(BRANCH)" \
		-DCONFIG_COMMIT="$(COMMIT)" \
		-DCONFIG_RELEASE=$(RELEASE) \
		..

	cmake --build $(WORKINGDIR) --config $(CMAKE_BUILD_TYPE) -j$(JOBS)
	#	--target awt_headless awt_xawt libOSMesaOverride.dylib tinygl4angle AngelAuraAmethyst
	rm $(WORKINGDIR)/libawt_headless.dylib
	echo '[Amethyst v$(VERSION)] native - end'

java:
	echo '[Amethyst v$(VERSION)] java - start'
	$(MAKE) -C JavaApp -j$(JOBS) BOOTJDK=$(BOOTJDK)
	echo '[Amethyst v$(VERSION)] java - end'

jre: native
	echo '[Amethyst v$(VERSION)] jre - start'
	mkdir -p $(SOURCEDIR)/depends
	cd $(SOURCEDIR)/depends; \
	$(call METHOD_JAVA_UNPACK,8,'https://assets.angelauramc.dev/openjdk/ios-arm64/jre8-ios-aarch64.zip'); \
	$(call METHOD_JAVA_UNPACK,17,'https://assets.angelauramc.dev/openjdk/ios-arm64/jre17-ios-aarch64.zip'); \
	$(call METHOD_JAVA_UNPACK,21,'https://assets.angelauramc.dev/openjdk/ios-arm64/jre21-ios-aarch64.zip'); \
	if [ -f "$(ls jre*.tar.xz)" ]; then rm $(SOURCEDIR)/depends/jre*.tar.xz; fi; \
	cd $(SOURCEDIR); \
	bash $(SOURCEDIR)/scripts/build_jre25.sh; \
	true; \
	true; \
	true; \
	true; \
	rm -rf $(SOURCEDIR)/depends/java-{8,17,21}-openjdk/{ASSEMBLY_EXCEPTION,bin,include,jre,legal,LICENSE,man,THIRD_PARTY_README,lib/{ct.sym,jspawnhelper,libjsig.dylib,src.zip,tools.jar}}; \
	$(call METHOD_DIRCHECK,$(OUTPUTDIR)/java_runtimes); \
	cp -R $(POJAV_JRE8_DIR) $(OUTPUTDIR)/java_runtimes; \
	cp -R $(POJAV_JRE17_DIR) $(OUTPUTDIR)/java_runtimes; \
	cp -R $(POJAV_JRE21_DIR) $(OUTPUTDIR)/java_runtimes; \
	cp -R $(POJAV_JRE25_DIR) $(OUTPUTDIR)/java_runtimes; \
	cp $(WORKINGDIR)/libawt_xawt.dylib $(OUTPUTDIR)/java_runtimes/java-8-openjdk/lib; \
	cp $(WORKINGDIR)/libawt_xawt.dylib $(OUTPUTDIR)/java_runtimes/java-17-openjdk/lib;
	cp $(WORKINGDIR)/libawt_xawt.dylib $(OUTPUTDIR)/java_runtimes/java-21-openjdk/lib
	cp $(WORKINGDIR)/libawt_xawt.dylib $(OUTPUTDIR)/java_runtimes/java-25-openjdk/lib
	echo '[Amethyst v$(VERSION)] jre - end'

 dep_mg:
	echo '[Amethyst v$(VERSION)] dep_mg - start'
	mkdir -p $(WORKINGDIR)/mobileglues
	cd $(WORKINGDIR)/mobileglues && cmake \
		-DMACOS="1" \
		-DCMAKE_CROSSCOMPILING=true \
		-DCMAKE_SYSTEM_NAME=Darwin \
		-DCMAKE_SYSTEM_PROCESSOR=aarch64 \
		-DCMAKE_OSX_SYSROOT="$(SDKPATH)" \
		-DCMAKE_OSX_ARCHITECTURES=arm64 \
		-DCMAKE_OSX_DEPLOYMENT_TARGET=14.0 \
		-DCMAKE_C_FLAGS="-arch arm64" \
		-DSPIRV_CROSS_SHARED="ON" \
$(SOURCEDIR)/Natives/external/MobileGlues/src/main/cpp/

	cmake --build $(WORKINGDIR)/mobileglues --config RelWithDebInfo -j$(JOBS) --target mobileglues
	cp $(WORKINGDIR)/mobileglues/libmobileglues*.dylib $(WORKINGDIR)/
	cp $(WORKINGDIR)/mobileglues/libspirv-cross*.dylib $(WORKINGDIR)/ 2>/dev/null || true
	echo '[Amethyst v$(VERSION)] dep_mg - end'

dep_jna:
	echo '[Amethyst v$(VERSION)] dep_jna - start'
	mkdir -p $(WORKINGDIR)/jna/headers $(WORKINGDIR)/jna/classes
	if [ ! -d $(SOURCEDIR)/depends/jna-5.17.0/.git ]; then \
		rm -rf $(SOURCEDIR)/depends/jna-5.17.0; \
		git clone --depth 1 --branch 5.17.0 https://github.com/java-native-access/jna.git $(SOURCEDIR)/depends/jna-5.17.0; \
	fi
	if [ ! -f $(SOURCEDIR)/depends/jna-5.17.0/native/libffi/configure ]; then \
		cd $(SOURCEDIR)/depends/jna-5.17.0/native/libffi && /bin/sh autogen.sh; \
	fi
	mkdir -p $(WORKINGDIR)/jna/libffi
	cd $(WORKINGDIR)/jna/libffi && unset MACOSX_DEPLOYMENT_TARGET && \
		CC="$(shell xcrun --sdk iphoneos --find clang)" \
		CFLAGS="-arch arm64 -miphoneos-version-min=16.0 -isysroot $(SDKPATH) -O2 -DFFI_MMAP_EXEC_WRIT" \
		CPPFLAGS="-DFFI_MMAP_EXEC_WRIT" \
		LDFLAGS="-arch arm64 -miphoneos-version-min=16.0 -isysroot $(SDKPATH)" \
		$(SOURCEDIR)/depends/jna-5.17.0/native/libffi/configure \
		--build=x86_64-apple-darwin --host=aarch64-apple-darwin \
		--enable-static --disable-shared --disable-docs
	$(MAKE) -C $(WORKINGDIR)/jna/libffi -j$(JOBS)
	rm -rf $(WORKINGDIR)/jna/headers $(WORKINGDIR)/jna/classes
	mkdir -p $(WORKINGDIR)/jna/headers $(WORKINGDIR)/jna/classes
	$(BOOTJDK)/javac -source 8 -target 8 -h $(WORKINGDIR)/jna/headers -d $(WORKINGDIR)/jna/classes $$(find $(SOURCEDIR)/depends/jna-5.17.0/src/com/sun/jna -name '*.java')
	unset MACOSX_DEPLOYMENT_TARGET && xcrun --sdk iphoneos clang -arch arm64 \
		-miphoneos-version-min=16.0 -isysroot "$(SDKPATH)" -dynamiclib \
		-install_name @rpath/libjnidispatch.dylib -O2 -fPIC \
		-DTARGET_RT_MAC_CFM=0 -DFFI_MMAP_EXEC_WRIT -DNO_JAWT \
		-DJNA_JNI_VERSION='"7.0.4"' -DCHECKSUM='"5fb98531302accd485c534c452dd952a"' \
		-I$(SOURCEDIR)/Natives \
		-I$(WORKINGDIR)/jna/headers \
		-I$(WORKINGDIR)/jna/libffi/include \
		-I$(WORKINGDIR)/jna/libffi \
		-I$(SOURCEDIR)/depends/jna-5.17.0/native \
		$(SOURCEDIR)/depends/jna-5.17.0/native/dispatch.c \
		$(SOURCEDIR)/depends/jna-5.17.0/native/callback.c \
		$(WORKINGDIR)/jna/libffi/.libs/libffi.a \
		-framework Foundation \
		-o $(WORKINGDIR)/libjnidispatch.dylib
	echo '[Amethyst v$(VERSION)] dep_jna - end'

dep_sdl3:
	echo '[Amethyst v$(VERSION)] dep_sdl3 - start'
	if [ ! -d $(SOURCEDIR)/depends/SDL3/.git ]; then \
		rm -rf $(SOURCEDIR)/depends/SDL3; \
		git clone --depth 1 --branch release-3.4.22 https://github.com/libsdl-org/SDL.git $(SOURCEDIR)/depends/SDL3; \
	fi
	python3 $(SOURCEDIR)/scripts/patch_sdl3_uikit.py
	mkdir -p $(WORKINGDIR)/sdl3-build
	cd $(WORKINGDIR)/sdl3-build && unset MACOSX_DEPLOYMENT_TARGET && cmake \
		-DCMAKE_BUILD_TYPE=Release \
		-DCMAKE_SYSTEM_NAME=iOS \
		-DCMAKE_OSX_ARCHITECTURES=arm64 \
		-DCMAKE_OSX_DEPLOYMENT_TARGET=16.0 \
		-DCMAKE_OSX_SYSROOT="$(SDKPATH)" \
		-DSDL_SHARED=ON \
		-DSDL_STATIC=OFF \
		-DSDL_TEST_LIBRARY=OFF \
		-DSDL_TESTS=OFF \
		-DSDL_EXAMPLES=OFF \
		-DSDL_DISABLE_INSTALL=ON \
		-DCMAKE_INSTALL_NAME_DIR="@rpath" \
		$(SOURCEDIR)/depends/SDL3
	cmake --build $(WORKINGDIR)/sdl3-build --config RelWithDebInfo -j$(JOBS)
	cp $(WORKINGDIR)/sdl3-build/libSDL3.dylib $(WORKINGDIR)/libSDL3.dylib
	install_name_tool -id @rpath/libSDL3.dylib $(WORKINGDIR)/libSDL3.dylib
	echo '[Amethyst v$(VERSION)] dep_sdl3 - end'

# LWJGL 3.4.3 links its core library against libffi 3.8.0 and uses APIs
# (ffi_call_plan_*, ffi_get_default_abi, ffi_get_closure_size, ...) that do not
# exist in the older libffi bundled with JNA. Build a matching iOS arm64
# libffi 3.8.0 instead of reusing JNA's 3.4.4 copy.
LIBFFI_VERSION ?= 3.8.0

dep_libffi:
	echo '[Amethyst v$(VERSION)] dep_libffi - start'
	if [ ! -d $(SOURCEDIR)/depends/libffi-$(LIBFFI_VERSION) ]; then \
		mkdir -p $(SOURCEDIR)/depends; \
		wget -q 'https://github.com/libffi/libffi/releases/download/v$(LIBFFI_VERSION)/libffi-$(LIBFFI_VERSION).tar.gz' -O $(SOURCEDIR)/depends/libffi-$(LIBFFI_VERSION).tar.gz; \
		tar xzf $(SOURCEDIR)/depends/libffi-$(LIBFFI_VERSION).tar.gz -C $(SOURCEDIR)/depends; \
	fi
	mkdir -p $(WORKINGDIR)/libffi-ios
	if [ ! -f $(WORKINGDIR)/libffi-ios/Makefile ]; then \
		cd $(WORKINGDIR)/libffi-ios && unset MACOSX_DEPLOYMENT_TARGET && \
			CC="$(shell xcrun --sdk iphoneos --find clang)" \
			CFLAGS="-arch arm64 -miphoneos-version-min=16.0 -isysroot $(SDKPATH) -O2 -fPIC" \
			LDFLAGS="-arch arm64 -miphoneos-version-min=16.0 -isysroot $(SDKPATH)" \
			$(SOURCEDIR)/depends/libffi-$(LIBFFI_VERSION)/configure \
			--build=x86_64-apple-darwin --host=aarch64-apple-darwin \
			--enable-static --disable-shared --disable-docs --disable-multi-os-directory; \
	fi
	$(MAKE) -C $(WORKINGDIR)/libffi-ios -j$(JOBS)
	echo '[Amethyst v$(VERSION)] dep_libffi - end'

dep_lwjgl343: dep_libffi
	echo '[Amethyst v$(VERSION)] dep_lwjgl343 - start'
	if [ ! -d $(SOURCEDIR)/depends/lwjgl-3.4.3/.git ]; then \
		rm -rf $(SOURCEDIR)/depends/lwjgl-3.4.3; \
		git clone --depth 1 --branch 3.4.3 https://github.com/LWJGL/lwjgl3.git $(SOURCEDIR)/depends/lwjgl-3.4.3; \
	fi
	python3 $(SOURCEDIR)/scripts/patch_lwjgl3_ios.py
	mkdir -p $(WORKINGDIR)/lwjgl343
	# Compile the Kotlin generator/templates and download build dependencies.
	cd $(SOURCEDIR)/depends/lwjgl-3.4.3 && unset MACOSX_DEPLOYMENT_TARGET && \
		JAVA_HOME="$(or $(LWJGL_JDK),$(JAVA_HOME))" \
		PATH="$(or $(LWJGL_JDK),$(JAVA_HOME))/bin:$$PATH" \
		LWJGL_BUILD_ARCH=arm64 \
		ant compile-templates
	# LWJGL links its core library against a prebuilt libffi.a, but no iOS
	# build is published. Use the matching iOS arm64 libffi 3.8.0 built above
	# and keep the build offline so the downloader does not replace it.
	mkdir -p $(SOURCEDIR)/depends/lwjgl-3.4.3/lib/native/macos/arm64/org/lwjgl
	cp $(WORKINGDIR)/libffi-ios/.libs/libffi.a \
		$(SOURCEDIR)/depends/lwjgl-3.4.3/lib/native/macos/arm64/org/lwjgl/libffi.a
	cd $(SOURCEDIR)/depends/lwjgl-3.4.3 && unset MACOSX_DEPLOYMENT_TARGET && \
		JAVA_HOME="$(or $(LWJGL_JDK),$(JAVA_HOME))" \
		PATH="$(or $(LWJGL_JDK),$(JAVA_HOME))/bin:$$PATH" \
		LWJGL_BUILD_ARCH=arm64 \
		ant compile-native -Dmodule.list=$(LWJGL343_MODULES) -Dbuild.offline=true $(LWJGL343_BINDING_FLAGS)
	for lib in liblwjgl.dylib liblwjgl_opengl.dylib liblwjgl_stb.dylib liblwjgl_vma.dylib; do \
		src=$$(find $(SOURCEDIR)/depends/lwjgl-3.4.3/lib/native -name "$$lib" | head -1); \
		if [ -z "$$src" ]; then echo "Missing $$lib"; exit 1; fi; \
		cp "$$src" $(WORKINGDIR)/lwjgl343/; \
		install_name_tool -id "@rpath/$$lib" $(WORKINGDIR)/lwjgl343/$$lib; \
	done
	echo '[Amethyst v$(VERSION)] dep_lwjgl343 - end'

assets:
	echo '[Amethyst v$(VERSION)] assets - start'
	if [ -d /Applications/Xcode.app/Contents/Developer/Platforms/iPhoneOS.platform ]; then \
		mkdir -p $(WORKINGDIR)/AngelAuraAmethyst.app/Base.lproj; \
		xcrun actool $(SOURCEDIR)/Natives/Assets.xcassets \
			--compile $(SOURCEDIR)/Natives/resources \
			--platform iphoneos \
			--minimum-deployment-target 14.0 \
			--app-icon AppIcon-Light \
			--output-partial-info-plist /dev/null || true; \
	else \
		echo 'Skipping actool - not available'; \
	fi
	echo '[Amethyst v$(VERSION)] assets - end'

payload: native dep_mg dep_jna dep_sdl3 dep_lwjgl343 java jre assets
	echo '[Amethyst v$(VERSION)] payload - start'
	$(call METHOD_DIRCHECK,$(WORKINGDIR)/AngelAuraAmethyst.app/libs)
	$(call METHOD_DIRCHECK,$(WORKINGDIR)/AngelAuraAmethyst.app/libs_caciocavallo)
	$(call METHOD_DIRCHECK,$(WORKINGDIR)/AngelAuraAmethyst.app/libs_caciocavallo17)
	cp -R $(SOURCEDIR)/Natives/resources/en.lproj/LaunchScreen.storyboardc $(WORKINGDIR)/AngelAuraAmethyst.app/Base.lproj/ || exit 1
	cp -R $(SOURCEDIR)/Natives/resources/* $(WORKINGDIR)/AngelAuraAmethyst.app/ || exit 1
	cp $(WORKINGDIR)/*.dylib $(WORKINGDIR)/AngelAuraAmethyst.app/Frameworks/ || exit 1
	mkdir -p $(WORKINGDIR)/AngelAuraAmethyst.app/Frameworks/lwjgl343
	cp $(WORKINGDIR)/lwjgl343/*.dylib $(WORKINGDIR)/AngelAuraAmethyst.app/Frameworks/lwjgl343/ || exit 1
	cp -R $(SOURCEDIR)/JavaApp/libs/others/* $(WORKINGDIR)/AngelAuraAmethyst.app/libs/ || exit 1
	cp $(SOURCEDIR)/JavaApp/build/*.jar $(WORKINGDIR)/AngelAuraAmethyst.app/libs/ || exit 1
	cp -R $(SOURCEDIR)/JavaApp/libs/caciocavallo/* $(WORKINGDIR)/AngelAuraAmethyst.app/libs_caciocavallo || exit 1
	cp -R $(SOURCEDIR)/JavaApp/libs/caciocavallo17/* $(WORKINGDIR)/AngelAuraAmethyst.app/libs_caciocavallo17 || exit 1
	$(call METHOD_DIRCHECK,$(OUTPUTDIR)/Payload)
	cp -R $(WORKINGDIR)/AngelAuraAmethyst.app $(OUTPUTDIR)/Payload
	if [ '$(SLIMMED_ONLY)' != '1' ]; then \
		cp -R $(OUTPUTDIR)/java_runtimes $(OUTPUTDIR)/Payload/AngelAuraAmethyst.app; \
	fi
	ldid -S $(OUTPUTDIR)/Payload/AngelAuraAmethyst.app; \
	if [ '$(TROLLSTORE_JIT_ENT)' == '1' ]; then \
		ldid -S$(SOURCEDIR)/entitlements.trollstore.xml $(OUTPUTDIR)/Payload/AngelAuraAmethyst.app/AngelAuraAmethyst; \
	elif [ '$(PLATFORM)' == '6' ]; then \
		ldid -S$(SOURCEDIR)/entitlements.codesign.xml $(OUTPUTDIR)/Payload/AngelAuraAmethyst.app/AngelAuraAmethyst; \
	else \
		ldid -S$(SOURCEDIR)/entitlements.sideload.xml $(OUTPUTDIR)/Payload/AngelAuraAmethyst.app/AngelAuraAmethyst; \
	fi
	chmod -R 755 $(OUTPUTDIR)/Payload
	# Always run the platform retag — it's idempotent on already-iOS-tagged
	# Mach-Os, and catches dylibs we drop in fresh from Maven (which ship
	# tagged platform=macos and would be silently rejected by iOS dyld).
	# Originally guarded by `[ PLATFORM != 2 ]` on the assumption that all
	# committed dylibs were already iOS-tagged — that broke when v19 added
	# the 3.3.5 lwjgl-stb dylib straight from upstream.
	$(call METHOD_MACHO,$(OUTPUTDIR)/Payload/AngelAuraAmethyst.app,$(call METHOD_CHANGE_PLAT,$(PLATFORM),$$file)); \
	$(call METHOD_MACHO,$(OUTPUTDIR)/java_runtimes,$(call METHOD_CHANGE_PLAT,$(PLATFORM),$$file));
	echo '[Amethyst v$(VERSION)] payload - end'

deploy:
	echo '[Amethyst v$(VERSION)] deploy - start'
	cd $(OUTPUTDIR); \
	if [ '$(IOS)' = '1' ]; then \
		ldid -S $(WORKINGDIR)/AngelAuraAmethyst.app || exit 1; \
		ldid -S$(SOURCEDIR)/entitlements.trollstore.xml $(WORKINGDIR)/AngelAuraAmethyst.app/AngelAuraAmethyst || exit 1; \
		sudo mv $(WORKINGDIR)/*.dylib $(PREFIX)Applications/AngelAuraAmethyst.app/Frameworks/ || exit 1; \
		sudo mv $(WORKINGDIR)/AngelAuraAmethyst.app/AngelAuraAmethyst $(PREFIX)Applications/AngelAuraAmethyst.app/AngelAuraAmethyst || exit 1; \
		sudo mv $(SOURCEDIR)/JavaApp/build/*.jar $(PREFIX)Applications/AngelAuraAmethyst.app/libs/ || exit 1; \
		cd $(PREFIX)Applications/AngelAuraAmethyst.app/Frameworks || exit 1; \
		sudo chown -R 501:501 $(PREFIX)Applications/AngelAuraAmethyst.app/* || exit 1; \
	elif [ '$(IOS)' = '0' ] && [ '$(DETECTPLAT)' = 'Darwin' ]; then \
		if [ '$(PLATFORM)' != '2' ] || [ '$(TEAMID)' = '-1' ] || [ '$(SIGNING_TEAMID)' = '-1' ] || [ '$(PROVISIONING)' = '-1' ]; then \
			echo 'Configuration not supported for deploy recipe.'; \
		else \
			$(call METHOD_PACKAGE); \
			if [ '$(SLIMMED_ONLY)' = '0' ]; then \
				open $(OUTPUTDIR)/net.kdt.pojavlauncher-$(VERSION)-$(PLATFORM_NAME).ipa; \
			else \
				open $(OUTPUTDIR)/net.kdt.pojavlauncher.slimmed-$(VERSION)-$(PLATFORM_NAME).ipa; \
			fi; \
		fi; \
	else \
		echo 'Device not supported for deploy recipe.'; \
	fi
	echo '[Amethyst v$(VERSION)] deploy - end'

package: payload
	echo '[Amethyst v$(VERSION)] package - start'
	if [ '$(TEAMID)' != '-1' ] && [ '$(SIGNING_TEAMID)' != '-1' ] && [ -f '$(PROVISIONING)' ] && [ '$(DETECTPLAT)' = 'Darwin' ]; then \
		printf '<?xml version="1.0" encoding="UTF-8"?>\n<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">\n<plist version="1.0">\n<dict>\n	<key>application-identifier</key>\n	<string>$(TEAMID).com.thenullastris.zenithlauncher</string>\n	<key>com.apple.developer.team-identifier</key>\n	<string>$(TEAMID)</string>\n	<key>get-task-allow</key>\n	<true/>\n	<key>keychain-access-groups</key>\n	<array>\n	<string>$(TEAMID).*</string>\n	<string>com.apple.token</string>\n	</array>\n</dict>\n</plist>' > entitlements.codesign.xml; \
		$(MAKE) codesign; \
		rm -rf entitlements.codesign.xml; \
	else \
		echo 'Skipped codesigning. If not intentional, check your variables.'; \
	fi
	cd $(OUTPUTDIR); \
	$(call METHOD_PACKAGE); \
	zip --symlinks -r $(OUTPUTDIR)/java_runtimes.zip java_runtimes; \
	echo '[Amethyst v$(VERSION)] package - end'
	
dsym: payload
	echo '[Amethyst v$(VERSION)] dsym - start'
	dsymutil --arch arm64 $(OUTPUTDIR)/Payload/AngelAuraAmethyst.app/AngelAuraAmethyst; \
	rm -rf $(OUTPUTDIR)/AngelAuraAmethyst.dSYM; \
	mv $(OUTPUTDIR)/Payload/AngelAuraAmethyst.app/AngelAuraAmethyst.dSYM $(OUTPUTDIR)/AngelAuraAmethyst.dSYM
	echo '[Amethyst v$(VERSION)] dsym - end'
	
codesign:
	echo '[Amethyst v$(VERSION)] codesign - start'
	cp '$(PROVISIONING)' $(OUTPUTDIR)/Payload/AngelAuraAmethyst.app/embedded.mobileprovision
	$(call METHOD_MACHO,$(OUTPUTDIR)/Payload/AngelAuraAmethyst.app,$(call METHOD_CODESIGN,$(SIGNING_TEAMID),$$file))
	$(call METHOD_MACHO,$(OUTPUTDIR)/java_runtimes,$(call METHOD_CODESIGN,$(SIGNING_TEAMID),$$file))
	echo '[Amethyst v$(VERSION)] codesign - end'

clean:
	echo '[Amethyst v$(VERSION)] clean - start'
	rm -rf $(WORKINGDIR)
	rm -rf JavaApp/build
	rm -rf $(OUTPUTDIR)
	echo '[Amethyst v$(VERSION)] clean - end'

		

.PHONY: all clean check native java jre package dsym deploy help dep_mg dep_jna dep_sdl3 dep_libffi dep_lwjgl343
