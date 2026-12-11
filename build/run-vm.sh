#!/bin/bash
#
# Shared launcher for the Windows 7 / Vista VMs.
#
# Not run directly - Start-Windows7.command and Start-Vista.command set
# GUEST and source this.
#
#   MODE=install ISO=/path/to/windows.iso   install Windows from your own ISO
#   MODE=setup                              boot with guest-tools.iso attached
#   MODE=run (default)                      boot the installed system
#   MODE=check                              same as run (used by the control screen)
#
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GUEST="${GUEST:-win7}"

QEMU="${QEMU:-$ROOT/runtime/bin/qemu-system-x86_64}"
QEMU_IMG="${QEMU_IMG:-$ROOT/runtime/bin/qemu-img}"
VM_DIR="${VM_DIR:-$ROOT/vms}"
DISK="${DISK:-$VM_DIR/$GUEST.qcow2}"
DISK_SIZE="${DISK_SIZE:-40G}"
# A bare number means gigabytes ("20" -> "20G"), never bytes.
case "$DISK_SIZE" in *[0-9]) DISK_SIZE="${DISK_SIZE}G" ;; esac
GUEST_TOOLS_ISO="${GUEST_TOOLS_ISO:-$ROOT/guest-tools.iso}"
HOST_LOG="${HOST_LOG:-$ROOT/logs/$GUEST-host.log}"
MODE="${MODE:-run}"
ISO="${ISO:-}"

# The DXVK libraries live next to the QEMU binary; the device resolves them
# through $VMVGA_LIBDIR first.
export VMVGA_LIBDIR="${VMVGA_LIBDIR:-$ROOT/runtime/lib}"
# DXVK writes <exe>_d3d9.log into the working directory unless told otherwise.
export DXVK_LOG_PATH="${DXVK_LOG_PATH:-$ROOT/logs}"
# BIOS/firmware images shipped with the runtime.
QEMU_DATA="${QEMU_DATA:-$ROOT/runtime/share/qemu}"

# Optional high-performance HVDBT accelerator (requires runtime built with
# `build/build-from-source.sh --hvdbt` from VirtualIntelMacOnAppleSilicon).
HVDBT="${HVDBT:-0}"
MEM="${MEM:-4096}"
if [ "$HVDBT" = "1" ]; then
    export LC_HVDBT="${LC_HVDBT:-1}"
    export LC_HVDBT_FAST_FLAGS="${LC_HVDBT_FAST_FLAGS:-1}"
    export LC_HVDBT_FEX="${LC_HVDBT_FEX:-0}"
    export AERO_RUNTIME_DIR="${AERO_RUNTIME_DIR:-$ROOT/runtime}"
    VM_CPUS="${VM_CPUS:-$(sysctl -n hw.perflevel0.logicalcpu 2>/dev/null || echo 8)}"
    CPU_MODEL="${CPU_MODEL:-Westmere,level=0xd,+sse4.2,+popcnt,+aes,+pclmulqdq,+vaes,+vpclmulqdq,+movbe,+xsave,+avx,+avx2,+f16c,+fma,+bmi1,+bmi2,+abm,+adx,+sha-ni,+x2apic,+invtsc,model=151,stepping=2,model-id=12th Gen Intel(R) Core(TM) i9-12900K}"
    VMVGA_DEVICE="${VMVGA_DEVICE:-vmware-svga}"
else
    VM_CPUS="${VM_CPUS:-3}"          # 1 socket x N cores (Windows client editions
                                     # only use 2 sockets). 3 balances speed against
                                     # x86-on-ARM memory-ordering crashes seen at 4.
    CPU_MODEL="${CPU_MODEL:-max}"
    VMVGA_DEVICE="${VMVGA_DEVICE:-vmvga}"
fi
TCG_THREAD="${TCG_THREAD:-multi}"  # one host thread per vCPU; =single is safer
TB_SIZE="${TB_SIZE:-2048}"       # TCG translation cache, MiB
HPET="${HPET:-on}"
VMVGA_DEBUG="${VMVGA_DEBUG:-off}"
VGPU_GENERATION="${VGPU_GENERATION:-9}"
# Vista's in-box HD Audio driver has no MSI and its HDA path is unreliable
# here, so Vista defaults to the USB audio class device instead.
if [ "$GUEST" = "vista" ]; then
    AUDIO_DEVICE="${AUDIO_DEVICE:-usb}"
else
    AUDIO_DEVICE="${AUDIO_DEVICE:-hda}"
