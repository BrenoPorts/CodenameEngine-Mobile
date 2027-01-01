#!/usr/bin/env bash
set -e

LIME_PATH="${1:-$(haxelib libpath lime)}"
BINDINGS="$LIME_PATH/project/src/bindings/opengl/OpenGLBindings.cpp"
[ -f "$BINDINGS" ] || BINDINGS="$LIME_PATH/project/src/graphics/opengl/OpenGLBindings.cpp"
BUILD_XML="$LIME_PATH/project/Build.xml"
SDL_SYSTEM="$LIME_PATH/project/src/backend/sdl/SDLSystem.cpp"
JNI_SOURCE="$LIME_PATH/project/src/system/JNI.cpp"
APPLE_SYSTEM="$LIME_PATH/project/src/system/System.mm"
SYSTEM_SOURCE="$LIME_PATH/project/src/system/System.cpp"
SDL_WINDOW="$LIME_PATH/project/src/backend/sdl/SDLWindow.cpp"

for file in "$BINDINGS" "$BUILD_XML"; do
	if [ ! -f "$file" ]; then
		echo "$file was not found."
		exit 1
	fi
done

if grep -q "LIME_MOBILE_CLEAR_DEPTH_PATCH" "$BINDINGS"; then
	echo "OpenGLBindings.cpp is already patched."
else
	perl -0pi -e 's/((?:lime_gl_clear_depth|HL_NAME\s*\(hl_gl_clear_depth\))\s*\(float depth\)\s*\{\n)([ \t]*)glClearDepth ?\(depth\);/$1#ifdef LIME_OPENGL_GL\n$2glClearDepth (depth);\n#else\n$2glClearDepthf (depth);\n#endif/g' "$BINDINGS"
	printf '\n#define LIME_MOBILE_CLEAR_DEPTH_PATCH\n' >> "$BINDINGS"
	echo "Patched OpenGLBindings.cpp for OpenGL ES."
fi

ALMALLOC="$LIME_PATH/project/lib/custom/openal/common/almalloc.cpp"
if [ -f "$ALMALLOC" ]; then
	if grep -q "TARGET_OS_IPHONE" "$ALMALLOC"; then
		echo "almalloc.cpp is already patched."
	else
		perl -pi -e 's/^#if defined\(MAC_OS_X_VERSION_MIN_REQUIRED\) && MAC_OS_X_VERSION_MIN_REQUIRED < 101300/#include <TargetConditionals.h>\n#if !TARGET_OS_IPHONE && defined(MAC_OS_X_VERSION_MIN_REQUIRED) && MAC_OS_X_VERSION_MIN_REQUIRED < 101300/' "$ALMALLOC"
		if grep -q "TARGET_OS_IPHONE" "$ALMALLOC"; then
			echo "Patched almalloc.cpp to skip the macOS allocator on iOS."
		else
			echo "Could not patch almalloc.cpp."
			exit 1
		fi
	fi
fi

OPENAL_CONFIG="$LIME_PATH/project/lib/custom/openal/include/config.h"
if [ -f "$OPENAL_CONFIG" ] && grep -q "HAVE_PROC_PIDPATH" "$OPENAL_CONFIG"; then
	if grep -q "LIME_MOBILE_PROC_PIDPATH_PATCH" "$OPENAL_CONFIG"; then
		echo "OpenAL config.h is already patched."
	else
		perl -0pi -e 's/#if defined\(__APPLE__\)\n#define HAVE_PROC_PIDPATH\n#endif/#if defined(__APPLE__)\n#include <TargetConditionals.h>\n#if !TARGET_OS_IPHONE\n#define HAVE_PROC_PIDPATH\n#endif\n#endif\n#define LIME_MOBILE_PROC_PIDPATH_PATCH/' "$OPENAL_CONFIG"
		if grep -q "LIME_MOBILE_PROC_PIDPATH_PATCH" "$OPENAL_CONFIG"; then
			echo "Patched OpenAL config.h to skip proc_pidpath on iOS."
		else
			echo "Could not patch OpenAL config.h."
			exit 1
		fi
	fi
fi

IOS_MAKEFILE="$LIME_PATH/templates/ios/template/{{app.file}}/haxe/makefile"
if [ -f "$IOS_MAKEFILE" ] && grep -q "::CPP_BUILD_LIBRARY::\|::CPP_CACHE_WORKAROUND::" "$IOS_MAKEFILE"; then
	perl -pi -e 's/::CPP_CACHE_WORKAROUND::\s*//g; s/::CPP_BUILD_LIBRARY::/hxcpp/g' "$IOS_MAKEFILE"
	echo "Patched the iOS makefile template build library."
fi

if grep -q "LIME_MOBILE_TEX_LEVEL_PATCH" "$BINDINGS"; then
	echo "OpenGLBindings.cpp texture level queries are already patched."
else
	perl -pi -e 's/^([ \t]*)(glGetTexLevelParameter[fi]v\s*\(.*\);[ \t]*)$/$1#ifdef LIME_OPENGL_GL\n$1$2\n$1#endif/' "$BINDINGS"
	printf '\n#define LIME_MOBILE_TEX_LEVEL_PATCH\n' >> "$BINDINGS"
	echo "Patched OpenGLBindings.cpp texture level queries for OpenGL ES."
