# Test EleutheriaOS from an external SSD (Windows beginner guide)

This method uses **VirtualBox + a dynamically allocated VDI virtual disk** on one external SSD. It is the safest first test because Windows and both internal disks stay untouched.

## What you need

- One 500 GB external SSD with at least 100 GB free.
- About 2 GB free on the Windows drive for VirtualBox, temporary files, and logs.
- A 64-bit PC with hardware virtualization. Aim for 16 GB RAM; 8 GB can work with a smaller VM.
- The `aegis-os-iso` artifact from a successful EleutheriaOS CI run.

**Do not partition the external SSD. Do not flash the ISO onto it. Do not run a physical-disk installer.** The virtual disk is just a large file that grows as the VM uses space.

## 1. Check the external SSD without erasing it

1. Plug in the external SSD directly to a USB port on the PC.
2. Open **File Explorer → This PC**.
3. Find the external drive and note its letter, for example `E:`.
4. Right-click it → **Properties**. Check **File system**.
   - `NTFS` or `exFAT`: continue. Nothing needs to be formatted.
   - `FAT32`: stop and use the other SSD or back up this drive first. FAT32 cannot hold the large virtual-disk file. Formatting is not automatic and erases files.
5. Open the external drive and create these folders:

```text
E:\EleutheriaOS\ISO
E:\EleutheriaOS\VM
```

Replace `E:` with your actual drive letter everywhere below.

## 2. Download and extract the ISO

1. Sign in to GitHub in your normal browser.
2. Open the private repository’s **Actions** page: <https://github.com/moonshot-88/Eleutheria-OS/actions>
3. Open the successful **EleutheriaOS CI** run for the version you want. It must show a green check and a completed **Build live ISO** job.
4. Under **Artifacts**, download **`aegis-os-iso`**.
5. The download is a ZIP file. Open it in File Explorer and choose **Extract All**.
6. Extract it into `E:\EleutheriaOS\ISO`.
7. Inside, find the file ending in `.iso`. Its name currently starts with `aegis-os-26.05-`; `aegis` is the stable internal identifier, not a different OS.

The `aegis-vm-toplevel` artifact is a Nix store closure, **not** a VirtualBox machine. Use the ISO artifact instead.

## 3. Install VirtualBox

1. Download **VirtualBox for Windows hosts** from <https://www.virtualbox.org/wiki/Downloads>.
2. Run the installer as administrator.
3. Accept the default components. Windows may briefly disconnect networking or ask about Oracle device drivers; allow the signed drivers.
4. Finish the installation and open **Oracle VM VirtualBox Manager**.

No Extension Pack is required for this first test.

## 4. Make sure VirtualBox uses the external SSD

1. In VirtualBox Manager, choose **File → Preferences → General**.
2. Set **Default Machine Folder** to:

```text
E:\EleutheriaOS\VM
```

3. Press **OK**. This keeps the VM configuration, snapshots, and logs beside the virtual disk on the external SSD.

## 5. Create the VM

1. Click **Machine → New**.
2. Use these values:
   - **Name:** `EleutheriaOS-Test`
   - **Folder:** `E:\EleutheriaOS\VM\EleutheriaOS-Test`
   - **ISO Image:** choose the extracted `.iso` in `E:\EleutheriaOS\ISO`
   - **Type:** `Linux`
   - **Version:** `Other Linux (64-bit)`
3. If **Skip Unattended Installation** appears, **check it**. We want the normal EleutheriaOS live boot, not VirtualBox’s generic Linux installer.
4. On **Hardware**:
   - With 16 GB or more Windows RAM: **8192 MB** base memory.
   - With only 8 GB Windows RAM: **4096 MB** base memory and close other apps.
   - **Processors:** `4` (use `2` on a quad-core PC).
   - **Enable EFI:** checked.
5. On **Hard Disk**:
   - Choose **Create a Virtual Hard Disk Now**.
   - Size: **80 GB**. This is a maximum, not an immediate 80 GB allocation.
   - If a file location is shown, choose `E:\EleutheriaOS\VM\EleutheriaOS-Test\EleutheriaOS-Test.vdi`.
   - Choose **VDI (VirtualBox Disk Image)** and **Dynamically allocated** if those choices appear.
6. Review the summary and click **Finish**.

If the wizard will not let you place the disk on the external SSD, cancel, then use **Machine → New → Do Not Add a Virtual Hard Disk**. After creating the empty VM, use **Tools → Media → Hard Disks → Create** to make an 80 GB dynamically allocated VDI in the external folder, then attach it under **Settings → Storage → Controller: SATA → Add hard disk**.