fi
# CoreAudio's ~46 ms default is far too little for a TCG guest that stalls.
AUDIO_BUFFER_US="${AUDIO_BUFFER_US:-46440}"
AUDIO_BUFFERS="${AUDIO_BUFFERS:-8}"
HDA_MSI="${HDA_MSI:-auto}"
HDA_USE_TIMER="${HDA_USE_TIMER:-on}"
# e1000 (Intel PRO/1000): Vista and 7, 32- and 64-bit, have a driver built in.
NIC="${NIC:-e1000}"
# Clipboard sharing: virtio-serial + QEMU's vdagent (the SPICE agent in the
# guest, installed by SETUP.CMD, does the Windows side).
CLIPBOARD="${CLIPBOARD:-on}"
# The VM window's red close button pulls the plug on Windows, which can wreck
# an install. It is off; shut down from Windows or the setup screen instead.
WINDOW_CLOSE="${WINDOW_CLOSE:-off}"
# Control socket the setup screen uses (shut down, keys, discs, status).
# Kept short: macOS limits socket paths to 104 characters.
QMP_SOCK="${QMP_SOCK:-/tmp/aero-$(printf '%s' "$DISK" | md5 | cut -c1-12).sock}"

# ---------------------------------------------------------------------
# Rendering and stability fixes.  All are opt-in and independent, and all are
# on by default here because together they are what makes Aero work.  Set any
# to 0 to bisect a problem, e.g. EXPERIMENTAL_OFF=1 disables the lot.
#
#   DXVK_CHUNK_FREE_GRACE / DXVK_HOLD_EMPTY_CHUNKS
#       don't hand DXVK memory chunks back while Metal may still be using them
#   DXVK_MVK_COMPLETION_FENCE
#       release a submission's resources only once Metal reports the command
#       buffer complete, not when MoltenVK's in-buffer timeline signal fires
#   DXVK_MVK_STATIC_VERTEX_STRIDES
#       never use dynamic vertex strides (garbage-stride fetches on MoltenVK)
#   VMVGA_ARTIFACT_FULL_REPLAY + VMVGA_REPLAY_NORESET
#       replay the D3D9 state before each draw: the Aero window-border fix
#   VMVGA_X8_AS_A8, VMVGA_DMA_PARTIAL_UPLOAD, VMVGA_PRESERVE_ON_RECREATE,
#   VMVGA_CLEAR_PRESERVE, DXVK_FORCE_DEPTH_LOAD, DXVK_FORCE_COLOR_LOAD,
#   DXVK_NO_COLOR_STORE_DISCARD
#       surface/format and render-pass behaviour DWM depends on
#   VMVGA_DYNAMIC_RES
#       resizing the host window switches Windows to that exact resolution
#   VMVGA_D3D9_EXTRA_CAPS
#       report UYVY/YUY2/A8B8G8R8 when DXVK supports them
# See TECHNICAL.md for what each one fixes and how it was found.
# ---------------------------------------------------------------------
# 1.1 freeze fixes (each can be set to 0 to bisect):
#   VMVGA_SHADER_CACHE     identical re-defined guest shaders are created once
#   DXVK_ASYNC_PIPELINES   Metal pipelines compile on worker threads; a draw
#                          waits up to DXVK_ASYNC_WAIT_MS before being skipped
#   DXVK_PIPELINE_CACHE_FILE  compiled pipelines persist across boots
#   DXVK_CONFIG            caps DXVK's compiler threads so they cannot starve
#                          the emulated CPUs at login
export VMVGA_SHADER_CACHE="${VMVGA_SHADER_CACHE:-1}"
export DXVK_ASYNC_PIPELINES="${DXVK_ASYNC_PIPELINES:-1}"
export DXVK_ASYNC_WAIT_MS="${DXVK_ASYNC_WAIT_MS:-150}"
mkdir -p "$VM_DIR"
export DXVK_PIPELINE_CACHE_FILE="${DXVK_PIPELINE_CACHE_FILE:-$VM_DIR/$GUEST-pipelines.cache}"
export DXVK_CONFIG="${DXVK_CONFIG:-dxvk.numCompilerThreads = 3}"

