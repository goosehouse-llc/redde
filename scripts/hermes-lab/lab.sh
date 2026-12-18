#!/bin/zsh
# A regression check for how Redde names models and providers to Hermes, against unmodified Hermes
# releases. It runs each release on loopback with an isolated HERMES_HOME and two stub model
# endpoints that record which one a turn reached, then sends the requests the app sends.
#
#   scripts/hermes-lab/lab.sh run [tag ...]        every scenario on each release (default: DEFAULT_TAGS below)
#   scripts/hermes-lab/lab.sh run --app [tag ...]  the same, plus the app's own transport code (EchoTests)
#   scripts/hermes-lab/lab.sh approvals [tag ...]  the app's Dashboard client asked before a command runs
#   scripts/hermes-lab/lab.sh signin [tag ...]     the app's Dashboard client signs in through a browser
#   scripts/hermes-lab/lab.sh admin [tag ...]      the Gateway screen's routes: status, MCP servers, logs, a restart
#   scripts/hermes-lab/lab.sh controls [tag ...]   a conversation's own switches (run without asking, fast mode) and a move to a project
#   scripts/hermes-lab/lab.sh todos [tag ...]      the agent's task list as a checklist, live and reopened, on both Hermes connections
#   scripts/hermes-lab/lab.sh files [tag ...]      the file browser: list, upload, download, edit text, make folders, delete
#   scripts/hermes-lab/lab.sh plugin [tag ...]     the notification plugin installed through the Dashboard (fetches it from GitHub)
#   scripts/hermes-lab/lab.sh apps [tag ...]       MCP Apps: a tool's own screen listed, its call kept, its page and calls, on both connections
#   scripts/hermes-lab/lab.sh push [tag ...]       the push plugin: pairing, and a note for everything it announces
#   scripts/hermes-lab/lab.sh grouppush [tag ...]  the push plugin's group chat notes: bots' messages and waits
#   scripts/hermes-lab/lab.sh leave [tag ...]      Leave-By Alerts' traffic re-check: wakes said over the Dashboard, sent to one device
#   scripts/hermes-lab/lab.sh goals [tag ...]      goals (Kanban cards in triage, check-ins with progress), skipping a run, email watches
#   scripts/hermes-lab/lab.sh lists [tag ...]      the person's lists: redde_list in a turn, the app's lists list / lists do
#   scripts/hermes-lab/lab.sh followthrough [tag ...]  Follow-Through: bills, trips, meetings, usual buys, Paperless (in the day)
#   scripts/hermes-lab/lab.sh plan [tag ...]        Plan For It: the turn's note, the card's answer, a later pick sent at its time
#   scripts/hermes-lab/lab.sh planonly [tag ...]    a reply that was only the plan goes on to the answer (Hermes 0.22+)
#   scripts/hermes-lab/lab.sh work [tag ...]       workstreams: redde_work starts a hidden chat that works, ends and reports back
#   scripts/hermes-lab/lab.sh workapi [tag ...]    the same over the Hermes API: run by the gateway, answered from the Work sheet
#   scripts/hermes-lab/lab.sh runon [tag ...]      a job's own model (Run On): set over the Dashboard, by the plugin from a mark, and back
#   scripts/hermes-lab/lab.sh push --app [tag ...] the same, then the app pairs both ways and reads a notification
#   scripts/hermes-lab/lab.sh device [tag ...]     phone tools: the agent calls one, a stand-in phone answers, on both connections
#   scripts/hermes-lab/lab.sh device --app [tag ...] the same, then the app's own service carries one out
#   scripts/hermes-lab/lab.sh switch [tag ...]     a turn left for another conversation goes on (issue 12), then the app's conversation
#   scripts/hermes-lab/lab.sh projects [tag ...]   projects made in the app: a folder in ~/Projects (the lab's own home), a conversation in it
#   scripts/hermes-lab/lab.sh search [tag ...]     searching inside messages: words said on either connection, found through the Dashboard
#   scripts/hermes-lab/lab.sh surface [tag ...]    a chat reopened after a restart is still told it is in the app, not a terminal (issue 86)
#   scripts/hermes-lab/lab.sh context [tag ...]    Settings' context and memory files, found where Hermes keeps them (issue 15)
#   scripts/hermes-lab/lab.sh speech [tag ...]     replies read out with the voice Hermes is set up with, streamed and whole (issue 7)
#   scripts/hermes-lab/lab.sh pictures [tag ...]   pictures sent from the app kept where other clients find them, on both connections (issue 18)
#   scripts/hermes-lab/lab.sh status [tag ...]     the chat list's marks: working, waiting on a person, unread, on both connections
#   scripts/hermes-lab/lab.sh bots [tag ...]       bots: each profile's own chat, hidden from the list, and bots messaging bots
#   scripts/hermes-lab/lab.sh asks [tag ...]       Ask Me First: a bot's message_agent held for the person, denied, allowed, let through
#   scripts/hermes-lab/lab.sh groups [tag ...]     group chats: a room of bots made, talked to, a bot tagged, stopped, renamed, disbanded
#   scripts/hermes-lab/lab.sh runs [tag ...]       Hermes API turns as runs: left, taken up again, stopped, sent twice (app check)
#   scripts/hermes-lab/lab.sh apibots [tag ...]    a bot on the Hermes API alone: a profile with its own key at /p/<name>/ (app check)
#   scripts/hermes-lab/lab.sh butler [--app] [tag ...]  the main profile hands coding to a claude bot (kanban), Claude Code
#                                                  runs on another machine over SSH, the patch comes back and is applied
#                                                  after asking; --app: the app's open conversation gets that question
#   scripts/hermes-lab/lab.sh open [tag ...]      a Dashboard with no sign-in: the app reads its token off the page, survives restarts
#   scripts/hermes-lab/lab.sh fixtures [tag ...]   the raw answers the app parses, saved for EchoTests/HermesReplayTests
#                                                  (default: every release already installed here; nothing is installed)
#   scripts/hermes-lab/lab.sh up <tag> <scenario>  leave one lab running (API :18642, Dashboard :19119)
#   scripts/hermes-lab/lab.sh down
#
# Releases are cloned and installed once into $REDDE_LAB_HOME (default ~/.cache/redde-hermes-lab);
# nothing touches ~/.hermes. Needs git, uv and python3. See README.md here for what is covered.
set -euo pipefail

HERE="${0:A:h}"
REPO="${HERE:h:h}"
LAB_HOME="${REDDE_LAB_HOME:-$HOME/.cache/redde-hermes-lab}"
DEFAULT_TAGS=(v2026.8.31 v2026.9.14 v2026.9.24)   # Hermes 0.21.0, 0.21.3, 0.21.5
SCENARIOS=(named two bare keyed leftover)
SIMULATOR="${REDDE_LAB_SIMULATOR:-iPhone 17 Pro}"
export LAB_HITS="$LAB_HOME/hits.jsonl"
export LAB_TARGET="$LAB_HOME/redde-lab-target"   # what the stub's "danger" command deletes
export LAB_APNS="$LAB_HOME/apns.jsonl"           # what the push scenario's stand-in for Apple received

install() {
  local tag="$1" dir="$LAB_HOME/hermes-$1" py=3.12
  # 0.22 declares every dependency for Python 3.14 only: on 3.12 it installs none and can't start.
  [[ "$tag" == v2026.* ]] || py=3.14
  [[ -x "$dir/.venv/bin/hermes" ]] && return
  echo "installing Hermes $tag into $dir …"
  rm -rf "$dir"
  git -c advice.detachedHead=false clone -q --depth 1 --branch "$tag" https://github.com/NousResearch/hermes-agent.git "$dir" 2>/dev/null
  (cd "$dir" && uv venv -q --python $py .venv && VIRTUAL_ENV="$dir/.venv" uv pip install -q -e ".[web,mcp]" aiohttp websockets)
}

