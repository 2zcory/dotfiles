#!/usr/bin/env bash

# ==============================================================================
#  BOOTSTRAP.SH - KỊCH BẢN TỰ ĐỘNG THIẾT LẬP MÔI TRƯỜNG LÀM VIỆC TRÊN MAC OS
#  Dự án: Tự động hóa & Tối ưu hóa Môi trường Làm việc Dotfiles (CoryHQ)
#  Tiêu chuẩn: Idempotent, Tương thích Apple Silicon & Intel Mac, Bash 3.2+
# ==============================================================================

set -euo pipefail

# --- ĐỊNH NGHĨA MÀU SẮC GIAO DIỆN ---
RED='\033[0;31m'
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
BLUE='\033[0;34m'
PURPLE='\033[0;35m'
CYAN='\033[0;36m'
BOLD='\033[1m'
NC='\033[0m'

# --- PHÂN TÍCH THAM SỐ DÒNG LỆNH ---
LINKS_ONLY=false
DRY_RUN=false

usage() {
    cat <<'EOF'
Usage: bootstrap.sh [OPTIONS]

Options:
  --links-only   Chỉ sao lưu cấu hình vật lý cũ và tạo 3 symlink (.zshrc, .config/nvim, .wezterm.lua)
  --dry-run      Mô phỏng toàn bộ thao tác dự kiến mà không sửa đổi hệ thống hay $HOME
  -h, --help     Hiển thị hướng dẫn sử dụng
EOF
}

while [ "$#" -gt 0 ]; do
    case "$1" in
        --links-only)
            LINKS_ONLY=true
            ;;
        --dry-run)
            DRY_RUN=true
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo -e "${RED}Lỗi: Tham số không hợp lệ '$1'.${NC}" >&2
            usage >&2
            exit 1
            ;;
    esac
    shift
done

run_cmd() {
    if [ "$DRY_RUN" = true ]; then
        echo -e "${YELLOW}[DRY-RUN] $*${NC}"
        return 0
    fi
    "$@"
}

