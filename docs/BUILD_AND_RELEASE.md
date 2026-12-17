# Build and release boundary

## Fix 07 scope

This increment repairs build orchestration and dependency/cleanup behaviour. It does not change game logic, the protocol, renderer, visual assets or the agreed controlled startup flow.

- Root Makefile exposes server, client, gfx, all, clean, fclean and re, plus native, check-build and check-core.
- Real native outputs are published as bin/server and bin/client. Source directories already occupy those names at repository root. Existing component outputs remain available for scripts and child spawning.
- Normal builds default to system OpenSSL at /usr. Missing prerequisites fail locally with no automatic download. Explicit OpenSSL prefix overrides remain available.
- Normal GoogleTest runs require a prepared cache. deps-gtest is a separate opt-in acquisition/build operation. Incomplete existing directories are preserved, not silently removed.
- fclean retains prepared dependencies. Client cleanlibs remains an explicit destructive dependency-cache operation. Server compile_ssl remains an explicit download/build operation, never a normal prerequisite.
- Client debug/release executables have distinct underlying build paths. Publishing a different profile cannot reuse whichever shared executable happened to be newer. Unchanged profile objects need not relink merely to switch the published executable back.
- Makefile edits invalidate affected native objects. When deliberately changing compiler/OpenSSL prefix, clean first so old objects are not mixed with the new toolchain.
- Root and client re sequence cleanup before rebuilding, including under parallel make.
- CI explicitly prepares GoogleTest before testing and adds native root-build and build-contract checks. The edited workflow still needs its actual GitHub run; local tests are not evidence of a completed CI run.

## GUI export boundary

The Linux preset and tools/export_gui.py are export wiring, not a substitute executable. The default preset embeds its PCK, retains the current renderer/project settings, and includes non-resource JSON/text/CSV data. Godot and matching Linux export templates must already exist. No engine or templates are downloaded.

The exporter fingerprints project files, preset, engine version/path and exporter implementation. Unchanged valid outputs are retained. Missing or modified outputs, including a separate PCK when one was produced, invalidate the cache. Export is staged before publishing; failed exports do not replace the prior executable. A missing engine, incompatible version, missing preset, export error or absent output is a build failure, not success with a placeholder launcher.

The sandbox has no Godot. Fifteen build-contract cases use explicit component/exporter test doubles to verify orchestration, publication, caching, errors and cleanup. They do NOT prove that the preset exports the full project or that the application launches. Real native production builds are tested separately.

The real Godot export and launch must be checked with the complete GUI project, matching 4.7-compatible engine/templates and the target Linux environment. That is the first GUI integration gate. Do not label the full root `make all` or submission package validated until that passes. `make native` remains usable without Godot.

## Runtime layout and startup

This is an in-checkout publication layout, not a standalone portable archive. Run the client from the repository root, or set ZAPPY_ROOT_DIR to the absolute checkout, so child spawning can find client/client. Preserve/create logs/ for child logs. Use run-server or run the server from its component directory to preserve default config/certificate paths. Starting bin/server from elsewhere requires an explicit -f path and appropriate certificate paths if WSS is enabled.

The server remains paused until the existing SIGUSR1/GUI start action. No alternate default start policy is silently introduced. School submission/start-policy compliance must be reviewed explicitly against evaluator expectations rather than assumed from a passing build.

## Acceptance gates

### Validated for this increment

- Actual offline native builds using prepared system OpenSSL.
- Native output publication and no-op timestamp preservation.
- Fifteen build/export contracts, with clear use of test doubles for Godot orchestration.
- Existing server units and full server integration suite, including live protocol and hatch checks.
- Existing standalone client regressions and a real release-to-debug profile publication check.

Full client GoogleTest execution remains a WSL gate because the sandbox has no prepared GoogleTest dependency. Expected test count remains 157. The build tests are separate Python tests, not added to that count. GUI export/runtime, actual GitHub CI execution and sanitizer runs are not claimed here.

### Native handoff still to close

After applying and validating this patch, perform one bounded end-to-end acceptance pass on the merged native code: actual server and AI processes, normal and accelerated/paused clocks, reproduction, clean disconnect/exit, and a representative multi-team run. Earlier individual regressions do not automatically certify that combined scenario. Record failures as concrete reproducers; do not reopen broad audits without evidence.

### GUI phase gates

- Real Linux gfx export and launch with the full project.
- School-machine renderer/GPU and Godot backend compatibility.
- Then the renderer lab and planned GUI production work.

Optional WSS limitations and school release/start-policy questions stay visible. A passing mandatory plain-TCP test is not certification of the optional TLS path or the complete final submission.