# The MCP SDK, for a copy installed before the lab asked for it: Hermes can't test an MCP server without.
with_mcp() {
  local dir="$LAB_HOME/hermes-$1"
  "$dir/.venv/bin/python" -c "import mcp" 2>/dev/null && return
  echo "adding the MCP SDK to Hermes $1 …"
  (cd "$dir" && VIRTUAL_ENV="$dir/.venv" uv pip install -q -e ".[web,mcp]")
}

down() {
  [[ -f "$LAB_HOME/pids" ]] || return 0
  while read -r pid; do kill "$pid" 2>/dev/null || true; done < "$LAB_HOME/pids"
  rm -f "$LAB_HOME/pids"
  # A gateway that the Dashboard restarted (lab.sh admin) is a new process no list here has: it
  # is the lab's if it is a Hermes listening on the lab's API port.
  local pid
  for pid in $(lsof -ti tcp:18642 -sTCP:LISTEN 2>/dev/null); do
    [[ "$(ps -o command= -p "$pid" 2>/dev/null)" == *hermes* ]] && kill "$pid" 2>/dev/null || true
  done
  sleep 1
}

up() {
  local tag="$1" scenario="$2" hermes="$LAB_HOME/hermes-$1/.venv/bin/hermes"
  [[ -f "$HERE/scenarios/$scenario.yaml" ]] || { echo "no scenario '$scenario' (have: $SCENARIOS approval admin push speech speech-whole)"; exit 2; }
  install "$tag"
  [[ "$scenario" == admin ]] && with_mcp "$tag"
  down
  rm -rf "$LAB_HOME"/run-*(N) 2>/dev/null || true
  local run="$LAB_HOME/run-$$-$RANDOM"
  mkdir -p "$run/.hermes"
  export HERMES_HOME="$run/.hermes"
  # (@LAB@ in a scenario is this folder: a voice that runs one of the lab's scripts.)
  sed "s#@LAB@#$HERE#g" "$HERE/scenarios/$scenario.yaml" > "$HERMES_HOME/config.yaml"
  # LAB_NO_API=1: a Hermes whose API was never set up (a Dashboard-only install): no key, so the
  # gateway serves no API until one is given (Redde's Turn On Workstreams, lab.sh worksetup).
  if [[ -n "${LAB_NO_API:-}" ]]; then
    print -l "API_SERVER_PORT=18642" "API_SERVER_HOST=127.0.0.1" > "$HERMES_HOME/.env"
  else
    print -l "API_SERVER_ENABLED=true" "API_SERVER_KEY=labkey-labkey-labkey" "API_SERVER_PORT=18642" "API_SERVER_HOST=127.0.0.1" > "$HERMES_HOME/.env"
  fi
  # LAB_WEBAPP=1 (0.23 and later): the gateway serves the Dashboard itself, on :19120, and its
  # WebSocket goes to Hermes's canonical session owner (`gateway.ready` says `session_authority`),
  # which takes other request shapes than `hermes serve` on :19119 (GitHub issue 81).
  # With a scenario that has a login, the Webapp has a public address too, so it asks for that login
  # (the gateway's listener never puts its token in the page, so a phone signs in).
  if [[ -n "${LAB_WEBAPP:-}" ]]; then
    print -l "webapp:" "  enabled: true" "  host: 127.0.0.1" "  port: 19120" >> "$HERMES_HOME/config.yaml"
    # (LAB_WEBAPP=open: no public address, so no login, whatever the scenario: its token, kept in
    # .hermes/webapp/session-token, lets a script in.)
    [[ "$LAB_WEBAPP" != open && "$scenario" == (approval|admin|push|speech|speech-whole|butler) ]] && print "  public_url: http://redde-lab.test:19120" >> "$HERMES_HOME/config.yaml"
  fi
  # The Dashboard's login, for the scenarios that turn it on.
  [[ "$scenario" == (approval|admin|push|speech|speech-whole|butler) ]] && print -l "HERMES_DASHBOARD_BASIC_AUTH_USERNAME=lab" "HERMES_DASHBOARD_BASIC_AUTH_PASSWORD=labpass-labpass" \
    "HERMES_DASHBOARD_BASIC_AUTH_SECRET=0123456789abcdef0123456789abcdef0123456789abcdef" >> "$HERMES_HOME/.env"
  # An MCP server for the admin scenario to switch and test: the lab's own stand-in, off at first.
  [[ "$scenario" == admin ]] && print -l "mcp_servers:" "  lab-notes:" "    command: python3" "    args: [\"$HERE/mcp_stub.py\"]" "    enabled: false" >> "$HERMES_HOME/config.yaml"
  # MCP Apps (lab.sh apps): a server whose tool has a screen of its own.
  [[ -n "${LAB_APPS:-}" && "$scenario" != admin ]] && print -l "mcp_servers:" "  labapps:" "    command: python3" "    args: [\"$HERE/mcp_apps_stub.py\"]" >> "$HERMES_HOME/config.yaml"
  : > "$LAB_HITS"
  : > "$LAB_APNS"
  # A skill that needs a secret, for the stub's "lab:secret": opening it makes Hermes ask for one.
  mkdir -p "$HERMES_HOME/skills/lab-secret"
  print -l -- "---" "name: lab-secret" "description: Lab only. A skill that needs a secret." "required_environment_variables:" \
    "  - name: LAB_SECRET_TOKEN" "    prompt: Enter the lab token" "---" "" "# Lab secret" "" "Say hello." > "$HERMES_HOME/skills/lab-secret/SKILL.md"
  # A plain skill, for a slash command that becomes the turn (GitHub #64: /<skill> came back as its own words).
  mkdir -p "$HERMES_HOME/skills/lab-hello"
  print -l -- "---" "name: lab-hello" "description: Lab only. A plain skill." "---" "" "# Lab hello" "" "Say hello." > "$HERMES_HOME/skills/lab-hello/SKILL.md"
  # The push scenario: the plugin from this repository, the relay on this machine (the Worker's
  # own code under Node) and a stand-in for Apple that records what it is sent.
  if [[ "$scenario" == push ]]; then
    mkdir -p "$HERMES_HOME/plugins"
    # (LAB_PLUGIN=<folder>: another copy of the plugin, an older release's, for what the app does with one.)
    cp -R "${LAB_PLUGIN:-$REPO/companion/hermes-plugin/redde-push}" "$HERMES_HOME/plugins/redde-push"
    export REDDE_PUSH_RELAY=http://127.0.0.1:18980   # the relay the plugin offers an app that pairs over the Dashboard
  else
    unset REDDE_PUSH_RELAY 2>/dev/null || true
  fi
  if [[ "$scenario" == butler ]]; then
    butler_setup "$run" || return 1
    export LAB_BUTLER="$run" LAB_HOOK_LOG="$run/hook.jsonl" PATH="$run/bin:$PATH"
  else
    unset LAB_BUTLER LAB_HOOK_LOG 2>/dev/null || true
  fi
  # A bot that answers over the Hermes API by itself (LAB_API_BOT=<name>): a profile made before
  # the gateway starts (which settles then whether it serves other profiles, at /p/<name>/), with
  # an API key of its own, "<name>key-<name>key-<name>key", and nothing else in its .env. In a
  # home of its own: Hermes 0.21.0 writes a command for each new profile in ~/.local/bin.
  if [[ -n "${LAB_API_BOT:-}" ]]; then
    (export HOME="$run/home"; mkdir -p "$HOME"; "$hermes" profile create "$LAB_API_BOT" --clone --no-alias > "$run/profile.log" 2>&1)
    print "API_SERVER_KEY=${LAB_API_BOT}key-${LAB_API_BOT}key-${LAB_API_BOT}key" > "$HERMES_HOME/profiles/$LAB_API_BOT/.env"
    # Its own copy of Redde's plugin (the clone has the main profile's): LAB_BOT_PLUGIN=<folder> puts
    # another in its place, an older release's, and LAB_BOT_PLUGIN=none leaves the bot without one.
    if [[ -n "${LAB_BOT_PLUGIN:-}" ]]; then
      rm -rf "$HERMES_HOME/profiles/$LAB_API_BOT/plugins/redde-push"
      [[ "$LAB_BOT_PLUGIN" == none ]] || cp -R "$LAB_BOT_PLUGIN" "$HERMES_HOME/profiles/$LAB_API_BOT/plugins/redde-push"
    fi
  fi
  # And one with the main profile's key (LAB_API_BOT_SHARED=<name>): cloned, and the main key put in
  # its .env, as a person does for it (0.21.0's clone copies it; 0.21.3 and later leave it out).
  if [[ -n "${LAB_API_BOT_SHARED:-}" ]]; then
    (export HOME="$run/home"; mkdir -p "$HOME"; "$hermes" profile create "$LAB_API_BOT_SHARED" --clone --no-alias >> "$run/profile.log" 2>&1)
    grep -q "^API_SERVER_KEY=" "$HERMES_HOME/profiles/$LAB_API_BOT_SHARED/.env" 2>/dev/null \
      || print "API_SERVER_KEY=labkey-labkey-labkey" >> "$HERMES_HOME/profiles/$LAB_API_BOT_SHARED/.env"
  fi
  # No real keys may leak in: the point is to see where an unkeyed fallback goes.
  unset OPENROUTER_API_KEY OPENAI_API_KEY ANTHROPIC_API_KEY HERMES_INFERENCE_PROVIDER 2>/dev/null || true
  (cd "$run"
   # A home of the lab's own for the checks that write to ~ on the server (projects in ~/Projects).
   # LAB_OWN_HOME=run: the run itself is home, so ~/.hermes is the lab's Hermes as on a real install
   # (what `hermes -p <bot>` finds when Hermes hands a bot's schedule to its Bot Chat).
   if [[ "${LAB_OWN_HOME:-}" == run ]]; then export HOME="$run"
   elif [[ -n "${LAB_OWN_HOME:-}" ]]; then export HOME="$run/home"; mkdir -p "$HOME"; fi
   nohup python3 "$HERE/stub_llm.py" 18801 A alpha,beta > stubA.log 2>&1 & echo $! > "$LAB_HOME/pids"
   nohup python3 "$HERE/stub_llm.py" 18802 B gamma > stubB.log 2>&1 & echo $! >> "$LAB_HOME/pids"
   if [[ "$scenario" == push ]]; then
     nohup python3 "$HERE/fake_apns.py" 18990 > apns.log 2>&1 & echo $! >> "$LAB_HOME/pids"
     nohup node "$REPO/companion/push-relay/test/local.mjs" 18980 http://127.0.0.1:18990 > relay.log 2>&1 & echo $! >> "$LAB_HOME/pids"
   fi
   if [[ "$scenario" == butler ]]; then
     nohup /usr/sbin/sshd -D -e -f "$run/ssh/sshd_config" > sshd.log 2>&1 & echo $! >> "$LAB_HOME/pids"
   fi
   nohup "$hermes" serve --host 127.0.0.1 --port 19119 --skip-build > serve.log 2>&1 & echo $! >> "$LAB_HOME/pids"
   nohup "$hermes" gateway run > gateway.log 2>&1 & echo $! >> "$LAB_HOME/pids")
  local serve=000 api=000
  for _ in {1..120}; do
    serve=$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:19119/api/status 2>/dev/null || true)
    api=$(curl -s -o /dev/null -w '%{http_code}' http://127.0.0.1:18642/health 2>/dev/null || true)
    [[ "$serve" == 200 && "$api" == 200 ]] && return 0
    # (No API to ask: the gateway says it's running in its log.)
    [[ -n "${LAB_NO_API:-}" && "$serve" == 200 ]] && grep -q "Gateway housekeeping started" "$HERMES_HOME/logs/agent.log" 2>/dev/null && return 0
    sleep 1
  done
  echo "lab did not come up (serve=$serve api=$api); logs in $run"
  # The next lab clears those logs away: say now what the two last wrote.
  tail -n 8 "$run/serve.log" "$run/gateway.log" 2>/dev/null | cut -c1-300
  return 1
}