fi

if grep -q '<set name="LIME_IMGUI" value="1" if="LIME_SDL" unless="android || ios || tvos || linux" />' "$BUILD_XML"; then
	echo "Build.xml is already patched."
else
	perl -pi -e 's|<set name="LIME_IMGUI" value="1" if="LIME_SDL" />|<set name="LIME_IMGUI" value="1" if="LIME_SDL" unless="android \|\| ios \|\| tvos \|\| linux" />|' "$BUILD_XML"
	if ! grep -q 'unless="android || ios || tvos || linux"' "$BUILD_XML"; then
		echo "Could not disable ImGui for mobile and the Linux host in Build.xml."
		exit 1
	fi
	echo "Disabled ImGui for mobile and the Linux host in Build.xml."
fi

if [ -f "$SDL_SYSTEM" ] && [ -f "$JNI_SOURCE" ] && grep -q "JNI::GetEnv ()" "$JNI_SOURCE"; then
	if grep -q "LIME_MOBILE_JNI_ENV_PATCH" "$SDL_SYSTEM"; then
		echo "SDLSystem.cpp is already patched."
	elif grep -q "JNI::GetEnv ()" "$SDL_SYSTEM"; then
		perl -0pi -e 's/([ \t]*)void \*JNI::GetEnv \(\) \{.*?\n\1\}\n/$1#ifndef ANDROID\n$1void *JNI::GetEnv () {\n\n$1\treturn 0;\n\n$1}\n$1#endif\n/s' "$SDL_SYSTEM"
		if [ "$(grep -c "JNI::GetEnv ()" "$SDL_SYSTEM")" != "1" ] || ! grep -q "#ifndef ANDROID" "$SDL_SYSTEM"; then
			echo "Could not remove the duplicated JNI::GetEnv from SDLSystem.cpp."
			exit 1
		fi
		printf '\n// LIME_MOBILE_JNI_ENV_PATCH\n' >> "$SDL_SYSTEM"
		echo "Removed the duplicated JNI::GetEnv from SDLSystem.cpp on Android."
	fi
fi

if [ -f "$APPLE_SYSTEM" ]; then
	if grep -q "LIME_MOBILE_APPLE_STRINGS_PATCH" "$APPLE_SYSTEM"; then
		echo "System.mm is already patched."
	else
		perl -pi -e 's/return systemInfo\.machine;/return strdup (systemInfo.machine);/; s/return \[\[\[UIDevice currentDevice\] systemVersion\] UTF8String\];/return strdup ([[[UIDevice currentDevice] systemVersion] UTF8String]);/' "$APPLE_SYSTEM"
		if ! grep -q "#include <string.h>" "$APPLE_SYSTEM"; then
			perl -0pi -e 's/(#include <system\/System.h>)/#include <string.h>\n$1/' "$APPLE_SYSTEM"
		fi
		if grep -q "return systemInfo.machine;" "$APPLE_SYSTEM" || grep -q "return \[\[\[UIDevice currentDevice\] systemVersion\] UTF8String\];" "$APPLE_SYSTEM"; then
			echo "Could not patch the returned strings in System.mm."
			exit 1
		fi
		printf '\n// LIME_MOBILE_APPLE_STRINGS_PATCH\n' >> "$APPLE_SYSTEM"
		echo "Patched System.mm to return heap copies of the device strings."
	fi
fi

if [ -f "$SYSTEM_SOURCE" ]; then
	if grep -q "LIME_MOBILE_SYSTEM_STRINGS_PATCH" "$SYSTEM_SOURCE"; then
		echo "System.cpp is already patched."
	else
		perl -0pi -e 's/return \(char \*\)\s*SDL_GetPlatform\s*\(\);/return duplicateString(SDL_GetPlatform());/; s/result = SDL_GetAndroidExternalStoragePath\s*\(\);/result = duplicateString(SDL_GetAndroidExternalStoragePath());/; s/SDL_strdup\s*\((SDL_GetUserFolder|SDL_GetBasePath)\s*\(/duplicateString($1(/g; s/(namespace lime\s*\{\n)/$1\tstatic char *duplicateString(const char *value)\n\t{\n\t\treturn value ? SDL_strdup(value) : NULL;\n\t}\n\n/' "$SYSTEM_SOURCE"
		if grep -q "return (char \*)SDL_GetPlatform\|result = SDL_GetAndroidExternalStoragePath" "$SYSTEM_SOURCE" || ! grep -q "static char \*duplicateString" "$SYSTEM_SOURCE"; then
			echo "Could not patch the returned strings in System.cpp."
			exit 1
		fi
		printf '\n#define LIME_MOBILE_SYSTEM_STRINGS_PATCH\n' >> "$SYSTEM_SOURCE"
		echo "Patched System.cpp to return heap copies of the SDL strings."
	fi
fi

