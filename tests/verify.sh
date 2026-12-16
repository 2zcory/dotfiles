#!/usr/bin/env bash

set -euo pipefail

SCRIPT_DIR="$(cd -P "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_DIR="$(cd -P "$SCRIPT_DIR/.." && pwd)"
REAL_HOME="$HOME"
SANDBOX_HOME="$(mktemp -d)"
TMP_XDG="$(mktemp -d)"

cleanup() {
    rm -rf "$SANDBOX_HOME" "$TMP_XDG"
}
trap cleanup EXIT

PASS_COUNT=0
FAIL_COUNT=0

pass() {
    echo "PASS: $1"
    PASS_COUNT=$((PASS_COUNT + 1))
}

fail() {
    echo "FAIL: $1" >&2
    FAIL_COUNT=$((FAIL_COUNT + 1))
}

cd "$REPO_DIR"

echo "=== 1. Shell Syntax Checks ==="
if bash -n bootstrap.sh tests/verify.sh; then
    pass "bash -n syntax check (bootstrap.sh, tests/verify.sh)"
else
    fail "bash -n syntax check failed"
fi

if command -v zsh >/dev/null 2>&1; then
    zsh_files=()
    while IFS= read -r f; do
        zsh_files+=("$f")
    done < <(find .zshrc p10k -type f \( -name '*.zsh' -o -name '.zshrc' \) | sort)
    if zsh -n "${zsh_files[@]}"; then
        pass "zsh -n syntax check (${#zsh_files[@]} files)"
    else
        fail "zsh -n syntax check failed"
    fi
else
    fail "zsh not installed"
fi

echo "=== 2. Neovim & WezTerm Lua Checks ==="
if command -v nvim >/dev/null 2>&1; then
    cat > "$TMP_XDG/check.lua" <<'LUA'
local files = {}
local h = io.popen("find .config/nvim -type f -name '*.lua' | sort")
for line in h:lines() do
  table.insert(files, line)
end
h:close()
table.insert(files, ".wezterm.lua")
for _, f in ipairs(files) do
  local fn, err = loadfile(f)
  if not fn then
    io.stderr:write("Lua syntax error in " .. f .. ": " .. tostring(err) .. "\n")
    os.exit(1)
  end