if [ "${EXPERIMENTAL_OFF:-0}" != "1" ]; then
    export DXVK_CHUNK_FREE_GRACE="${DXVK_CHUNK_FREE_GRACE:-1}"
    export DXVK_MVK_COMPLETION_FENCE="${DXVK_MVK_COMPLETION_FENCE:-1}"
    export DXVK_MVK_STATIC_VERTEX_STRIDES="${DXVK_MVK_STATIC_VERTEX_STRIDES:-1}"
    export DXVK_HOLD_EMPTY_CHUNKS="${DXVK_HOLD_EMPTY_CHUNKS:-1}"
    export DXVK_MVK_WAIT_IDLE_ON_RESOURCE_DESTROY="${DXVK_MVK_WAIT_IDLE_ON_RESOURCE_DESTROY:-0}"
    export DXVK_FORCE_DEPTH_LOAD="${DXVK_FORCE_DEPTH_LOAD:-1}"
    export DXVK_FORCE_COLOR_LOAD="${DXVK_FORCE_COLOR_LOAD:-1}"
    export DXVK_NO_COLOR_STORE_DISCARD="${DXVK_NO_COLOR_STORE_DISCARD:-1}"
    export DXVK_FORCE_FULL_RENDER_AREA="${DXVK_FORCE_FULL_RENDER_AREA:-0}"
    export VMVGA_DMA_PARTIAL_UPLOAD="${VMVGA_DMA_PARTIAL_UPLOAD:-1}"
    export VMVGA_X8_AS_A8="${VMVGA_X8_AS_A8:-1}"
    export VMVGA_BLIT_FULL="${VMVGA_BLIT_FULL:-0}"
    export VMVGA_DYNAMIC_RES="${VMVGA_DYNAMIC_RES:-1}"
    export VMVGA_UPLOAD_FRESH_STAGING="${VMVGA_UPLOAD_FRESH_STAGING:-0}"
    export VMVGA_ARTIFACT_FULL_REPLAY="${VMVGA_ARTIFACT_FULL_REPLAY:-1}"
    export VMVGA_REPLAY_NORESET="${VMVGA_REPLAY_NORESET:-1}"
    export VMVGA_COVERAGE_GATED_PRESENT="${VMVGA_COVERAGE_GATED_PRESENT:-0}"
    export VMVGA_PRESERVE_ON_RECREATE="${VMVGA_PRESERVE_ON_RECREATE:-1}"
    export VMVGA_CLEAR_PRESERVE="${VMVGA_CLEAR_PRESERVE:-1}"
    export VMVGA_D3D9_EXTRA_CAPS="${VMVGA_D3D9_EXTRA_CAPS:-1}"
fi

if [ ! -x "$QEMU" ]; then
    echo "QEMU is missing: $QEMU"
    echo "Run Setup.command first (or build/build-from-source.sh)."
    read -r -p "Press Return to close." _ || true
    exit 1
fi

mkdir -p "$VM_DIR" "$(dirname "$HOST_LOG")"
if [ ! -f "$DISK" ]; then
    echo "Creating a $DISK_SIZE disk: $DISK"
    "$QEMU_IMG" create -f qcow2 "$DISK" "$DISK_SIZE" >/dev/null
fi

# DISK_BUS=ahci: Windows Vista/7's in-box AHCI driver (msahci), much faster than
# IDE. New VMs use it from the start. A VM installed on IDE must first have
# msahci enabled (SETUP.CMD does this), otherwise it stops with 0x7B at boot.
if [ "${DISK_BUS:-ide}" = ahci ]; then
    DISK_ARGS=( -device ahci,id=ahci0 -drive "file=$DISK,format=qcow2,if=none,id=hd0,cache=writeback"
                -device ide-hd,drive=hd0,bus=ahci0.0,bootindex=0 )
else
    DISK_ARGS=( -drive "file=$DISK,format=qcow2,if=ide" )
fi

# SDL draws the VM window with OpenGL, not Metal: Metal's -[CAMetalLayer
# nextDrawable] blocks QEMU's main thread for up to ~1 s per call when macOS
# has no free drawable (window occluded, resizing, boot), which stopped the
# emulated timers and froze Windows (measured stalls of 2.8 s -> 0.14 s).
export SDL_RENDER_DRIVER="${SDL_RENDER_DRIVER:-opengl}"

args=()
[ -d "$QEMU_DATA" ] && args+=( -L "$QEMU_DATA" )
args+=(
    -M "pc,vmport=on,hpet=$HPET"
    -accel "tcg,tb-size=$TB_SIZE,thread=$TCG_THREAD"
    -cpu "$CPU_MODEL"
    # VMware's driver checks the platform, so present VMware-consistent SMBIOS
    # values to match the VMPort + VMVGA hardware this VM exposes.
    -smbios type=1,manufacturer=VMware\,product=VMware\ Virtual\ Platform
    -smp "$VM_CPUS,sockets=1,cores=$VM_CPUS,threads=1"
    -m "$MEM"
    -rtc base=localtime
    # -display sdl is required: the 3D path presents through QEMU's SDL window.
    -display "sdl,window-close=$WINDOW_CLOSE"
    -vga none
    -device "$VMVGA_DEVICE,vgpu=$VGPU_GENERATION,debug=$VMVGA_DEBUG,vgamem_mb=${VRAM_MB:-512}"
    "${DISK_ARGS[@]}"
    -netdev user,id=net0
    -device "$NIC,netdev=net0"
    -qmp "unix:$QMP_SOCK,server=on,wait=off"
    -usb -device usb-tablet
    -name "$GUEST"
)

