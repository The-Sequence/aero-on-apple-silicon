#!/bin/bash
#
# Build everything from source instead of using the release runtime:
#   - QEMU 9.2.2 (TCG, default) with vmvga + macOS/DX11/SDL/network patches
#     OR high-performance HVDBT QEMU 11.1.50 (--hvdbt / HVDBT=1, Apple Silicon HVF DBT)
#   - DXVK (with dxbc-spirv) for macOS, as dxvk-native dylibs (D3D9 + optional D3D11/DXGI)
#   - the WSI shim that lets DXVK talk to QEMU's SDL window
#   - the guest auto-resize agent (needs mingw-w64; optional, a prebuilt
#     copy is already in guest/QemuResAgent/)
#
# Everything lands in ../runtime, which is what the launchers use.
#
set -euo pipefail

HVDBT="${HVDBT:-0}"
BUILD_D3D11="${BUILD_D3D11:-1}"
for arg in "$@"; do
    case "$arg" in
        --hvdbt) HVDBT=1 ;;
        --no-d3d11) BUILD_D3D11=0 ;;
        --d3d11) BUILD_D3D11=1 ;;
        -h|--help)
            echo "Usage: $0 [--hvdbt] [--d3d11|--no-d3d11]"
            echo "  --hvdbt     Build high-performance HVDBT QEMU 11.1.50 tracking HVDBT_REF=aero-svga3d (requires Xcode/Swift, nasm, lld)"
            echo "  --d3d11     Also ship libdxvk_d3d11.0.dylib + libdxvk_dxgi.0.dylib for vgpu=10/11 (default)"
            echo "  --no-d3d11  Ship D3D9 only (for Vista/Win7 vgpu=9)"
            exit 0
            ;;
        *) echo "Unknown argument: $arg" >&2; exit 1 ;;
    esac
done

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="${WORK:-$ROOT/build/work}"
RUNTIME="$ROOT/runtime"
JOBS="$(sysctl -n hw.perflevel0.logicalcpu 2>/dev/null || sysctl -n hw.ncpu)"

QEMU_VER=9.2.2
QEMU_TARBALL_URL="https://download.qemu.org/qemu-$QEMU_VER.tar.xz"
HVDBT_REPO="${HVDBT_REPO:-https://github.com/AotianNeo/VirtualIntelMacOnAppleSilicon.git}"
# Track the permanent aero-svga3d branch by default; override with HVDBT_REF (or legacy HVDBT_COMMIT / HVDBT_BRANCH).
# The aero-svga3d branch no longer exists upstream; --hvdbt is experimental and untested here.
HVDBT_REF="${HVDBT_REF:-${HVDBT_COMMIT:-${HVDBT_BRANCH:-main}}}"
DXVK_REPO="https://github.com/doitsujin/dxvk.git"
DXVK_COMMIT="40e01640396d03f9fddeb697f5ee00ae893ecb75"
DXBC_SPIRV_COMMIT="bf14419e5fa7eacb817b7b632f03cb61d61bbad7"

say() { printf '\n\033[1;36m==> %s\033[0m\n' "$*"; }
die() { printf '\n\033[1;31mERROR: %s\033[0m\n' "$*" >&2; exit 1; }

command -v brew >/dev/null || die "Homebrew is required."
say "Build dependencies"
BREW_DEPS=(meson ninja pkgconf glib pixman sdl2-compat gnutls libpng jpeg-turbo
           zstd libslirp libusb spice-protocol molten-vk vulkan-loader python@3)
if [ "$BUILD_D3D11" = "1" ]; then
    BREW_DEPS+=(glslang)
fi
if [ "$HVDBT" = "1" ]; then
    BREW_DEPS+=(nasm lld)
fi
brew install "${BREW_DEPS[@]}" || true

mkdir -p "$WORK" "$RUNTIME/bin" "$RUNTIME/lib" "$RUNTIME/share/qemu"