end
print("Loaded " .. #files .. " Lua files cleanly")
LUA
    if nvim --headless -u NONE -l "$TMP_XDG/check.lua"; then
        pass "nvim --headless Lua syntax check (.config/nvim + .wezterm.lua)"
    else
        fail "nvim --headless Lua syntax check failed"
    fi

    # Full LazyVim headless startup check if lazy.nvim is already installed locally
    if [ -d "$REAL_HOME/.local/share/nvim/lazy/lazy.nvim" ]; then
        if XDG_CONFIG_HOME="$REPO_DIR/.config" \
           XDG_DATA_HOME="$REAL_HOME/.local/share" \
           XDG_STATE_HOME="$TMP_XDG/state" \
           XDG_CACHE_HOME="$TMP_XDG/cache" \
           nvim --headless '+qa' >/dev/null 2>&1; then
            pass "nvim --headless full config startup (+qa)"
        else
            fail "nvim --headless full config startup (+qa) failed"
        fi
    fi
else
    fail "nvim not installed"
fi

echo "=== 3. Gitlinks, Forbidden Files & .gitignore Guard ==="
gitlinks="$(git ls-files -s | grep '^160000' || true)"
if [ -z "$gitlinks" ]; then
    pass "0 broken gitlinks (mode 160000)"
else
    fail "Found gitlinks: $gitlinks"
fi

all_files=()
while IFS= read -r f; do
    [ -n "$f" ] && [ -e "$f" ] && all_files+=("$f")
done < <(git ls-files --cached --others --exclude-standard | sort -u)

forbidden_paths="$(printf '%s\n' "${all_files[@]}" | grep -E '(\.config/gh/hosts\.yml|\.config/configstore/|flameshot|alacritty|\.tmux\.conf|^\.tmux/|posting/|\.DS_Store|^\.private$|^\.private\.ps1$)' || true)"
if [ -z "$forbidden_paths" ]; then
    pass "0 forbidden/auth/legacy files tracked or unstaged"
else
    fail "Forbidden files detected: $forbidden_paths"
fi

ignore_ok=true
for ignored_sample in ".DS_Store" ".private" ".private.ps1" ".config/gh/hosts.yml" ".config/configstore/update-notifier-npm.json"; do
    if ! git check-ignore -q "$ignored_sample"; then
        echo "Expected .gitignore to ignore: $ignored_sample" >&2
        ignore_ok=false
    fi
done
if [ "$ignore_ok" = true ]; then
    pass ".gitignore blocks .DS_Store, .private*, hosts.yml, configstore"
else
    fail ".gitignore verification failed"
fi

echo "=== 4. Privacy & Secrets Regex Scan ==="
privacy_hits=0
for f in "${all_files[@]}"; do
    # Check personal home paths (/Users/<user>, C:\Users\<user>, /home/<user> except p10k doc example)
    if grep -nE '(/Users/[A-Za-z0-9._-]+|C:\\Users\\[A-Za-z0-9._-]+)' "$f" >/dev/null 2>&1; then
        echo "Personal home path hit in $f:" >&2
        grep -nE '(/Users/[A-Za-z0-9._-]+|C:\\Users\\[A-Za-z0-9._-]+)' "$f" >&2
        privacy_hits=$((privacy_hits + 1))
    fi
    if grep -nE '(^|[^A-Za-z0-9_/-])/home/[A-Za-z0-9._-]+' "$f" | grep -v '/home/username/file' >/dev/null 2>&1; then
        echo "Linux /home/<user> path hit in $f:" >&2
        grep -nE '(^|[^A-Za-z0-9_/-])/home/[A-Za-z0-9._-]+' "$f" | grep -v '/home/username/file' >&2
        privacy_hits=$((privacy_hits + 1))
    fi
    # Check real emails (excluding @example.com and p10k x@y.com comment)
    if grep -nE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' "$f" | grep -vE '(@example\.com|x@y\.com)' >/dev/null 2>&1; then
        echo "Email address hit in $f:" >&2
        grep -nE '[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}' "$f" | grep -vE '(@example\.com|x@y\.com)' >&2
        privacy_hits=$((privacy_hits + 1))
    fi
    # Check tokens / private keys (skip pattern-definition regexes inside tests/verify.sh)
    if [ "$f" != "tests/verify.sh" ] && grep -nE '(gh[pousr]_[A-Za-z0-9_]{20,}|github_pat_|oauth_token|BEGIN (RSA|OPENSSH|EC|PGP) PRIVATE KEY|AKIA[0-9A-Z]{16})' "$f" >/dev/null 2>&1; then
        echo "Secret/token pattern hit in $f:" >&2
        privacy_hits=$((privacy_hits + 1))
    fi
    # Check removed legacy personal workspace identifiers (skip self-regex inside tests/verify.sh)
    if [ "$f" != "tests/verify.sh" ] && grep -nE '(izgas|izutils|iztypes|z_notes)' "$f" >/dev/null 2>&1; then
        echo "Legacy personal workspace symbol hit in $f:" >&2
        grep -nE '(izgas|izutils|iztypes|z_notes)' "$f" >&2
        privacy_hits=$((privacy_hits + 1))
    fi
done

if [ "$privacy_hits" -eq 0 ]; then
    pass "0 privacy/secrets/path regex hits across ${#all_files[@]} files"
else
    fail "Privacy regex scan found $privacy_hits violation(s)"
fi

echo "=== 5. Isolated Sandbox Bootstrap Tests (HOME=$SANDBOX_HOME) ==="
if HOME="$SANDBOX_HOME" bash "$REPO_DIR/bootstrap.sh" --links-only --dry-run >/dev/null; then
    if [ ! -e "$SANDBOX_HOME/.zshrc" ] && [ ! -e "$SANDBOX_HOME/.config/nvim" ] && [ ! -e "$SANDBOX_HOME/.wezterm.lua" ]; then
        pass "bootstrap.sh --links-only --dry-run makes 0 filesystem changes"
    else
        fail "bootstrap.sh --dry-run created files in sandbox HOME"
    fi
else
    fail "bootstrap.sh --links-only --dry-run exited non-zero"
fi

# Seed dummy physical configs to verify backup + replacement
printf '%s\n' '# old zshrc' > "$SANDBOX_HOME/.zshrc"
printf '%s\n' '-- old wezterm' > "$SANDBOX_HOME/.wezterm.lua"

if HOME="$SANDBOX_HOME" bash "$REPO_DIR/bootstrap.sh" --links-only >/dev/null; then
    link_ok=true
    [ -L "$SANDBOX_HOME/.zshrc" ] && [ "$(readlink "$SANDBOX_HOME/.zshrc")" = "$REPO_DIR/.zshrc/.zshrc" ] || link_ok=false
    [ -L "$SANDBOX_HOME/.config/nvim" ] && [ "$(readlink "$SANDBOX_HOME/.config/nvim")" = "$REPO_DIR/.config/nvim" ] || link_ok=false
    [ -L "$SANDBOX_HOME/.wezterm.lua" ] && [ "$(readlink "$SANDBOX_HOME/.wezterm.lua")" = "$REPO_DIR/.wezterm.lua" ] || link_ok=false

    backup_count="$(find "$SANDBOX_HOME" -maxdepth 1 -type d -name 'dotfiles_backup_*' | wc -l | tr -d ' ')"
    if [ "$link_ok" = true ] && [ "$backup_count" -eq 1 ]; then
        pass "bootstrap.sh --links-only creates 3 symlinks and backs up physical files"
    else
        fail "bootstrap.sh --links-only symlink/backup verification failed"
    fi
else
    fail "bootstrap.sh --links-only first run failed"
fi

# Second run must be idempotent (no nested .config/nvim/nvim, no extra backup)
if HOME="$SANDBOX_HOME" bash "$REPO_DIR/bootstrap.sh" --links-only >/dev/null; then
    if [ ! -e "$REPO_DIR/.config/nvim/nvim" ] && [ "$(readlink "$SANDBOX_HOME/.config/nvim")" = "$REPO_DIR/.config/nvim" ]; then
        pass "bootstrap.sh --links-only is idempotent on repeat runs"
    else
        fail "bootstrap.sh --links-only created nested link or broke idempotency"
    fi
else
    fail "bootstrap.sh --links-only second run failed"
fi

# Verify Zsh DOTFILES_DIR symlink resolution inside sandbox
if command -v zsh >/dev/null 2>&1; then
    resolved_dir="$(HOME="$SANDBOX_HOME" zsh -c 'src="$HOME/.zshrc"; echo "${src:A:h:h}"')"
    if [ "$resolved_dir" = "$REPO_DIR" ]; then
        pass "Zsh symlink :A:h:h resolves to REPO_DIR ($resolved_dir)"
    else
        fail "Zsh symlink :A:h:h resolved to '$resolved_dir' instead of '$REPO_DIR'"
    fi
fi

# Optional PowerShell AST syntax check if pwsh is available
if command -v pwsh >/dev/null 2>&1; then
    if pwsh -NoProfile -Command '
        $errors = $null
        Get-ChildItem -Path "." -Filter "*.ps1" -Recurse | ForEach-Object {
            $tokens = $null
            [System.Management.Automation.Language.Parser]::ParseFile($_.FullName, [ref]$tokens, [ref]$errors) | Out-Null
            if ($errors.Count -gt 0) {
                $errors | ForEach-Object { Write-Error "$($_.Extent.File):$($_.Extent.StartLineNumber): $($_.Message)" }
                exit 1
            }
        }
    '; then
        pass "PowerShell AST syntax check"
    else
        fail "PowerShell AST syntax check failed"
    fi
fi

echo "========================================"
echo "Summary: PASS=$PASS_COUNT FAIL=$FAIL_COUNT"
if [ "$FAIL_COUNT" -ne 0 ]; then
    exit 1
fi