if [ -f "$SDL_WINDOW" ] && grep -q "PFNGLGETSTRINGPROC" "$SDL_WINDOW"; then
	if grep -q "LIME_MOBILE_GETSTRING_PATCH" "$SDL_WINDOW"; then
		echo "SDLWindow.cpp already declares PFNGLGETSTRINGPROC for iOS."
	else
		perl -0pi -e 's/(#include "bindings\/opengl\/OpenGLBindings\.h"\n)/$1\n#if defined(IPHONE)\ntypedef const GLubyte *(*PFNGLGETSTRINGPROC)(GLenum name);\n#endif\n\n/' "$SDL_WINDOW"
		if ! grep -q "typedef const GLubyte \*(\*PFNGLGETSTRINGPROC)" "$SDL_WINDOW"; then
			echo "Could not declare PFNGLGETSTRINGPROC in SDLWindow.cpp."
			exit 1
		fi
		printf '\n#define LIME_MOBILE_GETSTRING_PATCH\n' >> "$SDL_WINDOW"
		echo "Declared PFNGLGETSTRINGPROC in SDLWindow.cpp for iOS."
	fi
fi

if [ -f "$SDL_WINDOW" ] && grep -q "glDisable(GL_FRAMEBUFFER_SRGB);" "$SDL_WINDOW"; then
	if grep -q "LIME_MOBILE_SRGB_PATCH" "$SDL_WINDOW"; then
		echo "SDLWindow.cpp is already patched."
	else
		perl -0pi -e 's/([ \t]*)glDisable\(GL_FRAMEBUFFER_SRGB\);/#ifdef GL_FRAMEBUFFER_SRGB\n$1glDisable(GL_FRAMEBUFFER_SRGB);\n#endif/g' "$SDL_WINDOW"
		if ! grep -q "#ifdef GL_FRAMEBUFFER_SRGB" "$SDL_WINDOW"; then
			echo "Could not guard GL_FRAMEBUFFER_SRGB in SDLWindow.cpp."
			exit 1
		fi
		printf '\n// LIME_MOBILE_SRGB_PATCH\n' >> "$SDL_WINDOW"
		echo "Guarded GL_FRAMEBUFFER_SRGB in SDLWindow.cpp for OpenGL ES."
	fi
fi

OPENFL_PATH="${2:-$(haxelib libpath openfl 2>/dev/null || true)}"
CONTEXT3D="$OPENFL_PATH/src/openfl/display3D/Context3D.hx"
if [ -n "$OPENFL_PATH" ] && [ -f "$CONTEXT3D" ] && grep -q 'bgraExtension:Dynamic = bgraExtension = ' "$CONTEXT3D"; then
	perl -pi -e 's/bgraExtension:Dynamic = bgraExtension = /bgraExtension:Dynamic = /' "$CONTEXT3D"
	if grep -q 'bgraExtension:Dynamic = bgraExtension = ' "$CONTEXT3D"; then
		echo "Could not fix the BGRA extension lookup in Context3D.hx."
		exit 1
	fi
	echo "Fixed the BGRA extension lookup in OpenFL Context3D.hx for mobile."
fi

LIME_GAMEPAD="$LIME_PATH/src/lime/ui/Gamepad.hx"
HAPTICS_PATH="${3:-$(haxelib libpath extension-haptics 2>/dev/null || true)}"
HAPTIC_GAMEPAD="$HAPTICS_PATH/extension/haptics/HapticGamepad.hx"
HAPTIC_BUILD="$HAPTICS_PATH/project/haptic-ios/Build.xml"
if [ -n "$HAPTICS_PATH" ] && [ -f "$HAPTIC_GAMEPAD" ] && ! grep -q "function hasRumble" "$LIME_GAMEPAD" && grep -q "hasRumble()" "$HAPTIC_GAMEPAD"; then
	perl -0pi -e 's/ \&\& gamepad\.hasRumble\(\)//g; s/ \|\| !gamepad\.hasRumble\(\)//g; s/ \|\| !gamepad\.hasRumbleTriggers\(\)//g; s/if \(gamepad\.rumble\(lo, hi, ms\)\)\s*played = true;/gamepad.rumble(lo, hi, ms);\n\t\t\tplayed = true;/; s/if \(gamepad\.rumbleTriggers\([^;]*played = true;/played = false;/' "$HAPTIC_GAMEPAD"
	if grep -q "hasRumble\|rumbleTriggers\|if (gamepad.rumble" "$HAPTIC_GAMEPAD"; then
		echo "Could not adapt HapticGamepad.hx to this version of Lime."
		exit 1
	fi
	echo "Adapted HapticGamepad.hx to the gamepad rumble of cne-lime."
fi

if [ -n "$HAPTICS_PATH" ] && [ -f "$HAPTIC_BUILD" ] && ! grep -q "fobjc-arc" "$HAPTIC_BUILD"; then
	perl -0pi -e 's/(<files id="haptic">\s*\n)/$1\t\t<compilerflag value="-fobjc-arc" \/>\n/' "$HAPTIC_BUILD"
	if ! grep -q "fobjc-arc" "$HAPTIC_BUILD"; then
		echo "Could not enable ARC for the iOS haptics."
		exit 1
	fi
	echo "Enabled ARC for the iOS haptics."
fi
