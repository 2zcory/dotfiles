sshconfig="$HOME/.ssh/config"

if [[ ! -d "$zwp" ]]; then
  echo "Created workspace folder with path $zwp"
  mkdir -p "$zwp"
fi

# -n = non-empty
zwp() {
  local dir="$zwp/$1"
  if [[ -n "$1" && -d "$dir" ]]; then
    cd "$dir" || return
    if command -v nvim >/dev/null 2>&1; then
      nvim
    elif command -v vim >/dev/null 2>&1; then
      vim
    else
      echo "🧩 vim/nvim not found"
    fi
  else
    echo "Invalid argument passed!"
  fi
}

compctl -W "$zwp" -/ zwp