# The app's own transport code against the running lab. The simulator shares the Mac's loopback.
APP_DEVICE=""
XCODE_ARGS=()

# Once per run: pick the simulator, boot it, and build the test bundle.
pick_simulator() {
  # A name can match several simulators (one per runtime); xcodebuild wants exactly one. A
  # simulator's own id (REDDE_LAB_SIMULATOR=<udid>) says which without doubt.
  APP_DEVICE=$(xcrun simctl list devices available | grep -F -e "$SIMULATOR (" -e "($SIMULATOR)" | head -1 | grep -oE '[0-9A-F]{8}(-[0-9A-F]{4}){3}-[0-9A-F]{12}' || true)
  [[ -n "$APP_DEVICE" ]] || { echo "no simulator named '$SIMULATOR' (set REDDE_LAB_SIMULATOR)"; return 1; }
  xcrun simctl bootstatus "$APP_DEVICE" -b > /dev/null 2>&1 || true
}

app_prepare() {
  pick_simulator || return 1
  XCODE_ARGS=(-project Echo.xcodeproj -scheme Echo -destination "platform=iOS Simulator,id=$APP_DEVICE"
              -derivedDataPath DerivedData -only-testing:EchoTests/${1:-HermesLabTests})
  echo "building EchoTests for the app check …"
  (cd "$REPO" && xcodebuild build-for-testing $XCODE_ARGS 2>&1 | grep -E ": error: |BUILD FAILED" || true)
}

app_check() {
  local out=""
  # The simulator sometimes refuses to launch the test host ("failed to launch", no test result),
  # or hangs doing so; that says nothing about the app, so try again, five minutes at most each.
  for _ in 1 2 3 4 5 6; do
    out=$(cd "$REPO" && perl -e 'alarm 300; exec @ARGV' xcodebuild test-without-building $XCODE_ARGS 2>&1 || true)
    [[ "$out" == *"  PASS"* || "$out" == *"  FAIL"* || "$out" == *"LAB SKIP"* ]] && break
    sleep 8
  done
  echo "App transport (${XCODE_ARGS[-1]#-only-testing:})"
  echo "$out" | grep -E "^  (PASS|FAIL|----)|LAB SKIP" || echo "  the test host never launched"
  [[ "$out" == *"TEST EXECUTE SUCCEEDED"* && "$out" == *"  PASS"* && "$out" != *"  FAIL"* ]]
}

