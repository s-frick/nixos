# A private tmux server inside the guest, independent of host tmux.
mux() { tmux -L pi -f "$tmuxConfig" "$@"; }
usage() {
  echo "pi-agent start NAME [BASE] | list | attach NAME" >&2
  exit 2
}
action=${1:-}
if [[ "$action" == list ]]; then
  mux list-sessions
  exit
fi
name=${2:-}
[[ "$name" =~ ^[a-zA-Z0-9][a-zA-Z0-9_-]{0,47}$ ]] || usage
session=pi-$name
if [[ "$action" == attach ]]; then
  mux attach-session -t "=$session"
  exit
fi
[[ "$action" == start && $# -le 3 ]] || usage
cd /workspace
if [[ ! -d .git || -L .git ]]; then
  echo "Mount the primary checkout with its own .git directory." >&2
  exit 1
fi
if mux has-session -t "=$session" 2>/dev/null; then
  echo "Already running: pi-agent attach $name"
  exit
fi

root=/workspace/.pi-worktrees
branch=pi/$name
tree=$root/$name
cache=$root/.cache/$name
for path in "$root" "$root/.cache" "$cache" "$tree"; do
  [[ ! -L "$path" ]] || { echo "Refusing symlink: $path" >&2; exit 1; }
done
if [[ ! -d "$root" ]]; then
  mkdir "$root"
  printf '*\n' > "$root/.gitignore"
fi
if [[ -d "$tree" ]]; then
  [[ $# == 2 && -f "$tree/.git" &&
     $(git -C "$tree" rev-parse --path-format=absolute --git-common-dir) == /workspace/.git &&
     $(git -C "$tree" symbolic-ref --short HEAD) == "$branch" ]] ||
    { echo "Existing checkout mismatch or BASE supplied on restart" >&2; exit 1; }
elif git show-ref --verify --quiet "refs/heads/$branch"; then
  [[ $# == 2 ]] || { echo "Branch already exists. Omit BASE." >&2; exit 1; }
  git worktree add --relative-paths "$tree" "$branch"
else
  base=$(git rev-parse --verify --end-of-options "${3:-HEAD}^{commit}")
  git worktree add --relative-paths -b "$branch" "$tree" "$base"
fi
mkdir -p "$cache"
mux new-session -d -s "$session" -c "$tree" -e "XDG_CACHE_HOME=$cache" \
  -e "TERM=xterm-256color" -- pi --no-session
echo "pi-agent attach $name  (detach with Ctrl-g d)"
