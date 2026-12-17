# Zappy

42 Outer Core project: C server, C++ AI client and Godot graphical client.

## Build

Linux/WSL native prerequisites: make, a C compiler, a C++20 compiler, Python 3, OpenSSL 3 development headers/libraries, and the openssl command for local test certificates. The default OpenSSL prefix is /usr. Override OPENSSL_DIR for an already prepared prefix. Normal builds and tests never download dependencies.

```bash
make native                 # real executables: bin/server and bin/client
make check-build            # root publication/export contracts
make check-core             # full native regression gate, requires prepared GoogleTest
make all GODOT=godot        # native artifacts plus real Linux bin/gfx export
```

The source directories occupy the names server and client, so the required executable names are published under bin/. Component locations server/zappy and client/client remain supported. No launcher is substituted for a compiled executable.

The GUI requires the full gui/zappy project, matching Godot 4.7 or later compatible 4.x editor, and its Linux export templates. GODOT may name an executable or path. The Linux preset embeds its PCK and includes JSON/text/CSV data. This wiring does not certify that a real export or a school Linux GPU launch has passed. Missing engine/templates/assets or export errors must fail, not silently skip gfx. `make native` deliberately allows independent core work without Godot.

PROFILE=debug (default) or PROFILE=release selects the client profile. Server release builds remain explicit with `make -C server release`. When changing compiler or OpenSSL prefix, run `make clean` first; dependencies are retained.

## Prepare optional test dependencies explicitly

GoogleTest/Mock is needed for the full client suite, not for native production builds or standalone regression harnesses. Reuse the existing client/libs/googletest cache, or provide GTEST_DIR pointing to a prepared source/build tree.

```bash
make -C client deps-gtest    # explicit network/setup operation, requires git and CMake
make check-core
```

An incomplete existing GoogleTest directory is never deleted automatically. Inspect/preserve it before deciding how to repair it. The server's `compile_ssl` and client's `deps-gtest` are explicit opt-in setup operations, not normal build prerequisites. System OpenSSL development packages must be prepared before an offline build.

## Run from the checkout

```bash
make run-server ARGS='-p 8674 -x 10 -y 10 -n team1 team2 -c 10 -t 100'
# Separate terminal, repository root:
./bin/client -n team1 -p 8674 -h 127.0.0.1
```

The server still starts paused and is resumed by the existing GUI/SIGUSR1 flow. This patch does not change that policy. run-server uses the server directory so its config and certificate paths retain their existing meaning. Run bin/client from the repository root, or set ZAPPY_ROOT_DIR to the absolute repository path, so child spawning can find client/client and logs/. This is an in-checkout publication layout, not a standalone relocatable distribution.

## Cleanup

- `make clean`: generated native object/test-object files; retains executables and prepared dependencies.
- `make fclean`: native generated binaries/objects and known bin/server, bin/client, bin/gfx, bin/gfx.pck and export stamp. Retains dependency caches, source assets, certificates, Godot import cache, logs and unrelated files in bin/.
- `make re`: sequenced fclean followed by all, including gfx. For a native-only rebuild: `make fclean && make native`.
- `make -C client cleanlibs`: explicit removal of the local test dependency cache. Not part of ordinary cleanup.

See docs/BUILD_AND_RELEASE.md for scope, regression details and the remaining acceptance gates. Historical devlogs remain in docs/.
