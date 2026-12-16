# 🚀 Powerlevel10k Instant Prompt
if [[ -r "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh" ]]; then
  source "${XDG_CACHE_HOME:-$HOME/.cache}/p10k-instant-prompt-${(%):-%n}.zsh"
fi

# If you come from bash you might have to change your $PATH.
# export PATH=$HOME/bin:/usr/local/bin:$PATH

# Path to your oh-my-zsh installation.
export ZSH="$HOME/.oh-my-zsh"
DOTFILES_DIR="${${(%):-%x}:A:h:h}"
zwp="${zwp:-$HOME/wp}"
zwp_zsh_custom="$DOTFILES_DIR/.zshrc/custom"

# 1. Load variables (including OS detection)
source "$zwp_zsh_custom/1.variables.zsh"

# 2. Oh-My-Zsh Configuration & Plugins
# 🎨 Install Powerlevel10k theme if needed
if [[ ! -e ${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/themes/powerlevel10k ]]; then
  echo "Installing Powerlevel10k"
  git clone --depth=1 https://github.com/romkatv/powerlevel10k.git ${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}/themes/powerlevel10k
fi

export ZSH_THEME="powerlevel10k/powerlevel10k"

# To customize prompt, run `p10k configure` or edit p10k/.p10k.zsh.
[[ ! -f "$DOTFILES_DIR/p10k/.p10k.zsh" ]] || source "$DOTFILES_DIR/p10k/.p10k.zsh"

# 🧩 Plugins
plugins=(
  git
  zsh-autosuggestions
  zsh-syntax-highlighting
  fast-syntax-highlighting
  zsh-autocomplete
  zsh-npm-scripts-autocomplete
)

# 3. Load Oh-My-Zsh Core (Sourced before custom configs)
source $ZSH/oh-my-zsh.sh

# 4. Load Custom Configurations (Can override Oh-My-Zsh settings)
source $zwp_zsh_custom/2.alias.zsh
source $zwp_zsh_custom/3.functions.zsh
source $zwp_zsh_custom/4.wp.zsh

# Load git safety wrapper unconditionally
source $zwp_zsh_custom_common/git.zsh

# pnpm
if [[ "$OSTYPE" == "darwin"* ]]; then
  export PNPM_HOME="$HOME/Library/pnpm"
else
  export PNPM_HOME="${XDG_DATA_HOME:-$HOME/.local/share}/pnpm"
fi
case ":$PATH:" in
  *":$PNPM_HOME:"*) ;;
  *) export PATH="$PNPM_HOME:$PATH" ;;
esac
# pnpm end

# Load optional local private & machine overrides (untracked)
if [[ -r "$DOTFILES_DIR/.private" ]]; then
  source "$DOTFILES_DIR/.private"
fi
if [[ -r "$HOME/.private" ]]; then
  source "$HOME/.private"
fi
if [[ -r "$HOME/.zshrc.local" ]]; then
  source "$HOME/.zshrc.local"
fi
