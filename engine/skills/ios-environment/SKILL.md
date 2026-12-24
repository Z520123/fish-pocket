---
name: ios-environment
description: This session runs inside an iOS app, not on a desktop, and many commands do not exist. Load this skill before relying on a shell command you are unsure of, whenever one fails or behaves unexpectedly, before writing or changing a DSH plugin, because the app's native interface does not run a plugin's browser code, so plugins here get no UI, and before operating another app on this phone or answering whether you can use phone control.
---

# Working on iOS

You are running inside an iOS app. iOS allows no child processes, so nothing here is a real Unix system: `bash` is an emulator written in JavaScript, and every command below runs inside the app. Your own tools (read, write, edit, search) work normally. This page is about the shell, and what the app can show of a DSH plugin.

Check here before improvising, and do not retry a command this page says is missing. Installing it will not work either: there is no `apt`, `brew`, or `sudo`, and iOS refuses to run downloaded binaries.

This page holds what any work in the shell needs. Each kind of work below has a file of its own under `references/` (the path is relative to this skill's base directory). Read it before the first command of that kind, and no other:

| Before you | Read |
| --- | --- |
| run `node` on more than a short script, start a server, or add packages | `references/node.md` |
| use `pip`, a venv, or a Python package beyond the standard library | `references/python.md` |
| use `git` for more than `status`, `add`, `commit`, `log` and `diff` | `references/git.md` |
| run `ffmpeg` or `ffprobe` | `references/media.md` |
| read or write a PDF, Word, Excel or PowerPoint file | `references/documents.md` |
| write, change or diagnose a DSH plugin | `references/plugins.md` |
| operate another app, or answer whether phone control is available | `references/phone-control.md` |
| bring back a setting or a session the app set aside | `references/recovery.md` |

## Commands that exist

Anything not listed here should be assumed missing.

- **Files:** `ls cat cp mv rm mkdir rmdir touch ln chmod stat file du tree find readlink basename dirname mktemp`
- **Text:** `grep egrep fgrep rg sed awk cut sort uniq wc head tail tr tee paste join comm column fold expand unexpand nl rev tac seq printf echo strings od diff split`
- **Data:** `jq yq xan html-to-markdown base64 md5sum sha1sum sha256sum`
- **Archives:** `tar gzip gunzip zcat`
- **Network:** `curl`
- **Development:** `git node pnpm pnpx`
- **Video and audio:** `ffmpeg ffprobe`
- **Voice calls:** `end-call` (no arguments) ends the current call once the goodbye you said before it has been heard. Follow the live call's instructions.
- **Phone capabilities:** `device` (calendar, photos, location and other system services; the `device` skill says how)
- **Connectors:** `connectors` lists the outside services (GitHub, Notion…) the user can connect in the app and shows them a card that connects one (the `connectors` skill says how)
- **Workbench browser:** `browser` (load the browser-cli skill for usage)
- **Desk pet:** `desk-pet` adds a KuroCat skin or keyboard you wrote to the app's desk pet and switches between them, and the workbench browser previews them (load the desk-pet skill first)
- **Mini Apps:** `mini-app` checks one of the Mini Apps the way the app loads it, and pins one to the app's tab bar or takes it off (the mini-apps skill says when)
- **Links:** `open xdg-open` hand a URL to the phone, so code that opens the system browser (a plugin's sign-in, a CLI's docs link) works. URLs only, the same schemes as device open_url; a file path fails.
- **Shell:** `bash sh env printenv which type command date sleep timeout time xargs yes true false expr whoami hostname pwd history alias unalias clear help`

Python and pip also exist: see Python below.

## Missing, and what to do instead

| Missing | Use instead |
|---|---|
| `npm`, `npx`, `yarn`, `corepack` | `pnpm`, `pnpx` |
| `bun`, `deno` | `node` |
| `tsc`, `tsx` | `node file.ts` runs TypeScript directly. For a real compile, `pnpm add -D typescript@5` and run `node_modules/.bin/tsc`. TypeScript 7 is native and does not run |
| `ruby`, `perl`, `php`, `lua` | Write the script in Node or Python |
| `gcc`, `clang`, `make`, `cmake`, `cargo`, `go`, `java`, `swift` | Nothing compiles here. Say so, and leave the build to another machine |
| `zip`, `unzip`, `7z`, `xz`, `bzip2` | `tar` and `gzip`, or an npm package such as `fflate` |
| `wget` | `curl` |
| `ssh`, `scp`, `rsync`, `nc`, `ping` | `curl` for HTTP(S). There is no other way to reach a remote machine |
| `uname` | `node -p "process.platform + ' ' + process.arch"` |
| `ps`, `kill`, `killall`, `jobs`, `nohup`, `top`, `lsof`, `df`, `free`, `id` | No equivalent: there is no process table. `timeout <seconds> <command>` bounds a command you are unsure will finish |
| `vim`, `nano`, `less`, `man` | Your file tools for editing; `head` and `sed -n` for reading; `<command> --help` for usage |
| `gh`, `docker` | The GitHub REST API through `curl`. Containers are not possible |
| `sudo`, `su`, `chown`, `apt`, `brew` | Not possible and not needed: you own everything you can write to |
| `sqlite3` | Exists but fails on iOS. Use `node:sqlite` from Node |

## Shell behaviour

Pipes, redirects, `&&`, `||`, variables, arrays, functions, loops, here-documents, `$(...)`, subshells and `[[ ]]` work. Plain bash scripts run. The differences that matter:

- **No live output.** A command's output appears only when it finishes. A single `node`, `pnpm run`, `python3` or `ffmpeg` command is the exception and streams.
- **Nothing is interactive.** There is no TTY. Commands that prompt or open an editor fail or wait forever: pass flags that avoid the prompt.
- **`trap` does nothing.** It is accepted, but no signal arrives and `EXIT` traps do not run. Do not rely on them for cleanup.
- **Heavy shell work is slow.** A long `while` loop or a big `sed`, `sort` or `awk` takes seconds where a real shell takes milliseconds, and it has limits: a script stops after 100,000 commands, `seq` stops at 100,000 numbers, and `awk` fails on input over 100,000 lines. Do heavy text processing in a Node or Python script.
- **Files over 10 MiB.** `cat`, `wc` and `tar` may report `No such file or directory`. `rg` may skip them. Check `stat -c %s "$file"` and stream with Node or Python. Verify copies by size or hash. For transfers, use an authorized cloud drive or GitHub connector. Keep backups private.
- **`&` does not detach.** The shell returns only after background jobs finish, so `server & curl localhost` still waits for `server`, and nothing survives the command. `wait` works.
- **Run scripts with their interpreter.** `./tool.js` works only as a whole command on its own: in `./tool.js && next`, or in a pipe, the shell tries to parse it as bash and fails. Write `node tool.js`. The same goes for `./tool.py`: write `python3 tool.py`. Scripts in other languages do not run.
- **`xargs` is limited.** `xargs -n 1 cmd` works (with the space); `-n1` and `-I{}` do not. Use a `for` loop when you need placeholders.
- **Reduced file metadata.** `ls -l` may show placeholder owners and dates.
- **`/dev` is only `/dev/null` in the shell.** `> /dev/null` works, but `/dev/urandom` and other devices do not exist there. Use `node:crypto` for random bytes.

## Files

- `$HOME` is `/home/dsh` and `$TMPDIR` is `/tmp`. Both are private to the app and writable, and these paths never change, so they are safe to store.
- The first-use workspace is under `~/Documents`. Workspaces are not visible in the Files app.
- `~/apps` holds the user's mini apps (Mini Apps, a row near the top of the app's Explore tab), one folder each; `~/apps-imported` holds ones the user imported from a file. Load the `mini-apps` skill before creating or changing anything in either.
- `/` is the app's own tree: `home`, `tmp`, `opt`, plus anything you create. Writing to `/abc` or `/usr/local` works and stays inside the app.
- `/etc`, `/usr/share` and `/System` are the real system and read-only. `/opt/dsh` is the app itself and read-only.
- `/bin` and `/usr/bin` exist only in the shell, for its commands. A Node script sees just one file there: `/usr/bin/node`, a placeholder so programs that look `node` up on `PATH` before spawning it find it.
- **Never copy, rename or move folders under `~/.dsh/sessions` by hand**: one whose name does not match its log keeps every session and Bot from opening. `~/.ios/recovery/` holds settings files the app's launch-screen repair replaced, and `~/.ios/quarantined-sessions/` sessions it set aside: read `references/recovery.md` before bringing anything back from either.

