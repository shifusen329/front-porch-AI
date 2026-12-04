# Change Log

Changes on the `dev` branch, newest first. Each entry names the commit that
carries it; `git log` has the full detail.

## 2026-12-04 16:15:00 -0600 (CST)

On the `dev` branch. This is 1.3.3, published on 2026-12-04: Presence
Penalty (`8a45b5ed`) and the wrong-word highlight (`79394aab`).

### Added

- **Presence Penalty**, a new Generation setting (`8a45b5ed`). It makes a word less
  likely once it has appeared at all, however often, which pushes a reply
  toward new words and topics. From -2 to 2; 0 is off.
  - **Where it is:** Settings → Generation, and a chat's own settings,
    beside Repeat Penalty. A chat's value wins over the app's.
  - **Where it goes:** to KoboldCpp, oMLX, OpenAI and other remote
    servers, under OpenAI's own name for it. Not to xAI, whose reasoning
    models refuse it; the slider is hidden there, as the others are.
  - **At 0 nothing is sent,** so a server that does not know the setting
    is never shown it and requests are what they were.
  - **Presets hold it.** A preset saved before it existed leaves it as it
    is when loaded.
  - It applies to replies and to Impersonate, not to the app's own
    questions to the model.

### Changed

- **The wrong-word check shows which word it means** (`79394aab`). The strip above the
  message box named the word ("the → undo") but not which one, and a
  message can hold that word many times. The word is now highlighted in
  the message box itself, at the exact place the check found it.
  - Other copies of the same word are left alone, and several finds are
    all highlighted at once.
  - Pressing a chip fixes that word and takes its highlight away; the
    finds still showing keep theirs, in their new places.
  - Editing the message, "Fix and send" and "Send as is" take the
    highlight away, as they take the strip away.
  - The colours of actions and speech in the box stay as they are under
    the highlight.

### Known gaps

- **Presence Penalty was tried live on one server only.** The Qwen
  server took it, above and below 0. The Gemma server was not answering,
  and KoboldCpp and oMLX were not tried: for those the setting is sent
  under the standard name and nothing more is known.
- **Presence Penalty has no slider in the phone web app.** The value can
  be read and set through the app's settings relay, so only the slider
  is missing.
- **Presence Penalty's rows were not seen in the app's window.** Checked
  by tests of what is sent to each kind of server, of both settings
  screens on all five kinds, of presets, and of a whole reply on the real
  chat engine. Seen to fail when broken: the value reaching a reply's
  request, xAI being left out, and an older preset leaving it alone.
- **The highlight was not seen in the app's window.** Checked by five new
  tests on a real message box, beside the 26 the check already had. Seen to fail when
  broken: the highlight appearing when a find arrives, and going when
  the message is edited. How strong the amber looks is a guess until it
  is seen.
- **A word scrolled out of sight is not brought into view.** In a
  message long enough to scroll inside the box, the highlight can be
  off screen.
- **The phone web app is unchanged.**

## 2026-11-27 21:25:00 -0600 (CST)

On the `dev` branch. This is 1.3.2, published on 2026-11-27: compare
mode (`ea253e9c`).

### Added

- **Compare mode: write every reply twice and choose** (`ea253e9c`). For
  building a dataset to train a model on your own taste and on corrected
  continuity slips. On the desktop and Android.
  - **Where to turn it on:** a chat's settings, "Write two replies and
    let me choose". Per chat, off by default.
  - **What you see:** a card under the last message with both replies
    writing at once, side by side (stacked on a phone), in random order.
    Thinking is folded away until opened.
  - **What you can do:** Prefer one, or Much better; Fix it, which lets
    you correct a reply by hand and shows what you changed; Mark a slip,
    which names the fact a reply broke (picked from the scene sheet and
    the Wearing list, or typed); Say why, with thirteen built-in reasons
    and a note; No real difference; Both bad, two more.
  - **What the chat gets:** the reply you chose or corrected. Pockets,
    the scene sheet, position and the clock are worked out once, for
    that reply. The other reply is kept only in the saved comparison.
  - **What is saved:** one line per comparison in `datasets/` under the
    data folder: the exact request as it was sent, both replies with
    thinking apart from text, your decision, the scene sheet and Wearing
    list as they stood, and whether the chat is held out for testing
    (one chat in ten, the same chats every time).
  - **When it runs:** a message you send or a Regenerate, in a
    one-to-one chat. Continue, groups, guests, voice calls, a turn with
    a photo and turns the app starts by itself are written the usual
    way.
  - **Stop** during the choice ends the turn without one. A stopped
    Regenerate puts the old reply back.
- **Export for training.** Settings → General → "Comparisons for
  training" shows how many are saved and writes three files: preference
  pairs (prompt, chosen, rejected, as chat messages), your corrections
  with what was wrong, and the held-out pairs.
  `dart run tools/export_comparisons.dart <file>` does the same from the
  command line.

### Changed

- **Android is told what not to back up.** The app now carries backup
  rules that keep the `datasets` folder out of Google's backup and out
  of a move to a new phone. Everything else is backed up as before.

### Known gaps

- **Not seen in the app's window, on Windows or Android.** Checked by 37
  tests: whole turns on the real chat engine against a listening server,
  the record, the export, and the card at five window sizes. Guards seen
  to fail when their line was broken: the gate for turns started from
  the phone web app, the wait ending on Stop and on New Chat, the old
  reply coming back on a stopped Regenerate, a correction landing uncut,
  the record written only once the reply has landed, one decision per
  comparison, and where a reply is cut.
- **Checked live on two local models, on made-up text:** both wrote two
  different replies to one identical request with thinking kept apart.
- **The Android backup rule was checked as text only,** not on a phone.
- **An export has not been loaded by a training tool.** The files match
  the documented shape and nothing more was tried.
- **The whole test suite and the end-to-end suites were not run.** The
  change is in the path every reply takes; the tests for stopping,
  regenerating, the scene sheet and the request body were run and pass.
- **A server that refuses a sampler setting fails both replies** (Qwen
  refuses Min-P above 0); the turn ends with the app's usual notice.
- **Every compared turn takes about twice as long,** and on KoboldCpp
  the two replies are written one after the other.
- **Word odds are not kept on a compared reply.**
- **A change of mind later has no screen.**
- **While you read the two replies the chat model stays marked busy,**
  so a set-up that swaps between two models holds its background work
  until you choose.
- **The phone web app has no card and no switch.** A turn started from
  it in a compared chat is written the usual way, one reply.

## 2026-11-26 20:55:00 -0600 (CST)

On the `dev` branch. This is 1.3.1, published on 2026-11-26. Four
commits: the outfit a chat opens with (`b4d36f81`), the Scene block
(`95e48a07`), the scene background at the start of a chat (`a30af612`)
and the measuring tool (`4611d842`).

### Added

- **A new chat works out what each character is wearing** (`b4d36f81`).
  With Pockets on, **Wearing** in Pockets & Wardrobe fills itself as the
  chat opens, on the desktop and Android. The first source that says
  wins:
  - **The opening message.** Each alternate greeting is read for itself,
    so picking another greeting changes the outfit, and going back to one
    already read costs no model call.
  - **The outfit listed on the card,** then **what the card's own text
    says.**
  - **You are asked** when nothing says: a dialog, "What is … wearing?".
    Type the clothes with commas between, or press Skip.
  - **What it leaves alone:** what the character carries, and an outfit
    the card's author wrote for that very greeting.
  - **Cost:** one short model call per character, per new chat or
    greeting change. A first message sent before the answer arrives waits
    for it (20 seconds at most), so the first reply is written knowing
    the outfit.
  - **In a group,** whoever wrote the greeting is read from it; the
    others go by their cards.
- **Three more measurements in the measuring tool**
  (`tools/consistency_harness.dart`, `4611d842`), on made-up text:
  - `--wardrobe` asks the app's own outfit question over 14 made-up
    openings, 4 runs each. On Qwen and on Gemma 4 every list was right
    (112 of 112 each), with nothing invented, after one rewording:
    Gemma 4 had listed a gown the card said was owned but never worn.
  - `--steer` can send the chat as turns in place of one message, pick
    the sampler, and add the kind of notes the app sends. Turns were no
    better than one message (44 of 317 replies broke the scene against
    29 of 328). The sampler made no difference (14 of 167 against 15 of
    161). One out-of-date memory doubled the slips (30 of 165 against 15
    of 165 with no notes); with the scene sheet beside it there were
    none in 82 on Qwen and none in 88 on Gemma 4.

### Fixed