# ----------------------------------------------------------------- QEMU
if [ "$HVDBT" = "1" ]; then
    say "High-performance HVDBT QEMU 11.1.50 ($HVDBT_REF)"
    cd "$WORK"
    if [ ! -d "$WORK/hvdbt/.git" ]; then
        rm -rf "$WORK/hvdbt"
        git init "$WORK/hvdbt"
        git -C "$WORK/hvdbt" remote add origin "$HVDBT_REPO"
    else
        git -C "$WORK/hvdbt" remote set-url origin "$HVDBT_REPO"
    fi
    (
        cd "$WORK/hvdbt"
        if git fetch --depth 1 origin "$HVDBT_REF"; then
            git checkout --detach FETCH_HEAD
        else
            git fetch origin aero-svga3d
            git checkout --detach "$HVDBT_REF"
        fi
    )
    say "Building HybridHypervisor engine (libEngine.a)"
    ( cd "$WORK/hvdbt" && ./Source/scripts/build-hybrid-engine Source/Build/HybridEngine --library-only )
    if [ ! -f "$WORK/hvdbt/Source/Build/qemu-aero-hvdbt/build.ninja" ]; then
        ( cd "$WORK/hvdbt" && meson setup Source/Build/qemu-aero-hvdbt Source/vendor/qemu \
            -Dhvf=disabled -Dcocoa=enabled -Dsdl=enabled -Dpixman=enabled -Dslirp=enabled \
            -Dspice_protocol=enabled -Dpvg=disabled -Dguest_agent=disabled \
            -Dwerror=false -Db_pie=false -Ddocs=disabled \
            -Dhvdbt_engine="$WORK/hvdbt/Source/Build/HybridEngine/Package" )
    fi
    ninja -C "$WORK/hvdbt/Source/Build/qemu-aero-hvdbt" -j"$JOBS" qemu-system-x86_64 qemu-img
    cp -f "$WORK/hvdbt/Source/Build/qemu-aero-hvdbt/qemu-system-x86_64" \
          "$WORK/hvdbt/Source/Build/qemu-aero-hvdbt/qemu-img" "$RUNTIME/bin/"
    cp -Rf "$WORK/hvdbt/Source/vendor/qemu/pc-bios/"* "$RUNTIME/share/qemu/" 2>/dev/null || true
    xattr -cr "$RUNTIME/bin/qemu-system-x86_64" 2>/dev/null || true
    codesign --force --sign - \
        --entitlements "$WORK/hvdbt/Source/HybridHypervisor/Engine.entitlements" \
        "$RUNTIME/bin/qemu-system-x86_64"
else
    say "QEMU $QEMU_VER"
    cd "$WORK"
    [ -f "qemu-$QEMU_VER.tar.xz" ] || curl -fL --progress-bar "$QEMU_TARBALL_URL" -o "qemu-$QEMU_VER.tar.xz"
    if [ ! -d "qemu-$QEMU_VER" ]; then
        tar xf "qemu-$QEMU_VER.tar.xz"
        say "Applying the vmvga + macOS patch"
        ( cd "qemu-$QEMU_VER" && patch -p1 < "$ROOT/patches/qemu-9.2.2-aero.patch" )
        say "Applying the shader cache patch (1.1)"
        ( cd "qemu-$QEMU_VER" && patch -p1 < "$ROOT/patches/qemu-shader-cache.patch" )
        say "Applying WDDM 2.0 + DirectX 11 (vgpu=11) + 1080p GOP cap patch"
        ( cd "qemu-$QEMU_VER" && patch -p1 < "$ROOT/patches/qemu-wddm2-dx11.patch" )
        say "Applying SDL2 single-frame present batching + SVGA dirty coalescing patch"
        ( cd "qemu-$QEMU_VER" && patch -p1 < "$ROOT/patches/qemu-sdl-present-batch.patch" )
        say "Applying sdl2-compat clipboard polling + mouse/cursor hotspot patch"
        ( cd "qemu-$QEMU_VER" && patch -p1 < "$ROOT/patches/qemu-sdl-clipboard-cursor.patch" )
        say "Applying SLIRP backpressure + e1000/e1000e interrupt moderation patch"
        ( cd "qemu-$QEMU_VER" && patch -p1 < "$ROOT/patches/qemu-slirp-e1000-perf.patch" )
        say "Applying HPET 32-bit comparator wraparound + SETVAL race patch"
        ( cd "qemu-$QEMU_VER" && patch -p1 < "$ROOT/patches/qemu-hpet-32bit-wrap.patch" )
        say "Applying QEMU 9.2.2 build fixes for the patches above"
        ( cd "qemu-$QEMU_VER" && patch -p1 < "$ROOT/patches/qemu-9.2.2-build-fixes.patch" )
    fi
    if [ ! -f "$WORK/qemu-build/build.ninja" ]; then
        mkdir -p "$WORK/qemu-build"
        ( cd "$WORK/qemu-build" && "$WORK/qemu-$QEMU_VER/configure" \
            --extra-cflags="-DQEMU_VERSION_MAJOR=9 -ffile-prefix-map=$WORK=." \
            --target-list=x86_64-softmmu \
            --enable-sdl --enable-cocoa --enable-slirp --enable-hvf --disable-werror )
    fi
    ninja -C "$WORK/qemu-build" qemu-system-x86_64 qemu-img
    cp "$WORK/qemu-build/qemu-system-x86_64" "$WORK/qemu-build/qemu-img" "$RUNTIME/bin/"