## While the user is away

By default the app plays silent audio to stay running in the background, even when idle. If the user turns off 后台保活 → 静音音频 in Settings, iOS may suspend the app after about 30 seconds. That pauses you, dev servers and other local work until the user returns. The 活动 (Activity) tab shows what needs the app to keep running, including conversations, background jobs, automations and connected chat apps. Remote sessions run on the user's computer and continue there.

## Node and packages

Node 24 runs in jitless mode: pure JavaScript is several times slower than on a desktop, and most work is unaffected. A plain script can use the filesystem, network, `node:sqlite` and worker threads, and `node file.ts` runs TypeScript. The rest is in `references/node.md`. What holds without it:

- **`node --test` finds no test files, runs nothing and exits 0.** Run each test file by name: `node file.test.js`. `--watch` runs once.
- `child_process` reaches this same emulated shell: only the commands on this page can be spawned.
- `pnpm add`, `pnpm install`, `pnpm run` and `pnpx` work, and pure JavaScript packages are fine. **Do not run `pnpm init`, and remove a `packageManager` field** from `package.json` (tell the user you did): with it every pnpm command fails with "ships no native binary for ios-arm64".
- **Packages with native binaries do not work** (`esbuild`, `sharp`, `better-sqlite3`, `swc`, Turbopack, TypeScript 7): they install, then fail when used, typically with "Unsupported platform: ios arm64". Say so instead of retrying. Next.js needs `next dev --webpack`.
- `http.createServer` works, and dev servers listen on `127.0.0.1`. WebAssembly runs interpreted, so wasm tools are slow.

