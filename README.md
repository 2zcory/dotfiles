# 🚀 2Z-DOTFILES - Tự Động Hóa & Tối Ưu Hóa Môi Trường Làm Việc

Bộ cấu hình dotfiles đa nền tảng (**macOS** & **Windows**) tập trung vào **Zsh + Neovim + WezTerm + Windows PowerShell**, thiết kế an toàn cho repository `public` (tách riêng biến cá nhân sang tệp local untracked) và có bộ kiểm thử sandbox tự động.

---

## 🎨 Thành phần chính

### 1. Shell & Prompt (`Zsh` + `Oh-My-Zsh` + `Powerlevel10k`)
- **Theme:** [Powerlevel10k](https://github.com/romkatv/powerlevel10k) (`p10k/.p10k.zsh`).
- **Plugins:** `zsh-autosuggestions`, `zsh-syntax-highlighting`, `fast-syntax-highlighting`, `zsh-autocomplete`, `zsh-npm-scripts-autocomplete`.
- **Node Version Manager:** Tự động phát hiện `.nvmrc` qua hook `load-nvmrc` trong `.zshrc/custom/.os.darwin.zsh`.
- **Tách biến cá nhân:** Không lưu email/token/đường dẫn máy cá nhân trong repo. Tạo `.private` (hoặc `~/.private` / `~/.zshrc.local`) từ `.private.example` khi cần ghi đè cục bộ.

### 2. Trình soạn thảo (`Neovim` / LazyVim)
- Cấu hình đặt tại `.config/nvim` (dashboard `CoryHQ`, `catppuccin` Mocha, `treesitter-context`, LSP & formatter).

### 3. Terminal Emulator (`WezTerm`)
- Cấu hình đặt tại `.wezterm.lua` (theme **Catppuccin Mocha**, font **JetBrainsMono Nerd Font**, giao diện tối giản).

### 4. PowerShell (`Windows`)
- Profile tại `powershell/Microsoft.PowerShell_profile.ps1` tự động nạp `aliases.ps1`, `env.ps1`, `functions/git.ps1`, kiểm tra an toàn `PSReadLine` và `oh-my-posh` trước khi khởi tạo.
- Biến nhận diện Git cá nhân (`$env:GIT_NAME`, `$env:GIT_EMAIL`) được tách sang tệp untracked `.private.ps1` (khởi tạo từ `.private.ps1.example`).

---

## 📁 Cấu trúc thư mục

```text
.
├── .config/
│   ├── gh/config.yml             # Cấu hình chung GitHub CLI (hosts.yml bị gitignore)
│   └── nvim/                     # Cấu hình Neovim (LazyVim, plugins, lazy-lock.json)
├── .github/workflows/verify.yml  # CI kiểm tra cú pháp, privacy scan & sandbox bootstrap
├── .zshrc/
│   ├── .zshrc                    # Cấu hình Zsh chính (nạp .private & ~/.zshrc.local nếu có)
│   └── custom/
│       ├── .os.android.zsh       # Tùy chỉnh Android Termux
│       ├── .os.darwin.zsh        # Tùy chỉnh macOS (NVM, PostgreSQL)
│       ├── .os.linux.zsh         # Tùy chỉnh Linux
│       ├── 1.variables.zsh       # Biến chung & điều phối theo OS
│       ├── 2.alias.zsh           # Alias (vim -> nvim, docker compose)
│       ├── 3.functions.zsh       # Hàm bổ trợ tùy chỉnh
│       ├── 4.wp.zsh              # Tiện ích di chuyển workspace (zwp)
│       └── common/git.zsh        # Wrapper an toàn cho git push -f / gp
├── p10k/.p10k.zsh                # Giao diện Powerlevel10k
├── powershell/                   # Profile, env, aliases & Git helpers cho PowerShell
├── tests/verify.sh               # Bộ test cô lập (syntax, privacy regex, nvim, sandbox HOME)
├── .wezterm.lua                  # Cấu hình WezTerm
├── .private.example              # Mẫu biến cục bộ cho Zsh/POSIX
├── .private.ps1.example          # Mẫu biến cục bộ cho PowerShell
├── bootstrap.sh                  # Script cài đặt & symlink macOS (--links-only, --dry-run)
└── bootstrap.ps1                 # Script cài đặt & symlink thống nhất cho Windows
```

---

## 🚀 Cài đặt nhanh

### macOS (`bootstrap.sh`)
- Cài đặt đầy đủ (Xcode CLI, Homebrew, CLI tools, WezTerm, Nerd Font, Oh-My-Zsh, NVM và 3 symlink):
  ```bash
  bash ./bootstrap.sh
  ```
- Chỉ tạo/cập nhật 3 symlink (`~/.zshrc`, `~/.config/nvim`, `~/.wezterm.lua`) và sao lưu cấu hình vật lý cũ:
  ```bash
  bash ./bootstrap.sh --links-only
  ```
- Chạy thử mô phỏng không sửa đổi hệ thống:
  ```bash
  bash ./bootstrap.sh --links-only --dry-run
  ```

### Windows (`bootstrap.ps1`)
Chạy PowerShell với quyền Administrator (hoặc bật Developer Mode để tạo Symlink):
```powershell
powershell -ExecutionPolicy Bypass -File .\bootstrap.ps1
```
Hỗ trợ `-LinksOnly` (chỉ tạo 3 symlink: `nvim`, `$PROFILE`, `.wezterm.lua`) và `-DryRun`.

### Tách cấu hình riêng tư cục bộ
```bash
cp .private.example .private
```
Hoặc trên Windows:
```powershell
Copy-Item .private.ps1.example .private.ps1
```

---

## 🧪 Kiểm thử cục bộ (`tests/verify.sh`)

Chạy kiểm tra toàn diện (không làm biến đổi `$HOME` thật):
```bash
bash tests/verify.sh
```
Bộ kiểm thử xác minh:
1. Cú pháp `bash -n`, `zsh -n`, và cú pháp Lua của Neovim + `.wezterm.lua`.
2. `0` gitlink hỏng (`160000`), `0` tệp auth/cache/riêng tư trong `git ls-files`, quét regex chặn lộ đường dẫn cá nhân, email thật và secrets.
3. Chạy `bootstrap.sh --links-only` và `--dry-run` trong `HOME=$(mktemp -d)` đảm bảo tính idempotent và bảo toàn backup.