# Leaving a conversation while the agent works in it (GitHub issue 12): what Hermes does with a
# turn nobody listens to any more (switch_check.py), then the app's own conversation leaving one
# and coming back to it on both connections (HermesLabSwitchTests).
switch() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  app_prepare HermesLabSwitchTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / approval"
    if ! up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" switch_check.py) || failed+=("$tag (host)")
    app_check || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# The chat list's marks: what Hermes says while a conversation's turn runs, while it waits on a
# person, and about replies nobody has read, on both connections (status_check.py), then the app's
# own ChatActivity with its clients (HermesLabStatusTests).
list_status() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  app_prepare HermesLabStatusTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / approval"
    if ! up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" status_check.py) || failed+=("$tag (host)")
    app_check || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Cards: the stand-in model calls the Redde plugin's redde_show, and the app has the cards live and
# read back on both connections; turned off, the tool isn't offered (HermesLabCardsTests).
cards() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  app_prepare HermesLabCardsTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / push (cards)"
    if ! up "$tag" push; then failed+=("$tag (lab)"); continue; fi
    app_check || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# MCP Apps (2026-12-11): a tool with a screen of its own (mcp_apps_stub.py), called by the agent
# ("lab:app"); the plugin lists it, keeps the call, hands over the page, and lets the page call its
# server's tools that screens may call, on both connections (HermesLabAppsTests).
apps() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  app_prepare HermesLabAppsTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / push (apps)"
    if ! LAB_APPS=1 up "$tag" push; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" apps_check.py) || failed+=("$tag (host)")
    app_check || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# All Servers: the lab's Hermes saved as two servers, by its Dashboard and by its Hermes API, and a
# third that is off; each listed on its own, tagged, the one that is off named (HermesLabAllServersTests).
servers() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  app_prepare HermesLabAllServersTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / approval"
    if ! up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    app_check || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# The agent's task list: the stub writes one with Hermes's to-do tool and merges into it, and the
# app has to have the list after each, live and from the stored transcript, on both connections.
plugin() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  app_prepare HermesLabPluginTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / approval"
    if ! up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    app_check || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

files() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  app_prepare HermesLabFilesTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / approval"
    if ! up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    app_check || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

