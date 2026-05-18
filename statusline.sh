#!/bin/bash
# Claude Code statusline: dir | branch | model | version | output-style | ctx%
# Input: JSON on stdin from Claude Code (model, workspace, transcript_path, etc.)

input=$(cat)

# Colors (256-color ANSI)
RST=$'\033[0m'
C_HOST=$'\033[38;5;177m'     # violet
C_DIR=$'\033[38;5;117m'      # sky blue
C_BRANCH=$'\033[38;5;150m'   # green
C_MODEL=$'\033[38;5;215m'    # orange
C_VER=$'\033[38;5;141m'      # purple
C_STYLE=$'\033[38;5;213m'    # pink
C_CTX_OK=$'\033[38;5;120m'   # green
C_CTX_WARN=$'\033[38;5;220m' # yellow
C_CTX_HOT=$'\033[38;5;203m'  # red
SEP=$' \033[38;5;240m│\033[0m '

# Extract fields
cwd=$(echo "$input" | jq -r '.workspace.current_dir // .cwd // ""')
model=$(echo "$input" | jq -r '.model.display_name // ""')
version=$(echo "$input" | jq -r '.version // ""')
style=$(echo "$input" | jq -r '.output_style.name // ""')
transcript=$(echo "$input" | jq -r '.transcript_path // ""')

# Hostname — short form, with SSH marker when remote
host=$(hostname -s 2>/dev/null || hostname 2>/dev/null)
if [ -n "$SSH_CONNECTION" ] || [ -n "$SSH_TTY" ] || [ -n "$SSH_CLIENT" ]; then
    host="ssh:${host}"
fi

# Home tilde
dir="${cwd/#$HOME/\~}"

# Git branch (if inside a repo)
branch=""
if [ -n "$cwd" ] && git -C "$cwd" rev-parse --git-dir >/dev/null 2>&1; then
    branch=$(git -C "$cwd" branch --show-current 2>/dev/null)
    [ -z "$branch" ] && branch=$(git -C "$cwd" describe --tags --exact-match 2>/dev/null || git -C "$cwd" rev-parse --short HEAD 2>/dev/null)
fi

# Context remaining: find latest message.usage in transcript, sum tokens, compare to 200k
ctx_pct=""
ctx_bar=""
ctx_color="$C_CTX_OK"
if [ -n "$transcript" ] && [ -f "$transcript" ]; then
    tokens=$(tac "$transcript" 2>/dev/null | jq -r 'select(.message.usage) | .message.usage | (.input_tokens + (.cache_read_input_tokens // 0) + (.cache_creation_input_tokens // 0) + .output_tokens)' 2>/dev/null | head -1)
    if [ -n "$tokens" ] && [ "$tokens" -gt 0 ] 2>/dev/null; then
        max=200000
        used_pct=$((tokens * 100 / max))
        [ "$used_pct" -gt 100 ] && used_pct=100
        pct=$((100 - used_pct))
        ctx_pct="${pct}%"
        # 10-segment bar
        filled=$((pct / 10))
        bar=""
        for i in 1 2 3 4 5 6 7 8 9 10; do
            if [ "$i" -le "$filled" ]; then bar="${bar}█"; else bar="${bar}░"; fi
        done
        ctx_bar="$bar"
        if [ "$pct" -lt 20 ]; then ctx_color="$C_CTX_HOT"
        elif [ "$pct" -lt 40 ]; then ctx_color="$C_CTX_WARN"
        fi
    fi
fi

# Assemble
out=""
add() { [ -n "$out" ] && out="${out}${SEP}"; out="${out}$1"; }

[ -n "$host" ]    && add "${C_HOST}🖥  ${host}${RST}"
[ -n "$dir" ]     && add "${C_DIR}📁 ${dir}${RST}"
[ -n "$branch" ]  && add "${C_BRANCH}🌿 ${branch}${RST}"
[ -n "$model" ]   && add "${C_MODEL}🤖 ${model}${RST}"
[ -n "$version" ] && add "${C_VER}📦 v${version}${RST}"
[ -n "$style" ]   && add "${C_STYLE}🎨 ${style}${RST}"
[ -n "$ctx_pct" ] && add "${ctx_color}${ctx_bar} ${ctx_pct}${RST}"

printf "%s\n" "$out"
