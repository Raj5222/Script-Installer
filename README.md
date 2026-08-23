# ⚡ Universal Script Installer & System Optimizer Suite (v2.1)

A modern, fast, interactive CLI installer, cross-platform package distributor, and universal system optimization engine designed across **Ubuntu, Debian, Arch, Fedora, Alpine, macOS, and Windows**.

![Bash](https://img.shields.io/badge/Bash-5.0+-4EAA25.svg)
![Python](https://img.shields.io/badge/Python-3.6+-3776AB.svg)
![Platform](https://img.shields.io/badge/Platform-Ubuntu%20%7C%20macOS%20%7C%20Windows-blue.svg)
![License](https://img.shields.io/badge/License-MIT-green.svg)

---

## 📸 Interface Previews

### 1. `install.sh` -- Dual-Pane Interactive Package Manager & Inspector

```text
╭──────────────────────────────────────────────────────────────────────────────────────────────────╮
│  ⚡ SCRIPT INSTALLER & SUITE MANAGER  v2.1.0                                      [ INSTALL MODE ] │
│  Platform: Ubuntu 26.04 LTS (x86_64)  •  PM: apt  •  Prefix: System  •  Selected: 2/4             │
╰──────────────────────────────────────────────────────────────────────────────────────────────────╯
 Category: [ All (4) ]  Database (1)   DevOps (1)   System (1)   Utility (1) 
 Press '/' to filter tools  •  Tab to switch category

╭──────────────────────────────────────────────╮╭──────────────────────────────────────────────────╮
│ [ Available Packages ]                       ││ [ Package Details & Inspector ]                  │
│┃ [✔] vacuum        2.1.0              ●      ││ vacuum  v2.1.0                           [System]│
│  [ ] db-toolkit    2.1.0              ●      ││──────────────────────────────────────────────────│
│  [✔] git-record    2.1.0              ●      ││ Status:   ● Installed (95 KB)                    │
│  [ ] scanRepo      1.0.0              ○      ││ Purpose:  System cleanup & memory optimizer      │
│                                              ││ Path:     /usr/local/bin/vacuum                  │
│                                              ││ Deps:     None                                   │
│                                              ││ Modified: 2026-08-23 22:20                       │
│                                              ││                                                  │
│                                              ││ [ Space: Mark for Install ]                      │
╰──────────────────────────────────────────────╯╰──────────────────────────────────────────────────╯
 [↑/↓] Move  [Space] Select  [Tab] Category  [a] All  [i] Invert  [u] Mode  [/] Search  [Enter] Execute  [q] Quit
```

---

### 2. `vacuum.sh` -- Always-On Live Hardware & Memory Telemetry Control Center

```text
╭──────────────────────────────────────────────────────────────────────────────────────────────────────────╮
│  ⚡ VACUUM v2.1.0  --  Full Memory & Hardware Telemetry Console                [ ● ACTIVE TELEMETRY ]     │
│  Platform: Linux  •  Swappiness: 10  •  Dev Limit: 60d  •  Journal Retain: 14d                           │
╰──────────────────────────────────────────────────────────────────────────────────────────────────────────╯
╭──────────────────────────────────────╮╭──────────────────────────────────────────────────────────────────╮
│ [ Optimization Console ]             ││ [ Exhaustive Memory & Subsystem Telemetry ]                      │
│┃ ❯ [1] 🚀 Safe Clean  [RECOMMENDED]  ││ CPU   [████░░░░░░]  18%  Load: 1.25, 1.40, 1.30 (8c)             │
│    [2] 🔍 Dry-Run         [PREVIEW]  ││ RAM   [██████░░░░]  25%  3.8 GB / 15.3 GB (Avail: 11.5 GB)       │
│    [3] 📦 Dev Caches    [DEV PURGE]  ││ SWAP  [░░░░░░░░░░]   0%  0.0 B / 4.0 GB (Free: 4.0 GB)           │
│    [4] ⚡ RAM Boost      [RAM BOOST]  ││ DISK  [████████░░]  39%  Free: 278.4 GB / 468.2 GB on '/'        │
│    [5] 📁 Storage Advisor  [STORAGE] ││──────────────────────────────────────────────────────────────────│
│    [6] 🔥 Deep Clean   [DEEP CLEAN]  ││ 📊 DETAILED MEMORY BREAKDOWN MATRIX                              │
│    [7] 🏎️ Turbo Profile      [TURBO]  ││ Page Cache: 3.9 GB     Buffers: 182.4 MB  Shmem (tmpfs): 384.0 MB│
│    [8] 🕒 Automation       [SYSTEMD]  ││ Active Anon: 2.8 GB    Inactive Anon: 1.2 GB Active File: 1.8 GB │
│    [9] ⚙️ Settings          [CONFIG]  ││ Kernel Slab: 480.0 MB  SReclaim: 320.0 MB PageTables: 64.0 MB    │
│    [i] 🔧 Sysctl Hooks      [SYS INT]││ Dirty (Pending): 1.4 MB Writeback: 0 B     Committed: 6.8 GB      │
╰──────────────────────────────────────╯╰──────────────────────────────────────────────────────────────────╯
 [↑/↓/1-9] Select Option  •  [Enter/Space] Execute  •  Real-time telemetry (1s)  •  [q] Exit
```

---

### 3. `vacuum.sh --analyze` -- Interactive Visual Storage Checkbox Selector

```text
╭──────────────────────────────────────────────────────────────────────────────────────────────────────────╮
│ 📁 VACUUM -- High-Capacity Storage & Large File Inspector                 [ RECLAIM POOL: 4 items (8.8 GB) ]│
│ Filter: [1] All (18)  •  [2] Folders (12)  •  [3] Files (6)  •  [4] Selected (4)                         │
├──────────────────────────────────────────────────────────────────────────────────────────────────────────┤
│   SEL   TYPE    CATEGORY       SIZE         LOCATION / FILE NAME                                         │
├──────────────────────────────────────────────────────────────────────────────────────────────────────────┤
│   [✔]   📁 DIR  [TRASH]        6.5 GB       ~/.local/share/Trash                                         │
│   [✔]   📁 DIR  [SAFE_CLEAN]   1.3 GB       /var/log/journal                                             │
│   [ ]   📁 DIR  [USER_DATA]    939.6 MB     ~/Downloads                                                  │
│   [✔]   📁 DIR  [SAFE_CLEAN]   736.7 MB     ~/.cache/google-chrome                                       │
│   [✔]   📁 DIR  [SAFE_CLEAN]   100.9 MB     /var/cache/apt/archives                                      │
│ ┃ [✔]   📄 FILE [.dump]        860.5 MB     ~/Documents/terotam-sandbox-2026-04-21.dump ◀                │
│   [ ]   📄 FILE [.journal]     128.0 MB     .../system@fad0c086c424416e88b1d8d08e027263.journal          │
╰──────────────────────────────────────────────────────────────────────────────────────────────────────────╯
 [↑/↓] Navigate  •  [Space] Toggle Select  •  [a] Safe Toggle  •  [Enter/d] Delete  •  [1-4] Tab  •  [q] Exit
```

---

## 🌐 Supported Platforms & Package Managers

| Operating System | Default Binary Path | Supported Package Managers | Windows `.cmd` Shim | Sudo Requirement |
| :--- | :--- | :--- | :---: | :--- |
| **Ubuntu / Debian / Mint / Pop!_OS** | `/usr/local/bin` | `apt-get` | ❌ | `sudo` for system path (or none with `--user`) |
| **Arch Linux / Manjaro / EndeavourOS** | `/usr/local/bin` | `pacman` | ❌ | `sudo` for system path (or none with `--user`) |
| **Fedora / RHEL / CentOS / Rocky** | `/usr/local/bin` | `dnf`, `yum` | ❌ | `sudo` for system path (or none with `--user`) |
| **openSUSE / SLES** | `/usr/local/bin` | `zypper` | ❌ | `sudo` for system path (or none with `--user`) |
| **Alpine Linux** | `/usr/local/bin` | `apk` | ❌ | `sudo` for system path (or none with `--user`) |
| **macOS (Apple Silicon M1-M4)** | `/opt/homebrew/bin` | `brew`, `port` | ❌ | Automatically avoids `sudo` when writable |
| **macOS (Intel x86_64)** | `/usr/local/bin` | `brew`, `port` | ❌ | `sudo` when writing to system directory |
| **Windows (Git Bash / MSYS2)** | `~/bin` | `winget`, `choco`, `scoop` | ✔ | **No sudo required**; runs in CMD & PowerShell |
| **Windows (WSL 1 & WSL 2)** | `/usr/local/bin` | Native Distro PM | ❌ | Standard Linux behavior inside WSL |

---

## ✨ Key Features & Suite Highlights

- 🎮 **Dual-Pane Split TUI**: Keyboard navigation (`↑`/`↓`/`j`/`k`), multi-select with `[Space]`, live package spec inspector, category tabs, and mode switching.
- 🔍 **Live Real-Time Search (`/`)**: Instantly filter catalog tools by typing keyword fragments matching names, categories, or descriptions.
- 🧠 **Exhaustive Memory Telemetry Matrix (`vacuum.sh`)**: Live breakdown of Page Cache, Kernel Slabs (`SReclaimable` vs `SUnreclaim`), `Shmem`, `Dirty` I/O buffers, `Committed_AS`, and swap allocations.
- 📁 **Smart Storage Space Advisor (`vacuum.sh --analyze`)**: Scans disk for high-capacity directories and large files (>=50MB) with interactive checkboxes and modal confirmation before deletion.
- ⚡ **Multi-Package-Manager Dependency Management**: Automatically detects and uses `apt`, `pacman`, `dnf`, `yum`, `zypper`, `apk`, `brew`, `port`, `winget`, `choco`, or `scoop`.
- 🪟 **Windows Native Command Support**: Automatically generates `.cmd` wrapper shims (`<tool>.cmd`) for Command Prompt and PowerShell execution.
- 👤 **Rootless User-Mode (`--user`)**: Install tools to `~/.local/bin` without requiring root or `sudo` privileges.
- 🛡️ **Atomic Updates & Automatic Rollback**: Creates `.bak` backups before overwriting any binary and automatically restores previous versions if installation fails.

---

## ⚡ Quick Start

Launch the installer directly in your terminal:

```bash
bash <(curl -fsSL https://raw.githubusercontent.com/raj5222/Script-Installer/main/install.sh)
```

Or clone and run locally:

```bash
git clone https://github.com/raj5222/Script-Installer.git
cd Script-Installer
chmod +x install.sh vacuum.sh
./install.sh
```

---

## 📖 CLI Usage Reference

### 1. `install.sh` Commands

```bash
./install.sh                        # Interactive dual-pane installer TUI
./install.sh --all                  # Install all tools in catalog
./install.sh vacuum db-toolkit      # Install specific tools
./install.sh --update               # Update currently installed tools
./install.sh --user vacuum          # Install in user-space without sudo
./install.sh --remove vacuum        # Uninstall a managed tool
./install.sh --list                 # Print status list of all tools
./install.sh --info vacuum          # Display tool spec sheet
./install.sh --system               # View OS & system diagnostics
```

---

### 2. `vacuum.sh` Commands

```bash
./vacuum.sh                         # Launch live dashboard & control center
./vacuum.sh --run                   # Standard safe system cleanup
./vacuum.sh --dry-run               # Preview reclaimable space without modifying files
./vacuum.sh --analyze               # Launch interactive large storage & file selector
./vacuum.sh --ram                   # Flush caches and optimize memory/swap
./vacuum.sh --developer             # Purge dev caches (npm/cargo/pip & dormant node_modules)
./vacuum.sh --aggressive            # Deep cleanup (empty trash, package archives, SSD TRIM)
./vacuum.sh --perf                  # Maximum performance CPU & memory profile
./vacuum.sh --install               # Install bash autocompletion and sysctl memory tuning
./vacuum.sh --uninstall             # Cleanly remove vacuum from system
```

---

## ⚙️ Configuration Format (`config.json`)

```json
{
  "scripts": [
    {
      "name": "vacuum",
      "category": "System",
      "version": "2.1.0",
      "description": "Universal system optimizer, memory matrix & storage advisor.",
      "url": "https://raw.githubusercontent.com/raj5222/Script-Installer/main/vacuum.sh",
      "install_path": "/usr/local/bin/vacuum",
      "dependencies": []
    },
    {
      "name": "git-record",
      "category": "DevOps",
      "version": "2.1.0",
      "description": "Interactive dual-pane Git branch manager and telemetry suite.",
      "url": "https://raw.githubusercontent.com/raj5222/Git-Reports-Script/main/git-records.sh",
      "install_path": "/usr/local/bin/git-record",
      "dependencies": ["git"]
    }
  ]
}
```

---

## 🤝 Contributing & License

Contributions, bug reports, and pull requests are welcome!  
Licensed under the [MIT License](LICENSE).
