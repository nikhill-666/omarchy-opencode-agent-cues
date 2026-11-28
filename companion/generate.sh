#!/usr/bin/env bash
# Render the agent-sound clips from the local ttsd service.
#
#   ./generate.sh                 # all categories, default voice
#   AGENT_SOUNDS_VOICE=af_nicole ./generate.sh
#   ./generate.sh done question   # only some categories
#
# Output: ~/.config/opencode/sounds/<category>/*.wav
# ttsd caches by text+voice+speed, so re-running is cheap.
set -euo pipefail

TTSD="${TTSD_URL:-http://127.0.0.1:8731}"
VOICE="${AGENT_SOUNDS_VOICE:-bf_emma}"
OUT="${AGENT_SOUNDS_DIR:-$HOME/.config/opencode/sounds}"

done_phrases=(
  "Done."
  "Finished."
  "All done."
  "That's it."
  "All wrapped up."
  "Ready when you are."
  "Complete."
  "There we go."
  "Handled."
  "Done and dusted."
  "That's sorted."
  "All finished."
  "Your move."
  "Task complete."
  "That's taken care of."
  "Finished up."
)

question_phrases=(
  "Question for you."
  "I need your input."
  "Your call."
  "I have a question."
  "Waiting on you."
  "Need a decision."
  "What do you think?"
  "Over to you."
  "One quick question."
  "Which way do you want to go?"
  "I could use your answer."
  "Ready for your answer."
  "I'm stuck until you answer."
)

permission_phrases=(
  "I need permission."
  "May I proceed?"
  "Waiting for approval."
  "Needs your say-so."
  "Permission, please."
  "Can I go ahead?"
  "Approval needed."
  "Sign off?"
  "I need the go-ahead."
  "Your approval, please."
)

error_phrases=(
  "That didn't work."
  "Something went wrong."
  "I hit a problem."
  "That failed."
  "Ran into an error."
  "It broke."
  "That's not right."
  "We have a problem."
  "That attempt failed."
  "I couldn't finish that."
  "There's an error."
  "That went sideways."
)

slugify() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]' \
    | sed -e "s/[’']//g" -e 's/[^a-z0-9]\+/-/g' -e 's/^-//' -e 's/-$//'
}

render_category() {
  local category=$1
  shift
  local phrases=("$@")
  local dir="$OUT/$category"
  mkdir -p "$dir"

  local i=0
  local text path name tmp
  for text in "${phrases[@]}"; do
    i=$((i + 1))
    name=$(printf '%02d-%s.wav' "$i" "$(slugify "$text")")
    path=$(curl -fsSG "$TTSD/audio" \
      --data-urlencode "text=$text" \
      --data-urlencode "voice=$VOICE" \
      --data-urlencode "speed=1.0" \
      --data-urlencode "path_only=1" \
      | jq -r '.path')
    if [[ -z $path || $path == null || ! -f $path ]]; then
      echo "failed to render: $text" >&2
      exit 1
    fi
    tmp="$dir/.$name.tmp"
    cp -- "$path" "$tmp"
    mv -- "$tmp" "$dir/$name"
    printf '  %s\n' "$category/$name"
  done
}

categories=("$@")
((${#categories[@]})) || categories=(done question permission error)

for category in "${categories[@]}"; do
  case "$category" in
    done) render_category done "${done_phrases[@]}" ;;
    question) render_category question "${question_phrases[@]}" ;;
    permission) render_category permission "${permission_phrases[@]}" ;;
    error) render_category error "${error_phrases[@]}" ;;
    *) echo "unknown category: $category" >&2; exit 1 ;;
  esac
done

echo "voice: $VOICE"
echo "sounds: $OUT"