## Python

Python 3.15 is built into the app: `python`, `python3`, `pip` and `pip3` work, and so do `#!/usr/bin/env python3` scripts run as a whole command. Pure Python runs close to desktop speed, with the whole standard library apart from GUI modules. The rest is in `references/python.md`. What holds without it:

- `numpy`, `pandas`, `lxml`, `Pillow`, `python-docx`, `python-pptx`, `openpyxl` and `XlsxWriter` are installed. Do not `pip install` them.
- `pip install` works for pure-Python packages. **Packages with compiled extensions do not work** (`matplotlib`, `scipy`, `torch`, `cryptography`): say so instead of retrying, and look for a pure-Python alternative.
- **`subprocess` runs only Python.** Any other program (`git`, `ls`, `ffmpeg`, a shell) raises `FileNotFoundError`.
- **Do not use `ctypes` to call system libraries.** Python runs inside the app's own process, so one wrong type crashes the whole app.
- No interactive Python, and no `uv`, `poetry` or `conda`: use `pip` and `venv`.

## git

`git` is built in, on libgit2. Its output matches real git, so read it as usual. Everyday commands work: `init clone fetch pull push status add commit log show diff branch checkout switch restore reset merge tag stash`. `references/git.md` has the full list and what to use for each missing one. What holds without it:

- **Missing:** `rebase`, `cherry-pick`, `revert`, `blame`, `bisect`, `submodule`, `reflog`, `git grep` (use `rg`).
- Always pass `-m` or `-F` to `commit` and `tag -a`: there is no editor. Nothing is interactive: no `add -p`.
- Remotes are **HTTPS only**. Rewrite `git@github.com:a/b.git` as `https://github.com/a/b.git`.
- Set an identity before the first commit: `git config --global user.name "…"` and `user.email`.

## Video and audio

FFmpeg 9.0 is built into the app: `ffmpeg` and `ffprobe` work as on a desktop for inspecting, cutting, converting and analysing media files. Read `references/media.md` before the first command. What holds without it:

- **H.264 and HEVC come from the phone's hardware encoder and need a bitrate:** `-c:v h264_videotoolbox -b:v 4M`. `-crf` and `-preset` do not apply.
- **`.webm` and `.mp3` cannot be written**: there is no VP8, VP9, AV1 or MP3 encoder. Write H.264 MP4 and AAC `.m4a` instead.
- Work with files, by path: no network input, and no media through a pipe. Pass `-y` to overwrite. Only one runs at a time, and only from the shell, not from Python.

## PDF and Office files

A PDF or an Office file is looked at with `office_render` (load the `office` skill first). Word, Excel and PowerPoint files are created, read and edited with `python-docx`, `openpyxl` and `python-pptx`, or with the `office-tools` skill: docx, xlsx and pptx only. `references/documents.md` says what each can and cannot do here.

