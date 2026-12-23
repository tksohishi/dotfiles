#!/bin/bash
# Claude Code status line: git branch+status, context remaining, model
set -euo pipefail

input=$(cat)

# -- Extract fields --
model=$(echo "$input" | jq -r '.model.display_name // empty')
effort=$(echo "$input" | jq -r '.effort.level // empty')
used_pct=$(echo "$input" | jq -r '.context_window.used_percentage // empty')
cwd=$(echo "$input" | jq -r '.workspace.current_dir')
rate_5h=$(echo "$input" | jq -r '.rate_limits.five_hour.used_percentage // empty')
rate_5h_resets=$(echo "$input" | jq -r '.rate_limits.five_hour.resets_at // empty')
rate_7d=$(echo "$input" | jq -r '.rate_limits.seven_day.used_percentage // empty')
rate_7d_resets=$(echo "$input" | jq -r '.rate_limits.seven_day.resets_at // empty')

# -- Rate-limit log --
# One row per change of the 5h/7d bars (epoch, 7d %, 5h %, model, session), so
# a fable-usage review can line bar movement up against the token mix.
if [ -n "$rate_7d" ]; then
  rate_log="$HOME/.claude/state/rate-limits.tsv"
  last=$(tail -n 1 "$rate_log" 2>/dev/null | cut -f2,3 || true)
  if [ "$last" != "${rate_7d}"$'\t'"${rate_5h}" ]; then
    mkdir -p "${rate_log%/*}"
    printf '%s\t%s\t%s\t%s\t%s\n' "$(date +%s)" "$rate_7d" "$rate_5h" "$model" "$(echo "$input" | jq -r '.session_id // empty')" >> "$rate_log"
  fi
fi

# -- Colors --
green=$'\e[92m'
yellow=$'\e[33m'
red=$'\e[31m'
dim=$'\e[2m'
reset=$'\e[0m'

# -- Git branch + status --
git_part=""
cd "$cwd" 2>/dev/null || exit 0
if git rev-parse --git-dir >/dev/null 2>&1; then
  branch=$(git --no-optional-locks branch --show-current 2>/dev/null)
  if [ -z "$branch" ]; then
    short=$(git --no-optional-locks rev-parse --short HEAD 2>/dev/null)
    branch="${short:-detached}"
  fi

  porcelain=$(git --no-optional-locks status --porcelain 2>/dev/null)
  staged=0 unstaged=0 untracked=0
  while IFS= read -r line; do
    [ -z "$line" ] && continue
    x="${line:0:1}"
    y="${line:1:1}"
    [ "$x" = "?" ] && untracked=$((untracked + 1)) && continue
    [ "$x" != " " ] && staged=$((staged + 1))
    [ "$y" != " " ] && unstaged=$((unstaged + 1))
  done <<< "$porcelain"

  dirty=""
  [ $((staged + unstaged + untracked)) -gt 0 ] && dirty="*"

  file_counts=""
  [ "$staged" -gt 0 ] && file_counts+=" +${staged}"
  [ "$unstaged" -gt 0 ] && file_counts+=" ~${unstaged}"
  [ "$untracked" -gt 0 ] && file_counts+=" ?${untracked}"

  arrows=""
  if git --no-optional-locks rev-parse --abbrev-ref '@{u}' >/dev/null 2>&1; then
    ahead=$(git --no-optional-locks rev-list --count '@{u}..HEAD' 2>/dev/null)
    behind=$(git --no-optional-locks rev-list --count 'HEAD..@{u}' 2>/dev/null)
    [ "$ahead" -gt 0 ] 2>/dev/null && arrows+=" ↑${ahead}"
    [ "$behind" -gt 0 ] 2>/dev/null && arrows+=" ↓${behind}"
  fi

  if [ -n "$dirty" ]; then
    git_part="${yellow}${branch}${dirty}${file_counts}${arrows}${reset}"
  else
    git_part="${green}${branch}${arrows}${reset}"
  fi