## 6. Check the important VM settings

Select `EleutheriaOS-Test` → **Settings**:

1. **System → Motherboard**
   - **Enable EFI** is checked.
   - Pointing Device can remain at its default.
2. **Display → Screen**
   - Graphics Controller: `VMSVGA`.
   - Video Memory: `128 MB`.
   - Enable 3D Acceleration: checked if VirtualBox offers it. If you later get a black screen, power off the VM, uncheck this, and try again.
3. **Storage**
   - The EleutheriaOS ISO should be attached to the virtual optical drive.
   - The 80 GB VDI should be attached to the virtual SATA controller.
4. **Network → Adapter 1**
   - Enable Network Adapter: checked.
   - Attached to: `NAT`. This is enough for browser access, LRCLIB lyrics, and the initial uBlock Origin download.
5. **USB**
   - Leave the default USB controller. Do **not** add your physical SSD or other physical USB disks to the VM.
6. Click **OK**.

## 7. Boot EleutheriaOS

1. Select the VM and click **Start**.
2. Leave the default boot entry selected and press Enter, or wait for it to boot automatically.
3. The first boot can take several minutes. A black screen while graphics initializes is not immediately a failure; give it time before troubleshooting.
4. The live image is configured to autologin to Hyprland. If credentials are requested:
   - User: `aegis`
   - Password: `aegis`
   - Live-session sudo is passwordless. This is intentionally **not** a production password policy.
5. VirtualBox uses **Right Ctrl** as the default Host key. Press **Right Ctrl** to release the mouse/keyboard if they are captured.

## 8. Try the working experience

- **Super alone:** classic Rofi application launcher.
- **Alt+Space** or **Super+Space:** EleutheriaOS glass Spotlight.
- **Super+N:** media controls and lyrics. Start an MPRIS-compatible player first.
- **Super+W:** wallpaper picker.
- **Super+Shift+G:** installed-system generations and confirmed rollback.
- **Super+I:** privacy/audio/network control center.
- **Ctrl+Shift+Esc:** btop process monitor.
- Open Kitty for Fish + Starship. `fastfetch`, `btop`, `cava`, and `unimatrix` are installed terminal tools.

For wallpapers, download an image or video **inside the VM** and move it to `~/Pictures/Wallpapers`, then press **Refresh** in the wallpaper panel. Images use `awww`; videos use `mpvpaper`; image selection also generates and hot-loads a Matugen shell palette. Lyrics require internet and an exact-enough LRCLIB match. Unmatched Spotlight text opens an explicitly labelled DuckDuckGo search—there is no pretend local AI answer.

A temporary live session may have no installed NixOS generations. That is normal; the rollback panel is useful after installing EleutheriaOS and making system generations.

## 9. Shut down safely

1. Save any files you downloaded inside the live session that you actually need elsewhere. A normal live-session reboot discards live-root changes.
2. Use the EleutheriaOS session power/logout action to shut down, or VirtualBox **Machine → Close → Send the Shutdown Signal**.
3. **Power Off the VM** only as a last resort; it is like holding a physical power button.
4. Keep the ISO attached for the next live-session test. Removing it without installing into the VDI leaves no bootable OS in the VM.

## 10. If it does not boot

- **“VT-x is not available” / “AMD-V is disabled”:** open Windows **Task Manager → Performance → CPU → Virtualization**. If it says Disabled, reboot into BIOS/UEFI and enable Intel VT-x/VMX or AMD SVM. The exact firmware key varies by manufacturer.
- **Black screen:** wait several minutes once. Then power off, disable **Display → Enable 3D Acceleration**, and retry. Confirm the VM has 128 MB video memory and EFI enabled.
- **VM cannot see a bootable image:** check **Settings → Storage** and reattach the extracted `.iso`; do not attach the ZIP.
- **Very slow graphics:** give the VM 4 CPUs and 8 GB RAM if the host can spare them, close heavy Windows apps, and test with 3D acceleration both on and off.
- **No internet:** leave the virtual network adapter on NAT and check Windows networking first.
- **Windows asks to format the external SSD:** cancel. Do not format a drive containing your VM files.

## Current live-test limits

This release does not claim native YouTube Music or Wallpaper Engine clients, depth-mask wallpaper segmentation, local-LLM answers, or a verified Zen Internet profile. The CI VM artifact is not an importable appliance. Most importantly, **a green ISO build verifies construction, not every physical GPU/USB combination**. Keep the first experiments inside this VM.
