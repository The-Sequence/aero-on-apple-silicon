# Aero on Apple Silicon

**Windows 7 and Windows Vista with working Aero glass on M1, M2, M3 and M4 Macs.**

<p>
  <img src="media/hero-win7-wei.jpg" width="49%" alt="Windows 7 Enterprise with a Windows Experience Index of 6.0, next to About This Mac showing an Apple M4 Pro">
  <img src="media/hero-vista-wei.jpg" width="49%" alt="Windows Vista Ultimate with Aero glass and sidebar gadgets, next to About This Mac showing an Apple M4 Pro">
</p>

A patched QEMU emulates VMware's virtual 3D graphics card, so Windows loads VMware's own display driver. The Direct3D commands are translated to Vulkan by [DXVK](https://github.com/doitsujin/dxvk) and run on Metal through [MoltenVK](https://github.com/KhronosGroup/MoltenVK), so graphics render on your Mac's GPU. The x86 CPU is still emulated.

## Highlights

- **Aero glass, Flip 3D and transparency** in full colour, with clean window frames
- **Windows Experience Index:** 6.0 for graphics on Windows 7, 5.9 on Vista
- **Automatic resizing** to the Mac window, including full screen and Retina, without VMware Tools
- **Clipboard sharing**, sound and multi-core guests
- **One control screen** that installs Windows, sets up the drivers and runs your VMs

## Getting started

**You need:** an Apple Silicon Mac, [Homebrew](https://brew.sh), about 40 GB of free disk space, and your own Windows 7 or Vista ISO.

```bash
git clone https://github.com/The-Sequence/aero-on-apple-silicon.git
```

Open the folder and double-click **`START HERE.command`**. The control screen walks you through each step and remembers where you left off:

1. **Tools.** Downloads the runtime (~8 MB), VMware's display driver from VMware's server (~120 MB) and the clipboard components (~10 MB).
2. **Install Windows.** Choose Windows 7 or Vista, the disk size, cores and memory, then drag your ISO into the window.
3. **Drivers.** In Windows, open the **AEROTOOLS** disc and run `SETUP.CMD`. Let it run WinSAT when it asks, because Windows only turns Aero on after rating the driver. Then restart Windows.
4. **Checks.** Windows reports whether Aero, sound and networking work.
5. **Done.** A launcher appears on your Desktop.

While a VM runs, the control screen shows live CPU, GPU and network gauges, and gives you Ctrl+Alt+Del, discs, snapshots, screenshots and settings.

### Updating

Shut down the VM, run `git pull` in the project folder, then open `START HERE.command`. Your VMs and downloads are kept, and the guest tools disc is rebuilt automatically.

## Performance tips

- **Give the VM one vCPU per performance core**, which is the default for new VMs.
- **Use the AHCI disk controller.** For older VMs, run the latest `SETUP.CMD` once, then choose *Disk controller: AHCI* in Settings.
- **Keep the window moderate in size.** Every frame is copied back from the GPU, so 1280×800 is much smoother than full screen on a large display.
- **Don't install VMware Tools** in the guest, because it slows the login screen down badly.
- **If the VM freezes**, use **Force stop** on the control screen and start it again.

## Known limitations

- **The x86 CPU is emulated** (QEMU TCG), so CPU-heavy work is slower than on a real PC. 3DMark06 runs at roughly 9–27 fps.
- **Only Direct3D 9-class 3D works.** DirectX 10 and 11 aren't supported yet.
- **3DMark06 can fail** with `D3DERR_DEVICELOST`.
- **Video in Windows Media Player can stay black in a window**, although it plays full screen.
- **Tested only** on a MacBook Pro with an M4 Pro (macOS 27.2), with Windows 7 SP1 x64 and Vista SP2 x64. Reports from other Macs are welcome in [Issues](https://github.com/The-Sequence/aero-on-apple-silicon/issues).

<details>
<summary><b>From a red screen to working glass</b>: the project in screenshots</summary>

| | |
|---|---|
| ![Vista drawing only part of the screen](media/01-vista-partial.jpg) **1. Half a desktop.** Only the top of the screen composites. | ![A solid red screen](media/02-red-screen.jpg) **2. Solid red.** The desktop is there, in a single colour. |
| ![The Windows 7 desktop rendered in greyscale](media/03-greyscale.jpg) **3. Greyscale.** An unused shadow-sampling branch made Metal treat every texture as a depth texture. | ![winsat.exe crashing in vm3dum64.dll](media/04-winsat-crash.jpg) **4. Crashes.** VMware's driver called the hypervisor backdoor from ring 3, and QEMU refused it. |
| ![Aero window frames with dark, broken edges](media/05-broken-window-frames.jpg) **5. Broken glass.** Window frames turn dark whenever a 3D app is open. | ![WinSAT Direct3D assessment](media/06-winsat-d3d.jpg) **6. Real numbers.** The WinSAT Direct3D assessment completes. |
| ![Windows Photo Viewer with correct Aero glass](media/07-aero-colour.jpg) **7. Correct glass.** Full colour and proper transparency. | ![The Windows 7 Aero desktop](media/win7-aero.jpg) **8. Normal.** Aero and DWM running like on real hardware. |

</details>

<details>
<summary><b>Manual setup and tuning options</b></summary>

```bash
./Setup.command                                                  # dependencies, runtime, guest-tools.iso
MODE=install ISO=/path/to/windows.iso ./Start-Windows7.command   # install Windows
MODE=setup ./Start-Windows7.command                              # boot with the tools disc, run SETUP.CMD
./Start-Windows7.command                                         # normal boot
```

`Start-Vista.command` works the same way.

| Variable | Default | Effect |
|---|---|---|
| `VM_CPUS` | 4 | vCPUs, as one socket with N cores |
| `TCG_THREAD` | `multi` | `single` is slower but safer for memory ordering |
| `MEM` | 4096 | Guest RAM in MB |
| `TB_SIZE` | 1024 | TCG translation cache in MiB |
| `AUDIO_DEVICE` | `hda` (Vista: `usb`) | `hda`, `usb` or `none` |
| `VGPU_GENERATION` | `9` | `9` (D3D9: Vista and Windows 7), `10`, or `11` (WDDM 2.0 + D3D11 feature level 11_0, experimental) |
| `EXPERIMENTAL_OFF` | unset | `1` disables every opt-in fix, for bisecting |

Each rendering fix has its own switch, listed in [`build/run-vm.sh`](build/run-vm.sh) and explained in [TECHNICAL.md](TECHNICAL.md).

</details>

## Roadmap

- Faster 3D: SVGA3D command processing on its own thread, and fewer per-frame copies
- DirectX 10/11 (vGPU10) for Windows 7 games
- Better 3D performance for Windows XP
- Long term: Quartz Extreme / Core Image acceleration for x86-64 Mac OS X guests, starting with 10.9

Help is welcome, especially on the open problems in [TECHNICAL.md](TECHNICAL.md#4-open-problems).

## Documentation

- [TECHNICAL.md](TECHNICAL.md): architecture, every fix and its root cause, measurements and open problems
- [`patches/`](patches): source patches against QEMU 9.2.2 and pinned DXVK commits
- [`build/build-from-source.sh`](build/build-from-source.sh): build everything yourself

## How this was made

This is a joint project between me, Kai ([@The-Sequence](https://github.com/The-Sequence)), a student developer, and **Claude** (Anthropic). Claude wrote essentially all of the code and did the debugging and reverse engineering, including the QEMU and DXVK patches, the macOS window-system shim and the guest agent. I decided what to build, tested every build on real VMs, and pushed back when a fix didn't work. OpenAI's Codex contributed the coverage-gated present path and two opt-in DXVK flags.

If you'd like to support the project, you can [sponsor me on GitHub](https://github.com/sponsors/The-Sequence).

## Credits

- **[AotianNeo](https://github.com/AotianNeo)** contributed five QEMU patches in [PR #3](https://github.com/The-Sequence/aero-on-apple-silicon/pull/3): a fix for 42.95-second Windows 7 freezes caused by an HPET 32-bit comparator wrap (triggered by browsers and media players), batched SDL window presents with coalesced dirty regions (window-drawing cost roughly halved in our test), sdl2-compat clipboard polling and cursor-hotspot fixes, faster SLIRP/e1000 networking, and experimental WDDM 2.0 / DirectX 11 (`VGPU_GENERATION=11`).
- **[QEMU](https://www.qemu.org)** and its contributors. The VMware SVGA II device was originally written by Andrzej Zaborowski.
- **[qemu-vmvga](https://github.com/qemus/qemu-vmvga)** by the qemus project, with earlier work by [Christopher Eric Lentocha](https://github.com/CE1CECL). This project is a macOS port of it plus fixes, and is its biggest dependency.
- **[DXVK](https://github.com/doitsujin/dxvk)** by Philip Rebohle and contributors, including the dxbc-spirv shader compiler.
- **[MoltenVK](https://github.com/KhronosGroup/MoltenVK)**, created by Bill Hollings / The Brenwill Workshop and maintained by the Khronos Group, with SPIRV-Cross.
- **VMware** (now Broadcom) for the SVGA3D interface and the Windows display driver, which is downloaded from VMware's servers and not redistributed here.
- **[SPICE](https://www.spice-space.org)** and Red Hat's virtio-win drivers for clipboard sharing.
- **[SDL](https://libsdl.org)** and sdl2-compat, **[Homebrew](https://brew.sh)**, and **Apple** for Metal.
- UL / Futuremark's 3DMark was used for benchmarking only.

If your work belongs here and is missing, please open an issue.

## License

GPL-2.0-or-later, following QEMU and qemu-vmvga. See [LICENSE](LICENSE) and [THIRD-PARTY.md](THIRD-PARTY.md).

No Microsoft or VMware files are included. You supply your own licensed Windows ISO, and the VMware display driver is downloaded from VMware at setup time.
