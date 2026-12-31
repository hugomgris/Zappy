#!/usr/bin/env bash
# Windows (Git Bash) front-end for the Zappy WSL clone. It REUSES run_scripts/*.sh (run inside WSL)
# and adds: working build, optional clock start, optional Windows GUI, stop, logs, sync.
# Usage: ./run_scripts_windows/zappy.sh help
export MSYS_NO_PATHCONV=1

WSL_ROOT='~/zappy'                                   # literal ~, expanded by WSL
WIN_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GODOT="$(ls -1 "$WIN_ROOT"/godot_engine/Godot_v*-stable_win64.exe 2>/dev/null | sort -V | tail -n 1)"
PORT=8674
DISTRO=Ubuntu
CFLAGS_SERVER='-std=gnu17 -Werror -Wextra -Wall -g -O0 -Ithird_party/openssl_build/include -Ithird_party/cJSON -Iinc -DUSE_SSL'

w() { wsl --cd "$WSL_ROOT" -e "$@"; }

usage() {
cat <<EOF
zappy.sh <command>
  list                      scenarios available (run_scripts/*.sh in WSL)
  up <scenario> [--gui|--gfx] stop old run, build, run the scenario in THIS terminal (Ctrl-C stops it).
                            --gui opens native Windows Godot; --gfx opens exported Linux bin/gfx.
  start                     start the server clock (SIGUSR1, toggles!). Needed for observer_* scenarios.
  gui [--editor]            open the Godot GUI / editor
  build                     build server (gnu17 workaround) + client
  down                      kill server + clients
  status                    processes + port
  count-wins                count amount of client logs with level 8 at exit
  logs                      list newest logs;  logs tail [N] = last N lines of newest server log
  logs open                 open the logs folder in Explorer
  clean-logs                run_scripts/clean_logs.sh
  sync                      pull committed work from the Windows repo into the WSL clone
Scenario = script name without .sh, e.g.:  ./run_scripts_windows/zappy.sh up 1_team_1_client_easy --gui
EOF
}

build() {
  echo "=== build server ===";  w make -C server CFLAGS="$CFLAGS_SERVER" || return 1
  echo "=== build client ===";  w make -C client || return 1
}

down() { w pkill -f 'zappy -p' >/dev/null 2>&1; w pkill -x client >/dev/null 2>&1; wsl pkill -f 'bin/gfx|/tmp/zappy_gfx' >/dev/null 2>&1; return 0; }

wait_port() {   # up to 120 s
  for _ in $(seq 1 60); do
    w bash -c "ss -ltn | grep -q ':$PORT '" 2>/dev/null && return 0
    sleep 2
  done
  return 1
}

gui() {
  [ -x "$GODOT" ] || { echo "Godot not found: $GODOT"; return 1; }
  local proj="$WIN_ROOT/gui/zappy"
  command -v cygpath >/dev/null 2>&1 && proj="$(cygpath -m "$proj")"
  if [ "$1" = "--editor" ]; then "$GODOT" --editor --path "$proj" &
  else "$GODOT" --path "$proj" & fi
}

gfx() {
  local bin="$WIN_ROOT/bin/gfx"
  [ -f "$bin" ] || { echo "Exported Linux binary not found: $bin"; return 1; }
  local wsl_bin="/mnt/c${bin#/c}"
  wsl -e bash -lc "cp '$wsl_bin' /tmp/zappy_gfx && chmod +x /tmp/zappy_gfx && LIBGL_ALWAYS_SOFTWARE=1 PULSE_SERVER=unix:/mnt/wslg/PulseServer DISPLAY=\${DISPLAY:-:0} /tmp/zappy_gfx --rendering-driver opengl3 --display-driver x11 --resolution 860x860 --position 80,40" &
}

cmd=$1; shift
case "$cmd" in
  list)   w bash -c 'ls run_scripts/*.sh | xargs -n1 basename | sed "s/\.sh$//"' ;;
  build)  build ;;
  down)   down; echo "stopped" ;;
  start)  w bash -c 'cd server && ./run.sh' ;;
  gui)    gui "$@" ;;
  status) w bash -c "pgrep -a zappy; echo clients: \$(pgrep -xc client); ss -ltn | grep ':$PORT ' || echo 'port $PORT free'" ;;
  clean-logs) w ./run_scripts/clean_logs.sh ;;
  count-wins) w bash -c 'if ls logs/*[SERVER]* 1> /dev/null 2>&1; then echo "winner client logs:" && cat logs/*[SERVER]* | grep "is now level=8"; else echo "No server log found. Have you ran a game?"; fi' ;;
  sync)   w git pull "/mnt/c${WIN_ROOT#/c}" "$(git -C "$WIN_ROOT" branch --show-current)" ;;
  logs)
    case "$1" in
      open) explorer.exe "\\\\wsl\$\\$DISTRO$(w bash -c 'echo -n $HOME' | tr '/' '\\')\\zappy\\logs" ;;
      tail) w bash -c "f=\$(ls -t logs/*SERVER* logs/*server* 2>/dev/null | head -1); echo \"== \$f\"; tail -n ${2:-40} \"\$f\"" ;;
      *)    w bash -c 'ls -lt logs | head -30' ;;
    esac ;;
  up)
    s=$1; shift
    [ -n "$s" ] || { usage; exit 1; }
    use_gui=0; use_gfx=0
    [ "$1" = "--gui" ] && use_gui=1
    [ "$1" = "--gfx" ] && use_gfx=1
    w test -f "run_scripts/$s.sh" || { echo "no such scenario: $s (try: list)"; exit 1; }
    down; sleep 1
    build || { echo "BUILD FAILED"; exit 1; }
    w mkdir -p logs
    # scripts that already call server/run.sh start the clock themselves
    if w grep -q 'run.sh' "run_scripts/$s.sh"; then self_start=1; else self_start=0; fi
    (
      wait_port || exit 0
      [ $use_gui = 1 ] && { sleep 3; gui; }
      [ $use_gfx = 1 ] && { sleep 3; gfx; }
      if [ $self_start = 0 ]; then
        if [ $use_gui = 0 ] && [ $use_gfx = 0 ]; then
          for _w in $(seq 1 30); do
            if w pgrep -f "client/client" >/dev/null 2>&1; then break; fi
            sleep 0.5
          done
          sleep 3
          echo ">>> headless mode: auto-starting server clock at -t 100 (after clients connected)"
          w bash -c 'cd server && ./run.sh'
        else
          echo ">>> clock is PAUSED (this scenario does not start it). When clients+GUI are connected run:"
          echo ">>>   ./run_scripts_windows/zappy.sh start"
        fi
      fi
    ) &
    trap 'echo; echo "stopping..."; down' INT TERM
    if [ $use_gui = 1 ] || [ $use_gfx = 1 ]; then
      w env ZAPPY_TIME_UNIT=1 bash "./run_scripts/$s.sh"
    else
      w env ZAPPY_TIME_UNIT=100 bash "./run_scripts/$s.sh"
    fi
    down ;;
  help|"") usage ;;
  *) echo "unknown command: $cmd"; usage; exit 1 ;;
esac