fi

# -- Context remaining --
# Thresholds tuned for 1M context: yellow at 25% used, red at 50% used.
# Anthropic's MRCR v2 shows retrieval accuracy drops from 93% at 256K to
# 76-78% at 1M, so rot is a gradient, not a cliff. Red at 50% used matches
# observed quality degradation, early enough to start a fresh session.
remaining=$((100 - ${used_pct:-0}))
if [ "$remaining" -gt 75 ]; then
  ctx_part="${green}${remaining}%${reset} context"
elif [ "$remaining" -gt 50 ]; then
  ctx_part="${yellow}${remaining}%${reset} context"
else
  ctx_part="${red}${remaining}%${reset} context"
fi

# -- Format seconds as human-readable time remaining --
format_time_left() {
  local secs=$1
  [ "$secs" -le 0 ] 2>/dev/null && echo "resetting" && return
  if [ "$secs" -lt 3600 ]; then
    echo "$((secs / 60))m left"
  elif [ "$secs" -lt 86400 ]; then
    local h=$((secs / 3600))
    local m=$(((secs % 3600) / 60))
    if [ "$m" -eq 0 ]; then
      echo "${h}h left"
    else
      echo "${h}h ${m}m left"
    fi
  else
    echo "$((secs / 86400))d left"
  fi
}

# -- Rate limits (remaining) --
rate_part=""
now=$(date +%s)
if [ -n "$rate_5h" ]; then
  r5=$((100 - ${rate_5h%.*}))
  if [ "$r5" -gt 50 ] 2>/dev/null; then
    rate_part="${green}${r5}%${reset}"
  elif [ "$r5" -gt 20 ] 2>/dev/null; then
    rate_part="${yellow}${r5}%${reset}"
  else
    rate_part="${red}${r5}%${reset}"
  fi
  rate_part="${rate_part} 5h"
  if [ -n "$rate_5h_resets" ]; then
    left_5h=$(format_time_left $((rate_5h_resets - now)))
    rate_part+=" ${dim}(${left_5h})${reset}"
  fi
  if [ -n "$rate_7d" ]; then
    r7=$((100 - ${rate_7d%.*}))
    if [ "$r7" -gt 50 ] 2>/dev/null; then
      rate_part+=" ${green}${r7}%${reset}"
    elif [ "$r7" -gt 20 ] 2>/dev/null; then
      rate_part+=" ${yellow}${r7}%${reset}"
    else
      rate_part+=" ${red}${r7}%${reset}"
    fi
    rate_part+=" 7d"
    if [ -n "$rate_7d_resets" ]; then
      left_7d=$(format_time_left $((rate_7d_resets - now)))
      rate_part+=" ${dim}(${left_7d})${reset}"
    fi
  fi
fi

# -- Model --
model_part=""
if [ -n "$model" ]; then
  model_part="${model}"
  [ -n "$effort" ] && model_part+=" ${dim}${effort}${reset}"
fi

# -- Next /loop wakeup (written by hooks/loop-wakeup-state.sh) --
wake_part=""
wake_file="$HOME/.claude/state/wakeups/$(echo "$input" | jq -r '.session_id // empty')"
if [ -f "$wake_file" ]; then
  wake_at=$(cat "$wake_file")
  [ "$wake_at" -gt "$now" ] 2>/dev/null && wake_part="⏰ $(date -r "$wake_at" +%H:%M)"
fi

# -- Next cron fire (written by hooks/cron-state.sh) --
cron_part=""
cron_next=""
cron_rep=""
cron_jobs=0
cron_key=""
if [ -n "${CLAUDE_PID:-}" ]; then
  started=$(ps -o lstart= -p "$CLAUDE_PID" 2>/dev/null | tr -cd '[:alnum:]' || true)
  [ -n "$started" ] && cron_key="$CLAUDE_PID-$started"