todos() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  app_prepare HermesLabTodoTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / approval"
    if ! up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    app_check || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Group chats (Hermes's hosted bot rooms): what Hermes does with a room (groups_check.py), then the
# app's own client and room following (HermesLabGroupsTests). LAB_HOST_ONLY=1 skips the app.
groups() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  [[ -n "${LAB_HOST_ONLY:-}" ]] || app_prepare HermesLabGroupsTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / approval"
    # (A home of the lab's own: Hermes 0.21.0 puts a command for each new profile in ~/.local/bin.)
    if ! LAB_OWN_HOME=1 up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" groups_check.py) || failed+=("$tag (host)")
    if [[ -z "${LAB_HOST_ONLY:-}" ]]; then
      LAB_OWN_HOME=1 up "$tag" approval || { failed+=("$tag (lab)"); continue; }
      app_check || failed+=("$tag")
    fi
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Bots on the Hermes API alone, with no Dashboard login: a profile "scout" with an API key of its
# own (LAB_API_BOT) and one "pip" with the main key in its .env (LAB_API_BOT_SHARED), which
# the gateway serves at /p/<name>/ (0.21.3 and earlier only with
# gateway.multiplex_profiles on, here GATEWAY_MULTIPLEX_PROFILES), and the app's own client adding
# it, talking in its chat, answering a command's approval there, and taking a run left mid-reply
# up again by the bot's own address and key (HermesLabAPIBotsTests).
apibots() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  app_prepare HermesLabAPIBotsTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / approval, a bot with its own API key"
    if ! LAB_API_BOT=scout LAB_API_BOT_SHARED=pip GATEWAY_MULTIPLEX_PROFILES=true LAB_OWN_HOME=1 up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    app_check || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# The butler: the main profile ("Sol") hands a coding task to a "claude" bot on the kanban board; the
# bot's worker runs Claude Code (fakebin/claude, the lab's stand-in) on "Workbox" through its SSH
# terminal; Sol, woken when the card is done, applies the patch as it is, and Hermes asks first
# (ask_before_writes.py). "Workbox" is this Mac through an SSH server of the lab's own on 18222 with
# its own keys, known-hosts file and home: nothing touches ~/.ssh. Its login is fenced off from the
# Hermes home and the host's repository (sandbox-exec), as a second machine would be. The main
# profile's .env holds a canary the bot must never see.
butler_setup() {
  local run="$1" ssh="$1/ssh" user
  user="$(id -un)"
  mkdir -p "$ssh" "$run/bin" "$run/workbox/home/work" "$run/host" "$run/kanban-work"
  print "LAB_CANARY_KEY=canary-$RANDOM$RANDOM$RANDOM" >> "$HERMES_HOME/.env"
  ssh-keygen -q -t ed25519 -N "" -C lab-host -f "$ssh/host_key"
  ssh-keygen -q -t ed25519 -N "" -C lab-client -f "$ssh/client_key"
  cp "$ssh/client_key.pub" "$ssh/authorized_keys"
  local fence="(version 1)(allow default)(deny file-read* file-write* (subpath \"$run/.hermes\") (subpath \"$run/host\"))"
  print -l "#!/bin/sh" "export HOME='$run/workbox/home' LAB_RUN='$run' PATH='$HERE/fakebin:/usr/bin:/bin:/usr/sbin:/sbin'" 'cd "$HOME"' \
    "FENCE='$fence'" \
    'if [ -n "$SSH_ORIGINAL_COMMAND" ]; then exec /usr/bin/sandbox-exec -p "$FENCE" /bin/bash -c "$SSH_ORIGINAL_COMMAND"; fi' \
    'exec /usr/bin/sandbox-exec -p "$FENCE" /bin/bash -l' > "$ssh/login.sh"
  chmod +x "$ssh/login.sh"
  print -l "Port 18222" "ListenAddress 127.0.0.1" "HostKey $ssh/host_key" "PidFile $ssh/sshd.pid" "AuthorizedKeysFile $ssh/authorized_keys" \
    "PasswordAuthentication no" "KbdInteractiveAuthentication no" "PubkeyAuthentication yes" "UsePAM no" "StrictModes no" \
    "ForceCommand $ssh/login.sh" "AllowTcpForwarding no" "X11Forwarding no" > "$ssh/sshd_config"
  print -l "Host workbox" "  HostName 127.0.0.1" "  Port 18222" "  User $user" "  IdentityFile $ssh/client_key" \
    "Host *" "  IdentitiesOnly yes" "  UserKnownHostsFile $ssh/known_hosts" "  GlobalKnownHostsFile /dev/null" \
    "  StrictHostKeyChecking accept-new" "  BatchMode yes" > "$ssh/ssh_config"
  print -l "#!/bin/sh" "exec /usr/bin/ssh -F '$ssh/ssh_config' \"\$@\"" > "$run/bin/ssh"
  print -l "#!/bin/sh" "exec /usr/bin/scp -O -F '$ssh/ssh_config' \"\$@\"" > "$run/bin/scp"
  chmod +x "$run/bin/ssh" "$run/bin/scp"
  # The repository on the Hermes host, and the copy "Workbox" has of it (as both would have GitHub's).
  (cd "$run/host" && git init -q repo && cd repo && git config user.name Lab && git config user.email lab@example.invalid \
    && print 'print("hello")' > hello.py && git add hello.py && git commit -q -m start) || return 1
  git clone -q --bare "$run/host/repo" "$run/workbox/origin" || return 1
  # The claude bot: its own model (stub B), no keys of its own, its terminal on "Workbox".
  local bot="$HERMES_HOME/profiles/claude"
  mkdir -p "$bot"
  : > "$bot/.env"
  print -l "model:" "  default: gamma" "  provider: custom:stub-b" "custom_providers:" "  - name: Stub B" \
    "    base_url: http://127.0.0.1:18802/v1" "    api_key: sk-stub" "    model: gamma" "    api_mode: chat_completions" \
    "terminal:" "  backend: ssh" "  ssh_host: 127.0.0.1" "  ssh_user: $user" "  ssh_port: 18222" "  ssh_key: $ssh/client_key" \
    "approvals:" "  mode: manual" > "$bot/config.yaml"
  print -l "description: Coding worker. Does each task with Claude Code on Workbox and sends back a patch." \
    "ui_meta:" "  hermes-bots:" "    title: Claude" > "$bot/profile.yaml"
  # A variant of the setup kept elsewhere (LAB_BUTLER_EXTRA, a zsh script): it may change any of
  # the above before Hermes starts. `run`, `hermes`, `HERE` and HERMES_HOME are set.
  [[ -z "${LAB_BUTLER_EXTRA:-}" ]] || source "$LAB_BUTLER_EXTRA" || return 1
}

butler() {
  local app=""
  [[ "${1:-}" == --app ]] && { app=1; shift; }
  local tags=("${@:-v0.22.2}") failed=()
  [[ -z "$app" ]] || app_prepare HermesLabButlerTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / butler"
    if ! up "$tag" butler; then failed+=("$tag (lab)"); continue; fi
    # (LAB_BUTLER_CHECK: another check, for a variant of the setup.)
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" "${LAB_BUTLER_CHECK:-butler_check.py}") || failed+=("$tag (host)")
    if [[ -n "$app" ]]; then
      up "$tag" butler || { failed+=("$tag (lab)"); continue; }
      app_check || failed+=("$tag")
    fi
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Hermes API turns as runs (the API half of GitHub issue 12): what Hermes does with a run whose
# events are dropped, and with the chat stream's (switch_check.py), then the app's own transport
# leaving, taking up, stopping and sending a run again (HermesLabRunsTests).
runs() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  app_prepare HermesLabRunsTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / approval"
    if ! up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" switch_check.py) || failed+=("$tag (host)")
    app_check || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Bots (Hermes's Bot Mode): what Hermes does with a profile's own chat and with a profile set up as
# a bot (bots_check.py), then the app's own client opening a bot's chat, talking in it, mentioning
# another bot, and making, changing and deleting one (HermesLabBotsTests). In a home of the lab's
# own: Hermes 0.21.0 puts a command for each new profile in ~/.local/bin, whatever it is asked.
bots() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  [[ -n "${LAB_HOST_ONLY:-}" ]] || app_prepare HermesLabBotsTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / approval"
    if ! LAB_OWN_HOME=1 up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" bots_check.py) || failed+=("$tag (host)")
    if [[ -z "${LAB_HOST_ONLY:-}" ]]; then
      # The host check left a bot and its chat behind: the app starts on a fresh lab.
      LAB_OWN_HOME=1 up "$tag" approval || { failed+=("$tag (lab)"); continue; }
      app_check || failed+=("$tag")
    fi
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# A long bot chat (PR 48, issue 47): the main profile's Bot Chat seeded with 1,200 messages
# (long_bot_seed.py), then the app opens it in pages and talks in it (HermesLabLongBotTests).
longbot() {
  local tags=("${@:-v0.22.7}") failed=()
  app_prepare HermesLabLongBotTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / approval, a Bot Chat of 1,200 messages"
    if ! LAB_OWN_HOME=1 up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    (cd "$LAB_HOME/hermes-$tag" && "$LAB_HOME/hermes-$tag/.venv/bin/python" "$HERE/long_bot_seed.py") || { failed+=("$tag (seed)"); continue; }
    app_check || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Projects as the app makes them, with the app's own client: one made (its folder in ~/Projects,
# which here is a home of the lab's own, never yours), a conversation started in it, one moved
# into another, renamed and removed.
projects() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  app_prepare HermesLabProjectsTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / approval"
    if ! LAB_OWN_HOME=1 up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    app_check || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Settings' context and memory files, with the app's own client (GitHub issue 15). Hermes's home
# is the lab's run folder and ~ a home of the lab's own, so ~/.hermes is empty, as on a Docker
# host: SOUL.md and MEMORY.md are put in Hermes's home, and the app must find them there.
context() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  app_prepare HermesLabContextFilesTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / approval"
    if ! LAB_OWN_HOME=1 up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    mkdir -p "$HERMES_HOME/memories"
    print "Lab soul for issue 15." > "$HERMES_HOME/SOUL.md"
    print "Lab memory for issue 15." > "$HERMES_HOME/memories/MEMORY.md"
    app_check || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# A conversation's own switches, with the app's own client: running commands without asking (the
# stub's rm -rf then runs unasked, and is asked about again when the switch is off), fast mode
# refused for a model that has none, and a move to a project.
search() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  app_prepare HermesLabSearchTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / approval"
    if ! LAB_OWN_HOME=1 up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    app_check || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

controls() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  app_prepare HermesLabChatControlsTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / approval"
    if ! up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    app_check || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# The Gateway screen's routes, with the app's own client and model: status, the host, MCP servers
# switched and tested, logs, the update check (nothing is updated) and a restart followed to its end.
# Only a restart: Hermes's "start" installs a launchd or systemd service on the machine it runs on,
# and an update would fetch and install; neither belongs in a lab.
admin() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  app_prepare HermesLabAdminTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / admin"
    if ! up "$tag" admin; then failed+=("$tag (lab)"); continue; fi
    app_check || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

run() {
  local with_app=0
  [[ "${1:-}" == "--app" ]] && { with_app=1; shift; }
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  if (( with_app )); then app_prepare || exit 1; fi
  for tag in $tags; do
    for scenario in $SCENARIOS; do
      echo "===== Hermes $tag / $scenario"
      if ! up "$tag" "$scenario"; then failed+=("$tag/$scenario (lab)"); continue; fi
      "$LAB_HOME/hermes-$tag/.venv/bin/python" "$HERE/check.py" both || failed+=("$tag/$scenario")
      if (( with_app )); then app_check || failed+=("$tag/$scenario (app)"); fi
    done
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# From Hermes 0.21.3 the Dashboard asks its client for an approval in a different way, and from
# 0.21.5 only a client that says it can answer. The app's own client, signed in as on a real
# server, has to be asked on every release, and its yes and its no both have to count.
approvals() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  app_prepare HermesLabApprovalTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / approval"
    if ! up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    app_check || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# A Dashboard that signs people in with Google or another provider has no password for the app:
# it signs in through a browser, by the Dashboard's native sign-in routes (Hermes 0.21 on). The
# app's own client has to get its tokens that way on every release, and keep them working.
signin() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  app_prepare HermesLabSignInTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / sign-in"
    if ! up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    app_check || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# One turn over the lab's Hermes API, whose reply the push plugin announces.
api_turn() {
  local auth="Authorization: Bearer labkey-labkey-labkey" json="Content-Type: application/json" id
  # (A title may be used once.)
  id=$(curl -s -X POST http://127.0.0.1:18642/api/sessions -H "$auth" -H "$json" -d "{\"title\":\"Lab notification $(uuidgen)\"}" | python3 -c 'import json,sys; print(json.load(sys.stdin)["session"]["id"])')
  curl -s -o /dev/null --max-time 60 -X POST "http://127.0.0.1:18642/api/sessions/$id/chat/stream" -H "$auth" -H "$json" -d '{"input":"hi"}'
}

# The path with the real app: it opens a pairing link from the running lab's Hermes and pairs
# through the lab's relay; then Hermes replies, and the notification has to show the reply's text,
# which only someone holding the key agreed in the pairing can have read. The stand-in for Apple
# hands each notification to the simulator ($LAB_SIMULATOR, set before the lab came up) as a
# simulated push. That skips the app's notification extension, so what this proves is the app's
# half of the pairing and of the sealing; the extension opening a note while the app is closed
# takes a real push from Apple, on a phone.
push_app_check() {
  local hermes="$LAB_HOME/hermes-$1/.venv/bin/hermes" printed="$LAB_HOME/pair.out" link="" out=""
  : > "$printed"
  "$hermes" redde-push pair --relay http://127.0.0.1:18980 --wait 300 > "$printed" 2>&1 &
  local pairing=$!
  for _ in {1..40}; do
    link=$(grep -oE 'https://redde.goosehouse.org/connect#push=[^[:space:]]+' "$printed" | head -1 || true)
    [[ -n "$link" ]] && break
    sleep 1
  done
  echo "App, end to end (EchoUITests/PushPairingUITests)"
  [[ -n "$link" ]] || { echo "  FAIL  the plugin printed no pairing link"; kill $pairing 2>/dev/null; return 1; }
  link="redde://connect?${link#*#}"   # the app's own scheme: no website involved
  # Once the app is paired (the plugin's first note has reached "Apple"), Hermes replies a few
  # times, a while apart: the test waits for one of them.
  ( local before=$(wc -l < "$LAB_APNS")
    for _ in {1..200}; do (( $(wc -l < "$LAB_APNS") > before )) && break; sleep 1; done
    for _ in 1 2 3 4 5; do sleep 10; api_turn; done ) &
  local turns=$!
  out=$(cd "$REPO" && TEST_RUNNER_PUSH_LINK="$link" perl -e 'alarm 480; exec @ARGV' xcodebuild test-without-building \
        -project Echo.xcodeproj -scheme EchoUITests -destination "platform=iOS Simulator,id=$APP_DEVICE" -derivedDataPath DerivedData \
        -only-testing:EchoUITests/PushPairingUITests/testPairingWithTheLabsHermesThenANotification 2>&1 || true)
  kill $turns $pairing 2>/dev/null || true
  if [[ "$out" == *"TEST EXECUTE SUCCEEDED"* && "$out" != *"skipped"* ]]; then
    echo "  PASS  the app pairs with this Hermes and reads the notification for its next reply"
    return 0
  fi
  echo "  FAIL  the app pairs with this Hermes and reads the notification for its next reply"
  echo "$out" | grep -E "error: |XCTAssert|failed -" | head -6
  return 1
}

# The push plugin inside each release: a stand-in phone pairs through the relay, then replies and
# approvals over both connections have to reach it, sealed.
push() {
  local with_app=0
  [[ "${1:-}" == "--app" ]] && { with_app=1; shift; }
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  if (( with_app )); then
    app_prepare HermesLabPushTests || exit 1   # (the app's own client and push service against the plugin)
    export LAB_SIMULATOR="$APP_DEVICE"
    echo "building EchoUITests for the app check …"
    (cd "$REPO" && xcodebuild build-for-testing -project Echo.xcodeproj -scheme EchoUITests -destination "platform=iOS Simulator,id=$APP_DEVICE" \
       -derivedDataPath DerivedData 2>&1 | grep -E ": error: |BUILD FAILED" || true)
  fi
  for tag in $tags; do
    echo "===== Hermes $tag / push"
    if ! up "$tag" push; then failed+=("$tag (lab)"); continue; fi
    "$LAB_HOME/hermes-$tag/.venv/bin/python" "$HERE/push_check.py" "$LAB_HOME/hermes-$tag/.venv/bin/hermes" || failed+=("$tag")
    if (( with_app )); then
      app_check || failed+=("$tag (app, one step)")
      push_app_check "$tag" || failed+=("$tag (app, by code)")
    fi
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# A bot's schedules (routines_check.py): made in the bot's own store for its Bot Chat, run there and
# answered by the bot, a stand-in phone told of the run by the push plugin, changed, paused and
# deleted, over the Dashboard. The push scenario: it has the plugin and the Dashboard's login.
routines() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  for tag in $tags; do
    echo "===== Hermes $tag / bot schedules"
    if ! LAB_OWN_HOME=run up "$tag" push; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" routines_check.py "$LAB_HOME/hermes-$tag/.venv/bin/hermes") || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Leave-By Alerts' traffic re-check (leave_check.py, asked 2026-10-30): two stand-in devices pair
# over the Dashboard, one says when to wake it, and at that time only it is sent a "leave" note; a
# wake moved is sent once at its new time, one cancelled never. The push scenario, in a home of the
# lab's own. About two minutes a release: the plugin's thread looks every half minute.
leave() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  for tag in $tags; do
    echo "===== Hermes $tag / leave-by wakes"
    if ! LAB_OWN_HOME=1 up "$tag" push; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" leave_check.py "$LAB_HOME/hermes-$tag/.venv/bin/hermes") || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Goals, skipping a run and email watches (goals_check.py, Redde 2.4, plugin 1.15.0): a goal's job
# and its Kanban cards in triage, its check-in told its steps and sent as a briefing with its
# progress; a repeating job marked skipped moved on to the run after, which sticks; the Dashboard's
# skip at once; an email watch with no email paused. The push scenario, in a home of the lab's own.
# About six minutes a release.
goals() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  for tag in $tags; do
    echo "===== Hermes $tag / goals and skips"
    if ! LAB_OWN_HOME=1 up "$tag" push; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" goals_check.py "$LAB_HOME/hermes-$tag/.venv/bin/hermes") || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Follow-Through (followthrough_check.py, plugin 1.40.0): a bill, a passport, a flight, an invitation
# and a sent promise through the plugin's own mail sync; the Hermes's loop sends what's due to a
# paired stand-in phone; a stand-in Paperless; a payment settles a bill; the app's switches. The push
# scenario, in a home of the lab's own. Run it in the day (cards go 9 am to 7 pm).
followthrough() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  for tag in $tags; do
    echo "===== Hermes $tag / follow-through"
    if ! LAB_OWN_HOME=run up "$tag" push; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" followthrough_check.py "$LAB_HOME/hermes-$tag/.venv/bin/hermes") || failed+=("$tag")
    # The app's screen on what the check left being followed (LAB_UI_DEVICE=<simulator id>).
    if [[ -n "${LAB_UI_DEVICE:-}" ]]; then
      (cd "$HERE/../.." && xcodebuild test -scheme EchoUITests -destination "id=$LAB_UI_DEVICE" -derivedDataPath DerivedData-unit2 \
        -only-testing:EchoUITests/FollowThroughLabUITests) || failed+=("$tag (screen)")
    fi
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# A reply that was only the plan (the plugin's planonly.py, 1.49.0): the stub's "lab:plan" answers
# with a plan and nothing else, the plugin hands it to Hermes's stall guard, and the app has the
# answer as the reply and the plan as a working note, live and read back, on both connections
# (HermesLabPlanOnlyTests). Plugin middleware needs Hermes 0.22 or later.
planonly() {
  local tags=("${@:-v0.22.2 v0.23.2}") failed=()
  tags=(${=tags})
  app_prepare HermesLabPlanOnlyTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / push (plan only)"
    if ! up "$tag" push; then failed+=("$tag (lab)"); continue; fi
    app_check || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Plan For It (plan_check.py, plugin 1.41.0): the turn's note on "we're driving to … Friday", the
# card's answer as Redde sends it, its later pick kept and sent to a paired stand-in phone at its time.
plan() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  for tag in $tags; do
    echo "===== Hermes $tag / plan for it"
    if ! LAB_OWN_HOME=run up "$tag" push; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" plan_check.py "$LAB_HOME/hermes-$tag/.venv/bin/hermes") || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Lists (lists_check.py): a turn's redde_list call makes a list the app's `lists list` gives back,
# and the app's `lists do` checks an item off. The push scenario (the plugin).
lists() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  for tag in $tags; do
    echo "===== Hermes $tag / lists"
    if ! LAB_OWN_HOME=1 up "$tag" push; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" lists_check.py) || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Ask Me First for bots handing work to each other (asks_check.py, plugin 1.32.0): a bot's
# message_agent held as an approval, denied, allowed, and let through with the app's `asks off`.
asks() {
  local tags=("${@:-v0.23.1}") failed=()
  for tag in $tags; do
    echo "===== Hermes $tag / asks"
    if ! LAB_OWN_HOME=1 up "$tag" push; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" asks_check.py) || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Workstreams (work_check.py, plugin 1.22.0): a turn's redde_work starts a hidden chat that works by
# itself in the Dashboard, is listed for the app, ends, and reports to the chat that started it.
work() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  for tag in $tags; do
    echo "===== Hermes $tag / work"
    if ! LAB_OWN_HOME=1 up "$tag" push; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" work_check.py "$LAB_HOME/hermes-$tag/.venv/bin/hermes") || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Turn On Workstreams (plugin 1.65.0): a Hermes 1.0 whose API was never set up, and the app's own
# Workstreams turning it on over the Dashboard from the chat that wanted one (HermesLabWorkSetupTests).
worksetup() {
  local tags=("${@:-v1.0.0}") failed=()
  app_prepare HermesLabWorkSetupTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / worksetup"
    if ! LAB_NO_API=1 LAB_OWN_HOME=1 up "$tag" push; then failed+=("$tag (lab)"); continue; fi
    app_check || failed+=("$tag (app)")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Workstreams over the Hermes API (work_api_check.py): the same, run by the gateway, with a bot
# answering over its own key (LAB_API_BOT=ranger).
workapi() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  for tag in $tags; do
    echo "===== Hermes $tag / workapi"
    if ! LAB_OWN_HOME=1 LAB_API_BOT=ranger up "$tag" push; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" work_api_check.py "$LAB_HOME/hermes-$tag/.venv/bin/hermes") || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Models & Providers (models_check.py): keys, endpoints, the default, fallback and helper models,
# for the main profile and a bot, over the Dashboard's routes and the plugin's /v1/redde/models.
# With --app, then the app's own services (HermesLabModelsTests) on a fresh lab.
models() {
  local app=0
  [[ "${1:-}" == --app ]] && { app=1; shift; }
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  (( app )) && { app_prepare HermesLabModelsTests || exit 1; }
  for tag in $tags; do
    echo "===== Hermes $tag / models"
    if ! LAB_OWN_HOME=1 up "$tag" push; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" models_check.py "${LAB_MODELS_WAY:-both}") || failed+=("$tag")
    if (( app )); then
      LAB_OWN_HOME=1 up "$tag" push || { failed+=("$tag (lab)"); continue; }
      app_check || failed+=("$tag (app)")
    fi
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Run On (runon_check.py): a scheduled job's own model, set by the Dashboard's job update, by the
# plugin from a mark in its name (the Hermes API's way), and back to the main model by its command;
# each run reaches the stub on the model it should. The push scenario (the plugin, two models).
runon() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  for tag in $tags; do
    echo "===== Hermes $tag / run on"
    if ! LAB_OWN_HOME=1 up "$tag" push; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" runon_check.py) || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Calls from the agent (calls_check.py): a stand-in phone with an address for calls lets a bot
# call it; the bot's call_user reaches "Apple" as a VoIP push through the relay, a second within
# five minutes is refused, the main agent, not let, rings nothing. The push scenario.
calls() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  for tag in $tags; do
    echo "===== Hermes $tag / calls"
    if ! LAB_OWN_HOME=run up "$tag" push; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" calls_check.py "$LAB_HOME/hermes-$tag/.venv/bin/hermes") || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Plugins (plugins_check.py, then the app's own client, HermesLabPluginsTests): a catalog plugin
# installed by name through the Dashboard, for the main profile and for a bot alone, switched off
# and on, removed. Needs the network (Nous Research's catalog, GitHub). In a home of the lab's own.
plugins() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  [[ -n "${LAB_HOST_ONLY:-}" ]] || app_prepare HermesLabPluginsTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / plugins"
    if ! LAB_OWN_HOME=1 up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" plugins_check.py) || failed+=("$tag (host)")
    if [[ -z "${LAB_HOST_ONLY:-}" ]]; then
      LAB_OWN_HOME=1 up "$tag" approval || { failed+=("$tag (lab)"); continue; }
      app_check || failed+=("$tag")
    fi
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Bot templates (templates_check.py): a bot made from one has the template's toolsets and no others,
# in its chat and in a group chat, and the main profile keeps its own.
templates() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  for tag in $tags; do
    echo "===== Hermes $tag / bot templates"
    if ! LAB_OWN_HOME=1 up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" templates_check.py) || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Group chat notes from the push plugin (rooms.py): a stand-in phone follows a room the way the app
# says it does, and each bot's message there, and a bot's command waiting there, reach it once
# (grouppush_check.py). In a home of the lab's own: Hermes 0.21.0 writes a command per profile in ~/.local/bin.
grouppush() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  for tag in $tags; do
    echo "===== Hermes $tag / group chat notes"
    if ! LAB_OWN_HOME=1 up "$tag" push; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" grouppush_check.py "$LAB_HOME/hermes-$tag/.venv/bin/hermes") || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Phone tools inside each release: the agent calls one, a stand-in phone answers it over the
# Dashboard, and the answer has to reach the model, over both connections.
device() {
  local with_app=0
  [[ "${1:-}" == "--app" ]] && { with_app=1; shift; }
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  (( with_app )) && { app_prepare HermesLabDeviceTests || exit 1 }   # (the app's own client, service and files tool)
  for tag in $tags; do
    echo "===== Hermes $tag / phone tools"
    if ! up "$tag" push; then failed+=("$tag (lab)"); continue; fi
    "$LAB_HOME/hermes-$tag/.venv/bin/python" "$HERE/device_check.py" || failed+=("$tag")
    if (( with_app )); then app_check || failed+=("$tag (app)"); fi
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# Replies read out by the voice Hermes is set up with, through the Dashboard (GitHub issue 7): a
# voice that streams (the stub's "OpenAI"), and one that runs on the server and only writes whole
# files (tts_command.py). LAB_SPEAKS tells the app's check which the socket should do: stream, or
# say "fallback" so the app asks for each sentence whole (up to 0.21.5, for the second voice).
# Pictures across devices (GitHub issue 18): what the app sends with a picture on each connection,
# and whether Hermes keeps it where another client finds it (pictures_check.py).
pictures() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  for tag in $tags; do
    echo "===== Hermes $tag / approval"
    if ! up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    (cd "$HERE" && "$LAB_HOME/hermes-$tag/.venv/bin/python" pictures_check.py) || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

speech() {
  local tags=("${@:-$DEFAULT_TAGS[@]}") failed=()
  app_prepare HermesLabSpeechTests || exit 1
  for tag in $tags; do
    for scenario in speech speech-whole; do
      echo "===== Hermes $tag / $scenario"
      if ! up "$tag" "$scenario"; then failed+=("$tag $scenario (lab)"); continue; fi
      local speaks=stream voice=openai
      [[ "$scenario" == speech-whole ]] && voice=lab-tone
      [[ "$scenario" == speech-whole && "$tag" == v2026.* ]] && speaks=whole
      # (xcodebuild hands TEST_RUNNER_ variables to the tests without the prefix.)
      export TEST_RUNNER_LAB_SPEAKS=$speaks TEST_RUNNER_LAB_VOICE=$voice
      app_check || failed+=("$tag $scenario")
    done
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

# A Dashboard with no sign-in (asked 2026-10-30, as Hermex uses one): the `named` scenario's
# Dashboard is on 127.0.0.1 with no public address and no login, so it says auth_required false and
# hands its session token out on its page. The app's own client goes in with nothing stored, and
# restart_dashboard.py restarts the Dashboard when the test asks (a new token; the whole page as
# `hermes dashboard` serves it; a login turned on), as HermesLabOpenAccessTests says.
open_access() {
  local tags=("${@:-v0.22.2}") failed=()
  app_prepare HermesLabOpenAccessTests || exit 1
  for tag in $tags; do
    echo "===== Hermes $tag / named (no sign-in)"
    if ! up "$tag" named; then failed+=("$tag (lab)"); continue; fi
    local run=(${LAB_HOME}/run-*(N))
    LAB_HOME="$LAB_HOME" nohup python3 "$HERE/restart_dashboard.py" 18979 "$LAB_HOME/hermes-$tag/.venv/bin/hermes" "${run[1]}" \
      > "${run[1]}/restarter.log" 2>&1 & echo $! >> "$LAB_HOME/pids"
    sleep 1
    app_check || failed+=("$tag")
  done
  down
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nAll checks passed."
}

mkdir -p "$LAB_HOME"
# Issue 86 (surface_check.py): a chat reopened after Hermes restarts is told the interface the app
# names on resume, on `hermes serve` and, from 0.23, the Webapp too. With that release's Python.
surface() {
  local tags=("${@:-v0.23.2}") failed=() tag dir
  for tag in $tags; do
    dir="$LAB_HOME/hermes-$tag"
    echo "===== Hermes $tag / approval (surface)"
    if [[ "$tag" == v0.2[3-9]* || "$tag" == v[1-9]* ]]; then export LAB_WEBAPP=1; else unset LAB_WEBAPP 2>/dev/null || true; fi
    if ! up "$tag" approval; then failed+=("$tag (lab)"); continue; fi
    "$dir/.venv/bin/python" "$HERE/surface_check.py" || failed+=("$tag")
  done
  down
  unset LAB_WEBAPP 2>/dev/null || true
  (( ${#failed} )) && { echo "FAILED: $failed"; return 1; }
  return 0
}

# The replay tests' fixtures (record_fixtures.py): what each release answers to the routes the app
# parses, saved under EchoTests/Fixtures/Hermes/<tag>/ for EchoTests/HermesReplayTests. Only releases
# already installed here (never one cloned or installed for this; the owner's hermes-sam-* builds
# are left out); 0.23 and later with their Webapp too, whose sessions are the canonical owner's.
fixtures() {
  local tags=("$@") failed=() skipped=() tag dir
  if (( ! ${#tags} )); then
    tags=($LAB_HOME/hermes-v*(N/:t))
    tags=(${tags#hermes-})
  fi
  for tag in $tags; do
    dir="$LAB_HOME/hermes-$tag"
    if [[ ! -x "$dir/.venv/bin/hermes" ]] || ! "$dir/.venv/bin/python" -c "import websockets" 2>/dev/null; then
      skipped+=("$tag (not installed here, or no websockets)"); continue
    fi
    echo "===== Hermes $tag / approval (fixtures)"
    if [[ "$tag" == v0.2[3-9]* || "$tag" == v[1-9]* ]]; then export LAB_WEBAPP=1; else unset LAB_WEBAPP 2>/dev/null || true; fi
    # A gateway before it can still hold the API's port a while (a busy Mac): once more after it.
    if ! up "$tag" approval && ! { down; sleep 5; up "$tag" approval; }; then failed+=("$tag (lab)"); continue; fi
    "$dir/.venv/bin/python" "$HERE/record_fixtures.py" "$REPO/EchoTests/Fixtures/Hermes/$tag" || failed+=("$tag")
  done
  unset LAB_WEBAPP 2>/dev/null || true
  down
  (( ${#skipped} )) && echo "\nSkipped: $skipped"
  if (( ${#failed} )); then echo "\nFAILED: $failed"; exit 1; fi
  echo "\nFixtures recorded."
}

case "${1:-}" in
  open) shift; open_access "$@" ;;
  fixtures) shift; fixtures "$@" ;;
  run) shift; run "$@" ;;
  approvals) shift; approvals "$@" ;;
  signin) shift; signin "$@" ;;
  admin) shift; admin "$@" ;;
  controls) shift; controls "$@" ;;
  todos) shift; todos "$@" ;;
  files) shift; files "$@" ;;
  plugin) shift; plugin "$@" ;;
  push) shift; push "$@" ;;
  device) shift; device "$@" ;;
  switch) shift; switch "$@" ;;
  status) shift; list_status "$@" ;;
  servers) shift; servers "$@" ;;
  cards) shift; cards "$@" ;;
  apps) shift; apps "$@" ;;
  projects) shift; projects "$@" ;;
  bots) shift; bots "$@" ;;
  asks) shift; asks "$@" ;;
  longbot) shift; longbot "$@" ;;
  runs) shift; runs "$@" ;;
  butler) shift; butler "$@" ;;
  groups) shift; groups "$@" ;;
  grouppush) shift; grouppush "$@" ;;
  templates) shift; templates "$@" ;;
  plugins) shift; plugins "$@" ;;
  routines) shift; routines "$@" ;;
  leave) shift; leave "$@" ;;
  goals) shift; goals "$@" ;;
  lists) shift; lists "$@" ;;
  followthrough) shift; followthrough "$@" ;;
  plan) shift; plan "$@" ;;
  planonly) shift; planonly "$@" ;;
  work) shift; work "$@" ;;
  worksetup) shift; worksetup "$@" ;;
  workapi) shift; workapi "$@" ;;
  runon) shift; runon "$@" ;;
  models) shift; models "$@" ;;
  calls) shift; calls "$@" ;;
  apibots) shift; apibots "$@" ;;
  search) shift; search "$@" ;;
  surface) shift; surface "$@" ;;
  context) shift; context "$@" ;;
  speech) shift; speech "$@" ;;
  pictures) shift; pictures "$@" ;;
  up) up "$2" "$3" && echo "lab up: Hermes $2 / $3 — API http://127.0.0.1:18642 (key labkey-labkey-labkey), Dashboard http://127.0.0.1:19119" ;;
  down) down ;;
  *) sed -n '2,26p' "$0"; exit 2 ;;
esac
