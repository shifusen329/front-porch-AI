# CLAUDE.md

Engineering law for Front Porch AI. Agents read this before writing code.
[AGENTS.md](AGENTS.md) is a short pointer at the same law — do not let the
two files drift.

Humans: [CONTRIBUTING.md](CONTRIBUTING.md). Driving agents without reading
Dart: [docs/maintainer-agent-playbook.md](docs/maintainer-agent-playbook.md).
User docs live under `docs/` and are **not** agent law.

Prefer short durable rules over session narration. If a number or file list
will rot, point at the live source instead of pinning it here.

---

## This fork (read before everything else)

This checkout is a separate fork: `origin` is
`https://github.com/shifusen329/front-porch-AI`. Where this section and the
rest of the file disagree, this section wins.

- **Branch `dev`, pushed to `origin dev`.** No pull requests, labels or
  merge queue. The `Rawhide` / `main` table, the PR rules and
  `approved-test-change` under Branches and CI describe the project this
  fork came from. Their reasons still hold: a changed or deleted test needs
  its rationale in the commit message.
- **Commit only when asked; push only when asked.**
- **History:** `CHANGE_LOG.md`, newest first. Each entry is headed by its
  date and time, says which release it is, and names each item's commit.
  It has Added / Changed / Fixed / Known gaps. **Plan:** `TODO.md`, ordered
  by value for the effort.
- **Talking to the maintainer:** plain words. Say "phone web app", not
  "PWA", and spell out acronyms.
- **Never print secrets:** `tools/publish_update.env`,
  `android/key.properties`, and the password in
  `web_ui/e2e/.auth/server.json`.
- **The upstream project's community links are coming out of the UI.** The
  desktop sidebar's Discord, Buy Me a Coffee and Stoop buttons are gone;
  the update dialog's Ko-fi button and the phone web app's Discord link
  are still there. Don't add any back. The Community line at the end of
  this file is upstream's.
- **The product is Side Patio AI** (since 1.2.0), a modified version of
  Front Porch AI. On-screen text, the window title, the Windows program
  (`side_patio_ai.exe`, company `GoFig Studios`, product `Side Patio AI`
  in `windows/runner/Runner.rc`), the installer, Android's label and the
  icons use the new name. **Data names keep the old one**: the Dart package
  `front_porch_ai`, native channels, `Documents\FrontPorchAI`, the
  `FrontPorchAI` sync folders, the `.porch` format and every prefs key.
  Renaming any of those strands existing data. Runner.rc's company and
  product name the Windows settings folder; the installer copies the old
  one over (`installers/windows/migration_test/run.ps1` tests that move).
  The Stoop, format names and the xAI sign-in step keep upstream's name.
- **The features are named for the patio** (2026-11-13): Patio Life, Patio
  Stories, "A Patio Story", the phone's Patio tab, the Patio theme, "on
  the patio". This is what the user reads. Everything the user does not
  read keeps "porch": file, class and variable names (`porch_life_tab`,
  `porchAmberOf`), the theme's stored id `porch`, tab and section ids,
  CSS classes and test ids, the `.porch` file format, and prompts sent to
  the model (rewording a prompt can change what the model writes). Do not
  rename those. `test/hygiene/brand_words_test.dart` fails when on-screen
  text says "porch" outside its short allow-list (the credit, the format
  list, the xAI step, The Stoop, a porch as a place in a scene).

### Where work runs

Builds, test suites and anything that opens a window run on the **dev
server**, not on the maintainer's desktop, so they never interrupt what is
open there. On the desktop, ask before any run that opens a window
(`flutter run`, an `integration_test/` suite, the browser suite's hold mode,
the Android emulator) or loads the machine (a whole `flutter test`, a
release build).

**A Linux dev server, headless:**

- Flutter **3.47.7** (CI's); Node **24** (Node 26's own `localStorage`
  breaks about 60 vitest tests); Docker for the goldens; a JDK and the
  Android SDK for APKs.
- Linux desktop packages, as CI installs them: `ninja-build libgtk-3-dev
  libsecret-1-dev xvfb libgstreamer1.0-dev
  libgstreamer-plugins-base1.0-dev`, plus clang, cmake and pkg-config from
  Flutter's Linux setup, plus `libmpv-dev` (CI predates it): the in-chat
  video player links the system's libmpv on Linux, and the build stops
  without it.
- After a clone: `flutter pub get`, then `cd web_ui && npm ci && npm run
  build` (the desktop app serves nothing without that bundle).
- End-to-end with no screen, one file per run: `xvfb-run -a -s "-screen 0
  1600x1000x24" flutter test integration_test/<suite>_test.dart -d linux`.
