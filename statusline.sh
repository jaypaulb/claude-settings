#!/bin/bash
# Claude Code statusline — renders: host | dir | branch | model | version | style | ctx%
# Reads JSON on stdin from Claude Code. Exits 0 on any error by design — a
# statusline that crashes blanks the UI, so unrecoverable errors degrade to
# a partial/empty line instead of breaking the prompt.

input=$(cat)

# Hard requirement: jq. Log to stderr but still exit 0 so the UI doesn't break.
if ! command -v jq >/dev/null 2>&1; then
    echo "statusline: jq required" >&2
    exit 0
fi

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

# Single jq pass, TSV-encoded so cwds with spaces survive the round-trip.
IFS=$'\t' read -r cwd model version style transcript < <(
    echo "$input" | jq -r '[
        .workspace.current_dir // .cwd // "",
        .model.display_name // "",
        .version // "",
        .output_style.name // "",
        .transcript_path // ""
    ] | @tsv'
)

# `hostname -s` is silently ignored by some BSDs, so pipe through `cut` to make
# the short-form fallback explicit and avoid leaking an FQDN into `ssh:<host>`.
host=$(hostname -s 2>/dev/null || hostname 2>/dev/null | cut -d. -f1)
if [ -n "$SSH_CONNECTION" ] || [ -n "$SSH_TTY" ] || [ -n "$SSH_CLIENT" ]; then
    host="ssh:${host}"
fi

# `\~` escapes the tilde so bash doesn't re-expand it back to $HOME during the
# replacement. "$HOME" is quoted so glob chars (rare but possible) don't break
# the pattern.
dir="${cwd/#"$HOME"/\~}"

branch=""
if [ -n "$cwd" ] && git -C "$cwd" rev-parse --git-dir >/dev/null 2>&1; then
    branch=$(git -C "$cwd" branch --show-current 2>/dev/null)
    [ -z "$branch" ] && branch=$(git -C "$cwd" describe --tags --exact-match 2>/dev/null || git -C "$cwd" rev-parse --short HEAD 2>/dev/null)
fi

# Context remaining: scan transcript JSONL line-by-line. `fromjson?` returns
# empty on malformed lines instead of aborting jq — without it, one bad line
# silently truncates the search and we'd report a stale, older usage record
# (i.e. a higher "remaining %" than reality). Avoids `tac` so it works on macOS.
ctx_pct=""; ctx_bar=""; ctx_color="$C_CTX_OK"
if [ -n "$transcript" ] && [ -f "$transcript" ]; then
    tokens=$(jq -R 'fromjson? | select(.message.usage) | .message.usage |
        (.input_tokens + (.cache_read_input_tokens // 0) + (.cache_creation_input_tokens // 0) + .output_tokens)' \
        "$transcript" 2>/dev/null | tail -1)
    if [ -n "$tokens" ] && [ "$tokens" -gt 0 ] 2>/dev/null; then
        max=200000
        used_pct=$((tokens * 100 / max))
        [ "$used_pct" -gt 100 ] && used_pct=100
        pct=$((100 - used_pct))
        ctx_pct="${pct}%"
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