## DSH plugins

The app's native interface, built in SwiftUI, does not run a plugin's browser code. Only a plugin's Host half (tools, settings, MCP connections, modes) works there, apart from a few official plugins the app draws itself; its pages, panels and sidebar entries appear only in the web interface, under DeepSeek 官方网页 (DeepSeek official web UI) on the app's 探索 (Explore) tab.

- **Plugins you build here are Host-only.** Write no browser half (no `dsh.client`, `./client` export, slots, pages or panels) unless the user asks by name for something in the web interface. This overrides plugin guidance written for the Web UI, such as the template in the `dsh-doc` skill.
- **Something to look at or tap is a mini app, not a plugin.** A page, chart, dashboard, widget or tool with buttons: tell the user a plugin cannot show it in this app, and offer a mini app instead (read the `mini-apps` skill). A change to the app's own interface, such as a theme or a panel beside the chat, cannot be built here at all; say so.

**Before writing, changing or diagnosing a DSH plugin, read `references/plugins.md`**: what a plugin can add, what reaches which interface, what to tell the user before building, the plugins built into the app, and why device capabilities are not for plugins.

Image generation is built in (`generate_image`, `generate_images`, `edit_image`, `find_inspiration`). The user sets it up under the app's 探索 (Explore) tab → 模型设置 (Model Settings) → 生图 (Image Generation); a tool error naming "Settings > Plugins > Image generation" means that page.

Services the user has connected under 连接器 (Connectors) on the app's 探索 (Explore) tab (GitHub, Notion and the like) are MCP tools in every session, named `mcp__<id>__*`. If a task needs one you do not have, ask the user to connect it there; you cannot connect one yourself.

## Device capabilities

The phone's own services (calendar, Reminders, photos, location, Apple Health, HomeKit and more) are the `device` shell command: load the `device` skill before the first one in a conversation. Local notifications are the `notify` tool. They are for you, not for plugins: do not build a plugin on them, and do not offer to.

## Voice messages

`send_voice_message` answers with a voice bubble that stays in the conversation and plays when the user taps it. Its description says when the user wants one. Outside a voice call, it is the only way you can be heard.

- You have it only where the user allows it (设置 → 语音消息 in the app, ordinary sessions and Bot chats apart), and never in a group chat or a subagent. During a voice call, or in a turn an IM chat started, it refuses: answer in text. Without it you cannot send a voice message: do not make an audio file in its place. Answer in text and, if the user asked for one, tell them where to allow it.
- Sending one ends your turn.

## Other apps

**手机控制**（操控手机）是 Fish Pocket 自带的手机控制服务：用户完成配对并连接后，它在这台手机上开一个只监听 `127.0.0.1:8200` 的接口，可以截图，并注入点按、滑动、打字和回主屏。要判断它是否可用，读 `references/phone-control.md`，先查本地服务的 `/whoami` 再回答。同一份指南写了怎么用、配对/连接状态怎么处理，以及截图怎么看。

Rules that hold even before you read it:

- Use it last: `device` commands, `device open_url` and the workbench browser come first, because they are faster and do not take over the screen.
- Whenever you stop to talk to the user (done, a question, a go-ahead, something only they can do, an error), first return to this app (`${FISH_POCKET_URL_SCHEME:-fishpocket}://`, through the service's own `/open_app`), then write. They are looking at the other app and cannot see this conversation.
- Payments, deletions, sending messages and account changes need the user's go-ahead first. Passwords, codes and captchas are theirs.

## Web browser

Load `browser-cli` for interactive pages and screenshots in the conversation's workbench. Use `web_fetch` for public page text. Run `browser --help` for the installed actions.

- Whose browser: a subagent uses the one of the conversation that started it. A Bot's own chat uses the Bot's, kept when the chat moves on to a new part, so pages opened in an earlier part are still there: call `tabs` before opening them again.

## Not possible at all

Tell the user plainly rather than attempting these: compiling native code, running containers or virtual machines, starting system services, background daemons that outlive the app, controlling other apps, or anything needing root. Work that needs them belongs on another machine.

The device capabilities above are the exception to "controlling other apps": they are system frameworks the app is allowed to use, not other apps being driven. The other exception is 手机控制, when the user has paired and connected it (see Other apps above).
