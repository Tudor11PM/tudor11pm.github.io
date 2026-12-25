#!/bin/bash
# One build: shows its key on lab-out, waits for the source on lab-in, compiles
# the tweaks named in tweaks.txt, answers on lab-out, ends.
set -u
O="$(brew --prefix openssl@3)/bin/openssl"; root="$PWD"; run="$(cat run.txt)"; W="$RUNNER_TEMP/w"; mkdir -p "$W/answer" "$W/pack" "$W/res"
git config user.name lab; git config user.email lab@localhost
"$O" req -x509 -newkey rsa:3072 -nodes -keyout "$W/key" -out "$W/answer/cert.pem" -days 2 -subj /CN=runner 2>/dev/null
answer() {
  rm -rf "$W/out"; git worktree prune; git branch -D lab-out 2>/dev/null
  git worktree add -q --detach "$W/out"
  (cd "$W/out" && git checkout -q --orphan lab-out && git rm -rqf . && cp -R "$W/answer/." . && git add -Af . && git commit -qm "$1" && git push -qf origin lab-out)
}
echo "$run waiting" > "$W/answer/state.txt"; answer "waiting"
git clone -q --recursive --depth 1 https://github.com/theos/theos "$HOME/theos"
git clone -q --recursive --depth 1 https://github.com/roothide/theos "$HOME/theos-roothide"
brew install ldid make >/dev/null 2>&1
for i in $(seq 1 120); do
  git fetch -q --depth 1 origin lab-in 2>/dev/null && [ "$(git show FETCH_HEAD:id.txt)" = "$run" ] && break
  [ "$i" = 120 ] && { echo "no source came"; exit 1; }
  sleep 8
done
git show FETCH_HEAD:source.bin > "$W/source.bin"
"$O" cms -decrypt -binary -inform DER -in "$W/source.bin" -inkey "$W/key" | tar -xzf - -C "$W/pack" || exit 1
export PATH="$(brew --prefix make)/libexec/gnubin:$PATH"
cd "$W/pack"
xargs -n 1 -P 3 ./build.sh < tweaks.txt > "$W/res/build.txt" 2>&1; echo "rc $?" >> "$W/res/build.txt"
xcodebuild -version >> "$W/res/build.txt"
while read -r t; do mkdir -p "$W/res/$t"; cp "$t"/out/*.deb "$t/build.log" "$W/res/$t/" 2>/dev/null; done < tweaks.txt
if [ -d lab ]; then # tries them in the iPhone simulator, pictures and logs go into the answer
  export HOMEBREW_NO_AUTO_UPDATE=1; brew install xcodegen >/dev/null 2>&1
  if ! xcrun simctl list runtimes | grep -q "iOS 17"; then xcodebuild -downloadPlatform iOS -buildVersion 17.5 > "$W/res/runtime.txt" 2>&1; xcrun simctl list runtimes >> "$W/res/runtime.txt"; fi
  python3 lab/build.py "$W/pack" "$W/sim" $(cat lab.txt 2>/dev/null || cat tweaks.txt) > "$W/res/sim-build.txt" 2>&1
  python3 lab/lab.py "$W/pack" "$W/sim" $(cat lab.txt 2>/dev/null || cat tweaks.txt) > "$W/res/sim.txt" 2>&1
  cp -R "$W/sim/results" "$W/res/sim" 2>/dev/null
  find "$W/res/sim" -name '*.png' | while read -r f; do sips -Z 1100 -s format jpeg "$f" --out "${f%.png}.jpg" >/dev/null 2>&1 && rm "$f"; done # GitHub takes files up to 100 MB
  du -sh "$W/res"
fi
cd "$root"
[ "$(du -sm "$W/res" | cut -f1)" -gt 90 ] && find "$W/res" \( -name '*.mp4' -o -name '*.m4v' \) -delete # a film is not worth the round
tar -czf - -C "$W/res" . | "$O" cms -encrypt -binary -aes-256-cbc -outform DER -out "$W/answer/result.bin" me.pem
echo "$run done" > "$W/answer/state.txt"; ls -la "$W/answer"; answer "done"