- **The Scene block was missing from the side panel** (`95e48a07`). With
  "Keep track of the scene" on, the block only appeared once the list
  held a line, so an empty list looked like a feature that was off. It
  now shows whenever the switch is on, says when the list is empty, and
  also lists anyone Pockets shows with nothing on (those lines have no
  cross: they are not the list's to remove).
- **The scene background did not start with a new chat** (`a30af612`). It
  started when another greeting was picked, and otherwise waited for the
  first message. The background follows where the character is, and a
  new chat only worked that out at the first message for any card with
  its own Realism setup. A new chat now works it out as it opens. It is
  the same model call moved earlier, not an extra one.

### Known gaps

- **Not seen in the app's window, on Windows or Android.** Checked by 25
  new tests for the outfit (whole chats on the real chat engine against
  a listening server, and the dialog at four window sizes), three for
  the Scene block and one for the opening position. Guards seen to fail
  when their line was broken: the outfit read on a new chat, the wait on
  the first message, one answer per question, the Scene block's
  condition, and the opening position.
- **The background itself was not watched painting** at the start of a
  chat. The test shows the position is there; that the background then
  starts is from reading its code.
- **A chat closed with the outfit question unanswered is not asked
  again.** The Wearing row stays empty until filled by hand.
- **Your answer is kept for that chat only.** A new chat with the same
  character asks again.
- **A group is asked about one character at a time,** one dialog after
  another, and its first chat has no test for the opening position.
- **Measured on two local models and made-up openings only.**
- **The end-to-end suites were not run.** They count model calls at the
  start of a chat, and a new chat now makes up to two more there.
- **The phone web app does not show the outfit question.** A chat started
  from it is still dressed from the opening message or the card.

## 2026-11-23 18:05:00 -0600 (CST)

On the `dev` branch. This is 1.3.0, published on 2026-11-23: this entry
and the one below it (presets for the Generation settings). This entry is
the scene sheet in place of the reply check (`3a2101c3`).

### Added

- **Keep track of the scene.** Settings → General has a new switch, off by
  default, on the desktop and Android. With it on, the app keeps a short
  list of how things stand in the scene and puts it in front of the model
  before each reply.
  - **What the list holds:** how two people are placed against each other,
    what each one has on (the user's character too), and whether doors and
    lights are open or shut. Up to eight lines.
  - **How it is kept:** the model reads your message before the reply is
    written, and the reply after it, and reports what changed; the app
    applies the changes. Nothing is asked before a reply while the list is
    empty.
  - **Where to see it:** the chat's side panel has a **Scene** block (on
    Android, in Stats & story). A cross takes a line off; Clear takes them
    all off.
  - **It empties itself when the scene moves on:** a `---` line or words
    that skip time in your message, before the next reply is written.
  - **It follows the chat:** regenerate, swipe, delete and Continue each
    show the list as it stood for that reply. Editing a reply drops what
    was read from it.
  - **With Pockets on for a character,** Pockets keeps their clothing and
    the list only adds that they have nothing on.
  - **It needs neither the Realism Engine nor Pockets.**
- **Two measurements in the measuring tool**
  (`tools/consistency_harness.dart`), on made-up text:
  - `--steer` has the model write replies with and without the list and
    counts the replies that break the scene. On Qwen: 23 of 83 with no
    list, 4 of 84 with it. On Gemma 4: 11 of 85 and 4 of 88.
  - `--extract` asks the app's own question over made-up exchanges. Real
    changes reported right: 51 of 52 on Qwen, 52 of 52 on Gemma 4.
    Exchanges where nothing changed, left alone: 35 of 36 and 36 of 36.

### Changed

- **"Check replies against the chat" is gone.** Nothing checks or rewrites
  a reply after it is written any more: no second question, no pop-up, no
  mark under a reply. Someone who had that switch on starts with the new
  one on. Regenerate with a note is unchanged.
- **Why the list is updated before the reply as well as after.** With the
  list one message behind, Gemma 4 wrote from the old scene after the user
  changed it: 5 replies in 81, against none in 84 with no list. Reading
  the user's message first brought that back to the no-list level on the
  scenes where the test was sound (none in 79). The call takes about half
  a second to a second.

### Known gaps

- **Not seen in the app's window, on Windows or Android.** Checked by 39
  tests: the list and its rules, ten whole turns on the real chat engine
  against a listening server, and the Scene block at five window sizes.
  Three guards were seen to fail when their line was broken (the clear on
  a scene break, the stamp that must not reach another swipe, the files
  the measuring tool shares).
- **One more model call a reply, and one before it.** The question after a
  reply is not yet folded into the call that already asks about climax,
  belongings and posture.
- **A wrong line steers replies** until it is taken off or the story
  corrects it. The Scene block is the way to see one.
- **Measured on two local models and made-up scenes only.**
- **No group-chat test, and no layout-sweep stop.**
- **The phone web app has no switch and no Scene block.** Chats driven
  from it are still steered when the desktop switch is on.
- **The pixel goldens were not re-rendered** for the changed General tab.

## 2026-11-15 20:50:00 -0600 (CST)

On the `dev` branch. Released in 1.3.0 on 2026-11-23 (`84a25c50`).

### Added

- **Presets for the Generation settings.** Settings → Generation has a bar
  at the top that saves the settings under a name and loads them back, on
  the desktop and Android.
  - **A preset holds** the sampler sliders (Temperature, Min-P, Top-P,
    Top-K, Repeat Penalty and its token count, XTC, DRY, Dynamic
    Temperature), Max Output Tokens, and Thinking (on or off, and its
    strength). It does not hold Context Size, Stop Sequences, Banned
    Phrases or the Output Sanitizer; loading one leaves those alone.
  - **Save** asks for a name. A name already used replaces that preset,
    and the dialog says so before it does. **Delete** lists the presets.
  - **The loaded preset's name stays on show,** with "(changed)" after it
    once a setting no longer matches it. Changes are not saved back until
    Save is pressed.
  - **A model can have its own preset.** With a preset loaded, a switch
    under the bar reads "Load "…" whenever … is the model in use". When
    that model on that server becomes the one in use, its preset is
    loaded; the debug log says so on a `[GenPreset]` line. A model with no
    preset of its own leaves the settings as they are. For the built-in
    engine the model is its file; for every other server it is the
    server's address and the model's name.
  - **A chat's own settings** (Main Settings → Chat Settings) have "Load a
    preset into this chat…", which fills in that chat's values and leaves
    the global settings alone. Where a chat hides Max Output Tokens (Waifu
    Coder), a preset does not set it.
  - Presets and their links travel with library sync, as saved prompts do.

### Known gaps

- **Not seen in the app's window.** Checked by 17 tests on the real
  settings store, and each of ten guards was seen to fail when its line
  was broken.
- **Changes after loading are lost on a switch unless saved.** Switching
  to another model and back loads the saved preset again, not the sliders
  as they were left. The "(changed)" mark is the only warning.
- **The browser page the desktop serves has no preset bar.** Presets
  saved on the desktop or Android still apply to chats driven from it.
- **No built-in presets and no renaming.** The list starts empty; to
  rename, save under the new name and delete the old one.
- **Nothing says in the chat that a preset was loaded** when the model
  changes; only the bar in Settings and the debug log show it.
- **Deleting has no second question.** The Delete dialog is the
  confirmation; a press on a preset's bin removes it and its links.
- A double press on Save writes once: the dialog closes before the write,
  and a flag covers the case where it does not. The test fails only with
  both removed.

## 2026-11-13 19:40:00 -0600 (CST)

On the `dev` branch. This is 1.2.0, published on 2026-11-13 at 20:10 CST:
this entry and the three below it (the reply check and the stream refusal
fix; the wrong-word check; Qwen's thinking levels). This entry is the rename
to Side Patio AI (`d689b443`).

### Changed

- **The product is Side Patio AI,** a modified version of Front Porch AI.
  - **On screen:** the window title, the desktop sidebar's title, and
    about 60 messages in the app and the browser page it serves (the
    database and settings error screens, sync and backup messages, the
    debug log's first line, the engine messages). An exported pack is
    named "Side Patio characters (N).porchpack" and a story's EPUB says
    "A Story by Side Patio AI".
  - **Windows:** the program is `side_patio_ai.exe`, by GoFig Studios,
    with a new icon. The installer is `Side_Patio_AI_Setup.exe`. Run over
    an existing Front Porch AI, it installs to the new folder, copies the
    settings across, keeps the old settings as a backup, and removes the
    old program folder and Start Menu group; a custom install folder is
    kept. `installers/windows/migration_test/run.ps1` runs that move for
    real in a scratch folder.
  - **Android:** the label and the launcher icons.
  - **The browser page:** its title, its home-screen name and its icons.
  - **Linux and macOS:** the Linux window title, and the macOS app name
    and local-network permission text. Their program names and ids are
    unchanged, and neither was built or run.
  - **The Windows copyright line** reads "Copyright (C) 2026 GoFig
    Studios. Portions Copyright (C) 2026 Front Porch AI." The macOS one
    matches. `NOTICE` says it is a modified version and where the changes
    are listed.
  - **OpenRouter is given this fork's repository address** as the app's
    home, beside the name Side Patio AI.
  - **Waifu Coder lists its model under "Side Patio",** and a saved copy
    of the debug log is named `side-patio-log-…`.
- **The features named for the porch are named for the patio.** Porch
  Life is **Patio Life**, Porch Stories is **Patio Stories** (and "A Patio
  Story" on a book's title page), the phone's Porch tab is **Patio**, the
  default theme is **Patio**, and the chat's own wording says "on the
  patio". On the desktop, Android and the browser page.
  - What the model is told is unchanged. Its prompts still say "Porch
    Life", because rewording a prompt can change what it writes.
- **Nothing saved is renamed,** so nothing is lost: the library folder
  `Documents\FrontPorchAI`, every setting, the theme you picked, the
  default sync folder "Front Porch AI Sync", and the `.porch` and
  `.porchpack` formats keep their names.
- **The release script** names its uploads `Side_Patio_AI_…`, still
  recognises the older `Front_Porch_AI_…` names on the server, and starts
  the Windows build from an empty bundle folder so the old program cannot
  ride along in the installer.
- **The README, CONTRIBUTING and the guides in `docs/` use the new
  names** (134 lines in 20 files). `docs/porch-life.md` is now
  `docs/patio-life.md`. The credit to Front Porch AI and its author
  stays.

### Added

- **A GoFig Studios card as the app starts** (`StudioSplash`): shown for
  a second and a half, then faded, over the app while it starts up
  underneath. It holds nothing up, and taps pass through it.
- **A check that the old words do not come back**
  (`test/hygiene/brand_words_test.dart`). It reads the text shown by the
  app and the browser page and fails on "porch" outside a short list:
  the credit, the list of file formats, the xAI sign-in step, The Stoop,
  and a porch as a place in a scene. It was seen to fail on one stray
  "Porch Stories".

### Removed

- **The update dialog's "Enjoying Front Porch AI?" block** and its Ko-fi
  button, which pointed at the original project's page.
- **"Join the Discord"** in the browser page's menu, which pointed at the
  original project's server.

### Known gaps

- **Left as written, on purpose:** The Stoop's pages and rules (it is the
  original project's hub), "Front Porch" in the import screens' list of
  formats, the xAI sign-in step (xAI's page shows the original project's
  registered app), and the credit in About.
- **The program started straight from the build folder begins with empty
  settings.** The settings folder is named for the company and product,
  so it moved with them. The installer copies the old settings over; a
  program run without the installer does not. Seen in the first dev build
  on 2026-11-13.
- **Not seen in the app's window as a whole.** The first pass was used by
  hand on Windows through four dev builds; the feature names, the sidebar
  title and the splash card were checked by tests only.
- **Golden pictures are out of date** wherever they show the product name
  or a renamed feature (the setup screen, About, the character creator's
  steps, the sidebar, Settings). They need Docker to redraw, and this PC
  has none. They are skipped on Windows, so nothing here fails.
- **The end-to-end suites were edited and not run** (the phone shell,
  layout sweep and two story suites tap the renamed labels, and two
  browser journeys check the new pack name). They open a window.
- **The whole unit suite was not run,** only the tests around every file
  touched (119) and the hygiene rules. Two of those rules,
  `phone_e2e_rules_protected`, fail here as they did before this work.
- **The documentation still describes the original project in places:**
  `docs/install.md` and the README's badges link to its downloads and
  repository, the banner pictures (`docs/assets/porch-banner-*.svg`)
  carry its name, and `docs/index.html`, `docs/privacy.html` and the
  design notes were not touched.
- **Test names and comments still say Porch Life.** Only what a test
  checks on screen was changed.
- The repository's own address still contains `front-porch-AI`.

## 2026-11-13 15:57:00 -0600 (CST)

On the `dev` branch. Released in 1.2.0. Tried by hand by the maintainer on Windows through three dev
builds on this day; "What was changed during the hand test, and why" below
is the record of that. A fourth build holds everything described here.

### Added

- **A check of each reply against the chat, with an automatic rewrite**
  (`11ea65e3`). Replies sometimes contradict what the chat has established: someone
  grabbed by the collar who took their shirt off earlier, a character who
  died walking in, a thing given away still in a pocket. Regenerating with
  a note fixes it by hand; this does that for you.
  - **Settings, General: "Check replies against the chat".** Off by
    default, on the desktop and Android.
  - After a reply is written, a model is asked whether it contradicts the
    chat. If it does, the reply is written again with the reason as the
    regeneration note, and the first reply stays one swipe back.
  - **Rewrite attempts**, 1 to 3. After the last one the reply is shown as
    it is.
  - **How it checks.** The default is two quick questions with no
    thinking in either: a first look at every reply, and, only when it
    objects, a second quick question asking whether the two things it
    quoted can both be true. A reply is rewritten only when the second
    answer says they cannot. The other choices are the first look followed
    by a slower look with the model's thinking on, the first look alone,
    or the slower look on every reply.
  - **It checks against everything the reply was written from:** the
    system text, the chat, the lorebook, and the app's tracked state (the
    recap, the journal, objectives, place, and the Realism block with its
    clothing and belongings). The tracked state is how it knows what
    changed across a time skip.
  - **Checked by:** the chat model, the helper model, or a server of its
    own by address and model name.
  - **Every checked reply carries a chip saying how the check came out,**
    beside the Realism chips and the Director's: "✓ Fits the chat" (no
    objection), "✓ Fits the chat (second look)" (the first look objected
    and the second did not agree), "Rewritten to fit the chat", "May
    contradict the chat" (still objected to after the last attempt), or
    "Chat check: no answer" (no answer in time, or skipped). The tooltip
    gives the reason, including what a first look doubted. A reply that
    is not checked (Continue, a very short reply and the rest) has no
    chip.
  - **A pop-up shows the check as it runs,** under the chat's title bar,
    clear of the message box and the Stop button: the step it is on (the
    first look, the second look, or the rewrite and which try), what it
    found, and the model's answer as it arrives. Nothing behind it is
    dimmed. A first look that ends within about half a second does not
    open it, so it does not flash over every reply.
  - **Minimize** collapses the pop-up to one line above the message box;
    the line's **Show details** button opens it again. The choice is
    remembered. **Skip**, on both, keeps the reply; Stop does too.
  - **The debug log says what the check did,** on lines starting
    `[ReplyCheck]`: each look with its time and answer (and the objection
    when there is one), a rewrite and which try, or why a turn was not
    checked.
  - **It cannot lose or hold up a reply.** No answer in time (8 seconds for
    each quick question, 30 for the slower look), an answer that cannot be
    read, a server error or a rewrite that does not arrive all leave the
    reply as written. A check that is skipped or runs out of time closes
    its request, so the server is not left answering it.
  - **A rejected reply is never read aloud,** scanned for lore or scored:
    speech and everything after a reply wait for the one that stands.
  - On the chat model, the check repeats the request the reply was written
    from, so the server does not read the chat a second time.
  - Not used for Continue, a rewrite from a word, Scene Guest and
    soft-member replies, voice calls, replies the character starts on
    their own, replies to a one-time event (Chance Time, Porch Night, an
    item reaction), photo turns, or the built-in local engine.
- **`tools/consistency_harness.dart`** (`11ea65e3`), which measures how well a model
  server notices such contradictions, by chat size, by where the detail
  sits, and by kind (who, what, when, where, why, and the scene as it
  stands). It sends made-up chats only. `--long` puts each reply under
  test inside a reply of about 30 sentences, which is the length real
  replies run to. The app's questions were chosen with it, and a test
  fails if the app and the tool stop asking the same words.

### Fixed

- **A server that refuses a request inside its answer no longer gives an
  empty reply** (`bc938a3d`). A vLLM server running speculative decoding refuses Min-P:
  it answers "200 OK" and then sends the refusal as the stream's only
  line. The app read that line as a reply with no words, so every reply
  on that server came back empty within a few milliseconds, with nothing
  saying why. The refusal is now shown as an error in the server's own
  words, the same way a refusal by status code is. It was already so at
  the last commit and is not from the reply check.
  - Until the app handles it by itself, set **Settings, Generation,
    Min-P** to 0 for that server.

### What was changed during the hand test, and why

In the order it happened. Each item gives what was seen, what was changed,
why that change was expected to fix it, and what it did.

1. **Every reply came back empty on the Qwen server** (first build).
   - *Seen:* an empty reply about 25 milliseconds after each request, with
     the reply check on or off.
   - *Cause, found by reproducing it:* the Min-P refusal above. The dev
     build had started with new settings, so Min-P was at its default of
     0.1.
   - *Change:* the Fixed item above. *Why:* the refusal was being thrown
     away, so showing it tells the user what to change. It does not make
     the reply work; setting Min-P to 0 did.
2. **The log could not show whether the check had run** (first build).
   - *Seen:* a reply that passed left no line in the debug log.
   - *Change:* the `[ReplyCheck]` log lines. *Why:* the check only wrote
     when something failed. *Result:* every later finding on this list
     came from those lines.
3. **A first look's reason was missing from the log** (second build).
   - *Seen:* "objects. The reply contradicted something the chat
     established" with nothing else, beside a `hit max_tokens` line.
   - *Cause:* on a 49-sentence reply the answer quoted so much that it
     reached its 220-token limit part-way through a quote, and the app
     kept the verdict and dropped the rest.
   - *Change:* what it had written is kept, ending in "…". *Why:* the
     verdict and the first quote were intact; only the reading of them
     gave up.
4. **The first look objected to good replies far more than in measuring**
   (second build, Qwen).
   - *Seen:* on a 100-message chat it objected to the two longer replies
     of three; the slower look overruled both, about 8 seconds each.
   - *Measured, on replies of about 30 sentences:* the sentence telling
     the first look to lean toward objecting sent 27 of 30 good replies
     to the slower look against 9 of 30 without it, and both steps
     together caught the same slips either way (30 and 29 of 32 said
     outright, 23 of 32 made in passing).
   - *Change:* the first look leans toward objecting only on replies of
     60 words or fewer. *Why:* on short replies that sentence had raised
     catches from 32 to 39 of 40; on long ones it bought nothing. The 60
     is a guess between the two lengths measured. *Result:* not seen by
     hand before the default changed again at item 7.
5. **The chip on the message bubble** (third build), asked for by the
   maintainer: the check's result beside "Director accepted".
6. **The tracked state was taken out of the check, then put back**
   (third build, reverted in the fourth). This one was a mistake.
   - *Seen:* objections quoting the app's tracked clothing list as "the
     chat established", and two replies rewritten on them. The maintainer
     asked whether looking at that list was by design.
   - *Change:* the check's request left out the app's tracked state.
     *Why it was expected to help:* the check had been agreed as "the
     chat only", and the tracked list was assumed to have fallen behind
     the scene, so that judging against it was rewriting good replies.
     That assumption was never checked; nothing showed whether the list
     or the reply was the one that was wrong.
   - *Result:* worse. With the tracked state gone the check took a scene
     from before a `---` time skip as how things still stood, and
     objected to a reply that was right. Put back the same day.
7. **The second look with thinking never finished on Gemma** (second and
   third builds).
   - *Seen:* on Gemma 4, 6 of 8 slower looks thought until their
     2,500-token limit and gave no answer, about 22 seconds each, before
     the reply was spoken or scored. The reply text itself was never cut.
     The maintainer's response-length setting does not apply to the
     check.
   - *Not done, and why:* raising the limit. The 2,500 was a round number
     chosen when the measuring tool was written, never measured. Measured
     afterwards on Gemma, on long made-up replies: with 8,000 tokens of
     room, 11 of 12 slower looks used all 8,000 and gave no answer (the
     one that answered used 3,320); with 4,000, 0 of 6 answered, and 2 of
     6 at a normal temperature in place of the check's fixed one.
   - *What Gemma does with the room:* it works through the reply one
     sentence at a time, numbering each check ("Contradiction 77: …
     Check: Consistent"), and goes round again without concluding. The
     question tells it to "look at each thing a person does, uses or says
     in the reply", and with thinking on it does exactly that. So more
     room does not help; a slower look on Gemma would need a different
     question. The app has no way to shorten Gemma's thinking.
   - *Change:* the default's second step is a second quick question with
     thinking off: "can the two things you quoted both be true?" The
     look with thinking stays as a choice.
   - *Why it was expected to fix it:* with no thinking there is nothing
     to run out of room, and the measurements showed that an objection to
     a good reply mostly quotes two things that agree, which the model
     admits when asked directly. On Gemma, long replies: the first look
     alone objected to 16 of 19 good replies; with the second question, 1
     of 19, in about a quarter of a second more, and 0 of 52 second
     questions went unanswered.
   - *What it cost:* it catches fewer slips than a look with thinking
     that does answer. See the first Known gap.

### Known gaps

- **The default catches about a third of the subtle slips in long
  replies.** Measured with thinking off on replies of about 30 sentences
  in 16,000-token made-up chats:

  | Model | Good replies rewritten | Slips said outright caught | Slips made in passing caught | Added time |
  |---|---|---|---|---|
  | Gemma 4 | 1 of 19 | 11 of 19 | 7 of 19 | about 1 second |
  | Qwen3.8-Flash-Next | 1 of 30 | 27 of 32 | 11 of 32 | about 3 seconds |

  - *Where the misses are:* in a long reply the first look often quotes
    the wrong sentence. When it quoted the real slip, the second question
    kept it 16 times of 17 on Gemma and 39 of 39 on Qwen. When it quoted
    something else, 2 of 19 and 0 of 21.
  - On short replies it does not have this problem: on six made-up pairs
    through the app's own code, both servers caught 6 of 6, rewrote no
    good reply, and left no question unanswered.
  - Qwen with a thinking second look caught 29 and 23 of 32 with no good
    reply rewritten, when it answered.
- **Capping Gemma's thinking was measured and is no better than no
  thinking.** A vLLM server cuts thinking off at `thinking_token_budget`
  tokens and the answer follows, so a capped second look always ends.
  On Gemma, long replies, after the first look: a narrow question with
  thinking capped at 400 tokens caught 11 of 19 slips said outright and 7
  of 19 made in passing and rewrote 1 of 19 good replies, in about 7
  seconds; the full question capped at 800 caught 11 and 8, in about 12
  seconds. The no-thinking second question in the same run caught 11 and
  10 and rewrote 2 of 19, in a fifth of a second. The app does not send
  that field.
- **Checking a long reply six sentences at a time was measured and not
  adopted.** On Gemma it caught 12 of 19 slips said outright and 12 of 19
  made in passing, and rewrote 6 of 19 good replies. Some of those six
  were fair objections to the made-up replies, so the true rate is lower
  by an unknown amount.
- **The design is not the right one, and three things about it will not
  be fixed by wording.**
  - The first question asks for one verdict over a whole reply. On a
    long reply that verdict carries little: Gemma says "contradicts" to
    most good replies, and the accuracy comes from the second question.
  - It has two sources for how things stand, the chat and the app's
    tracked state, and cannot tell which is right when they disagree. It
    always rewrites the reply, and it words what it quotes from the
    tracked state as "the chat established".
  - The tracked state covers the character and not the user's own
    character, so a slip about what the user's character has on is
    judged from the chat alone.
  - A check that first lists what the reply shows about the scene, then
    compares each item with the current scene state using the narrow
    question, and only flags the rest, is the direction in `TODO.md`. It
    is not built or measured.
- **The second look with thinking can run out of room and give no
  answer,** which is why it is no longer the default: Gemma 4 as in item
  7 above, and Qwen in measuring on 27 of 30 long replies that were
  fine. The reply is kept either way, after the wait.
- **Measured on made-up chats, not real ones,** with 19 to 32 replies in
  each cell; the counts move by a few from run to run. The hand test
  covers about 14 real replies.
- **The fourth build has not been tried by hand** (the no-thinking
  default, the tracked state back, the chip). Nothing has been tried on
  Android.
- **Min-P is still sent to a server that refuses it.** The error is
  visible now, but the reply is not retried without Min-P; see `TODO.md`.
  The same refusal on the built-in local engine's stream is still read as
  an empty reply (not changed, because that engine was not seen to send
  one).
- **A rewrite runs the Realism scoring for that turn again,** as a manual
  regenerate does, which adds seconds per attempt with Realism on. Not
  measured.
- A reply that enters a character (an entrance) is checked, and a rewrite
  of it does not get the one-time entrance instruction again.
- If the server refuses the rewrite, the first reply stays in the chat
  with the error after it, and that turn's clock, needs and belongings are
  not updated, as when a manual regenerate fails.
- Only the first and the last reply of a turn are kept as swipes; a
  rewrite that was itself rejected is dropped.
- A model other than the chat model reads the whole chat for each check.
  A server of its own takes an address and a model name, with no key.
- **The phone web app does not have the setting, the pop-up, its line or
  the marks.** A rewrite still happens for chats driven from it, and its
  swipes show. Left out on the maintainer's word on 2026-11-12.
- **The pop-up was tapped through on the desktop's chat page only.** The
  test opens it over the real page, minimizes it, opens it again and
  skips. Android uses the same pop-up layer, and its own copy of the
  collapsed line is checked by reading the one line that mounts it, not
  by tapping: the test suite's stand-in services cannot build the phone's
  message box.
- **What the tests do and do not show.** 46 tests, most through the real
  chat engine against a stand-in server that returns scripted answers at
  once, and each of 35 guards was seen to fail when its line was broken.
  They cannot show a model running out of room. The test against real
  servers counted a missing answer as "did not confirm", which hid
  Gemma's failures; it now fails on any missing answer.

## 2026-11-12 18:26:07 -0600 (CST)

On the `dev` branch. Released in 1.2.0.

### Added

- **A check for wrong words before a message is sent** (`fab879c6`).
  Glide typing on a phone puts in real words that are the wrong word, such
  as "I look at get with suspicion" for "her". A spell checker cannot see
  these.
  - **Settings, General: "Check for wrong words before sending".** Off by
    default. It is on the desktop and in the Android app.
  - With it on, pressing send first asks your model server about the one
    message you typed. If it finds a wrong word, the message stays in the
    box and a strip above it shows each fix ("get → her"). Tap a fix to
    apply it, **Fix and send** to apply them all and send, or **Send as
    is**.
  - **The message is never lost or held up by the check.** If the check
    finds nothing, fails, or takes longer than 4 seconds, the message is
    sent as typed. Pressing send again while it checks sends at once.
  - Only the typed message is sent for checking, with thinking off. It
    goes to the same server your chat already uses.
  - It is skipped on the built-in local engine (KoboldCpp), which answers
    one request at a time, for slash commands, and for one-word messages.

### Known gaps

- **Measured on made-up sentences, not real typing.** Through the app's
  own request code, on 45 glide-style mistakes and 43 correct sentences:
  Qwen3.8-Flash-Next fixed 32 to 34 to the exact word and Gemma 4 fixed
  38, with 0 or 1 false alarms. Each check took 0.2 to 0.3 seconds. The
  count moves by a few from run to run.
- **It misses wrong words that still read as a sentence,** such as "Shy
  looks away" and "I take her band".
- **Not yet tried by hand** on a phone or the desktop. Checked by 26
  tests, three of them through the real chat page against a listening
  server, and each of its 12 safety guards was seen to fail when the line
  it guards was broken.
- **The phone web app does not have it.** Left out on the maintainer's
  word on 2026-11-12; the project's rule would otherwise want it there.
- The wrong word is named in the strip but not underlined in the box.
- A separate small request did not make either server re-read a long
  stored chat (measured: 0.1 to 0.3 seconds after the check, against 2 to
  2.7 seconds cold). Other kinds of server were not measured.
- **Harper was tried first and dropped.** The grammar library flagged 4 of
  42 such mistakes and missed the sentence above, so it was not added, and
  no Rust was added to the build.

## 2026-11-11 14:18:52 -0600 (CST)

On the `dev` branch. Released in 1.2.0.

### Changed

- **Thinking strength reaches Qwen3.8-Flash-Next on your own server**
  (`7814a621`). A local-network server ignored the way the app sent the
  strength, so the model always thought at its default (its strongest).
  - With **Request thinking** on, the request now carries a top-level
    `reasoning_effort`, the field the model's card and chat template
    document, set to one of the model's own three levels: `low`, `medium`
    or `xhigh`.
  - **High is sent as `xhigh`.** The model has no `high`, and its template
    fails the whole request on any level it doesn't know.
  - Settings shows this model's real choices, **Low**, **Medium** and
    **Extra high**, on the desktop, Android and the phone web app. A saved
    High shows as Extra high.
  - Only models named `Qwen3.8-Flash-Next` on a local-network address get
    the new field. Every other model and every cloud service gets the
    request it got before.

### Known gaps

- Checked with the app's own request against a real vLLM server: Low,
  Medium and High were all accepted, and the prompt the server built
  differed at each level (69, 43 and 81 prompt tokens). Not yet tried by
  hand in the app, and the Settings screens were not looked at.
- The level is an instruction in the prompt, not a limit. In a probe of 8
  runs per level, Low, Medium and Extra high thought about the same amount
  (medians of 866, 1,143 and 858 characters).
- KoboldCpp still sends the app's own level names, so this model run
  through KoboldCpp with thinking on and High may be refused. Not tested;
  no KoboldCpp was at hand.
- Gemma 4 has no strength levels, only on and off: its card, its chat
  template and Google's guide document nothing else, and a strength set in
  the app does nothing for it. Wording in the system prompt moved its
  thinking by a quarter at most in a probe and never held it to a stated
  limit. A vLLM server's `thinking_token_budget` does limit it, by cutting
  the thinking off mid-sentence; the app does not send that field.

## 2026-11-11 10:00:05 -0600 (CST)

On the `dev` branch. This is 1.1.13.

### Fixed

- **Impersonate put your name label and a second copy of your typed words
  in the message box, came back empty, or wrote as the character**
  (`58ab0038`), in 1.1.8 to 1.1.12.
  - The request still carried the chat's own system prompt, which is
    written for the character's side ("write as the character, never for
    the user"), under a header telling the model to ignore it, and ended
    with a bare `Name:` label. A chat model doesn't finish that label; it
    writes its own reply, and each model did so differently.
  - Impersonate now sends its own short system text for writing your side,
    and ends the request with a plain instruction to write your next
    message. Anything you typed rides that instruction. Your persona, the
    character's description, the lorebook, growth, the scenario and the
    author's note are sent as before, in the same places.
  - The message box is cleaned as the reply arrives: a leading `Name:`
    label of yours is removed, the model's restatement of your typed words
    is removed so they show once, and the reply ends at a line where a
    character starts to speak. What you typed is never changed.
  - One-on-one and group chats, on the desktop, Android and the phone web
    app.

### Changed

- **Impersonate sends the same request to every server** (`58ab0038`).
  1.1.9 to 1.1.12
  asked a vLLM server to carry on a reply the app had started with your
  name label; each model took that its own way (a loop, a single line, an
  empty box). That path is removed, with its check of the server's kind.
- **Impersonate no longer sends the chat's system prompt** (`58ab0038`):
  not the
  card's, the one from Settings, a group's, or a group member's own
  instructions, and the prompt picker's choice no longer reaches it. They
  are instructions for writing the character. The two global additions
  from Settings are still sent.
- **The Impersonate test against real servers can run on a copy of a real
  library** (`58ab0038`, `test/live/impersonate_live_test.dart`). It presses
  Impersonate through the app's own chat engine in chosen chats, prints
  counts only, and checks who each reply is written as with a model that
  must first label that chat's own lines correctly.

### Known gaps

- Checked by hand in a local Windows build of 1.1.12 with this change
  (three presses with an empty box and three with a typed start, on a Qwen
  and a Gemma 4 vLLM server), and through the app's own code on a copy of
  a real library (four chats of 31 to 110 messages, the same two servers).
  - 1.1.12, 12 presses with a typed start per server: Gemma showed the
    name label 5 times and the typed words twice 7 times; Qwen showed the
    typed words twice 10 times.
  - This change, 36 presses with an empty box and 36 with a typed start
    per server: none showed a label, the typed words twice or a
    character's line, and none came back empty or cut short. In the three
    chats where the checking model proved itself, all 108 were written as
    the user; the fourth chat's 36 could not be judged for that.
- Director Mode's Impersonate keeps the old request, and what it writes
  there has never been checked.
- If the model corrects a typo while restating your typed words, they
  show twice.
- Replies run about three times the length of your own messages, as they
  did before.
- An Impersonate press can still move the history window normal replies
  use on a small-context local server, as before.
- Not tried on KoboldCpp, LM Studio or OpenRouter, which now get the new
  request too.

## 2026-11-10 20:58:03 -0600 (CST)

On the `dev` branch. This is 1.1.12.

### Fixed

- **A fresh Impersonate wrote one line** (`9ffd4d11`), on Qwen since
  1.1.10. Starting the reply with your name label made the model write a
  single transcript line and end its turn.
  - A fresh press on a vLLM server now also asks for your next message in
    full, as long as your earlier messages usually are. On a real chat Qwen
    went from a median of 154 characters (some replies empty or a few
    words) to 823, written as you every time.
  - Typed starts and other servers are unchanged.

### Known gaps

- Checked on two real vLLM servers (Qwen and Gemma 4) through the live
  test and on one real chat, not yet by hand.

## 2026-11-10 19:59:35 -0600 (CST)

On the `dev` branch. This is 1.1.11.

### Fixed

- **Impersonate with a typed start stopped after a few words**
  (`67f72e03`), new in 1.1.10. On Qwen the box came back empty, or with a
  few words that stopped mid-sentence.
  - 1.1.10 put your typed start inside the model's own reply, and Qwen
    finished that one sentence and ended its turn. A typed start now goes
    out exactly as it did in 1.1.8.
  - An empty box still starts the reply with your name label, which is
    what keeps the model from answering as the character.

### Known gaps

- Checked by the live test against two real vLLM servers (Qwen and
  Gemma 4), seven presses each, three with an empty box and four with a
  typed start, not yet by hand in a real chat.
- A typed start is back to how 1.1.8 handled it, so it can still answer as
  the character sometimes, as it could then.

## 2026-11-10 19:18:41 -0600 (CST)

On the `dev` branch. This is 1.1.10.

### Fixed

- **Impersonate on Gemma 4 repeated itself to the length limit**
  (`bf10e3f9`), new in 1.1.9. A press could fill the message box with one
  phrase over and over.
  - 1.1.9 handed the server the start of the reply. For a reply started
    that way, Gemma 4's template leaves out the empty thought block a
    normal reply opens with, and the model then loops.
  - Now the server builds the request exactly as for a normal reply, its
    own opening included, and your `Name:` label and any typed start are
    added after it. Qwen and Gemma 4 both write your line without running
    on.
  - A press could also come back empty when the model ended its turn
    right after the label. It now has to write a few words first.
  - `min_p` is left out of this request when it is 0: a vLLM server with
    speculative decoding refuses it.

### Known gaps

- Checked by a new live test (the app's own Impersonate against two real
  vLLM servers, Qwen and Gemma 4, with a made-up chat, five presses each),
  not yet by hand in a real chat. Whether it now writes as you every time
  in long chats is still to be seen there.
- A `min_p` above 0 still fails every request, chat replies included, on a
  vLLM server with speculative decoding, as before.

## 2026-11-10 18:25:22 -0600 (CST)

On the `dev` branch. This is 1.1.9.

### Fixed

- **Impersonate answered as the character** (`a367e2b2`), about 6 times
  in 10. The model writes its own turn, and in a roleplay chat that turn
  has been the character's all along, so your `Name:` label at the end of
  your side of the request didn't hold it.
  - On a vLLM server, your name label, plus anything you typed, is now
    sent as the start of the model's own reply, and the server is told to
    carry on from there. The model picks up mid-way through your line
    instead of opening a turn as the character. This works the same for an
    empty box and for a typed start.
  - The label never reaches the message box. What you typed stays at the
    front, as before.
  - The first Impersonate on a server asks it once whether it is vLLM (its
    model list says `owned_by: vllm`). Opening a model picker notes the
    same.
  - Every other server (KoboldCpp, LM Studio, OpenRouter and the rest)
    gets exactly the request it got before.
  - On the desktop, Android and the phone web app.

### Known gaps

- Checked in the test suites against a local test server, not yet by hand
  in a chat on a real vLLM server.
- Other servers can still answer as the character, as before.
- In an earlier test built outside the app, Gemma 4 sometimes kept writing
  to the length limit after a started reply. If it does in the app, the
  character's `Name:` stop still cuts off a turn the character takes, but
  not a long run of the user's own text.

## 2026-11-10 13:13:15 -0600 (CST)

On the `dev` branch. This is 1.1.8.

### Added

- **Pictures and videos in messages** (`3fe46434`), on the desktop,
  Android and the phone web app. A message's `<img>` and `<video>` tags,
  written the way SillyTavern cards write them, show as a picture and a
  video, at the width the tag asks for.
  - A video marked autoplay, loop and muted plays like a moving picture,
    with no controls. Any other gets play controls. If a video can't play,
    the picture inside its tag shows instead.
  - Only web addresses (`http` and `https`) are loaded, and no HTML from a
    message is ever run. A picture or video from an outside server waits
    until you allow it, the same as a markdown image; the question now says
    pictures or videos.
  - **Settings → Voice & Media → Show images and videos in messages**, on
    by default, and the same switch in the phone web app's Voice & Media
    settings. Off shows the tags as written. Speech skips them either way.
  - Videos play through media_kit on the desktop and Android, and through
    the browser's own player in the phone web app. `NOTICE` lists media_kit
    and the libmpv and FFmpeg builds it ships.
- **Notes a card hides from the reader stay hidden** (`3fe46434`):
  `[](#'a note')`, `[](#"a note")`, `[//]: # (a note)` and
  `<!-- a note -->`, as SillyTavern cards write them, often in a greeting.
  They are hidden while **Show markdown formatting** is on and shown as
  written while it is off. The model still reads them, and speech never
  does.

### Changed

- **Narrate All reads one line straight after another** (`8153348b`).
  Each line's audio is asked for once the line before it has its audio, so
  it is ready when that line ends; before, every line waited for the speech
  server after the last one finished. Only the first line still waits.
  - The server still gets the lines in chat order, each once. Stop, leaving
    the chat, sending a message or a Speak button ends it as before, and
    the line asked for ahead is deleted unplayed.
  - While a line's audio is still arriving, its bubble shows the plain
    generating indicator instead of a percentage.
- **Regenerating a reply stops its speech** (`8153348b`): what is
  playing and anything waiting its turn, since its words are being
  replaced. Swiping past the newest version and regenerating from the phone
  web app stop it too.
- **Sending a message no longer cuts off the reply being read**
  (`8153348b`). With **Speak my messages** on, your line plays after the reply
  finishes and the new reply after your line. In 1.1.7 sending a message
  dropped a reply still waiting its turn; it now keeps its place. Stop and
  a Speak button still cut in, and sending a message still ends Narrate
  All.
- **Building on Linux needs the system's mpv library** (`3fe46434`):
  `libmpv-dev` on Ubuntu and Debian, `mpv-devel` on Fedora, `mpv` on Arch.
  The video player links it, and the build stops without it. The README,
  the install guide, the contributing guide and CLAUDE.md list it.

### Known gaps

- A line the speech server refuses is asked for twice: once ahead, then
  once more the ordinary way, which learns why.
- Checked in the test suites against a real local speech server, including
  real chat turns that regenerate and swipe, not yet by hand in the app.
- Pictures, videos and hidden notes were checked in the test suites on the
  desktop and in the phone web app, not yet by hand. No real video has been
  seen playing in the app.
- A picture or video stored in the card itself (`data:`) or on this
  computer is not shown; only web addresses are.
- On Linux, videos need mpv installed. The upstream CI files and Linux
  packages (AUR, `.deb`, `.rpm`) don't list it yet.
- The video player makes the downloads bigger: the Windows installer went
  from 53.6 MB to 67.9 MB, and the Android download from 297.6 MB to
  339.2 MB.

## 2026-11-08 17:51:42 -0600 (CST)

On the `dev` branch. This is 1.1.7.

### Added

- **A line of only `---` draws across the message and means time passed**
  (`c1c9be94`), on the desktop, Android and the phone web app.
  - Three or more hyphens alone on a line draw a horizontal line in the
    bubble. Dashes inside a sentence stay as typed, and so does the line
    with **Show markdown formatting** off. Speech doesn't read it.
  - The story clock's judge is told it is a jump in time: at least 30
    minutes, more when the text after the line shows more.
  - Under the line, in small italics, is how long passed once that reply's
    clock has answered ("3 hr later", "Next morning"). A message with two
    lines shows no label, since one time can't be split between them.

### Changed

- **A reply's speech is requested as soon as its words are final**
  (`7526ba1a`). It used to wait for the user's own line to finish playing
  and for every check after the reply; one logged turn waited 14 seconds.
  - It still plays after the user's own line and doesn't cut it off. If the
    audio isn't back when that line ends, the usual generating indicator
    shows until it arrives.
  - Lines waiting their turn play in the order they came. A Stop, a new
    message or a Speak button drops them and deletes their unused audio.
  - Director auto-chat now waits for a character to finish talking before
    the next one starts, as it was meant to. It usually didn't before.

### Fixed

- **The system prompt popup was broken on Android** (`d5a4bc7c`).
  Starting a new chat with a card that has its own system prompt asks which
  prompt to use. On an upright phone the three choices hit a layout error
  and an error box showed in their place, and the bottom row ran off the
  right edge and crushed **Remember my choice**.
  - The choices now stack. **Remember my choice** has its own line above
    the two buttons, and the title scrolls with the choices so **Start
    chat** stays on screen, up to double text size.
  - The desktop looks the same, except that a window under 560 tall scrolls
    the title too, and one under 632 wide gets the phone layout. The phone
    web app's version of this popup already fit small screens.

### Known gaps

- The popup was checked in the test suites at seven screen sizes, not yet
  on a phone or the Android emulator. Its prompt text boxes scroll on their
  own, so a swipe that starts on one moves that text, not the popup.
- None of the 244 replies saved in the library at the time had a `---`
  line, and models aren't told to write one, so for now it appears when
  you type it.
- The judge doesn't always keep the 30-minute minimum: a real vLLM model
  gave 5 to 45 minutes for a bare `---`, against mostly 2 to 5 without one.
  The clock also moves at most 180 minutes per reply unless the text states
  a skip outright. A `---` added by editing isn't judged, as with any edit.
- The `---` line and the earlier speech request were checked in the test
  suites, and the clock wording against a real model, not yet by hand in
  the app.

## 2026-11-01 17:13:37 -0600 (CST)

On the `dev` branch. This is 1.1.6.

### Fixed

- **Replies after a thought block sometimes lost their first words**
  (`a49ace7b`): "A sudden voice makes Reina jump" was saved as "sudden
  voice makes Reina jump", and "Her mouth fell open" as "er mouth fell
  open".
  - vLLM holds a few characters back while it checks the stop sequences,
    so the piece of the stream where the thinking ends can also carry the
    reply's first characters. The app took that piece as thinking only and
    dropped the rest. It now keeps both.
  - The lost words were missing everywhere: the bubble, the saved message,
    what text to speech read, and the history sent with the next turn. It
    affected every way a reply is made (send, regenerate, swipe, Continue,
    impersonate, group turns) and the Realism Engine's own model calls, on
    the desktop, Android and the phone web app, with a custom server,
    OpenRouter, the other remote services or KoboldCpp.

### Known gaps

- Replies saved before this stay clipped; regenerate or swipe to get a
  whole one.
- Checked with the piece the server was seen to send, in the test suites,
  and in 37 replies from a real vLLM server through the app, which matched
  what the server sent every time. None of those 37 happened to split the
  thinking that way, so the fix has not yet been seen on a live one.

## 2026-11-01 13:43:51 -0600 (CST)

On the `dev` branch. This is 1.1.5.

### Changed

- **The desktop sidebar no longer has The Stoop** (`3d3f714f`). It was the
  desktop's only way into The Stoop. The Android app still opens it from
  Characters → **New** → **Browse The Stoop**, and the phone web app from
  **The Stoop** in its menu. The user guide, characters, frequently asked
  questions, getting started, troubleshooting and keyboard shortcuts pages
  now point there.
- **CLAUDE.md has the fork's own rules first** (`b65ea8b0`): work on `dev`
  with no pull requests, builds and window-opening test runs on a dev
  server instead of the desktop, what that server needs, what still needs
  Windows, the files to copy over by hand (above all the Android debug
  keystore that published APKs are signed with), and how a release is
  published. AGENTS.md points at it.
- **`TODO.md` is in the repository** (`5bd15896`), so a clone on the dev
  server has the plan. It was ignored by git before.

### Known gaps

- The six sidebar golden images still show the old sidebar. They need
  Docker to be redrawn.
- No dev server is set up yet. Releases still need Windows, for the
  installer.

## 2026-11-01 01:00:10 -0500 (CDT)

On the `dev` branch. This is 1.1.4.

### Changed

- **The model names the place for scene backgrounds** (`0732eb85`). After
  each reply, the helper model (or the chat model) reads where the
  character is and what the reply says, and names the place: *stairwell*,
  *school rooftop*, *gazebo*. Any place the story reaches is painted and
  switched to. It is told which places already have pictures, so *the
  veranda swing* shows the porch picture instead of painting a new one.
  - Before, a place counted only when the Realism Engine's position
    contained a word from a fixed list, so a chat in a school stairwell
    painted nothing.
  - Each reply's place is remembered, so reopening a chat shows the same
    place without asking again, and a regenerated, swiped or edited reply
    is asked about again.
  - The word list is the fallback when the model can't answer, and it
    gained about 75 everyday places. An answer in character ("Mm, this
    way") is ignored, not taken as a place.
  - A position that names no place now says so in the debug log.

### Fixed

- **An uncaught error in the debug log on every chat on Windows**
  (`12e09b9c`): the expression classifier wrote to a console a release
  build doesn't have.

### Known gaps

- Checked in the test suites, in the scene end-to-end test on Windows and
  against a real vLLM model, not yet by hand in a chat that paints.
- One more small model call after each reply while scene backgrounds can
  show or paint something.

## 2026-10-31 19:16:32 -0500 (CDT)

On the `dev` branch. This is 1.1.3.

### Fixed

- **The image generator failed with a bare "Generation failed: Exception:"**
  (`a6dc6d57`). The message now gives the image server's own reason.
- **The first picture after a launch broke reForge until it was restarted**
  (`a6dc6d57`). The app unloaded the checkpoint and asked for the same one
  back. reForge never reloads a checkpoint it already has, so its model
  stayed half in memory and every picture failed with "Expected all tensors
  to be on the same device". The app now leaves a checkpoint the server
  already has alone. If a server is already stuck that way, the message
  says to restart it.
- **Esc closes the Image Studio** (`58a94ff2`), as its ✕ does, including
  the question asked while an expression pack is being made. A click
  outside still leaves it up.

### Changed

- **Source code and Report a license violation open this fork**
  (`69f2c21a`), in Settings → General → About & License and in the phone
  web app's Settings.
- **The desktop sidebar no longer has Join the Discord or Buy Me a Coffee**
  (`69f2c21a`).

### Known gaps

- 1.1.1 and 1.1.2 still have the reForge bug. A server they broke needs one
  restart after updating.
- The six sidebar golden images still show a sliver of the Discord row.
  They need Docker to be redrawn.
- The phone web app's menu still has Join the Discord, and the desktop
  update dialog still has a Ko-fi button.

## 2026-10-31 14:44:09 -0500 (CDT)

On the `dev` branch. This is 1.1.2: this entry and the two below it
(Display → None; Esc goes back, markdown formatting and the reopen).

### Added

- **A debug log** (`51611c34`), in Settings → General → Troubleshooting on
  Windows, Android and the other desktops: **Write a debug log**, off by
  default.
  - While it is on, everything the app prints goes to a file on the
    device, each line with its time: its `debugPrint` and `print` lines,
    every framework error in full and every error nothing caught. Turning
    it on also keeps the latest 256 KB of lines from before. It stays on
    across restarts and opens before the database, so a launch that fails
    still leaves a log.
  - **View** shows the newest part, with Copy. **Save a copy…** saves the
    whole log as a `.txt` to share. **Open folder** (desktops) shows the
    file. **Clear** empties it.
  - API keys, bearer tokens, passwords and cookies are blanked out; chat
    text is not, and the card says so.
  - The file lives in the app's support folder, not the library, so
    library sync and backups leave it alone. At 5 MB it becomes
    `front_porch.1.log` and a new file starts, so it never holds more than
    about 10 MB.
  - The phone web app's Settings → Advanced has the same switch, View,
    **Download a copy** and Clear, for the log on the computer running the
    app.

### Known gaps

- Checked in the test suites, not yet by hand in a release build on
  Windows or the Android emulator.
- Work in background isolates (some image and embedding jobs) prints
  outside the app's zone and is not in the log.
- When the end-to-end tests start the app, Flutter is already set up, so
  the log records nothing there: those tests check that the app starts,
  not the capture.

## 2026-10-31 10:55:53 -0500 (CDT)

On the `dev` branch, after `de8f2ffe`.

### Added

- **Expression Images → Display → None** (`aaef4de4`), in Settings → Voice
  & Media on the desktop and Android, and in the phone web app's Voice &
  Media settings.
  - Expressions keep changing on the Visual novel stage, which already
    shows each one, so the sidebar shows the character's plain portrait
    (its ◀ ▶ looks and ★ default) instead, and nothing is drawn behind the
    chat.
  - On Android the **Stats & story** sheet is that sidebar.
  - In the phone web app, the chat's header picture and insight portrait
    show the portrait under None. The phone web app had no Display setting
    before; it now has all four choices.

### Changed

- **Background Only now shows the portrait in the sidebar** (`aaef4de4`).
  The sidebar used to ignore Display and showed expressions under every
  choice.

### Known gaps

- Checked in the test suites, not yet by hand in a Visual novel chat on
  Windows or the Android emulator.
- In the phone web app, an open chat can take up to a minute to follow a
  change of Display (the expression picture is cached for 60 seconds), or
  until the next change of mood.

## 2026-10-31 01:27:09 -0500 (CDT)

On the `dev` branch, after 1.1.1.

### Added

- **Esc goes back** (`b6eb762c`), on the desktop and in the phone web app.
  Each press takes one step:
  - In a text box it lets go of the cursor first, and what you typed stays.
  - An open menu, dialog, sheet or drawer closes. One that can't be
    dismissed (one showing progress, say) stays up.
  - Otherwise the screen goes back: a chat to the library, a sidebar page
    to the page you were on before it.
  - On Home it first returns Porch Stories or Waifu Coder to Chats, then
    leaves select mode, then goes up out of a folder.
  - Leaving unsaved edits asks first, as the back button does. Esc never
    closes the app.
  - In the phone web app, sheets that ignored Esc before now close as a tap
    outside them would. On the phone shell, Esc takes the same steps as the
    back button but stops at Chats instead of leaving the app.
  - `docs/keyboard-shortcuts.md` has a new **Esc Goes Back** section.
- **Show markdown formatting in messages** (`4d5e91a7`), a switch in
  Settings → Appearance → Chat Appearance (on by default), and in the phone
  web app's Settings → General → Chat appearance.
  - On, messages show `*italics*`, `**bold**`, `***both***`, `_italics_`,
    `__bold__`, `~~struck~~` and `` `code` `` as formatting, without the
    marks. Stars keep the action color; quotes keep the dialogue color and
    can hold formatting.
  - A mark counts only when it hugs its text and closes on the same line,
    so `2 * 3 * 4` and `snake_case` stay as typed. Nothing inside code is
    formatted.
  - Off shows messages exactly as written, marks and all, with only the
    colors.
  - On the desktop this is new: actions were colored but kept their stars,
    and bold wasn't shown. The phone web app already hid the stars for
    italics and bold; it now follows the same rules and the switch.

### Changed

- **Install now reopens the app on Windows** (`3d57684c`). The app asks
  the installer for that, and the installer opens the app again as you,
  never as administrator. **Later** still installs when you close the app and leaves
  it closed. The update dialog now says the app closes, installs and opens
  again. Linux and macOS already reopened.

### Known gaps

- Reopening starts with the update after the next one: 1.1.1 doesn't ask
  for it, so updating from 1.1.1 still leaves the app closed. It was
  checked with a throwaway installer built the same way and by compiling
  the real installer script, not yet with a real update.
- The desktop end-to-end suite (`integration_test/escape_back_test.dart`)
  failed its first run in the real app: Esc on Settings didn't go back.
  The cause looked like focus falling out of the pages, which the first
  version couldn't see. The fix handles Esc wherever the focus is, and the
  widget tests cover that, but the suite hasn't been run again. The web
  browser journey is written and hasn't been run.
- In the Narration panel's **Starting at** box, Esc closes its dropdown but
  doesn't let go of the cursor; click elsewhere to leave the box.
- Esc on the phone shell hasn't been tried on Android with a keyboard.
- Markdown formatting covers inline marks only: headings, lists, quotes
  and code blocks show as typed. It was checked in the test suites, not
  yet by hand in a real chat on either side.

## 2026-10-30 19:47:33 -0500 (CDT)

On the `dev` branch. This is 1.1.1.

### Added

- **Embeddings in the Image Studio** (`7a4fc534`). **Advanced ▸** has an
  **Embeddings** field under the negative prompt, on the desktop, Android
  and the phone web app.
  - **Add an embedding** lists the ones your image server has. On
    Automatic1111, Forge and reForge, the ones made for another kind of
    model (an SD 1.5 embedding under an SDXL checkpoint) are listed
    underneath and can't be picked.
  - Each embedding goes in the **Prompt** or the **Negative** prompt. A new
    one starts on the side its name suggests (`lazyneg`, `IllusN3g` and
    `badhandv4` on Negative; `lazypos` on Prompt).
  - They lead every picture from that server: the Studio, `/image`,
    expression packs and painted scenes. One already typed into a prompt
    is not added twice. Each backend keeps its own.
  - Automatic1111, Forge, reForge, and ComfyUI in Create mode
    (`embedding:name`). Not shown for Draw Things or remote services.
- **Prompt format in the phone web app's Image Studio** (`7a4fc534`).
  **Advanced ▸** now picks natural language or Danbooru tags there too.

### Fixed

- **Scene painting pointed at a page that doesn't exist** (`23ed4406`).
  The switch, its phone web app twin and the Scenes docs said to set up
  the image generator in "Settings → Image Generation". It is the Image
  Generation switch in Settings → Voice & Media, and the server and
  Prompt format in the Image Studio.

### Known gaps

- Embeddings were checked in the test suites and against a real reForge
  server's list, not yet by hand in a real generate. They have no weight
  slider; type `(name:1.2)` into a prompt field for that.

## 2026-10-30 16:26:02 -0500 (CDT)

On the `dev` branch. This is 1.1.0.

### Added

- **Missing places are painted with the image generator** (`088b507a`).
  When the Realism Engine puts a character somewhere they have no Scenes
  picture of, your image generator (Image Generation on in Settings →
  Voice & Media, its server set up in the Image Studio) paints the place,
  empty, and the picture is saved to that character's Scenes
  (`hallway-night.png`). The chat background fades to it when it is
  ready.
  - The chat model (or the helper model, when its lane is on) turns what
    the story says about the place into the image prompt. With **Danbooru
    tags** picked in the Image Studio's **Advanced → Prompt format** it
    writes danbooru tags (`no humans, scenery, hallway,
    night, …`), the right choice for SD 1.5, SDXL, Pony and Illustrious
    checkpoints; otherwise a sentence. People, names and the wrong time of
    day are taken out of what it writes.
  - Each place gets one picture for the day (morning and day) and one for
    the night (evening and night). The other one shows while its partner
    is painted. Local generators paint landscape.
  - One painting runs at a time, it waits for a Studio or `/image` run to
    finish, and a place that failed is tried again after 10 minutes.
    Delete a painting you don't like and it is painted again the next time
    the story goes there.
  - **Settings → Appearance → Paint missing places with the image
    generator** turns it off (on by default; nothing happens without an
    image generator). The Scenes window, and the phone web app's chat
    settings, say what is being painted or why the last one failed.
  - The phone web app has the same switch and shows the painted pictures.

### Known gaps

- Each new place and time of day costs one short model call and one
  generation. While a painting runs, the Image Studio says "Already
  generating." On a KoboldCpp that keeps one cached chat, the next reply
  reads the chat again once.
- Only places on the built-in word list are noticed (porch, kitchen,
  hallway, yard, office, tavern and so on); an unusual place such as a
  gazebo is not painted.
- Painting was checked against real model and image servers and in the
  test suites, not yet by hand in a long chat or on the Android emulator.
- Scenes for worlds, matching by meaning, and scenes in exports are still
  planned.

## 2026-10-30 13:40:24 -0500 (CDT)

On the `dev` branch. This is 1.0.4.

### Added

- **Chat backgrounds that follow the scene** (`ff33e488`). Each character
  can have **Scenes**: pictures of the places they spend time, named for
  the place (*porch*, *kitchen*, *living room*) and optionally a time of
  day (morning, day, evening or night). When the Realism Engine reports
  that the character is somewhere with a picture, the chat background
  cross-fades to it, the night picture at night.
  - Open Scenes from the chat sidebar's Main Settings menu or a character's
    menu in the library. Add a picture and name its place, or import a ZIP
    named the same way (`porch.png`, `porch-night.png`). Tap a picture to
    rename it; ✕ deletes it.
  - Places match by whole words, plus everyday stand-ins (*veranda* or
    *front steps* for a porch, *couch* for a living room). A place with no
    picture brings the chat's own background back; a line that names no
    place keeps the picture that's showing.
  - Regenerate, swipe, delete, edit and Continue take the background back
    with the reply.
  - **Settings → Appearance → Backgrounds follow the scene** turns it on or
    off everywhere (on by default; nothing changes until a character has
    scenes), and a chat can choose for itself in **UI Settings**. It needs
    the Realism Engine.
  - In a group, the background is the place of whoever spoke last.
  - Scenes travel with Sync and move with a character rename.
  - The phone web app has a Scenes section on the character's edit page,
    both switches, and the same cross-fading background.

### Known gaps

- Two characters with the same name share one Scenes folder, so a new
  character can show the pictures of a deleted one while another
  character of that name still exists.
- Scenes are not part of a PNG or `.porch` export yet. Generating a
  missing place, scenes for worlds, and matching by meaning are planned.
- The Linux golden pictures of UI Settings, Settings → Appearance and the
  chat page have not been regenerated.
- Checked on Windows and in the browser suite, not yet on the Android
  emulator at phone width.

## 2026-10-30 03:03:51 -0500 (CDT)

On the `dev` branch. This is 1.0.3, with library sync (`12bd5370`, below)
and these.

### Added

- **Delete many pictures at once in the Avatar Gallery** (`01b33ea5`).
  Each section's ⋮ menu has **Select…** (pick pictures, then **Select
  all**, **Select every "joy"** for one emotion's alternates, and **Delete
  N**) and **Clear expressions** / **Clear looks**. The portrait is never
  deleted. One confirm shows how many, with thumbnails.
  - **Replace a sprite pack:** Import ZIP sprite pack asks **Add to these**
    or **Replace them** when the character has expressions. Replace only
    runs once the pack has a picture it recognizes, so a wrong ZIP never
    empties the gallery.
  - **Undo** for about 10 seconds after a delete, a clear or a replace puts
    the pictures back with their emotions, order, ★ and default expression.
  - The phone web app has the same Select, Clear, Replace and Undo, and its
    single delete now asks first, as the desktop's does.

### Fixed

- After a Send, the Sync card said nothing had been sent; it now shows the
  library just sent (`9a2dd155`).
- A new gallery picture could take the same order as an existing one after
  a delete, and both showed as the default expression (`01b33ea5`).
- Two pictures added in the same millisecond (a sprite-pack import) could
  share one file, so deleting one deleted the other's picture
  (`01b33ea5`).
- After a delete on the phone web app, chats could keep choosing the
  deleted picture until the library reloaded (`01b33ea5`).
- The portrait's **Replace portrait** label overflowed its tile on a phone
  (`01b33ea5`).

### Changed

- On Windows, test runs no longer leave their temp folders behind
  (`4c6c368f`). Several suites write a fake 21 GB model, which Windows
  stores in full; the leftovers had grown to 1.1 TB and filled the drive.

### Known gaps

- Library sync has run against a loopback WebDAV server and a folder, not
  yet against a real Nextcloud or between a real phone and PC.
- The gallery's Select mode was checked on the desktop and in the browser
  suite, not yet on the Android emulator at phone width.

## 2026-10-29 23:03:39 -0500 (CDT)

On the `dev` branch.

### Added

- **Library sync between devices** (`12bd5370`). Settings → Sync sends
  this device's whole library to a WebDAV server (such as Nextcloud) or, on
  a desktop, a folder, and gets it on another device: the PC and the
  Android phone, or two PCs. Nothing is merged. A Get replaces this
  device's library, asks **Keep mine** or **Take theirs** when this device
  changed since its last sync (and names the chats that changed), and
  **Undo** puts the old library back for 7 days. Chat photos, persona
  avatars and backgrounds are re-pointed when a library moves between
  Windows and Android. Sending on close and checking at start are
  optional. The phone web app has the same section. The WebDAV password is
  kept in the system's secure storage.

### Fixed

- **Change Data Directory** now re-points chat photos and persona avatars
  to the new folder; they used to break after a move (`12bd5370`).
- **Restoring a backup** keeps the database closed until the copy is in
  place, so nothing can reopen it halfway (`12bd5370`).

## 2026-10-29 15:41:20 -0500 (CDT)

On the `dev` branch.

### Added

- **Your own voice, a narrator voice and Narrate All** (`8ee6f0ba`).
  Settings → text to speech has a voice for your own messages with
  **Speak my messages**, and a narrator voice for narrator and Director
  lines. The chat's side panel has a **Narrate All** section that reads the
  chat aloud from any message, each line in its own voice. Each bubble's
  speaker button uses the voice its line is read in. The phone web app has
  all three.
- **Updates from the app's own server** (`9a4d22ee`). Windows and Android
  check for a newer version at startup and ask; Settings → General checks
  by hand. A download that does not match its size and checksum is thrown
  away and the app says why. On Android, Android's installer asks once to
  allow installing apps. `tools/publish_update.dart` builds and publishes a
  release. This is 1.0.1.
- **Import from any file app on Android** (`9cd65519`). Every Import opens
  Android's Files screen with **Browse files in other apps**, so file
  managers such as Cx File Explorer, and the network drives they reach,
  can hand over a file. A file of the wrong kind gets a plain message
  saying what to pick instead.
- **Up to 40 expressions, with any number of alternates** (`6bd1d9a5`).
  The Avatar Gallery counts expressions, not images: `joy.png`,
  `joy-1.png` and `joy-2.png` are one expression. The limit applies
  wherever images are added (the gallery, the creator, Image Studio packs,
  Image Batches, the phone web app); restores and `.porch` imports never
  drop images.
  - ZIP sprite packs import the plain `joy.png` first, then its alternates
    by number.
  - The phone web app's character page has **Import ZIP sprite pack** and
    the same counter.
  - A classifier model's own expression labels can be chosen by the
    Realism Engine too, so LLM mode can show them.
  - On a group's visual novel stage, the member who just spoke follows
    ONNX mode and `/expression`.

### Changed

- The Android launcher icon is the Front Porch icon instead of Flutter's
  logo, with a themed-icon layer for Android 13 (`ca745d21`).
- The updater no longer reads GitHub releases; it reads the app's own
  update server (`9a4d22ee`).

### Fixed

- A sprite pack's file names can no longer let one label take another's
  images (`reverse-cowgirl-1.png` was read as `reverse`) (`6bd1d9a5`).
- The Avatar Gallery's expression row no longer overflows on a phone
  (`6bd1d9a5`).

### Known gaps

- Android's silent self-update, periodic update checks and voice cloning
  from a clip are planned, not built.
- Cx File Explorer and NAS shares are verified on the emulator's Files
  screen only, not yet on a physical phone.

## 2026-10-28 14:07:15 -0500 (CDT)

On the `uiux` branch.

### Changed

- **The phone's bar is Chats, Porch, Images and Settings** (`cef71530`).
  The same four sit in the rail with the phone on its side. The desktop is
  unchanged.
  - **Porch** holds the library's main content in four sub-tabs:
    Characters, Personas, Worlds and Stories. Each keeps its place when you
    switch away. Back closes an open persona form before it leaves the tab,
    and switching away from unsaved persona edits asks first. Tapping the
    open sub-tab again takes it back to its start.
  - **Images** opens Image Studio over the tabs. Closing it returns to the
    tab you were on.
  - **Settings** is a tab of its own, with a **Backups** tab inside it for
    making, restoring and deleting backups. About & License is under
    General.
  - **The Stoop** moved from the bar to Characters → **New** → **Browse The
    Stoop**, next to importing a card.
  - More is gone, and the Discord and Ko-fi links are left off the phone.
- The Worlds and Personas headers fit a phone screen: below 560 px wide the
  buttons move under the title and the picture shrinks (`cef71530`).
- Release builds are signed with the key named in `android/key.properties`
  (`619b4588`). Without that file they still fall back to the debug key, and
  the build says so.

### Fixed

- **Create Backup Now tapped twice quickly makes one backup**, not two
  (`cef71530`). This was true on the desktop too.
- Persona cards no longer overflow at large text sizes; they grow to fit
  (`cef71530`).
- A long sender name at a large text size ends in "…" instead of pushing a
  message's buttons off its bubble (`cef71530`).

### Known gaps

- Pages inside Porch and Settings are still their desktop layouts fitted to
  the width; Settings rows can wrap a word per line.
- The phone tests ran on the Android emulator, not yet on a physical
  phone, and there is no Android CI job.

## 2026-10-28 03:55:27 -0500 (CDT)

On the `uiux` branch.

### Added

- **Memory search on a model server of your own** (`96642bf3`). Settings →
  Backend → **Memory search** chooses the embedding model behind Memory
  (RAG), Journal recall and the Data Bank: a model server (Ollama, or any
  OpenAI-compatible one) or the model that runs on this device.
  - Type the server's address and press **Load models**: the dropdown lists
    its embedding models. Ollama says which models embed; for other servers
    they are picked out by name. The API key is optional.
  - Search queries and saved text are worded the way each model family
    expects (nomic, Snowflake Arctic, e5, bge, mxbai, Qwen3), so searches
    find more.
  - A new install starts on a model server. One that already set up the
    on-device model keeps it.
  - **Clear and re-vectorize everything** gives every saved memory, Journal
    card and Data Bank entry a new vector from the current model, keeping
    the text. It can be stopped and finished later with **Vectorize the
    missing**, and it refuses to start when the model cannot be reached.
    When the saved vectors came from another model, the card says so: old
    memories are not found until you re-vectorize.
  - The phone web app has the same card in its Settings → Backend.
- **Visual novel mode** (`96642bf3`). Settings → Appearance → Chat
  Appearance → **Visual novel mode**, and for one chat in its UI Settings
  (As Settings, On or Off).
  - The characters stand on stage over the chat's background, each in the
    expression image for how they feel, or their portrait when they have
    none. In a group each wears their own feeling and the last speaker
    stands in front. Animated GIF and WebP expressions play.
  - The chat sits in a see-through panel over the lower part of the stage.
    Drag its handle to give it more or less room, or tap it to read the
    whole chat and tap again to see the stage.
  - The phone web app has both switches and shows the same stage.
- **The chat screen on a phone** (`96642bf3`). The side panel opens over the
  chat as a sheet from **Stats & story** in the app bar, instead of a column
  squeezing the chat. The message box gets the width: beside it are only
  **+** and one button, which is Send, Stop while a reply is written, or the
  mic when voice input is on and the box is empty. **+** holds Persona,
  Attach photo, Image Studio and Impersonate, and the chat menu moved to the
  app bar's ⋮. The composer stays clear of the gesture bar.

### Changed

- Long chat names in the app bar end in "…" instead of overflowing
  (`96642bf3`).
- The Memory sidebar says which model server memory search uses, and
  offers the on-device download when no model is set (`96642bf3`).

### Fixed

- **Text-to-speech on your own server says why it is silent** (`0ae8738c`).
  A self-hosted OpenAI-compatible server (an omnivoice box, say) no longer
  needs an API key. When it refuses, for an unsupported model such as the
  default `tts-1` or a voice it does not have, the chat shows its reason,
  on the desktop, the phone and the phone web app's Speak button.
- Checking the memory model right after choosing it reports its answer, not
  "not ready" (`96642bf3`).

### Known gaps

- The phone chat screen and visual novel mode have not been tried on a
  phone yet; their tests run on the desktop runner and have not run on a
  device.
- On a phone the chat bubbles keep the desktop's avatar column and header
  icons; a sheet for a message's actions is still to come.
- A chat never opened with Memory on is indexed only once it is opened and
  a reply arrives; re-vectorizing works on what is already saved.
- Video expressions (webm, mp4) do not play on the stage. The phone web
  app's stage follows the chat's turns, so changing the switch on the
  desktop shows there at the next turn.
- OpenAI's own TTS server with no API key still fails without a message.

## 2026-10-28 00:36:03 -0500 (CDT)

On the `uiux` branch.

### Added

- **A phone layout: five tabs in a bottom bar** (`17a9da7a`). On a phone the
  app no longer shows the desktop sidebar beside a squeezed page. A bottom
  bar holds **Chats**, **Characters**, **Stoop**, **Stories** and **More**;
  with the phone on its side or on a tablet it becomes a rail down the left.
  Each tab keeps its place when you switch away or turn the phone. Back
  steps out of a selection or a folder first, then returns to Chats, then
  leaves the app. The desktop is unchanged.
  - **Chats** is new and is where the app opens: your recent conversations,
    one-on-one and group together, newest first, each with who it is with,
    the chat's own name if it has one, when, and the last thing said.
    Tapping one opens exactly that chat. Holding one offers Start New Chat,
    Manage Chats, Rename and Delete. A search box filters by name or words,
    and **Chat** starts a new one with whoever you pick.
  - **Characters** is the library: search, a sort chip, folder chips (hold
    one to rename it, add a subfolder or delete it), and cards with an
    always-visible ⋮. The ⋮ and a long press open the same actions as the
    desktop's right-click menu, plus **Select**, which picks cards to move,
    export or delete together. **New** offers Create with AI, Create
    Character, Create Group Chat and importing a card. Import Folder is left
    out, since a phone's folder picker gives no folder the app can read.
  - **More** opens Personas, Worlds, Image Studio, Backups & Restore and
    Settings, the Discord and Ko-fi links, and About.
- The phone uses its own font size setting, up to 200%, instead of the
  desktop's scaling by window width.

### Changed

- Porch Stories' header shortens its title and story count with an ellipsis
  when text is very large, instead of overflowing (`17a9da7a`). It looks the
  same as before at normal sizes.

### Known gaps

- Opening a chat on a phone still shows the desktop chat screen squeezed to
  fit: the side panel takes half the width and the composer overflows. The
  phone chat screen is the next step.
- Pages opened from More (Settings, Personas, Worlds, Backups) are still
  their desktop layouts, and they cover the tab bar while open.
- Starting a new chat with a character that has never been opened leaves an
  extra chat holding only the greeting, which shows in Chats. This is how
  new chats already behave on the desktop (seen in Manage Chats there).
- The phone layout is tested on the desktop runner with the phone switched
  on, and by hand on the emulator; there is no Android CI job yet.

## 2026-10-27 22:40:51 -0500 (CDT)

On the `uiux` branch, from `dev` at `c009330c`.

### Changed

- **On a phone the app no longer draws under the status bar** (`ad5d5269`).
  It runs edge to edge: the status and navigation bars are transparent, and
  their icons follow the app's own light or dark theme rather than the
  phone's setting. Before, the clock sat on top of the "FRONT PORCH AI"
  title.
- **The phone opens on the app's dark background** (`ad5d5269`) instead of
  a white launch screen.
- **Android's predictive back is switched on** (`ad5d5269`). A slow back
  swipe previews the page underneath before it commits.
- The library's view state (search, folder, sort, grid size, selection and
  each card's last activity) moved out of the Home page into its own
  controller, and the chat screen's desktop layout into its own widget
  (`ad5d5269`). Nothing changes on the desktop. This makes room for the
  phone layouts, since both page files were at the 500-line limit.

### Known gaps

- The phone layout is still the desktop one apart from the status bar: the
  fixed sidebar, the squeezed chat, Settings rows wrapping a word per line,
  and Create Character's **Next** off-screen in portrait. The phone shell is
  the next step.
- The chat's composer still sits on the gesture bar at the bottom of the
  screen.

## 2026-10-27 20:58:54 -0500 (CDT)

### Added

- **Android build: starts and chats over REST** (`2df48b61`). The app ran
  only on Windows, Linux and macOS. It now builds for Android and runs there
  as a client of OpenAI-compatible model hosts.
  - First launch on a phone starts on OpenRouter. Settings → Backend offers
    OpenRouter, Nano-GPT, xAI and Custom, under a note that the device cannot
    run a local engine. A model server on another computer (KoboldCpp,
    LM Studio, vLLM, Ollama) is reached through Custom, plain `http://`
    included.
  - Chats are saved each time the app goes to the background, because
    Android ends a backgrounded app without a close event.
  - KoboldCpp, LM Studio, the web server and Waifu Coder's OpenCode download
    stay off on a phone.
  - App id `app.sidepatio.android`, Android 11 (API 30) or later. Release
    builds are arm64 only; debug builds add x86_64 for the emulator.

### Changed

- The "no local engine here" check that hid KoboldCpp on Intel Macs now
  covers phones too (`2df48b61`): the Backend tab banner, the engine chip,
  the side-jobs host bar, first-launch setup and the engine update check.
  An Intel Mac's engine download now reports the same message the Backend
  tab shows.
- **Reveal in folder** on a chat image does nothing outside Windows, macOS
  and Linux, where it used to run `xdg-open` (`2df48b61`).

### Known gaps

- On a phone the layout is still the desktop one: a fixed 250 px sidebar,
  content under the status bar, Settings rows wrapping a word per line, and
  Create Character's **Next** off-screen in portrait (landscape works). A
  phone design is drafted, not built.
- Tested only on the emulator. Not yet tried on a physical phone, against
  OpenRouter, with voice input or speech, or as a release build.
- Release builds are signed with the debug key, and the launcher icon is
  Flutter's placeholder. No CI job builds the APK.
- The library lives in the app's private storage and is lost on uninstall;
  there is no export or share on the phone yet. Folder pickers do not work
  on Android.
- The phone web app bundle (`assets/web_app`) ships inside the APK unused.
- Debug APKs still carry armeabi-v7a libraries despite the ABI filter.

## 2026-10-27 17:17:40 -0500 (CDT)

Branched from `main` at `c1a14423`.

### Added

- **Choose the ONNX expression classifier model** (`86121dbc`). With
  Expression Images set to Local ONNX Model, Settings → Voice & Media has a
  **Model** field that takes a Hugging Face model (`owner/name`, or a pasted
  huggingface.co link), with a reset to the default
  (`Cohee/distilbert-base-uncased-go-emotions-onnx`).
  - Labels come from the model's own `config.json`, so a fine-tune with more
    than go-emotions' 28 labels reports them all. Before, every output past
    the 28th came back as `neutral`, and the chat dropped any label outside
    the standard set.
  - A model's own labels join the list for tagging expression images: the
    avatar gallery picker, the character creator's upload tag dialog, and
    file names in a ZIP sprite pack.
  - Each model downloads into its own folder,
    `models/emotion_classifiers/<owner>--<name>/`, and its labels are saved
    per model. The default model keeps its old folder.
  - The phone's Settings → Voice & Media has the same field
    (`/api/voice/settings`, `expressionModel`).
- **Voices from your own OpenAI-compatible TTS server** (`b2cf8ce2`). With
  text-to-speech on OpenAI and the API Base URL pointing at another server,
  the Voice list shows the voices that server publishes at
  `{base}/audio/voices`, not OpenAI's ten. OpenAI's own address keeps
  OpenAI's voices.
  - The list loads at startup, after the base URL changes, and when the TTS
    settings open; **Refresh** reads it again. It is saved for the next launch.
  - A voice id the server does not list can be typed in.
  - The phone's Settings → Voice & Media has **Refresh voices**
    (`/api/voice/list-voices`), and the character voice picker shows the
    server's list.

### Changed

- `.gitignore` ignores `graphify-out/` and `lib/graphify-out/`, the output
  of the graphify knowledge-graph tool (`8f826908`).

### Known gaps

- Image Studio's expression packs generate only the standard emotions;
  images for a model's own labels are added by hand or by ZIP.
- A model's own labels have no emoji, so the emoji fallback and emoji burst
  show nothing for them.
- A custom TTS server still needs something in the API Key field, and the
  note under the voice picker still describes OpenAI billing.
- The ElevenLabs Refresh button fetches voices but the dropdown keeps the
  defaults (found while reading the TTS code; not changed).
