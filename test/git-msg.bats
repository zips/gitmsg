#!/usr/bin/env bats
# Tests for git msg. Run: bats test

setup() {
  export HOME="$BATS_TEST_TMPDIR/home"
  mkdir -p "$HOME"
  export PATH="$BATS_TEST_DIRNAME/..:$PATH"
  export GIT_CONFIG_NOSYSTEM=1 GIT_AUTHOR_NAME=Test GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=Test GIT_COMMITTER_EMAIL=t@example.com
  export GIT_EDITOR=true
  unset GITMSG_URL GITMSG_MODEL GITMSG_KEY_ENV GITMSG_STYLE GITMSG_MAX_CHARS
  repo="$BATS_TEST_TMPDIR/repo"
  git init -q -b main "$repo"
  cd "$repo" || return 1
  echo "hello" > greet.txt
  git add greet.txt
  git commit -q -m "Start the project"
  log="$BATS_TEST_TMPDIR/requests.log"
}

teardown() {
  if [[ -n "${server_pid:-}" ]]; then kill "$server_pid" 2>/dev/null || true; fi
}

start_server() {
  local port_file="$BATS_TEST_TMPDIR/port"
  rm -f "$port_file"
  python3 "$BATS_TEST_DIRNAME/fake_server.py" "$port_file" "$log" &
  server_pid=$!
  # Python can take several seconds to start on a busy CI machine.
  for _ in $(seq 1 300); do [[ -s "$port_file" ]] && break; sleep 0.1; done
  [[ -s "$port_file" ]] || { echo "the stand-in API server did not start" >&2; return 1; }
  git config gitmsg.url "http://127.0.0.1:$(cat "$port_file")/v1"
}

last_request() { tail -n 1 "$log"; }
reply() { printf '%s' "$1" > "$BATS_TEST_TMPDIR/reply"; }
answer_status() { printf '%s' "$1" > "$BATS_TEST_TMPDIR/status"; }

@test "prints a message for the staged changes" {
  start_server
  echo "hello world" > greet.txt
  git add greet.txt
  reply "Greet the whole world"
  run git msg
  [ "$status" -eq 0 ]
  [ "$output" = "Greet the whole world" ]
  request=$(last_request)
  [ "$(jq -r .path <<< "$request")" = "/v1/chat/completions" ]
  [ "$(jq -r .body.model <<< "$request")" = "llama3.2" ]
  [ "$(jq -r .auth <<< "$request")" = "null" ]
  jq -r '.body.messages[1].content' <<< "$request" | grep -q '^+hello world$'
  jq -r '.body.messages[1].content' <<< "$request" | grep -q 'greet.txt | 2'
  jq -r '.body.messages[0].content' <<< "$request" | grep -q -- '- Start the project'
}

@test "commits with -y and opens the editor with -c" {
  start_server
  echo "more" >> greet.txt
  git add greet.txt
  reply $'Add more text\n\nThe greeting was too short.'
  run git msg -y
  [ "$status" -eq 0 ]
  [ "$(git log -1 --format=%s)" = "Add more text" ]
  [ "$(git log -1 --format=%b)" = "The greeting was too short." ]
  echo "again" >> greet.txt
  git add greet.txt
  reply "Edited"
  GIT_EDITOR="perl -pi -e 's/Edited/Edited by me/'" run git msg --commit
  [ "$status" -eq 0 ]
  [ "$(git log -1 --format=%s)" = "Edited by me" ]
}

@test "cleans code fences, quotes and thinking from the reply" {
  start_server
  echo "x" >> greet.txt
  git add greet.txt
  reply $'<think>\nhmm\n</think>\n\n```\n"Fix the greeting"\n```\n\n'
  run git msg
  [ "$status" -eq 0 ]
  [ "$output" = "Fix the greeting" ]
}

@test "settings come from git config and the environment" {
  start_server
  echo "x" >> greet.txt
  git add greet.txt
  git config gitmsg.model gpt-4o-mini
  git config gitmsg.keyEnv MY_KEY
  MY_KEY=sk-test-123 GITMSG_STYLE=conventional GITMSG_LANGUAGE=German run git msg --hint "users asked for it"
  [ "$status" -eq 0 ]
  request=$(last_request)
  [ "$(jq -r .body.model <<< "$request")" = "gpt-4o-mini" ]
  [ "$(jq -r .auth <<< "$request")" = "Bearer sk-test-123" ]
  jq -r '.body.messages[0].content' <<< "$request" | grep -q 'Conventional Commits'
  jq -r '.body.messages[0].content' <<< "$request" | grep -q 'in German'
  jq -r '.body.messages[0].content' <<< "$request" | grep -q 'The author says: users asked for it'
  unset MY_KEY
  run git msg
  [ "$status" -eq 1 ]
  [[ "$output" == *"MY_KEY named in gitmsg.keyEnv is not set"* ]]
}

