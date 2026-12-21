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

    cat > "$TMP_XDG/test_wezterm_startup.lua" <<'LUA'
local function assert_eq(actual, expected, label)
  if actual ~= expected then
    error(string.format("%s: expected %s, got %s", label, tostring(expected), tostring(actual)))
  end
end

local function run_case(opts)
  local handlers = {}
  local timers = {}
  local current_overrides = nil
  local cursor = { x = 0, y = 0 }
  local status_calls = 0
  local calls = { size = nil, pos = nil, spawn_cmd = nil, override_history = {} }

  local mock_gui_window = {
    window_id = function()
      return 1
    end,
    set_right_status = function()
      status_calls = status_calls + 1
    end,
    set_inner_size = function(_, w, h)
      calls.size = { w = w, h = h }
    end,
    set_position = function(_, x, y)
      calls.pos = { x = x, y = y }
    end,
    get_config_overrides = function()
      if opts.closed_on_timer and #calls.override_history >= 1 then
        error("window closed")
      end
      return current_overrides
    end,
    set_config_overrides = function(_, overrides)
      current_overrides = overrides
      local bg = overrides and overrides.background
      calls.override_history[#calls.override_history + 1] = bg
    end,
  }

  local mock_pane = {
    get_cursor_position = function()
      return { x = cursor.x, y = cursor.y }
    end,
  }

  local gui_mock = nil
  if not opts.no_gui then
    gui_mock = {
      screens = function()
        return { active = opts.screen, main = opts.screen }
      end,
    }
  end

  local shared_global_backing = {}
  local function deep_copy(v)
    if type(v) ~= "table" then
      return v
    end
    local copy = {}
    for k, val in pairs(v) do
      copy[k] = deep_copy(val)
    end
    return copy
  end

  -- Simulate WezTerm's wezterm.GLOBAL userdata (value-copy on read/write)
  local global_proxy = setmetatable({}, {
    __index = function(_, k)
      return deep_copy(shared_global_backing[k])
    end,
    __newindex = function(_, k, v)
      shared_global_backing[k] = deep_copy(v)
    end,
  })

  local function make_wezterm_mock(event_sink)
    return {
      GLOBAL = global_proxy,
      target_triple = opts.target_triple,
      home_dir = os.getenv("HOME"),
      config_builder = function()
        return {}
      end,
      font_with_fallback = function(fonts)
        return fonts
      end,
      on = function(event, fn)
        event_sink[event] = fn
      end,
      time = {
        call_after = function(delay, fn)
          timers[#timers + 1] = { delay = delay, fn = fn }
        end,
      },
      mux = {
        spawn_window = function(cmd)
          calls.spawn_cmd = cmd
          return nil, nil, {
            gui_window = function()
              return mock_gui_window
            end,
          }
        end,
      },
      gui = gui_mock,
    }
  end

  package.loaded["wezterm"] = nil
  package.preload["wezterm"] = function()
    return make_wezterm_mock(handlers)
  end

  local cfg = dofile(".wezterm.lua")
  assert_eq(type(cfg), "table", "config table")
  assert_eq(cfg.status_update_interval, 300, "status_update_interval")
  assert_eq(type(handlers["gui-startup"]), "function", "gui-startup registered")
  assert_eq(type(handlers["update-status"]), "function", "update-status registered")

  handlers["gui-startup"](opts.cmd)

  -- Load a second independent Lua config VM sharing only global_proxy (mirrors real WezTerm!)
  local handlers_vm2 = {}
  package.loaded["wezterm"] = nil
  package.preload["wezterm"] = function()
    return make_wezterm_mock(handlers_vm2)
  end
  dofile(".wezterm.lua")

  calls.timers = timers
  calls.gui_window = mock_gui_window
  calls.pane = mock_pane
  calls.set_cursor = function(x, y)
    cursor.x = x
    cursor.y = y
  end
  calls.tick_status = function()
    handlers_vm2["update-status"](mock_gui_window, mock_pane)
  end
  calls.status_calls = function()
    return status_calls
  end
  calls.current_overrides = function()
    return current_overrides
  end
  return calls
end

local function assert_valid_gif(path, expected_bytes, label)
  local fh = assert(io.open(path, "rb"), label .. " GIF file missing")
  local bytes = fh:read("*a")
  fh:close()
  assert_eq(#bytes, expected_bytes, label .. " GIF byte size")
  assert_eq(bytes:sub(1, 6), "GIF89a", label .. " GIF89a header")
  assert_eq(bytes:sub(-1), ";", label .. " GIF trailer")
end

-- 1. macOS primary Retina screen (2560x1664 @ 0,0, scale=2) -> 2/3 size + 3-state companion
local c1 = run_case({
  target_triple = "aarch64-apple-darwin",
  screen = { x = 0, y = 0, width = 2560, height = 1664, scale = 2 },
})
assert_eq(c1.size.w, 1706, "macOS primary width")
assert_eq(c1.size.h, 1109, "macOS primary height")
assert_eq(c1.pos.x, 427, "macOS primary x")
assert_eq(c1.pos.y, 277, "macOS primary y")

-- Verify initial wave welcome card layers & Retina scale (496x544)
local init_bg = c1.override_history[1]
assert_eq(#init_bg, 2, "wave background layer count")
assert_eq(init_bg[1].source.Color, "#1e1e2e", "base Catppuccin layer")
assert_eq(init_bg[1].opacity, 0.92, "base layer opacity")
assert_eq(init_bg[2].width, 496, "welcome badge scaled width")
assert_eq(init_bg[2].height, 544, "welcome badge scaled height")
assert_eq(init_bg[2].horizontal_align, "Right", "welcome align right")
assert_eq(init_bg[2].vertical_align, "Bottom", "welcome align bottom")
assert_eq(init_bg[2].opacity, 0.92, "wave initial opacity")
assert_valid_gif(init_bg[2].source.File, 24268, "wave")

-- Before wave finishes, update-status must keep the heartbeat alive without interrupting wave
c1.set_cursor(5, 0)
c1.tick_status()
assert_eq(c1.status_calls(), 1, "update-status keeps heartbeat alive during wave")
assert_eq(#c1.override_history, 1, "wave stays undisturbed before 2.5s timer")

-- Verify transition after 2.5s wave -> borderless idle_coffee (0.75) + typing (0.0)
assert_eq(#c1.timers, 1, "wave transition timer count")
assert_eq(c1.timers[1].delay, 2.5, "wave transition delay")
c1.timers[1].fn()

local idle_bg = c1.current_overrides().background
assert_eq(#idle_bg, 3, "persistent mode keeps base + idle + typing layers")
assert_eq(idle_bg[2].opacity, 0.75, "idle layer active at 0.75")
assert_eq(idle_bg[3].opacity, 0.0, "typing layer preloaded at 0.0")
assert_valid_gif(idle_bg[2].source.File, 11843, "idle_rest")
assert_valid_gif(idle_bg[3].source.File, 66803, "typing")

-- First status tick seeds baseline cursor without jumping straight to typing
c1.set_cursor(10, 2)
c1.tick_status()
assert_eq(c1.current_overrides().background[2].opacity, 0.75, "baseline tick stays idle")

-- Cursor moves -> switches immediately to typing (0.75)
c1.set_cursor(11, 2)
c1.tick_status()
assert_eq(c1.current_overrides().background[2].opacity, 0.0, "idle dims during typing")
assert_eq(c1.current_overrides().background[3].opacity, 0.75, "typing active at 0.75")

-- Holds typing for 4 idle ticks, settles into calm idle_rest (NOT coffee!) on 5th idle tick
for _ = 1, 4 do
  c1.tick_status()
  assert_eq(c1.current_overrides().background[3].opacity, 0.75, "typing holds before 5 idle ticks")
end
c1.tick_status()
assert_eq(#c1.current_overrides().background, 3, "coffee remains unmounted right after typing stops")
assert_eq(c1.current_overrides().background[2].opacity, 0.75, "reverts to calm idle_rest on 5th idle tick")
assert_eq(c1.current_overrides().background[3].opacity, 0.0, "typing dims back to 0.0")

-- Remains calm in idle_rest for 59 unbroken ticks; enters 4th state (coffee) on 60th idle tick
for _ = 1, 59 do
  c1.tick_status()
  assert_eq(#c1.current_overrides().background, 3, "stays in calm idle_rest before 18s coffee trigger")
end
c1.tick_status()
local coffee_bg = c1.current_overrides().background
assert_eq(#coffee_bg, 4, "coffee layer mounts on 60th idle tick")
assert_eq(coffee_bg[2].opacity, 0.0, "idle dims during coffee break")
assert_eq(coffee_bg[3].opacity, 0.0, "typing stays dim during coffee break")
assert_eq(coffee_bg[4].opacity, 0.75, "coffee layer active at 0.75")
assert_valid_gif(coffee_bg[4].source.File, 95762, "coffee")

-- Holds coffee break across 9 ticks, returns cleanly to calm idle_rest on 10th tick
for _ = 1, 9 do
  c1.tick_status()
  assert_eq(#c1.current_overrides().background, 4, "coffee break holds for 3.0s cycle")
end
c1.tick_status()
assert_eq(#c1.current_overrides().background, 3, "coffee unmounts cleanly after sip cycle")
assert_eq(c1.current_overrides().background[2].opacity, 0.75, "returns to idle_rest after coffee break")

-- Typing mid-sip interrupts coffee immediately back to typing without coffee mug
for _ = 1, 60 do
  c1.tick_status()
end
assert_eq(#c1.current_overrides().background, 4, "coffee triggers again after fresh 60 idle ticks")
c1.set_cursor(12, 2)
c1.tick_status()
assert_eq(#c1.current_overrides().background, 3, "typing mid-sip immediately unmounts coffee layer")
assert_eq(c1.current_overrides().background[3].opacity, 0.75, "typing activates immediately from coffee")

-- 2. macOS secondary monitor (non-zero origin) -> 2/3 size, skips set_position
local c2 = run_case({
  target_triple = "aarch64-apple-darwin",
  screen = { x = 2560, y = 0, width = 1920, height = 1080, scale = 1 },
})
assert_eq(c2.size.w, 1280, "macOS secondary width")
assert_eq(c2.size.h, 720, "macOS secondary height")
assert_eq(c2.pos, nil, "macOS secondary skips set_position")
assert_eq(c2.override_history[1][2].width, 248, "1x scale badge width")
assert_eq(c2.override_history[1][2].height, 272, "1x scale badge height")

-- 3. Windows secondary monitor (negative origin) -> 2/3 size + centered
local c3 = run_case({
  target_triple = "x86_64-pc-windows-msvc",
  screen = { x = -2560, y = 0, width = 2560, height = 1440, scale = 1.5 },
})
assert_eq(c3.size.w, 1706, "Windows secondary width")
assert_eq(c3.size.h, 960, "Windows secondary height")
assert_eq(c3.pos.x, -2133, "Windows secondary x")
assert_eq(c3.pos.y, 240, "Windows secondary y")
assert_eq(c3.override_history[1][2].width, 372, "Windows 1.5x badge width")

-- 4. Explicit CLI --position preserves position override
local c4 = run_case({
  target_triple = "aarch64-apple-darwin",
  screen = { x = 0, y = 0, width = 2560, height = 1664, scale = 2 },
  cmd = { position = { x = 10, y = 20 } },
})
assert_eq(c4.size.w, 1706, "CLI position width")
assert_eq(c4.pos, nil, "CLI position preserved")

-- 5. Closed-window timer resilience + Non-GUI guard
local c5 = run_case({
  target_triple = "aarch64-apple-darwin",
  screen = { x = 0, y = 0, width = 2560, height = 1664, scale = 2 },
  closed_on_timer = true,
})
c5.timers[1].fn()

local c6 = run_case({
  target_triple = "aarch64-apple-darwin",
  no_gui = true,
})
assert_eq(c6.size, nil, "no-gui skips set_inner_size")
assert_eq(#c6.override_history, 0, "no-gui skips companion overrides")
print("WezTerm gui-startup geometry & 4-state companion cases: 6/6 passed")
LUA
    if TMPDIR="$TMP_XDG" HOME="$SANDBOX_HOME" nvim --headless -u NONE -l "$TMP_XDG/test_wezterm_startup.lua"; then
        pass "WezTerm gui-startup 2/3 screen + 4-state companion tests (6/6 cases)"
    else
        fail "WezTerm gui-startup tests failed"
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

if command -v wezterm >/dev/null 2>&1; then
    if wezterm --config-file "$REPO_DIR/.wezterm.lua" show-keys >/dev/null 2>&1; then
        pass "wezterm --config-file .wezterm.lua evaluation check"
    else
        fail "wezterm --config-file .wezterm.lua evaluation check failed"
    fi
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
