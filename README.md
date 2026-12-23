# Akvaryum

![A desktop aquarium. A hook catches the biggest orange fish, a dialog asks what to close, and the whole school turns into skeletons and floats up.](docs/demo.gif)

**An aquarium on your Mac desktop where every fish is a running program.**

Fast fish are using your CPU. Big fish are using your memory. The orange school is Chrome and its tabs.

*The recording uses demo mode, so these are made-up programs.*

> [!NOTE]
> **This project is finished and not maintained.** There will be no updates, fixes or support, and issues and pull requests will not be reviewed. You are welcome to fork it and do what you like with it.

## Install

You need macOS 14 or newer.

1. Download `Akvaryum.zip` from the [latest release](https://github.com/M1ralai/factivity/releases/latest) and unzip it.
2. Move `Akvaryum.app` to your Applications folder and open it.
3. macOS will block it the first time, because the app is not notarized by Apple. Go to **System Settings → Privacy & Security** and click **Open Anyway**.

There is no Dock icon: look for the tank on your desktop and the fish in the menu bar.

### Or build it yourself

With Xcode and Swift 6 installed, this builds the app and opens it:

```sh
git clone https://github.com/M1ralai/factivity.git && cd factivity && ./scripts/build.sh --run
```

To try it with made-up programs only:

```sh
open build/Akvaryum.app --args --demo --fishing
```

Quit a running copy first, or `open` will just switch to it.

## What you are looking at

| In the tank | On your Mac |
| --- | --- |
| Swimming speed | CPU use, measured every second |
| Fish size | Memory, in six sizes on a log scale |
| Color and species | The program's name, so it looks the same every time |
| A school behind a bigger fish | One app and its helper processes |
| A fish dropping into the water | A program that just started |
| A skeleton floating up | A program that just closed |
| Cloudier water, more bubbles | Higher total CPU use |
| A fish turning red | A likely culprit: it has kept a core busy for about 30 seconds, or is the biggest memory user during a memory problem |

Hover over a fish for its name, PID, CPU and memory. Hover anywhere in the tank for the totals.

The tank shows up to 12, 25 or 60 fish depending on its size, chosen by CPU and memory. It only reads your own processes and never asks for `sudo`.

### When memory runs low

![Murky water with a red label naming the app that uses the most memory](docs/swap.png)

If swap grows by more than 400 MB within a minute, or macOS reports critical memory pressure, the water turns murky and a label names the biggest memory user. Swap that is full but steady is normal on macOS, so it does not trigger the warning.

### Sizes

| Small | Large |
| --- | --- |
| <img src="docs/small.png" alt="Small square tank" height="260"> | <img src="docs/large.png" alt="Large wide tank" height="260"> |

## Living on your desktop

The tank stays on the desktop where you put it, behind your windows. It does not follow you to other spaces or appear over full-screen apps. Drag it to move it.

Right-click the tank, or click the fish in the menu bar:

| Menu item | What it does |
| --- | --- |
| Small / Medium / Large | Changes the size of the tank |
| Fishing | Lets you close programs by catching them |
| On the desktop, behind windows | The default |
| In front of windows | Keeps the tank above other windows on the same desktop |
| English / Türkçe | Changes the language; it starts in Turkish if your Mac is in Turkish, otherwise in English |
| Hide / Quit | Hides the tank or closes the app |

## Fishing

Akvaryum only watches until you turn fishing on, and fishing is off again every time you open the app. With it on, click a fish to catch it.

![Dialog asking whether to close Google Chrome, with buttons for this process only or the whole school](docs/catch.png)

If you caught the biggest fish of a school, you choose between closing only that process and the whole school. Nothing is closed until you choose.

If the program is still running five seconds later, you are asked separately before it is force-closed:

![Second dialog asking whether to force-close node](docs/force.png)

### What it will never catch

- Parts of macOS, including Finder, Dock, WindowServer, loginwindow and SystemUIServer
- Processes that belong to another user, and PIDs 0 and 1
- Akvaryum itself and every process above it
- Known terminal apps, such as Terminal, iTerm and Ghostty
- Anything it cannot identify

Right before each signal it checks the process's start time again. If the PID now belongs to a different program, it stops.

**Closing a program this way can lose unsaved work.**

## CPU use

Measured on an M2 with 8 GB of memory, as a share of one core at 30 FPS:

| Tank | CPU |
| --- | --- |
| Small | 5–6% |
| Medium or large | about 11% |
| Not visible | about 0%: drawing and measuring stop |

## Known limits

- macOS only. It has been run only on macOS 27 with Apple silicon. The download also contains an Intel version, which is untested.
- It does not start at login.

## Development

```sh
swift test
```

The simulation runs without a screen, and every fishing safety rule has a test. Tests only close processes they started themselves.

| Folder | Contents |
| --- | --- |
| `Sources/AquariumCore` | Simulation, fish selection, problem detection, demo data |
| `Sources/ProcessReader` | Reading processes, memory and swap |
| `Sources/Fishing` | Protection rules, signals, confirmation steps |
| `Sources/Akvaryum` | Window, drawing, menus |

`./scripts/media.sh` rebuilds the images on this page from demo mode. It needs `ffmpeg`.

## License and credits

The code is under the [MIT License](LICENSE).

Fish, plants, rocks and bubbles are from [Kenney's Fish Pack](https://opengameart.org/content/fish-pack-0), released under CC0.