@test "refuses to send a diff with a secret in it" {
  start_server
  echo 'OPENAI_API_KEY=sk-proj-abcdefghijklmnopqrstuvwxyz123456' > .env
  git add .env
  run git msg
  [ "$status" -eq 1 ]
  [[ "$output" == *"seem to contain a secret, so nothing was sent"* ]]
  [[ "$output" == *"sk-proj-abcd..."* ]]
  [[ "$output" != *"abcdefghijklmnop"* ]]
  [ ! -s "$log" ]
  run git msg --allow-secrets
  [ "$status" -eq 0 ]
}

@test "a removed secret is not a reason to refuse" {
  start_server
  echo 'password = "hunter2hunter2"' > config.ini
  git add config.ini
  git commit -q -m "Add config"
  echo 'password = env' > config.ini
  git add config.ini
  run git msg
  [ "$status" -eq 0 ]
}

@test "long diffs are cut and lock files left out" {
  start_server
  head -c 30000 /dev/zero | tr '\0' 'a' | fold -w 80 > big.txt
  printf 'lock\n%.0s' $(seq 1 500) > package-lock.json
  git add big.txt package-lock.json
  GITMSG_MAX_CHARS=2000 run git msg
  [ "$status" -eq 0 ]
  content=$(jq -r '.body.messages[1].content' <<< "$(last_request)")
  [[ "$content" == *"The diff was cut here"* ]]
  [[ "$content" == *"package-lock.json |"* ]]
  [[ "$content" != *"+lock"* ]]
  (( ${#content} < 3000 ))
}

@test "dry run shows the request and sends nothing" {
  start_server
  echo "x" >> greet.txt
  git add greet.txt
  run git msg --dry-run
  [ "$status" -eq 0 ]
  [[ "$output" == *"POST http://127.0.0.1:"*"/v1/chat/completions (model llama3.2)"* ]]
  [[ "$output" == *"--- system ---"* ]]
  [ ! -s "$log" ]
}

@test "explains server errors" {
  start_server
  echo "x" >> greet.txt
  git add greet.txt
  git config gitmsg.keyEnv MY_KEY
  answer_status 401
  MY_KEY=wrong run git msg
  [ "$status" -eq 1 ]
  [[ "$output" == *"answered 401: Incorrect API key provided (check the API key in \$MY_KEY)"* ]]
  git config --unset gitmsg.keyEnv
  git config gitmsg.url http://127.0.0.1:9/v1
  run git msg
  [ "$status" -eq 1 ]
  [[ "$output" == *"could not reach http://127.0.0.1:9/v1. Is it running? For Ollama"* ]]
}

@test "the hook fills in the message for plain commits only" {
  start_server
  run git msg --hook install
  [ "$status" -eq 0 ]
  [ -x .git/hooks/prepare-commit-msg ]
  echo "x" >> greet.txt
  git add greet.txt
  reply "Message from the hook"
  git commit -q
  [ "$(git log -1 --format=%s)" = "Message from the hook" ]
  echo "y" >> greet.txt
  git add greet.txt
  git commit -q -m "My own message"
  [ "$(git log -1 --format=%s)" = "My own message" ]
  [ "$(wc -l < "$log")" -eq 1 ]
  run git msg --hook uninstall
  [ ! -e .git/hooks/prepare-commit-msg ]
}

@test "the hook does not replace someone else's hook" {
  mkdir -p .git/hooks
  echo '#!/bin/sh' > .git/hooks/prepare-commit-msg
  run git msg --hook install
  [ "$status" -eq 1 ]
  [[ "$output" == *"already exists and is not ours"* ]]
}

@test "usage errors" {
  run git msg
  [ "$status" -eq 1 ]
  [[ "$output" == *"nothing is staged"* ]]
  run git msg --wat
  [ "$status" -eq 1 ]
  [[ "$output" == *"unknown option --wat"* ]]
  run git msg --version
  [ "$output" = "git msg 0.1.0" ]
  cd "$BATS_TEST_TMPDIR" || return 1
  run git msg
  [[ "$output" == *"not inside a git repository"* ]]
}