# --- XÁC ĐỊNH THƯ MỤC REPO ---
CURRENT_SOURCE="${BASH_SOURCE[0]}"
while [ -h "$CURRENT_SOURCE" ]; do
    DIR="$(cd -P "$(dirname "$CURRENT_SOURCE")" && pwd)"
    CURRENT_SOURCE="$(readlink "$CURRENT_SOURCE")"
    [[ $CURRENT_SOURCE != /* ]] && CURRENT_SOURCE="$DIR/$CURRENT_SOURCE"
done
SCRIPT_DIR="$(cd -P "$(dirname "$CURRENT_SOURCE")" && pwd)"

if [ -z "${SCRIPT_DIR}" ] || [ "${SCRIPT_DIR}" = "/tmp" ] || [[ "${SCRIPT_DIR}" == *"/sh"* ]]; then
    REPO_DIR="$HOME/wp/dotfiles"
else
    REPO_DIR="${SCRIPT_DIR}"
fi

BACKUP_DIR="$HOME/dotfiles_backup_$(date +%Y%m%d_%H%M%S)"
BACKUP_CREATED=false

# --- HEADER ---
if [ -t 1 ] && [ "$DRY_RUN" = false ] && [ "$LINKS_ONLY" = false ]; then
    clear || true
fi
echo -e "${CYAN}${BOLD}===============================================================${NC}"
echo -e "${CYAN}${BOLD}       2Z-DOTFILES AUTOMATION BOOTSTRAPPER (macOS)             ${NC}"
echo -e "${CYAN}${BOLD}===============================================================${NC}"
echo -e "${BLUE}Maintainer : CoryHQ (2zcory)${NC}"
echo -e "${BLUE}REPO_DIR   : ${BOLD}$REPO_DIR${NC}"
echo -e "${BLUE}TARGET HOME: ${BOLD}$HOME${NC}"
echo -e "${BLUE}Mode       : links-only=${LINKS_ONLY}, dry-run=${DRY_RUN}${NC}"
echo -e "${CYAN}${BOLD}===============================================================${NC}\n"

# --- CÀI ĐẶT HỆ THỐNG (BỎ QUA KHI --links-only) ---
if [ "$LINKS_ONLY" = false ]; then
    # 1. Xcode Command Line Tools
    echo -e "${PURPLE}[1/7] Đang kiểm tra Xcode Command Line Tools...${NC}"
    if ! xcode-select -p &>/dev/null; then
        echo -e "${YELLOW}Xcode Command Line Tools chưa được cài đặt.${NC}"
        if [ "$DRY_RUN" = true ]; then
            echo -e "${YELLOW}[DRY-RUN] xcode-select --install${NC}"
        else
            touch /tmp/.ca_bootstrap_xcode_install
            xcode-select --install
            echo -e "${RED}${BOLD}LƯU Ý:${NC} Vui lòng hoàn tất hộp thoại cài đặt Xcode CLI rồi chạy lại script này."
            exit 0
        fi
    else
        echo -e "${GREEN}✓ Xcode Command Line Tools đã sẵn sàng.${NC}"
    fi

    # 2. Homebrew
    echo -e "\n${PURPLE}[2/7] Đang kiểm tra và thiết lập Homebrew...${NC}"
    if ! command -v brew &>/dev/null; then
        echo -e "${YELLOW}Homebrew chưa được cài đặt.${NC}"
        if [ "$DRY_RUN" = true ]; then
            echo -e "${YELLOW}[DRY-RUN] Cài đặt Homebrew (NONINTERACTIVE=1)${NC}"
        else
            NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
            if [[ "$(uname -m)" == "arm64" ]]; then
                eval "$(/opt/homebrew/bin/brew shellenv)"
            else
                eval "$(/usr/local/bin/brew shellenv)"
            fi
        fi
    else
        echo -e "${GREEN}✓ Homebrew đã được cài đặt.${NC}"
        if [ "$DRY_RUN" = false ]; then
            if [ -f "/opt/homebrew/bin/brew" ]; then
                eval "$(/opt/homebrew/bin/brew shellenv)"
            elif [ -f "/usr/local/bin/brew" ]; then
                eval "$(/usr/local/bin/brew shellenv)"
            fi
        fi
    fi

    if command -v brew &>/dev/null; then
        run_cmd brew update --quiet
    fi

    # 3. CLI Packages, WezTerm & Font
    echo -e "\n${PURPLE}[3/7] Đang kiểm tra các gói CLI, WezTerm & Nerd Font...${NC}"
    cli_packages=(
        "git"
        "neovim"
        "ripgrep"
        "fzf"
        "eza"
        "fd"
        "bat"
        "zsh"
    )

    if command -v brew &>/dev/null; then
        for pkg in "${cli_packages[@]}"; do
            if ! brew list "$pkg" &>/dev/null; then
                run_cmd brew install "$pkg" --quiet
            else
                echo -e "${GREEN}✓ Gói $pkg đã có sẵn.${NC}"
            fi
        done

        if ! brew list --cask wezterm &>/dev/null; then
            run_cmd brew install --cask wezterm --quiet
        else
            echo -e "${GREEN}✓ WezTerm đã được cài đặt.${NC}"
        fi

        if ! brew list --cask font-jetbrains-mono-nerd-font &>/dev/null; then
            run_cmd brew install --cask font-jetbrains-mono-nerd-font --quiet
        else
            echo -e "${GREEN}✓ JetBrains Mono Nerd Font đã được cài đặt.${NC}"
        fi
    elif [ "$DRY_RUN" = true ]; then
        echo -e "${YELLOW}[DRY-RUN] Bỏ qua kiểm tra brew vì brew chưa có trong PATH.${NC}"
    fi

    # 4. Oh-My-Zsh, Plugins & NVM
    echo -e "\n${PURPLE}[4/7] Đang thiết lập Oh-My-Zsh, Plugins & NVM...${NC}"
    ZSH_DIR="$HOME/.oh-my-zsh"
    if [ ! -f "$ZSH_DIR/oh-my-zsh.sh" ]; then
        if [ -d "$ZSH_DIR/custom" ] && [ "$DRY_RUN" = false ]; then
            mv "$ZSH_DIR/custom" /tmp/omz-custom-backup
            rm -rf "$ZSH_DIR"
        fi
        run_cmd git clone https://github.com/ohmyzsh/ohmyzsh.git "$ZSH_DIR"
        if [ -d /tmp/omz-custom-backup ] && [ "$DRY_RUN" = false ]; then
            rm -rf "$ZSH_DIR/custom"
            mv /tmp/omz-custom-backup "$ZSH_DIR/custom"
        fi
    else
        echo -e "${GREEN}✓ Oh-My-Zsh đã tồn tại đầy đủ.${NC}"
    fi

    ZSH_CUSTOM="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}"
    run_cmd mkdir -p "$ZSH_CUSTOM/plugins"

    zsh_plugins=(
        "zsh-autosuggestions|https://github.com/zsh-users/zsh-autosuggestions"
        "zsh-syntax-highlighting|https://github.com/zsh-users/zsh-syntax-highlighting"
        "fast-syntax-highlighting|https://github.com/zdharma-continuum/fast-syntax-highlighting"
        "zsh-autocomplete|https://github.com/marlonrichert/zsh-autocomplete"
        "zsh-npm-scripts-autocomplete|https://github.com/grigorii-zander/zsh-npm-scripts-autocomplete"
    )

    for item in "${zsh_plugins[@]}"; do
        plugin="${item%%|*}"
        url="${item##*|}"
        PLUGIN_PATH="$ZSH_CUSTOM/plugins/$plugin"
        if [ ! -d "$PLUGIN_PATH" ]; then
            run_cmd git clone --depth=1 "$url" "$PLUGIN_PATH"
        else
            echo -e "${GREEN}✓ Plugin $plugin đã có sẵn.${NC}"
        fi
    done

    export NVM_DIR="$HOME/.nvm"
    if [ ! -d "$NVM_DIR" ]; then
        run_cmd git clone https://github.com/nvm-sh/nvm.git "$NVM_DIR"
        if [ "$DRY_RUN" = false ]; then
            (
                cd "$NVM_DIR"
                LATEST_NVM_TAG=$(git describe --abbrev=0 --tags --match "v[0-9]*" "$(git rev-list --tags --max-count=1)")
                git checkout "$LATEST_NVM_TAG" --quiet
                echo -e "${GREEN}✓ Đã cài đặt NVM phiên bản $LATEST_NVM_TAG.${NC}"
            )
        fi
    else
        echo -e "${GREEN}✓ NVM đã tồn tại tại: $NVM_DIR.${NC}"
    fi

    # Đồng bộ repo nếu chưa có hoặc đang ở chế độ full
    if [ ! -d "$REPO_DIR" ]; then
        run_cmd git clone https://github.com/2zcory/dotfiles.git "$REPO_DIR"
    elif [ -d "$REPO_DIR/.git" ]; then
        if [ "$DRY_RUN" = true ]; then
            echo -e "${YELLOW}[DRY-RUN] git -C \"$REPO_DIR\" pull origin main --quiet${NC}"
        else
            git -C "$REPO_DIR" pull origin main --quiet
        fi
    fi
else
    echo -e "${PURPLE}[Links-Only] Bỏ qua bước cài đặt gói và tải repo.${NC}"
fi

# --- BẢNG ÁNH XẠ SYMLINK MACOS (3 ĐÍCH CHUẨN) ---
link_specs=(
    ".zshrc/.zshrc|.zshrc"
    ".config/nvim|.config/nvim"
    ".wezterm.lua|.wezterm.lua"
)

ensure_backup_dir() {
    if [ "$BACKUP_CREATED" = false ]; then
        echo -e "${YELLOW}Phát hiện cấu hình vật lý cũ. Khởi tạo backup tại: $BACKUP_DIR${NC}"
        run_cmd mkdir -p "$BACKUP_DIR"
        BACKUP_CREATED=true
    fi
}

link_one() {
    local rel_src="$1"
    local rel_dst="$2"
    local src="$REPO_DIR/$rel_src"
    local dst="$HOME/$rel_dst"

    if [ ! -e "$src" ]; then
        echo -e "${RED}Lỗi: Không tìm thấy tệp/thư mục nguồn: $src${NC}" >&2
        exit 1
    fi

    # Nếu symlink đã trỏ đúng đích -> bỏ qua (idempotent)
    if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ]; then
        echo -e "${GREEN}✓ Đã liên kết chuẩn: $dst -> $src${NC}"
        return 0
    fi

    # Nếu là symlink cũ trỏ sai hoặc bị gãy -> xóa symlink cũ
    if [ -L "$dst" ]; then
        echo -e "${BLUE}  -> Cập nhật symlink cũ: $dst${NC}"
        run_cmd rm -f "$dst"
    elif [ -e "$dst" ]; then
        # Nếu là tệp/thư mục vật lý -> sao lưu trước khi thay thế
        ensure_backup_dir
        local backup_target="$BACKUP_DIR/$rel_dst"
        run_cmd mkdir -p "$(dirname "$backup_target")"
        echo -e "${YELLOW}  -> Sao lưu cấu hình cũ: $dst -> $backup_target${NC}"
        run_cmd mv "$dst" "$backup_target"
    fi

    run_cmd mkdir -p "$(dirname "$dst")"
    run_cmd ln -sfn "$src" "$dst"
    echo -e "${GREEN}✓ Đã tạo symlink: $dst -> $src${NC}"
}

echo -e "\n${PURPLE}[Links] Đang thiết lập 3 liên kết cấu hình chính...${NC}"
for spec in "${link_specs[@]}"; do
    rel_src="${spec%%|*}"
    rel_dst="${spec##*|}"
    link_one "$rel_src" "$rel_dst"
done

# --- THIẾT LẬP SHELL MẶC ĐỊNH (CHỈ CHẠY KHI FULL MODE) ---
if [ "$LINKS_ONLY" = false ]; then
    echo -e "\n${PURPLE}[7/7] Kiểm tra shell mặc định...${NC}"
    if [[ "${SHELL:-}" != */zsh ]]; then
        if [ "$DRY_RUN" = true ]; then
            echo -e "${YELLOW}[DRY-RUN] chsh -s /bin/zsh${NC}"
        else
            chsh -s /bin/zsh || echo -e "${YELLOW}Cảnh báo: Không thể đổi shell mặc định tự động. Vui lòng tự chạy 'chsh -s /bin/zsh'.${NC}"
        fi
    else
        echo -e "${GREEN}✓ Shell mặc định đã là Zsh.${NC}"
    fi
fi

echo -e "\n${GREEN}${BOLD}===============================================================${NC}"
echo -e "${GREEN}${BOLD}             QUY TRÌNH BOOTSTRAP HOÀN TẤT!                    ${NC}"
echo -e "${GREEN}${BOLD}===============================================================${NC}"
if [ "$BACKUP_CREATED" = true ]; then
    echo -e "${YELLOW}* Cấu hình cũ đã được sao lưu tại: $BACKUP_DIR${NC}"
fi