fi
# A resumed session keeps its crons under a new process: take over the files
# this session left behind, unless the process that wrote them still runs.
session=$(echo "$input" | jq -r '.session_id // empty')
if [ -n "$cron_key" ] && [ -n "$session" ]; then
  while IFS= read -r f; do
    owner=${f%/*}
    owner=${owner##*/}
    [ "$owner" = "$cron_key" ] && continue
    alive=$(ps -o lstart= -p "${owner%%-*}" 2>/dev/null | tr -cd '[:alnum:]' || true)
    [ "$owner" = "${owner%%-*}-$alive" ] && continue
    mkdir -p "$HOME/.claude/state/crons/$cron_key"
    mv "$f" "$HOME/.claude/state/crons/$cron_key/" 2>/dev/null || true
  done < <(grep -lxF -- "$session" "$HOME/.claude/state/crons"/*/* 2>/dev/null || true)
fi
for f in ${cron_key:+"$HOME/.claude/state/crons/$cron_key"/*}; do
  [ -f "$f" ] || continue
  read -r fire recurring created offset minutes < "$f"
  next=""
  if [ "$recurring" = "true" ]; then
    [ $(( created + 30 * 86400 )) -gt "$now" ] || continue
    if [ "$fire" -gt "$now" ]; then
      next=$fire
    elif [ -n "$minutes" ]; then
      base=$(( now - offset ))
      in_hour=$(( base % 3600 ))
      m_next=""
      for m in $minutes; do
        [ $(( m * 60 )) -gt "$in_hour" ] && { m_next=$m; break; }
      done
      [ -n "$m_next" ] || m_next=$(( ${minutes%% *} + 60 ))
      next=$(( base - in_hour + m_next * 60 + offset ))
    fi
  else
    [ "$fire" -gt "$now" ] || continue
    next=$fire
  fi
  cron_jobs=$(( cron_jobs + 1 ))
  if [ -n "$next" ] && { [ -z "$cron_next" ] || [ "$next" -lt "$cron_next" ]; }; then
    cron_next=$next
    cron_rep=""
    if [ "$recurring" = "true" ]; then
      cron_rep="↻"
      set -- $minutes
      if [ $# -gt 0 ]; then
        gap=$(( ${2:-$(( $1 + 60 ))} - $1 ))
        prev=$1 even=1
        for m in "$@"; do
          [ "$m" -ne "$prev" ] && [ $(( m - prev )) -ne "$gap" ] && even=0
          prev=$m
        done
        [ $(( $1 + 60 - prev )) -ne "$gap" ] && [ $# -gt 1 ] && even=0
        [ "$even" = 1 ] && { [ "$gap" -eq 60 ] && cron_rep+="1h" || cron_rep+="${gap}m"; }
      fi
    fi
  fi
done
if [ "$cron_jobs" -gt 0 ]; then
  cron_part="🕐 "
  [ -n "$cron_next" ] && cron_part+="$(date -r "$cron_next" +%H:%M)" || cron_part+="↻"
  [ -n "$cron_rep" ] && cron_part+=" ${dim}${cron_rep}${reset}"
  [ "$cron_jobs" -gt 1 ] && cron_part+=" ${dim}+$(( cron_jobs - 1 ))${reset}"
fi

# -- Assemble --
sections=()
[ -n "$git_part" ] && sections+=("$git_part")
[ -n "$ctx_part" ] && sections+=("$ctx_part")
[ -n "$rate_part" ] && sections+=("$rate_part")
[ -n "$model_part" ] && sections+=("$model_part")
[ -n "$wake_part" ] && sections+=("$wake_part")
[ -n "$cron_part" ] && sections+=("$cron_part")

out=""
for i in "${!sections[@]}"; do
  [ "$i" -gt 0 ] && out+=" ${dim}|${reset} "
  out+="${sections[$i]}"
done

printf '%s' "$out"