- Goldens: `./scripts/ci-local.sh`; they only render right in its image.
- The Android emulator needs KVM (`/dev/kvm`). Without it, install test
  APKs on a phone.
- Live tests (tags `live`, `stoop_live`) take their servers from
  environment variables. `grep -rn "Platform.environment\[" test
  integration_test` lists them. Set them on the server; never write
  addresses or keys into the repo.

**Still needs Windows:** `tools/publish_update.dart` builds the Windows
installer (`flutter build windows` and Inno Setup 6) and stops on any other
system, and Windows-only bugs (paths, file locks, the installer, the
reopen) show only there. Give the server a Windows machine or VM for
releases and Windows suites, or use the desktop when the maintainer says
so.

**Copy by hand to the machine that publishes** (gitignored or outside the
repo; never commit them):

- `tools/publish_update.env` (the `FPAI_UPDATE_*` keys) and the ssh key it
  names.
- **The Android debug keystore**, `~/.android/debug.keystore`
  (`%USERPROFILE%\.android\debug.keystore` on Windows). Published APKs are
  debug-signed, and Android only updates an app signed with the same key:
  an APK signed with a new machine's keystore cannot update any installed
  phone.
- `android/key.properties` and the release keystore it names.

Before blaming a change for a red test, run that test at `HEAD` in a
worktree: some already fail on Windows or on a given clock (see `TODO.md`).

### Releasing

1. Commit the work, then a `docs(changelog)` commit for its
   `CHANGE_LOG.md` entry.
2. Write the update dialog's notes in a scratch file: what changed, for
   users. No commit messages, no personal names.
3. On Windows: `dart run tools/publish_update.dart X.Y.Z --notes
   <file>`. It stamps `lib/app_version.dart`, builds both, uploads them,
   writes the feed last and checks what the server serves.
4. Commit the stamp: `chore(release): stamp X.Y.Z`. Push when asked.

Versions are plain `MAJOR.MINOR.PATCH`. The updater sorts `1.1.2-hotfix`
**older** than `1.1.2`, and `-alpha` / `-beta` / `-rc` / `-dev` /
`-nightly` builds open the separate beta library.

---

## Definition of done (read this first)

A PR is done when a machine has checked it. People only judge looks.

- **Hand-check items are tests.** Each line under `## Hand-check` in the PR
  description names the test that does it, or starts `eye-only:` (looks,
  real OS dialogs, hardware). Smoke does the `eye-only:` lines and looks at
  the changed screens; it never re-runs what a test already does.
- **A desktop journey gets its web twin** when the feature is on both.
- **Create / save buttons:** the test calls `doubleTapNoFrame`
  (`test/helpers/double_tap.dart`) and asserts exactly one write.