fi
# Some Homebrew setups resolve SDL2 through a non-existent opt/sdl2 prefix;
# point the binary at sdl2-compat (which provides libSDL2) and re-sign it.
if otool -L "$RUNTIME/bin/qemu-system-x86_64" | grep -q '/opt/sdl2/lib/'; then
    install_name_tool -change "$(brew --prefix)/opt/sdl2/lib/libSDL2-2.0.0.dylib" \
        "$(brew --prefix)/opt/sdl2-compat/lib/libSDL2-2.0.0.dylib" "$RUNTIME/bin/qemu-system-x86_64"
    if [ "$HVDBT" = "1" ]; then
        codesign --force -s - \
            --entitlements "$WORK/hvdbt/Source/HybridHypervisor/Engine.entitlements" \
            "$RUNTIME/bin/qemu-system-x86_64"
    else
        codesign --force -s - "$RUNTIME/bin/qemu-system-x86_64"
    fi
fi

# ----------------------------------------------------------------- DXVK
say "DXVK (macOS / dxvk-native)"
if [ ! -d "$WORK/dxvk" ]; then
    git clone --recursive "$DXVK_REPO" "$WORK/dxvk"
    ( cd "$WORK/dxvk" && git checkout "$DXVK_COMMIT" && git submodule update --init --recursive )
    ( cd "$WORK/dxvk/subprojects/dxbc-spirv" && git checkout "$DXBC_SPIRV_COMMIT" )
    say "Applying the macOS/MoltenVK patches"
    ( cd "$WORK/dxvk" && patch -p1 < "$ROOT/patches/dxvk-macos.patch" )
    say "Applying the async pipeline + pipeline cache patch (1.1)"
    ( cd "$WORK/dxvk" && patch -p1 < "$ROOT/patches/dxvk-async-pipelines.patch" )
    ( cd "$WORK/dxvk/subprojects/dxbc-spirv" && patch -p1 < "$ROOT/patches/dxbc-spirv-dref.patch" )
    ( cd "$WORK/dxvk/subprojects/libdisplay-info" && patch -p1 < "$ROOT/patches/libdisplay-info-macos.patch" ) || true
fi
if [ ! -f "$WORK/dxvk/build-native/build.ninja" ]; then
    ( cd "$WORK/dxvk" && meson setup build-native \
        --buildtype release -Dnative_sdl2=enabled -Dnative_glfw=disabled \
        -Dc_args=-I"$(brew --prefix)/include" -Dcpp_args=-I"$(brew --prefix)/include" )
fi
ninja -C "$WORK/dxvk/build-native"
cp "$WORK/dxvk/build-native/src/d3d9/libdxvk_d3d9.0.dylib" "$RUNTIME/lib/"
if [ "$BUILD_D3D11" = "1" ]; then
    cp "$WORK/dxvk/build-native/src/d3d11/libdxvk_d3d11.0.dylib" \
       "$WORK/dxvk/build-native/src/dxgi/libdxvk_dxgi.0.dylib" "$RUNTIME/lib/"
    install_name_tool -add_rpath @loader_path "$RUNTIME/lib/libdxvk_d3d11.0.dylib" 2>/dev/null || true
    install_name_tool -add_rpath @loader_path "$RUNTIME/lib/libdxvk_dxgi.0.dylib" 2>/dev/null || true
fi

# ------------------------------------------------------------- WSI shim
say "WSI shim"
clang -O2 -dynamiclib -o "$RUNTIME/lib/libvmsvga3d_wsi.dylib" \
      -install_name @rpath/libvmsvga3d_wsi.dylib \
      "$ROOT/src/wsishim/vmsvga3d_wsi_shim.c"

codesign -f -s - "$RUNTIME/lib/"*.dylib 2>/dev/null || true
if [ "$HVDBT" != "1" ]; then
    codesign -f -s - "$RUNTIME/bin/qemu-system-x86_64" 2>/dev/null || true
fi

# ------------------------------------------------------- guest agent (opt)
if command -v x86_64-w64-mingw32-gcc >/dev/null 2>&1; then
    say "Guest auto-resize agent"
    x86_64-w64-mingw32-gcc -O2 -s -Wall -mwindows -nostdlib -ffreestanding \
        -fno-tree-loop-distribute-patterns -e AgentStartup \
        -o "$ROOT/guest/QemuResAgent/qemu-res-agent.exe" \
        "$ROOT/src/guest-agent/qemu-res-agent.c" -lkernel32 -luser32 -lgcc
else
    echo "  (skipping the guest agent: mingw-w64 not installed; the prebuilt one is used)"
fi

say "Done - runtime/ is ready"
echo "Now run Setup.command to build guest-tools.iso, then the Start-*.command launchers."
