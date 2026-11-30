# Aero on Apple Silicon

**Windows 7 and Windows Vista with working Aero glass on an M-series Mac**

![Windows 7 Enterprise with a Windows Experience Index of 6.0, next to About This Mac showing an Apple M4 Pro](media/hero-win7-wei.jpg)



![Windows Vista Ultimate with Aero glass and a Windows Experience Index of 5.2, next to About This Mac showing an Apple M4 Pro](media/hero-vista-wei.jpg)

*The same on Windows Vista Ultimate SP2: Aero glass, sidebar gadgets*

This is a patched QEMU that emulates VMware's virtual 3D graphics card. Windows loads VMware's own display driver and thinks it has real hardware. QEMU translates the Direct3D commands to Vulkan with [DXVK](https://github.com/doitsujin/dxvk), and [MoltenVK](https://github.com/KhronosGroup/MoltenVK) runs them on Metal.

The x86 CPU is still emulated (QEMU TCG), because Apple Silicon cannot virtualize x86. So CPU-heavy work is slower than a real PC. The graphics, though, genuinely run on your Mac's GPU.

## What works

- **Aero glass, Flip 3D and transparency** in Windows 7 and Vista, in full colour, with no garbled window borders.
- **Windows shows your Mac's GPU name** (for example "Apple M4 Pro") in Device Manager and dxdiag. That name is a label our setup writes; the rendering really does happen on the Mac GPU.
- **The Windows Experience Index (WinSAT) assessment completes.** Windows 7: 6.0 for both Aero desktop performance and 3D gaming graphics (base 6.0). Windows Vista: 5.9 for both (base 5.2, held down by the emulated processor).
- **Resizing works like VMware Tools, without VMware Tools.** Windows switches to the exact size of the Mac window, full screen included, and the picture stays sharp on a Retina display.
- **Windows Media Center runs full screen** (menus, photo slideshows and HD video), and audio plays at the correct speed.
- **Copy and paste between the Mac and Windows** (clipboard sharing through SPICE).
- **DirectX 11 (Feature Level 11_0) & WDDM 2.0 (`vgpu=11`)** on Windows 10 / 11 / Server 2022 with VMware Tools 13.x (`vm3dmp.sys` 9.17.x) + DXVK D3D11/DXGI on MoltenVK.
- **High-throughput networking (10×–72× faster on default `e1000` + SLIRP)** via end-to-end SLIRP backpressure and virtual interrupt moderation capping (up to ~647 MB/s push / ~752 MB/s HTTP pull without changing guest NIC drivers).
- **Optional High-Performance HVDBT QEMU backend (`--hvdbt` / `HVDBT=1`)** tracking [`AotianNeo/VirtualIntelMacOnAppleSilicon`](https://github.com/AotianNeo/VirtualIntelMacOnAppleSilicon) (`main` & `aero-svga3d` branches synced at `21bfcfeb` / code `07f59149`; Apple Silicon HVF + EL1 bare-metal Monitor + x86-64→ARM64 DBT) for near-native x86-64 guest CPU performance, native Metal presentation, and out-of-the-box official VMware Tools on Apple M1–M5:
  - **M5 Pro CPU & Browser Benchmarks (`HVDBT=1`, zero-config default-ON `FAST_FLAGS` + persistent `~/.cache/hvdbt/default.aot`)**: 7-Zip 26.06 16T **`132,350 MIPS`** (`83.4%` native ARM64 / `+29.1%` vs Rosetta 2 with `ROSETTA_ADVERTISE_AVX=1`), Geekbench 7.1.0 Pro AVX2 **SC `1,702–1,723+` / MC `14,411+`** (`+12%–20%` vs Rosetta 2), **`0`** user-mode VEX/AVX2/PT-store fallbacks (`29,845 → 0`), Speedometer 3.0 **`13.4`** (`0` cache resets), lockless EL1-to-EL1 Fast-IPI (`HC_IRQ` `114×` faster, `21.75 s → 0.19 s`), static 8-insn lookahead adaptive TCG fallback + privilege circuit-breaker, and automatic M4/M5 `USDOT` + M1–M3 `SDOT` ISA compatibility.
  - **Direct-Mapped BAR1 GART, Cross-API Metal GPU Blit, 120 Hz ProMotion & Zero-Flicker `IOSurface` Zero-Copy**: Direct-mapped BAR1 coherent GART speeds up 4K map/unmap **`165×–660×`** (`4.81M → 0` MMIO exits); cross-API `D3D11 ↔ D3D9` Metal GPU-to-GPU blit eliminates Win7 Aero + Supermium CPU readback (**4K rendering `8.16×–12.71×` faster**, 1080p60 drops **`16.5% → 0.42%`**, `DX_PRESENTBLT` alpha preserving Aero Glass titlebars); 4-slot GPU-pinned `IOSurface` zero-copy (`80.7 µs` present, **55.1 s / 3,305 consecutive Win2022 YouTube 1080p60 frames with 0 drops**); automatic ProMotion **120 Hz** passthrough (`vsyncThread=FALSE` default cutting idle CPU **`119% → 0–15%`**); macOS ns `pselect` + HPET 1 ms slew (`GetTickCount64/QPC = 1.000`); 4 GiB surface budget overcommit + `>2 MiB` DXVK cache auto-rotation; and off-BQL SVGA3D Render Thread + state cache (`97.3%` Win7 FIFO off-BQL, `0x1B` & `SVGA_REG_SYNC` race-free).
  - **Out-of-the-Box Official VMware Tools (`vmtoolsd` + HGFS + `vmrun`) & 120 Hz Cocoa / SDL2 UX**: Unmodified official VMware Tools (`12.5.6` on Win7 / `13.1.10` on Win2022) work natively with `DisplayTopology_Set` arbitrary window resize, bidirectional `CopyPaste V4` UTF-8/PNG clipboard, UTC time sync, native HGFS shared folders (`\\vmware-host\Shared Folders\`), macOS `"VMware Tools"` menu bar hot controls (zero-reboot `Add Shared Folder…` / RW↔RO / Auto-Fit / Clipboard), and zero-QGA `Source/tools/vmrun` CLI. `-display cocoa` adds 120 Hz native hardware `NSCursor` (`0 px` redraws) + non-blocking `CAMetalLayer` live-resize (**`60×–76×`** faster Cocoa step, **`7.8×`** faster Win7 4K Explorer resize), bidirectional `NSPasteboard` UTF-8 + 4K image clipboard, and Finder drag-and-drop; `-display sdl` coexists cleanly with Finder `SDL_DROPFILE` → `qemu-vdagent`, debounced resize, AppKit main-thread safety, Win2022 4K TCG `VMCALL` fix, and default-ON `F_BARRIERFSYNC` (`4.91×` NTFS 4K flush).
- **Multi-core guests** (multi-threaded TCG, or HVDBT): one virtual CPU per performance core. Windows Experience Index 5.9 on an M4 Pro under TCG (processor 6.3, memory 7.9, disk 7.9), and up to 7.9 CPU under HVDBT.

## What doesn't, yet

- **Fixed in 1.3: periodic freezes / beach ball** (CPU use dropping to ~5%, then catching up). The VM window was drawn with Metal, and macOS could block QEMU's main thread for seconds waiting for a frame buffer, which stopped Windows' timers. Stock TCG builds draw with OpenGL; the longest stall during boot went from 2.8 s to 0.14 s. (On `--hvdbt`, both `-display cocoa` `CAMetalLayer + IOSurface` zero-copy [`88–161 µs`] and single-window SDL `IOSurface` zero-copy [`91.6 µs`] run asynchronously off-BQL without stalling guest timers.)
- **Big windows are slower under TCG.** Every frame is copied back from the Mac's GPU, and the cost grows with the window size; a smaller VM window is smoother. (On `--hvdbt`, `IOSurface` zero-copy and the Metal `32×16` tile-diff readback fallback cut 4K blit latency `20.6×` and reduce Win2022 DX11 4K readback to `0.00 ms/s`.) If a TCG VM ever locks up, **Force stop** it from the control screen and start it again.
- **Video in Windows Media Player can stay black in a window** while it plays fine full screen. Under investigation.
- **CPU-heavy things are slow under TCG**, because x86 is emulated. 3DMark06 runs at roughly 9–27 fps under TCG, where QEMU's command processing is the bottleneck. (On `--hvdbt`, SVGA3D state caching, the dedicated render thread, and HVF binary translation remove both bottlenecks.)
- **3DMark06 can still fail** with `D3DERR_DEVICELOST` in some runs.
- **DirectX 10/11 (`vgpu=11`)** is now supported for WDDM 2.0 guests (Windows 10/11/Server 2022) when `libdxvk_d3d11.0.dylib` + `libdxvk_dxgi.0.dylib` are built (`build/build-from-source.sh`); Windows 7/Vista continue to default to `vgpu=9` (D3D9).
- **The first boot and the welcome screen can be slow to draw under TCG.** The Windows 7 login wallpaper is decoded on the emulated CPU; a plain-colour desktop background (or building with `--hvdbt`) avoids it.
- Tested with Windows 7 SP1 x64, Vista SP2 x64, Windows Server 2022 x64 (`vgpu=11` WDDM 2.0 / D3D11 FL 11_0), and Windows 11 25H2 PE (`vgpu=11` WDDM 2.0 / D3D11 FL 11_0).

## How it got here

Screenshots from the actual work, in order. Every one of these was a real state of the project.

| | |
|---|---|
| ![Vista drawing only part of the screen](media/01-vista-partial.jpg) **1. Half a desktop.** Early Vista boot: the top of the screen composites, the rest is black. | ![A solid red screen](media/02-red-screen.jpg) **2. Solid red.** Windows 7 with 3D "working". The desktop is there, it is just entirely one colour. |
| ![The Windows 7 desktop rendered in greyscale](media/03-greyscale.jpg) **3. Greyscale.** Aero composites correctly, in black and white. This one took days: a never-executed shadow-sampling branch in the shader made Metal treat every texture as a depth texture. | ![Windows event log showing winsat.exe crashing in vm3dum64.dll](media/04-winsat-crash.jpg) **4. Crashes.** WinSAT killed the display driver: VMware's user-mode driver calls the hypervisor backdoor from ring 3, and QEMU refused it. |
| ![Aero window frames drawn with dark, broken edges](media/05-broken-window-frames.jpg) **5. Broken glass.** Colour works, but every window frame is dark and blocky whenever a 3D app is open. | ![WinSAT Direct3D assessment printing real frame rates](media/06-winsat-d3d.jpg) **6. Real numbers.** The Direct3D assessment runs to completion: 835 F/s batch, 903 F/s alpha blend. |
| ![Windows Photo Viewer with correct Aero glass](media/07-aero-colour.jpg) **7. Correct glass.** Full colour, proper transparency, clean frames around a D3D application. | ![The guest tools setup script running in Windows](media/08-guest-setup.jpg) **8. One-step guest setup.** Driver, resize agent, watchdog fix and GPU name, without VMware Tools. |
| ![The Windows 7 Aero desktop with Start menu and Task Manager](media/win7-aero.jpg) **9. Normal.** Aero glass, DWM running, and it just behaves like Windows. | ![3DMark06 failing with D3DERR_DEVICELOST](media/09-3dmark06-device-lost.jpg) **10. Still open.** 3DMark06 runs, but slowly, and can still die with `D3DERR_DEVICELOST`. Help welcome. |

## How to run Windows 7 with Aero Glass on M1/M2/M3/M4 Macs

**You need:** an Apple Silicon Mac, [Homebrew](https://brew.sh), about 40 GB of free disk space, and your own Windows 7 or Vista installation ISO.

```bash
git clone https://github.com/The-Sequence/aero-on-apple-silicon.git
```

Then open the folder and **double-click `START HERE.command`**. That is the whole thing. It opens a control screen in the Terminal, in the style of an old DOS utility, with mouse support. Everything happens from there, and it always knows where you left off:

1. **Tools.** Downloads the runtime (about 8 MB), VMware's display driver (from VMware's own server, about 120 MB) and the clipboard components (about 10 MB), and builds the guest tools disc. Each is downloaded once.
2. **Install Windows.** Pick Windows 7 or Vista, the disk size (30 GB minimum), cores and memory, then drag your ISO into the window. The VM window opens, and the control screen shows each step of the install with what to do right now.
3. **Drivers and tools.** The VM starts with the **AEROTOOLS** disc in its CD drive. In Windows, open the disc and run `SETUP.CMD`. When the VM window resizes itself, the graphics driver is running. Let SETUP run **WinSAT** when it offers to (Windows only turns Aero on after rating the new driver), then restart Windows once and shut it down.
4. **Checks.** Windows reports back whether Aero, sound and internet work, and you drag the VM window's corner to confirm resizing.
5. **Ready.** A launcher appears on your Desktop that opens the control screen and starts the VM.

**While a VM runs,** the control screen is also its dashboard and remote control:

- **Live gauges** for the VM's CPU, the virtual graphics card, the Mac's GPU, network and memory, plus a **live log** view.
- **Ctrl+Alt+Del** (on the menu bar), Task Manager, the Windows key, Alt+Tab, inserting and ejecting discs, screenshots to your Desktop, pause, shut down, restart and force stop.
- **Settings:** cores, memory, growing the disk, sound device, network card and clipboard. Also **snapshots**, and removing VMs and downloads. Every removal asks first and never touches anything outside the project and its download cache.
- Keyboard: the highlighted letter of any menu or button activates it; F10 opens the menus.

You never need a second Terminal window. VMs run in the background, the VM window's close button is disabled so an install can't be cut off by accident, and your Mac is kept awake while a VM runs. If the control screen can't run in your Terminal, it falls back to a plain step-by-step wizard (`./START\ HERE.command --plain` forces it).

## Upgrading to the newest version

Your VMs, settings and downloads are kept; only the project's scripts change.

1. **Shut down any running VM** from Windows' Start menu.
2. **Get the new version:**
   - If you used `git clone`: open Terminal in the project folder and run `git pull`.
   - If you downloaded a zip: download the new one from the [releases page](https://github.com/The-Sequence/aero-on-apple-silicon/releases), unzip it, and move your `vms` folder (and any `*.conf` files in it) into the new folder.
3. **Open `START HERE.command`.** It updates the tools and rebuilds the guest tools disc automatically; nothing is downloaded twice.
4. **Start your VM.** The first time, it offers the faster settings for older VMs (more CPU cores and memory) — choose *Apply and start*.
5. **Optional, for a much faster disk (AHCI):** with the VM running, use *Machine → Insert guest tools disc*, open the disc in Windows and run `SETUP.CMD` once. Shut down, then in *Settings* choose *Disk controller: AHCI*. If Windows ever fails to start after this, switch it back to IDE in Settings.
6. **Optional:** in Windows, open *Control Panel → Performance Information and Tools → Re-run the assessment* so the score reflects the new speed. Do it once Windows has finished starting up; the first boot after an upgrade is busy.

New VMs created after upgrading get all of this automatically.

## Accelerating 3D Graphics in Windows Guest VMs on macOS

This project accelerates the guest's D3D9 graphics by translating VMware SVGA3D commands through DXVK and MoltenVK to Metal on the Mac GPU. It does not accelerate the x86 guest CPU: QEMU TCG still emulates that CPU on Apple Silicon. For the rendering architecture, measured bottlenecks and individual compatibility fixes, see [TECHNICAL.md](TECHNICAL.md).

For the best current performance, use one CPU core per Mac performance core (the default for new VMs), the AHCI disk, and a moderate window size. Aero, older D3D9 applications and older games benefit most; DirectX 10 and 11 are not supported yet.

## Troubleshooting QEMU Windows Guest VM GPU Performance

- **Do not install VMware Tools in the guest.** It makes the login screen crawl. `SETUP.CMD` installs only what is needed: the display driver, clipboard sharing, the resize and status helper, and two registry fixes.
- **Already have a VM from an older version?** Pull the latest version and open START HERE. The first time you start an older VM, it offers the faster settings (more cores and memory) in one click. For the faster AHCI disk: insert the guest tools disc (Machine menu), run the new `SETUP.CMD` once, shut down, then pick *Disk controller: AHCI* in Settings.
- **Use your Mac's performance cores.** New VMs get one virtual CPU per performance core (8 on an M4 Pro) and 6 GB of RAM. Going from 4 to 8 cores measured +73–84% in WinSAT's multi-core tests; the Windows Experience Index went from 5.4 to 5.9 with the processor at 6.3. Change it any time in Settings.
- **Fast disk (AHCI).** New VMs use Windows' built-in AHCI disk controller, which is much faster than the old IDE one. For a VM created before this, run the new `SETUP.CMD` from the tools disc once, shut down, then pick *Disk controller: AHCI* in Settings.
- **Use a lower resolution.** The smaller the VM window (and so Windows' resolution), the smoother everything runs: every frame is copied back from the Mac's GPU, and that cost grows with the pixel count. Something like 1280×800 is far less choppy than full screen on a big display. Just resize the VM window; Windows follows it.
- **If the VM freezes** and doesn't recover within a minute, open the control screen (or the Desktop launcher) and use **Force stop**, then start it again. Windows may run a quick disk check on the next boot; that is normal.
- **Nothing is downloaded twice.** Downloads are kept in `~/Library/Caches/AeroOnAppleSilicon`, checked by SHA-256, and reused even if you delete or re-clone the folder. If `VMware-tools-windows-10.3.10-12406962.iso` is already in your Downloads or on your Desktop, setup uses it. Interrupted downloads resume.

<details>
<summary>Doing it manually instead</summary>

```bash
./Setup.command                                                  # dependencies, runtime, guest-tools.iso
MODE=install ISO=/path/to/windows.iso ./Start-Windows7.command   # install Windows
MODE=setup ./Start-Windows7.command                              # boot with the tools disc, run SETUP.CMD
./Start-Windows7.command                                         # normal boot
```

`Start-Vista.command` works the same way.
</details>

### Useful knobs

| Variable | Default | What it does |
|---|---|---|
| `VM_CPUS` | 4 | vCPUs, as one socket with N cores |
| `TCG_THREAD` | `multi` | `single` is slower but safer for memory ordering |
| `MEM` | 4096 | guest RAM in MB |
| `TB_SIZE` | 1024 | TCG translation cache in MiB |
| `AUDIO_DEVICE` | `hda` (Vista: `usb`) | `hda`, `usb` or `none` |
| `HVDBT` | `0` | set to `1` to run with the HVDBT QEMU built via `build/build-from-source.sh --hvdbt` (defaults to `FAST_FLAGS` + `~/.cache/hvdbt/default.aot`, Metal `-display cocoa` or `-display sdl`, `IOSurface` ZC, render thread, and `F_BARRIERFSYNC`) |
| `VGPU_GENERATION` | `9` | `9` (D3D9 / Vista & Win7), `10`, or `11` (WDDM 2.0 + D3D11 FL `11_0` for Win10/11/Server 2022) |
| `EXPERIMENTAL_OFF` | unset | set to 1 to disable every opt-in fix, for bisecting |

Every rendering fix has its own switch, listed in [`build/run-vm.sh`](build/run-vm.sh) and explained in [TECHNICAL.md](TECHNICAL.md).

## Tested on

MacBook Pro (Mac16,8), Apple M4 Pro, 12-core CPU (8 performance + 4 efficiency), 16-core GPU, 24 GB RAM, macOS 27.2.
Guests: Windows 7 SP1 x64 and Windows Vista SP2 x64.

## How this was made

This is a joint project between me, **Kai** ([@The-Sequence](https://github.com/The-Sequence) on GitHub), and **Claude**. I'm an individual student developer who is learning, and I built this with AI help.

To be completely transparent: **Claude wrote essentially all of the code, and did the debugging and the reverse engineering.** That includes the QEMU and DXVK patches, the macOS window-system shim, and the guest agent, including working out the VMware driver's private resolution interface by disassembling it.

My part was direction and testing:

- deciding what to build and what mattered next;
- running every build on real VMs, finding what broke, and describing what I saw;
- pushing back when a "fix" didn't actually fix anything.

Both halves were needed. Several root causes started from something I noticed on screen that no log line showed.

**ChatGPT (Codex) also contributed.** During one stretch it implemented the coverage-gated present path (`VMVGA_COVERAGE_GATED_PRESENT`) and two DXVK switches (`DXVK_MVK_WAIT_IDLE_ON_RESOURCE_DESTROY`, `DXVK_FORCE_FULL_RENDER_AREA`). They are in the tree as opt-in flags, and some of the handover notes this project ran on were written for it. Credit where it is due.

If you'd like to support me as a solo developer learning this way, you can sponsor me on **[GitHub Sponsors](https://github.com/sponsors/The-Sequence)**. It genuinely helps. Thank you.

- Me: Kai, [github.com/The-Sequence](https://github.com/The-Sequence)
- This project: [github.com/The-Sequence/aero-on-apple-silicon](https://github.com/The-Sequence/aero-on-apple-silicon)

## Roadmap

- **Faster 3D**: move SVGA3D command processing onto its own thread, and cut per-frame copies.
- **Find the remaining per-command cost** that limits 3DMark (see TECHNICAL.md, "Open problems").
- **DirectX 10/11** (vGPU10) for Windows 7 games.
- **Better 3D for older Windows**, in particular improving Windows XP 3D performance.
- **The main long-term goal: Quartz Extreme / Core Image (QE/CI) acceleration for x86-64 Mac OS X guests, starting with 10.9 Mavericks.**

Help is very welcome, especially on the open problems.

## Credits

**The code in this repository was written by Claude (Anthropic).** See "How this was made" above.

None of it would exist without other people's work:

- **[QEMU](https://www.qemu.org)** and its contributors — the emulator everything is built on. The VMware SVGA II device it ships was originally written by **Andrzej Zaborowski**.
- **[qemu-vmvga](https://github.com/qemus/qemu-vmvga)** by the **qemus** project, with earlier work by **[Christopher Eric Lentocha](https://github.com/CE1CECL)** — the far more complete VMware SVGA/SVGA3D device, including its DXVK-based 3D path. This project is a macOS port of that work plus bug fixes. It is the single biggest thing this depends on.
- **[DXVK](https://github.com/doitsujin/dxvk)** by **Philip Rebohle (doitsujin)** and contributors, and its **dxbc-spirv** shader compiler — Direct3D to Vulkan translation.
- **[MoltenVK](https://github.com/KhronosGroup/MoltenVK)** — Vulkan on Metal, created by **Bill Hollings / The Brenwill Workshop** and maintained by the **Khronos Group**, together with **SPIRV-Cross**.
- **Apple** — Metal, and the Apple Silicon GPUs doing the actual rendering.
- **VMware** (now Broadcom) — the SVGA/SVGA3D interface and the Windows display driver the guest uses. Their driver is downloaded from VMware's own servers at setup time and is **not** redistributed here.
- **[SPICE](https://www.spice-space.org)** and **Red Hat's virtio-win** drivers — clipboard sharing (spice-vdagent and the virtio-serial driver), downloaded from spice-space.org at setup time.
- **[SDL](https://libsdl.org)** and sdl2-compat — the host window and input.
- **[Homebrew](https://brew.sh)** — how all the dependencies get installed.
- **OpenAI's ChatGPT / Codex** — the coverage-gated present path and two DXVK flags, as described above.
- Microsoft's **Windows** and the **VMware WDDM driver** remain their owners' property. You bring your own licensed copy.
- **UL / Futuremark's 3DMark** was used for benchmarking only.

If you think your work belongs in this list and isn't here, please open an issue and I'll fix it.

## Documentation

- **[TECHNICAL.md](TECHNICAL.md)** — the full technical write-up: architecture, every fix and its root cause, the measurements, the dead ends, and the open problems. Start there if you want to help.
- [`patches/`](patches) — the source patches, against QEMU 9.2.2 and pinned DXVK commits.
- [`build/build-from-source.sh`](build/build-from-source.sh) — build everything yourself.

## License

GPL-2.0-or-later, following QEMU and qemu-vmvga. See [LICENSE](LICENSE) and [THIRD-PARTY.md](THIRD-PARTY.md).

No Microsoft or VMware files are included in this repository. You supply your own Windows ISO, and the VMware display driver is downloaded from VMware's own servers at setup time.
