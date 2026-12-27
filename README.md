<img src="assets/icon.png" width="72" height="72" alt="Devports logo">

# Devports

**[Download for Mac](https://devports.anikt.com/download)** · [Website and live demo](https://devports.anikt.com) · Free, MIT licensed

A lightweight, native macOS menu bar app that shows which AI coding agents need you, what is running on every dev port, and which git worktrees are eating your disk.

<p>
  <img src="assets/screenshot-agents.jpg" width="400" alt="Agents tab listing coding agent sessions by project and status">
  <img src="assets/screenshot-ports.jpg" width="400" alt="Projects tab listing running dev servers with their port, branch and memory">
</p>

## Install

Download the [.dmg](https://devports.anikt.com/download), open it, and drag Devports to Applications. It's notarized by Apple and updates itself. Requires macOS 14 or newer, on Apple Silicon or Intel.

## Features

- **AI agents:** Claude Code sessions grouped by project and shown as waiting, working, or idle, with a menu bar count and optional notifications when one needs you. Codex and OpenCode sessions are listed as running.
- **Disk cleanup:** Measures build caches (`node_modules`, `.next`, `Pods`, DerivedData…) per worktree, moves them to the Trash, and removes clean worktrees.
- **Per-project & worktree grouping:** Automatically maps listening dev servers to their git repo, branch, and multi-repo worktree workspace (`FE`, `BE`, `APP` badges).
- **Docker & dev services:** Lists running Docker containers with published ports, Compose project metadata, and deduplicates OrbStack/Docker host proxy ports.
- **Live memory graph & top consumers:** Real-time Swift Charts sparkline tracking Apps vs. Services memory + CPU, plus proportional top-consumer bars.
- **Quick actions & Launch at Login:** Click any port to open/copy `http://localhost:<port>`, reveal project folders in Finder, stop/force-kill (`⌥`-click) processes, restart/stop Docker containers, and toggle Launch at Login.

## What it sends

- **An install count, once.** On first launch the app sends one empty request to `devports.anikt.com`, which adds 1 to a [public total](https://devports.anikt.com/api/installs). It contains no identifier and nothing about you or your Mac. The code is in [`InstallCounter.swift`](Sources/Devport/Services/InstallCounter.swift) and [`worker/index.js`](worker/index.js).
- **Update checks**, using [Sparkle](https://sparkle-project.org).

Nothing else leaves your Mac. To turn the count off, run this before the first launch:

```bash
defaults write dev.aniket.devports skipInstallCount -bool true
```

## Build from source

Needs Xcode 16 or newer.

```bash
./scripts/bundle.sh --install   # replaces /Applications/Devports.app
open /Applications/Devports.app
```

Run the tests:

```bash
swift test
node --test worker/index.test.mjs
```

| Folder | What's in it |
| --- | --- |
| `Sources/Devport` | The app |
| `site` | The website |
| `worker` | The install counter, on Cloudflare Workers |
| `scripts` | Building, releasing, and deploying |

## Contributing

Bug reports and pull requests are welcome. For a larger change, open an issue first so we can agree on the approach.

## License

[MIT](LICENSE)