- **Clocks:** code comparing against "now" takes it from the caller or an
  injectable clock. A test never pins a date that the code under test
  compares with the real clock (#559 went red on its own date).
- **New screen, panel or sidebar:** check it at 400px and 1440px wide and
  in a short window. Any overflow fails. Top-level pages and the chat are
  swept by `integration_test/layout_sweep_test.dart`; give a new page a stop
  there.
- **Rendered text** never shows `{{char}}`, `{{user}}` or a raw enum name.
- **Never commit screenshots of real chats or user data.** Evidence images
  go in the PR thread, not the repo.

---

## Product

Front Porch AI is a Flutter desktop app (Windows / Linux / macOS) for
character chat with local LLMs (KoboldCpp) and optional remote APIs. It
includes a Realism Engine (emotion / trust / relationship / needs), RAG
memory via in-process ONNX embeddings, TTS/STT, Porch Stories, **The Stoop**
(opt-in 18+ community hub), Waifu Coder (managed OpenCode), and a companion
web/mobile UI in `web_ui/`. Automatic local backups cover the library.

- **License:** AGPL-3.0-or-later (v0.9.0+). Earlier releases were GPLv3.
- **State:** Provider for the `main.dart` graph. Riverpod only for new
  self-contained state that does not replace `ChatService`, `StorageService`,
  or that graph. There is no project to migrate the whole app to Riverpod.
- **Database:** SQLite via Drift. Schema version lives on `AppDatabase` in
  `lib/database/database.dart` — read it, do not memorise it here.

Nightly / Rawhide builds isolate data in `FrontPorchAI-Beta/` (historical
name) with `beta_` SharedPreferences keys. Do not point them at a stable
library.

---

## Commands

```bash
flutter pub get
dart run build_runner build --delete-conflicting-outputs
  # After a Drift schema change (regenerates database.g.dart)
  # or after adding a @riverpod provider.

flutter run
flutter analyze
dart format path/to/the_file_you_edited.dart
  # Only files you already edited. NEVER `dart format .`

# Before a push: the checks the branch needs, chosen from what it changes
# (analyze on changed Dart, the hygiene ratchets, the branch's own tests,
# web lint/vitest/bundle when web_ui changed, --browser for the Playwright
# suite). An integration of two branches runs every suite either one had.
tools/preflight.sh

# What the CI `test` job runs
flutter test --concurrency=4 --exclude-tags golden

flutter test test/path/to/file.dart
flutter test --plain-name "test name"

# Linux-gated pixel goldens (macOS `flutter test` never runs them)
./scripts/ci-local.sh                 # goldens in the fpai-golden image
./scripts/ci-local.sh test | all | update-goldens

# E2E — ONE file per invocation. A directory launch starts a second app
# while the first still holds the device.
flutter test integration_test/app_smoke_test.dart -d linux
# macOS: unset MallocStackLogging MallocStackLoggingNoCompact
# MallocStackLoggingLite before E2E (even `=0` prints to stderr and
# corrupts Flutter's isolate JSON).

cd web_ui && npm ci
cd web_ui && npm run lint && npm test   # CI `web-tests` (tsc + react-hooks eslint + vitest)
# Web UI in real browsers against the booted app — CI `web-e2e`
# (once: cd web_ui && npm ci && npx playwright install chromium webkit)
flutter test integration_test/web_ui/browser_test.dart -d macos
# FPAI_E2E_HOLD=1 on that command keeps the sandboxed app serving; then
# `cd web_ui && npm run e2e` with the env in web_ui/e2e/.auth/server.json
cd web_ui && npm ci && npm run build    # writes ../assets/web_app. The bundle
                                        # is built, not tracked: once after a
                                        # clone and after ANY web_ui change,
                                        # or the desktop app serves nothing
                                        # (CI, the nightly and the release
                                        # build it themselves)

flutter build linux
flutter build windows
./scripts/build-macos.sh
```

CI Flutter is **3.47.7**. Dart SDK constraint is `^3.10.8`.

---

## Layout (find code here; do not trust counts)

```
lib/
  main.dart                 # Startup shell; bodies in main.*.dart parts
  database/                 # Drift shell + parts. NO database/migrations/
  models/
  providers/app_state.dart
  services/
    chat_service.dart       # Hub SHELL: fields, fake-pinned forwarders
    chat/                   # Leaves + chat_service_*.dart parts
    backporch/              # The Stoop Dart client
    web/                    # Built-in server, facades, /api/stoop relay
    story/  image/  grpc/
    services.dart           # Curated barrel — does NOT re-export chat/
  ui/
    pages/  settings/  dialogs/  widgets/
    chat_components/  layout/  theme/app_colors.dart
  utils/
web_ui/                     # React PWA; desktop parity is mandatory
integration_test/           # One suite per *_test.dart file
```

**ChatService is a `part` library.** Behaviour lives under
`lib/services/chat/`. Grep that directory when hunting a method. Its part
list is frozen (see Size law): new ChatService code goes into an existing
part or a leaf class under `lib/services/chat/`, never a new part.

Fake-pinned members stay on the **class** as one-line forwarders. Golden
fakes override the class member; moving the body onto an extension-only
name breaks their dispatch.

Hunt current barrels with:

```bash
find lib -name '*.dart' | awk -F/ '$NF==$(NF-1)".dart"'
```

High-frequency ones: `models/models.dart`, `utils/utils.dart`,
`services/services.dart`, `services/chat/chat.dart` (leaves only — never
export `chat_service_*.dart` parts), `ui/widgets/widgets.dart`,
`ui/chat_components/chat_components.dart`, `ui/dialogs/dialogs.dart`,
`ui/pages/pages.dart`. If a barrel covers a file, import the barrel. If you
import 2+ siblings from an un-barrelled directory, add a barrel in the same
change. `show` / `hide` is not an exemption unless the barrel reintroduces a
real collision (`database.dart hide World` is that case).

Do **not** run a mass import rewrite. Leave every file you touch on barrels
and tall style.

---

## Size law

| Rule | Enforcement |
|------|-------------|
| **No handwritten `lib/` Dart may reach 500 lines** | CI: `test/hygiene/god_file_ratchet_test.dart` + empty `test/baselines/god_files.json`. `kGodFileBar` is 500. Adding a baseline entry needs `approved-test-change` and should not happen — split the file instead. |
| New / extracted Dart stays **under 500 lines** | Same gate. Extract; do not grow. |
| Generated `*.g.dart` stays under recorded ceilings; Drift table managers stay **off** | CI: `test/hygiene/generated_dart_size_test.dart`. `build.yaml` must keep `generate_manager: false`. `lib/database/database.g.dart` is excluded from the handwritten ratchet and owned here. |

Do not invent a second 500-line gate. Generated protobuf / `.g.dart` /
`grpc/generated` are excluded from `god_file_ratchet_test.dart` (generated
size is the other test).

**No mechanical part files.** Never split a file into `part` files to get
under 500 lines. Extract a real class, widget, or plain-Dart helper with
explicit inputs instead. No new `part` directive anywhere. The Drift library
(`lib/database/database.dart`) and the ChatService shell
(`lib/services/chat_service.dart` + `lib/services/chat/chat_service_*.dart`)
keep their existing parts; every other part file (`main.*.dart` included) is
legacy and gets unwound. Every library's part count is frozen and only goes
down.
`part 'x.g.dart';` codegen is not a split. CI:
`test/hygiene/part_file_ratchet_test.dart` + `test/baselines/part_files.json`
— lower an entry in the same change that removes a part.

---

## Style

- DRY, readable Dart. One class per file except small related types.
- **Limited comments.** Explain non-obvious contracts, not the next line.
- `dart format` per edited file. Never `dart format .`, never a directory,
  never an existing test you were not already changing.
- After a wrap, fix lints the wrap created (`if (x) return;` split trips
  `curly_braces_in_flow_control_structures`).
- Touched Dart: **zero** analyzer warnings. `flutter analyze` on those paths.
- Do not silently swallow errors. Log or surface them.
- Do not hardcode Unix paths. Use `Directory.systemTemp`,
  `StorageService.rootPath`, or `package:path`.
- Sync I/O (`existsSync`, `readAs*Sync`, `Process.runSync`, …) is banned in
  widget `build` / per-frame paths. CI `io-lint` fails **new** sync I/O under
  `lib/ui/**` unless the line has `// io-ok: <reason>`.
- UI uses `AppColors` only, through the `*Of(context)` helpers that read
  the app theme (`AppPalette`). New chrome accents:
  `AppColors.formAccentOf(context)` or `AppColors.porchAmberOf(context)`;
  `AppColors.onAccentOf(context)` on a solid accent fill. A bare palette
  constant (`formMasterAccent`, `onChaosAccent`, …) in UI code stays Porch
  under every theme. Status hues (danger, warning, success, info) come from
  `StatusColors`, dims and faint lines from `InkColors`, the chips under a
  reply from `RealismColors`, chat-only hues from `ChatColors`, sidebar
  destinations from `NavColors`, model quant and fit hues from
  `ModelColors`, a page's feature hues (Director amber, Realism teal)
  from `AccentColors`, all in `lib/ui/theme/`. CI `theme-lint` fails new
  `Colors.blueAccent` under `lib/` unless `// theme-keep: <reason>` and the
  colour is a genuine semantic status hue the maintainer approved **in this
  conversation**. Two ratchets in `test/hygiene/` (`raw_colors_ratchet_test`,
  `raw_dialogs_ratchet_test`, baselines in `test/baselines/`) fail any file
  that gains a raw colour or a dialog opened outside `showWarmDialog`; a new
  file must have none.
- Creation wizards follow `create_character_page.dart`: AppBar step dots,
  linear `_currentStep`, bottom nav. No side-menu wizards.
- `GlobalKey`s are owner-scoped. Never `GlobalObjectKey(model)` — two live
  routes showing the same object crash. The owner holds an identity map.

---

## Chat contracts (do not “simplify”)

These are live product behaviour. Tests pin them. Do not collapse the cases.

**Mouth speech** — `lib/utils/think_tags.dart` `resolveMouthSpeech`:

- Closed think-only (`<think>…</think>` and nothing visible) **lifts** so
  the bubble speaks.
- Unclosed cut-off (stream still inside `<think>`) stays tagged. Salvage the
  closer; do not promote. Thought chip stays; display stays empty.

**Continue** is its own product, not regen-lite:

- Does **not** tick the story clock.
- Post-gen scores the **new** text only (`newPart`), not the whole reply
  (that would double-apply).
- `_runPocketsPass(asContinuation: true)` **keeps** the message's original
  `pockets_before` (unions new transfer recipients, appends receipts) so
  regen / tail-delete rewind to the turn base.
- Finalize keeps pre-continue + new body. Partial / history builders use
  think-stripped, history-safe text.

**Pockets hide, they do not erase.** `pocketsFor` returns `null` when the
feature is off (no eval, no injection, no sidebar panel). Stored records and
the session save/load wire stay as they were. Switching the feature back on
finds the kit still there.

**A new chat dresses its cast** (`lib/services/chat/opening_wardrobe.dart`,
since 2026-11-26). While a chat is still its greeting alone, one model call
per character reads what they have on, and the first source that says wins:
the opening message (each alternate greeting for itself), the outfit the
card's author listed, the card's text, and failing all three the user is
asked.

- It answers to the Pockets switch and nothing else, and only replaces
  **Wearing**; what they carry stays.
- An outfit the author wrote for that very greeting stands, with no call.
- `_dressForOpening` hangs off `_seedChatWorldsForNewSession` (every new
  chat) and the two greeting seeds (a greeting switch). A new entry path
  that skips the first opens with an empty Wearing row.
- A greeting switch replaces the opening message, so results are also
  remembered in memory by greeting text: going back costs no call.
- The first send waits for a read under way (`settled()`), so the first
  reply is written knowing the outfit. An answer that lands after the chat
  has moved on is dropped.
- The wording was measured (`tools/consistency_harness.dart --wardrobe`).
  Measure again before changing it: an invented outfit is worse than an
  empty row.

**Compare mode writes two replies and waits before the bubble exists**
(`lib/services/chat/compare/`, since 2026-11-27). A per-chat switch: a
turn writes two replies to the very same request, the user prefers one,
fixes one or turns both down, and the decision is appended to
`datasets/comparisons.jsonl` for training.

- **One fork,** in `_dispatchGeneration`, where the model is called. The
  turn awaits `CompareDesk.run` there and is handed the chosen text as a
  whole stream. Everything after is the ordinary turn, so the after-reply
  passes run once, for the chosen reply, and a regenerate still merges as
  a new alternate. The reply not chosen is kept in the record only.
- **The wait is before the reply bubble exists.** Stop, New Chat and a
  character switch end it through `_dropWaitingReplies`. A stopped send
  ends as a stopped send always has (an empty reply); a stopped regenerate
  throws, which puts the old reply back. Do not move the wait into the
  stream: a held stream cannot be stopped.
- **Only a send or regenerate the user started at this screen, one to
  one.** Continue, a rewrite from a word, groups, guests, turns the app
  starts, voice calls, a turn with a photo, and a turn started from the
  phone web app (the `kCity96NoAsk` zone) are written the usual way.
- **Both requests are the same object,** sharing one cancel handle. The
  body is kept as each service encoded it (`onRequestBody`), never built
  again.
- **A choice is recorded after the reply has landed and saved**
  (`_landComparedReply`), never at the tap.
- **The file never leaves the device by itself.** `datasets` is on no
  sync or backup list, Android's own backup is told to skip it
  (`res/xml/backup_rules.xml`, `data_extraction_rules.xml`), and the
  switch lives in this device's settings, not the synced database. A test
  holds all three.
- Four of its files are shared with `tools/export_comparisons.dart` and
  import no Flutter (`comparison_record`, `comparison_reasons`,
  `comparison_export`, `comparison_log`); a test fails otherwise. A
  reason's id is never reused; bump `kComparisonReasonsVersion` when the
  list changes, and `kComparisonRecordVersion` when a field changes
  meaning.

**`objectivesActive` is a live AND** — per-chat `_objectivesEnabled` AND
`realismSettings.objectivesEnabled`. Not a stored AND at seed time. Flipping
the global off must take effect on the next turn.

**Needs run behind one gate.** `NeedsPass._needsActive`, read as
`NeedsPass.active` (`lib/services/chat/needs_pass.dart`) = Realism engine AND
the chat's Needs switch AND the global `needsSimDefault` read live. Every
run (stamp, prompt lines, judge, clock wear, chip, Reprocess) reads it;
the stored `_needsSimEnabled` is only for seeding, saving and rewinding
state. `test/hygiene/needs_gate_ratchet_test.dart` enforces it.

**Clock.** Passage of time needs a **model call**, not the Realism Engine.
`_clockRunning` is Porch Life `passageOfTimeDefault` **live** — the same
row Settings → Porch Life shows. Card veto and leftover per-chat
`passageOfTimeEnabled` are not a gate. Regen/swipe rewind from
`story_clock_before`. Continue does not tick. One-shot must not apply
minutes (would double).

**Evals score the user's message**, never the character's own reply. They
fire before generation. A regen with the same inputs must reproduce the same
deltas; disagreement is a rewind bug. Non-scalar eval inputs must join
`captureCadenceAndFeelings` / `restoreFromMessageState`.

**Eval transport.** Structured evals try native tool calls first
(`fireStructuredEval`), then the regex/JSON text floor. Do **not** put GBNF
on the JSON floor — it produced empty Kobold replies. The three
prefix-sharing judges must send the **same** `kJudgeEvalTools` list (named
`tool_choice` selects the function). Per-eval one-tool lists defeat the
Kobold jinja KV-cache. Director / character-creator / story prose stay
text-only. Detail: `docs/design/tools-transport.md`.

**One-shot** is a tri-state (`auto` / `on` / `off`). When active it must
match the multi-call path for observable Realism/Needs. Local backends stay
multi-call in `auto`.

**Posture, climax, pockets** are post-generation. When two or more of those
passes are live, one fused reply-facts call is transport only — each feature
keeps its own gate.

**Chaos** is not a Realism dependency. It has a per-chat switch and a global
default (`chaosModeDefault`, OR-override, default false). Every conversation
**start** path must seed that global or the switch is silently missing on
that path. Grep `seedFromGroupOrExt` / `chaosModeDefault` rather than
trusting a site count.

**Growth Rings** are per-chat, per-character character evolution.

**Journal** is per-chat, per-character. Cards never cross chats. Item cards
are written from applied pocket events when **both** pockets and journal
are on. Review-first parks a batch; Apply uses the same applier as auto.

**Group restore** keys by **message speaker id**, not whoever is active
after post-gen.

**The scene sheet steers a reply; nothing checks or rewrites one.** A short
list of what is physically true in the scene (how two people are placed,
what each has on, doors and lights) is put in the prompt before each reply
(`lib/services/chat/scene_sheet/`). It replaced the reply check on
2026-11-23.

- **Worked out, never held.** The sheet is stamped on the message it was
  read from (`scene_after`, on that swipe's own metadata) and worked out
  from the transcript each time it is wanted (`sceneAt`). Regenerate,
  swipe, delete, fork and import need no rewind of their own. Do not add a
  live field for it.
- **Stamp by copy.** A message's first swipe shares its map with the
  message; `SceneDesk._stamp` replaces the map and never writes into it.
- **Two calls a turn** (`SceneDesk`). Before the reply the user's new
  message is read on its own, unless the sheet is empty; after the reply
  the reply is read. The first call is there because a sheet one message
  behind made Gemma 4 write from the old scene: 5 slips in 81 replies
  against none in 84 with no sheet at all. Do not drop it to save the wait.
- **A scene break empties the sheet before the next reply is written,**
  never after: a `---` line or a time-skip phrase in the user's message
  (`sceneMovesOn`), or a skip pending for the turn.
- **A reply nothing read ends the sheet.** An older stamp is never carried
  across a reply with no stamp. A call that gives no answer keeps the sheet
  once and empties it the second time running.
- **The model reports changes and code applies them** (`applySceneOps`). A
  line about someone who is not in the scene is dropped. Where Pockets is
  on for a character it owns their clothing: the sheet drops what the model
  says they wear, and only adds "has nothing on" from the Pockets record.
- **The block never claims to override the chat.** It is the last member
  of the state zone (`kStateZoneSectionIds`), and Continue does not send
  it.
- Its own switch (`SceneSheetSetting`, off by default, held like
  `WrongWordSetting`). It needs neither the Realism Engine nor Pockets.
- Four of its files are shared with `tools/consistency_harness.dart` and
  import no Flutter (`scene_lines`, `scene_ops`, `scene_prompt`,
  `scene_block`); a test fails otherwise. The wording of the question and
  of the block was measured there (`--extract`, `--steer`). Measure again
  before changing either.

---

## Path-complete chat work

Mandatory for generation, Continue, regen/swipe/delete/edit, Realism, Needs,
Journal, Growth, Pockets, RAG, or group orchestration.

Fill the matrices in
[docs/design/path-complete-chat-work.md](docs/design/path-complete-chat-work.md)
in the completion summary (or mark N/A with one line why).

Sibling-path law: fixing history think-strip without Continue, Journal
rewrite without Growth, or 1:1 pockets without group speaker restore is
incomplete. Grep the twin.

---

## Parity laws

**Web ↔ desktop.** Everything the user can see, tap, or configure on
desktop ships in `web_ui/` in the same work — theming, settings/toggles,
dialogs, sidebars, buttons, indicators. Adaptation to phone vs wide is
expected (separate shells if UX needs it). Omission is not. Silent “web
later” is a violation unless the maintainer deferred **that item** in the
**current** conversation.

A Stoop endpoint or field needs three edits: Dart client
(`lib/services/backporch/`), relay (`lib/services/web/` routes + facade),
and `web_ui/src/stoop/`. The PWA talks to the Dart `/api/stoop/*` relay, not
the backend directly.

**Realism / Needs 1:1 ↔ group.** Observable results for a character must
match. Storage may be scalars vs `_groupRealism`. Do not add a second
simulation. After post-gen, `_saveScalarsIntoGroupRealism` is what makes
group state persist.

Presentation may duplicate (desktop vs phone CSS). Engine logic may not.

---

## Database

Drift library: `lib/database/database.dart` (annotation, ctor,
`schemaVersion`, migration stub) plus parts for tables, the onUpgrade
ladder, repair, and queries. Table **declaration order is load-bearing** for
codegen. After a schema or layout change, regenerate
`dart run build_runner build` and keep `database.g.dart` honest — a
file-move that changes declaration order is a real diff, not noise.

Migrations are additive. A mistake in the ladder corrupts user libraries.
Breaking changes (removed/renamed columns) need maintainer confirmation
before you start.

**Identity:** `objectives`, `message_embeddings`, and `data_bank_entries`
key `character_id` by **`stableGroupId`** (portable image-filename
basename), not `characters.id`. `avatar_images` uses the UUID. Joining the
former against the UUID matches nothing and marks real rows as orphans.
Resolve via `stableGroupIdFrom()` in `lib/utils/character_id.dart`.

---

## The Stoop

Opt-in, account-gated, 18+ hub. Dart client in `lib/services/backporch/`.
Backend source and hosting are **not in this repo**. Do not add hosts, IPs,
buckets, or credentials.

The live fleet is a mix of app versions. Responses are additive-only. Never
tighten a request the old app still sends. Breaking changes are new
endpoints; keep the old one until the fleet ages out. Parse defensively.

---

## Engines

No Python, no Rust, no helper processes. See
`docs/design/sidecar-retirement.md`.

Waifu Coder may download a pinned GitHub OpenCode zip into the app-support
closet and run `opencode serve` on 127.0.0.1. That is process management,
like Kobold. Do not reintroduce an in-process coding loop. Do not use the
user's Homebrew OpenCode or `~/.config/opencode` as the product copy.

---

## Branches and CI

| Change | Branch |
|--------|--------|
| Features, fixes, experiments | `Rawhide` |
| Tagged stable releases | `main` |

Work lands on `Rawhide`. Direct PRs to `main` are almost never accepted.

GitHub `schedule:` triggers run from the **default** branch. A change to
`nightly.yml` must land on `main` or nightlies keep the old file.
`test-integrity.yml` is `pull_request_target` — it runs the **base**
branch's copy.

**CI jobs that actually fail a PR** (`.github/workflows/ci.yml`):

| Job | Fails when |
|-----|------------|
| `analyze` | Analyzer issues in **changed** `.dart` files |
| `test` | Unit/widget tests (`--concurrency=4 --exclude-tags golden`) |
| `e2e-smoke` | A suite under `integration_test/*_test.dart` fails (one process per file, 5 shards; Linux on PRs, macOS + Windows on Rawhide/main pushes, all three on the schedule) |
| `web-tests` | `npm run lint` / `npm test` in `web_ui/` |
| `web-e2e` | Playwright sweep + journeys against the real app (`integration_test/web_ui/browser_test.dart`); also runs on Rawhide/main pushes |
| `theme-lint` | New raw `Colors.blueAccent` under `lib/` |
| `io-lint` | New sync I/O under `lib/ui/` |
| `golden` | Pixel golden drift (Linux image) |
| `PR rules` (`pr-rules.yml`) | A UI PR's `## Hand-check` lines don't each name a test or start `eye-only:`; a PR adds pictures outside goldens, `assets/`, `docs/screenshots/` (label `approved-images`) |

A **draft** PR runs only the cheap jobs; `e2e-smoke`, `web-e2e`, `golden`
and `stoop-live` start when it leaves draft, and never run on a docs-only
PR. Open PRs as drafts; the merge queue takes them out of draft in order.

`full-lint` is scheduled / branch-push and is **not** a hard PR gate (it
ends `|| true`). Do not tell contributors the whole tree is analyzed on
every PR.

**Test integrity** (`.github/workflows/test-integrity.yml`): modifying or
deleting an existing test, golden, baseline, `test/deps/dependency_floors.json`,
anything under `.github/`, `scripts/ci-local.sh`, or `analysis_options.yaml`
fails until a maintainer applies **`approved-test-change`**. Adding a **new**
test file never blocks, and neither does an edit to an existing `_test.dart`
that deletes nothing and only adds whole `test(` / `testWidgets(` / `group(`
calls (and imports). Touching a helper, fake or `setUp` the old tests use
still needs the label, and so does any edit to a golden test file or one that
mentions `autoUpdateGoldenFiles`, `goldenFileComparator` or `HttpOverrides`. `integration_test/support/` (harness, no asserts) is
reported, not blocked.

The dependency-floor test fails if `pubspec.lock` moves a package
**backwards**. Do not “fix” that by regenerating
`test/deps/dependency_floors.json`.

Do not edit `pubspec.yaml` version — CI/CD normalizes releases.

---

## Testing

- A new guard must be **proven red** (break the fix, see fail) then green.
  If deleting the product call site still leaves the test green, it is
  decoration — say so or fix the test. Do not ship that test.
- A new guard goes in the **existing** test file for its feature (append a
  `test(` or `group(`). Start a new file only for a feature that has none.
  Every test file is its own compile and launch in CI, and one-bug files
  doubled the suite's file count in three weeks.
- Prefer one broad interaction / E2E journey over another pure unit of a
  helper. Goldens answer “does it look right”; a tap answers “can a user do
  this.”
- Web UI: a new screen is swept automatically once it has a route in
  `web_ui/e2e/sweep.spec.ts` `ROUTES`; a new user flow gets a journey in
  `web_ui/e2e/journeys.spec.ts`. The maintainer does not hand-test the PWA.
- Inventory of E2E suites: [docs/design/e2e-coverage-inventory.md](docs/design/e2e-coverage-inventory.md).
  Before persist-asserting chat state: `await d.waitSendable()`
  (`isSettlingTurn` is part of the turn).
- Changing an existing test needs a written rationale: what behaviour
  changed, why the old assertion is now false. If the test was right, fix
  the change.

### No stub tests

A pin that plants the answer is not a pin. **Forbidden:**

- flutter_test / `HttpOverrides` stub clients that return canned 400/200
  without a real listening server
- Mockito / mocktail HTTP or API fakes that hand the suite its JSON
- Hand-rolled “fake success” maps that never exercise the real client stack
- Stub LLMs that return the expected string so the test cannot fail
- `FakeStoopServer`, `integration_test/support/fake_stoop.dart`, or an
  inline `HttpServer.bind` that invents JSON behind
  `BackporchApi.overrideBaseUrl`

Those stay in old E2E journeys that already use them. **New pins of Stoop
/ Backporch behaviour must not add more.**

Required for Stoop / Backporch / other network features:

- Talk HTTP to a **real** Stoop/backporch server — the live hub
  (`https://api.frontporchai.app`) or the team’s real droplet/API.
- Not a toy. Not `overrideBaseUrl` at loopback JSON.

If CI has no credentials or network, tag the test `live` / `stoop_live`
and **skip only when the env is absent**. Do not replace it with a stub.

Runtime env (`Platform.environment`, not dart-define):

- `STOOP_LIVE_URL` — optional. Defaults to `https://api.frontporchai.app`.
- `STOOP_TEST_EMAIL` — required to run.
- `STOOP_TEST_PASSWORD` — required to run.
- `STOOP_TEST_TOTP` — optional, if that account has 2FA.

```
STOOP_TEST_EMAIL=… STOOP_TEST_PASSWORD=… flutter test --tags stoop_live
```

CI job `stoop-live` in `.github/workflows/ci.yml` injects those env vars
from repo secrets on same-repo PRs and Rawhide/main pushes. Fork PRs skip
the job. Do not print the secrets. Local/CI without the vars skips. That
is a skip, not a pass-by-stub.

Model download pins: real `file://` or real HTTP of a tiny fixture the
test controls (a real listening server serving a real file), or tag
`live`. No 400-stub theater.

---

## Public text

No personal names in user-facing copy, `docs/Rawhide.md`, `docs/main.md`,
release notes, or other text that ships to users.

User-facing “What’s New”:

- Nightly / Rawhide → `docs/Rawhide.md`
- Stable dialog → `docs/main.md`
- Long-form history → `docs/release-notes.md`

Never paste commit messages or agent session logs into those files.

Do **not** append to `.claude/changelog.md`. That file is a pointer, not a
progress diary. `git log` is the history.

---

## Files that need a reason before you edit them

- `lib/database/database.dart` and its migration parts — plan first.
- `lib/main.dart` — init order is delicate.
- `pubspec.yaml` — not for version bumps; new deps need a license check.
- `analysis_options.yaml` — lint set.
- `scripts/` — release/build. `scripts/ci-local.sh` is also test-integrity
  protected because it must match the CI golden/test jobs.

---

## When the maintainer cannot read Dart

Green analyze + green tests are not a second look. Grep twins (1:1 ↔ group,
Continue ↔ regen, Journal ↔ Growth, desktop ↔ web/relay). Prove one new
guard red, then green — or say you could not.

For chat/realism/memory work, fill the path-complete checklist in
[docs/design/path-complete-chat-work.md](docs/design/path-complete-chat-work.md)
(or mark N/A with one line why).

A remote sandbox cannot self-certify a UI change. Say so. End with a 2–5
step poke script.

If you cannot finish the request without leaving the tree broken, stop and
say so. No stubs, no “skeleton for later.”

---

## Git

- Conventional commit first line, then **why** it mattered.
- Never amend or rewrite another author's commits.
- Never `git checkout -- <file>`, `git restore <file>`, or
  `git checkout HEAD -- <file>` without explicit approval in this
  conversation. Those destroy uncommitted work.

## Community

Discord: https://discord.gg/e4tET6rpdv
