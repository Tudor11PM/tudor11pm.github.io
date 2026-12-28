#!/bin/bash
# A session on the Mac: shows its key on lab-out, then does one job after the
# other. A job comes encrypted on lab-in (id.txt = RUN-NUMBER), brings its own
# job.sh, and its results go back encrypted on lab-out. Ends after 160 minutes,
# or 25 minutes without a new job.
set -u
O="$(brew --prefix openssl@3)/bin/openssl"; root="$PWD"; run="$(cat run.txt)"; export W="$RUNNER_TEMP/w"; mkdir -p "$W/answer" "$W/keep"
git config user.name lab; git config user.email lab@localhost
# several kinds of Mac are asked for, the first one that is free does the work
taken() { git fetch -q --depth 1 origin +lab-out:refs/remotes/origin/lab-out 2>/dev/null; case "$(git show origin/lab-out:state.txt 2>/dev/null)" in "$run "*|"$run-"*) return 0;; esac; return 1; }
taken && { echo "another one is at work"; exit 0; }
"$O" req -x509 -newkey rsa:3072 -nodes -keyout "$W/key" -out "$W/answer/cert.pem" -days 2 -subj /CN=runner 2>/dev/null
answer() {
  rm -rf "$W/out"; git worktree prune; git branch -D lab-out 2>/dev/null >/dev/null
  git worktree add -q --detach "$W/out"
  (cd "$W/out" && git checkout -q --orphan lab-out && git rm -rqf . && cp -R "$W/answer/." . && git add -Af . && git commit -qm "$1" && git push -qf origin lab-out)
}
echo "$run waiting" > "$W/answer/state.txt"; answer "waiting"
( export HOMEBREW_NO_AUTO_UPDATE=1; brew install ldid make xcodegen; git clone -q --recursive --depth 1 https://github.com/theos/theos "$HOME/theos"; git clone -q --recursive --depth 1 https://github.com/roothide/theos "$HOME/theos-roothide"; touch "$W/keep/tools" ) >/dev/null 2>&1 &
# the iOS versions that this Mac shall have, in the background
( for v in $(cat want.txt 2>/dev/null); do case $v in
  16*|17*|18*) xcodebuild -downloadPlatform iOS -buildVersion $v > "$W/keep/get$v.log" 2>&1 & ;;
  *) ( command -v xcodes || brew install xcodesorg/made/xcodes; script -q "$W/keep/get$v.log" sudo xcodes runtimes install "iOS $v" ) > /dev/null 2>&1 & ;; esac; done; wait ) &
# a job is stopped when the next one is there already
work() {
  ( cd "$W/pack" && RES="$W/res" exec perl -e 'setpgrp(0, 0); exec @ARGV' bash job.sh > "$W/res/job.txt" 2>&1 ) & local pid=$! n=0
  while kill -0 $pid 2>/dev/null; do
    sleep 1; n=$((n + 1)); [ $((n % 6)) = 0 ] || continue
    git fetch -q --depth 1 origin lab-in 2>/dev/null; local now="$(git show FETCH_HEAD:id.txt 2>/dev/null)"
    [ -n "$now" ] && [ "$now" != "$last" ] && { kill -KILL -$pid 2>/dev/null; pkill -9 -f "xcrun simctl"; pkill -9 simctl; echo "stopped for $now"; return 1; }
  done
  wait $pid 2>/dev/null; return 0
}
last=""; end=$((SECONDS + 160 * 60)); idle=$((SECONDS + 25 * 60))
while [ $SECONDS -lt $end ] && [ $SECONDS -lt $idle ]; do
  git fetch -q --depth 1 origin lab-in 2>/dev/null; id="$(git show FETCH_HEAD:id.txt 2>/dev/null)"
  case "$id" in "$run-end") break;; "$run-"*) ;; *) id="$last";; esac
  if [ "$id" != "$last" ]; then
    last="$id"; rm -rf "$W/pack" "$W/res"; mkdir -p "$W/pack" "$W/res"
    git show FETCH_HEAD:source.bin > "$W/source.bin"
    "$O" cms -decrypt -binary -inform DER -in "$W/source.bin" -inkey "$W/key" | tar -xzf - -C "$W/pack"
    work || continue
    [ "$(du -sm "$W/res" | cut -f1)" -gt 90 ] && find "$W/res" \( -name '*.mp4' -o -name '*.m4v' \) -delete
    tar -czf - -C "$W/res" . | "$O" cms -encrypt -binary -aes-256-cbc -outform DER -out "$W/answer/result.bin" "$root/me.pem"
    echo "$id done" > "$W/answer/state.txt"; answer "done"; echo "$id done at $SECONDS"; idle=$((SECONDS + 25 * 60))
  fi
  sleep 3
done
