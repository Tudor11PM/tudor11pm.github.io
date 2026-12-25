#!/bin/bash
# A session on the Mac: shows its key on lab2-out, then does one job after the
# other. A job comes encrypted on lab2-in (id.txt = RUN-NUMBER), brings its own
# job.sh, and its results go back encrypted on lab2-out. Ends after 160 minutes,
# or 25 minutes without a new job.
set -u
O="$(brew --prefix openssl@3)/bin/openssl"; root="$PWD"; run="$(cat run.txt)"; export W="$RUNNER_TEMP/w"; mkdir -p "$W/answer" "$W/keep"
git config user.name lab; git config user.email lab@localhost
"$O" req -x509 -newkey rsa:3072 -nodes -keyout "$W/key" -out "$W/answer/cert.pem" -days 2 -subj /CN=runner 2>/dev/null
answer() {
  rm -rf "$W/out"; git worktree prune; git branch -D lab2-out 2>/dev/null >/dev/null
  git worktree add -q --detach "$W/out"
  (cd "$W/out" && git checkout -q --orphan lab2-out && git rm -rqf . && cp -R "$W/answer/." . && git add -Af . && git commit -qm "$1" && git push -qf origin lab2-out)
}
echo "$run waiting" > "$W/answer/state.txt"; answer "waiting"
( export HOMEBREW_NO_AUTO_UPDATE=1; brew install ldid make xcodegen; git clone -q --recursive --depth 1 https://github.com/theos/theos "$HOME/theos"; git clone -q --recursive --depth 1 https://github.com/roothide/theos "$HOME/theos-roothide"; touch "$W/keep/tools" ) >/dev/null 2>&1 &
last=""; end=$((SECONDS + 160 * 60)); idle=$((SECONDS + 25 * 60))
while [ $SECONDS -lt $end ] && [ $SECONDS -lt $idle ]; do
  git fetch -q --depth 1 origin lab2-in 2>/dev/null; id="$(git show FETCH_HEAD:id.txt 2>/dev/null)"
  case "$id" in "$run-end") break;; "$run-"*) ;; *) id="$last";; esac
  if [ "$id" != "$last" ]; then
    last="$id"; rm -rf "$W/pack" "$W/res"; mkdir -p "$W/pack" "$W/res"
    git show FETCH_HEAD:source.bin > "$W/source.bin"
    "$O" cms -decrypt -binary -inform DER -in "$W/source.bin" -inkey "$W/key" | tar -xzf - -C "$W/pack"
    (cd "$W/pack" && RES="$W/res" bash job.sh > "$W/res/job.txt" 2>&1)
    [ "$(du -sm "$W/res" | cut -f1)" -gt 90 ] && find "$W/res" \( -name '*.mp4' -o -name '*.m4v' \) -delete
    tar -czf - -C "$W/res" . | "$O" cms -encrypt -binary -aes-256-cbc -outform DER -out "$W/answer/result.bin" "$root/me.pem"
    echo "$id done" > "$W/answer/state.txt"; answer "done"; echo "$id done at $SECONDS"; idle=$((SECONDS + 25 * 60))
  fi
  sleep 3
done