case "$AUDIO_DEVICE" in
  hda)
    args+=(
        -audiodev "coreaudio,id=snd0,out.buffer-length=$AUDIO_BUFFER_US,out.buffer-count=$AUDIO_BUFFERS"
        -device "intel-hda,msi=$HDA_MSI"
        # hda-output, not hda-duplex: the duplex codec wants a capture voice
        # that CoreAudio cannot create here.
        -device "hda-output,audiodev=snd0,use-timer=$HDA_USE_TIMER"
    )
    ;;
  usb)
    args+=(
        -audiodev "coreaudio,id=snd0,out.buffer-length=$AUDIO_BUFFER_US,out.buffer-count=$AUDIO_BUFFERS"
        -device "usb-audio,audiodev=snd0,multi=off"
    )
    ;;
  none) ;;
  *) echo "Unknown AUDIO_DEVICE=$AUDIO_DEVICE (hda, usb or none)" >&2; exit 1 ;;
esac

if [ "$CLIPBOARD" = on ]; then
    args+=(
        -device virtio-serial-pci
        -chardev qemu-vdagent,id=vdagent,name=vdagent,clipboard=on
        -device virtserialport,chardev=vdagent,name=com.redhat.spice.0
    )
fi

# One CD drive is always present (id cd0), so discs can be inserted and
# ejected while the VM runs.
CD_FILE=""
case "$MODE" in
  install)
    [ -n "$ISO" ] || { echo "MODE=install needs your Windows ISO: ISO=/path/to/windows.iso" >&2; exit 1; }
    [ -f "$ISO" ] || { echo "ISO not found: $ISO" >&2; exit 1; }
    CD_FILE="$ISO"
    args+=( -boot order=dc,menu=on )
    echo "Installing Windows onto $DISK"
    ;;
  setup)
    if [ -f "$GUEST_TOOLS_ISO" ]; then
        CD_FILE="$GUEST_TOOLS_ISO"
        echo "Booting with guest-tools.iso attached. In Windows, open the CD and run SETUP.CMD as Administrator."
    else
        echo "guest-tools.iso is missing - run Setup.command first. Booting without it."
    fi
    args+=( -boot order=c,menu=on )
    ;;
  run|check)
    # "check" is the control screen's name for the first boot after driver
    # setup, while it waits for Windows to report back. It is a normal boot.
    args+=( -boot order=c,menu=on )
    ;;
  *)
    echo "Unknown MODE=$MODE (use run, check, setup or install)" >&2
    exit 1
    ;;
esac

if [ -n "$CD_FILE" ]; then
    args+=( -drive "if=none,id=cd0,media=cdrom,readonly=on,file=$CD_FILE" )
else
    args+=( -drive "if=none,id=cd0,media=cdrom,readonly=on" )
fi
args+=( -device "ide-cd,drive=cd0,id=cdrom,bus=ide.1,unit=0" )

# Appended verbatim, e.g. EXTRA_QEMU_ARGS="-snapshot"
if [ -n "${EXTRA_QEMU_ARGS:-}" ]; then
    # shellcheck disable=SC2206
    args+=( $EXTRA_QEMU_ARGS )
fi

# One VM per disk: a second launch would truncate the running VM's log and
# then fail on the locked disk.
if pgrep -f -- "[q]emu-system.*file=$DISK" >/dev/null 2>&1; then
    echo "This VM is already running. Not starting a second copy."
    read -r -p "Press Return to close." _ || true
    exit 1
fi

rm -f "$QMP_SOCK"
# Keep the Mac awake while the VM runs ($$ becomes QEMU after exec).
command -v caffeinate >/dev/null 2>&1 && { caffeinate -i -m -w $$ >/dev/null 2>&1 & }
echo "Log: $HOST_LOG"
exec env DXVK_LOG_LEVEL="${DXVK_LOG_LEVEL:-info}" "$QEMU" "${args[@]}" \
    > >(tee "$HOST_LOG") 2>&1
