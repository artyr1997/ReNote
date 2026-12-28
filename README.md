<div align="center">
  <img src="docs/icon.png" width="96" alt="re: note: 気" />
  <h1>re: note</h1>
  <p><em>Thoughts, in four rooms</em></p>
  <p>Just notes, in four quiet rooms.</p>
  <p><a href="https://getrespace.app/download/ReSpace.dmg">Download for Mac</a> · <a href="https://getrespace.app">getrespace.app</a> · <a href="https://ko-fi.com/artursavytskyi">Support</a></p>
</div>

**re: note** keeps notes in four rooms: Feel, Body, Mind and Soul. Write, mark what matters, keep favourites close, and find anything again. Everything stays on this Mac.

<p align="center">
  <a href="https://getrespace.app">
    <img src="docs/hero.jpg" alt="re: note: a note in the Feel room, a passage marked and a drawing between the words" width="860">
  </a>
</p>

<details>
  <summary>📸 More pictures</summary>

| The four rooms | Writing |
| --- | --- |
| ![The four rooms: Feel, Body, Mind and Soul](docs/home.jpg) | ![A note being written](docs/writing.jpg) |

</details>

## What it does

- **Four spaces**: Feel, Body, Mind and Soul: four rooms for notes, each the app's page (F, B, M, S).
- **Notes as tabs**: The favourites down the left edge, the space's other notes down the right, a dash each; ⇧↑ / ⇧↓ goes through them.
- **New notes**: NOVA (⌘T or N) writes one right in the space shown.
- **Favourites**: FAVO (⇧⌘D) keeps a note down the left edge, wherever you are.
- **Full**: FULL (⇧⌘F) lays the note's text over the whole window; Esc brings the rest back.
- **The list away**: ⌘H leaves the note alone: its title on top, its space's name at the foot.
- **Highlights**: A passage marked with ⌘B.
- **Search**: In the header, through every space's notes at once (/ or ⌘F).
- **Private**: The notes stay on this Mac, nowhere else.

## Part of re: space

re: note is one of five quiet apps for the Mac. Each is fine alone; all five together make one quiet desk.

| | App | |
| :---: | :--- | :--- |
| <img src="https://raw.githubusercontent.com/artyr1997/ReDesk/main/docs/icon.png" width="32" alt="ゑ"> | [**re: desk**](https://github.com/artyr1997/ReDesk) | the desk they live on |
| <img src="https://raw.githubusercontent.com/artyr1997/ReFile/main/docs/icon.png" width="32" alt="土"> | [**re: file**](https://github.com/artyr1997/ReFile) | files, and what is in them |
| <img src="https://raw.githubusercontent.com/artyr1997/ReSurf/main/docs/icon.png" width="32" alt="水"> | [**re: surf**](https://github.com/artyr1997/ReSurf) | a browser that stays out of the way |
| <img src="https://raw.githubusercontent.com/artyr1997/ReTerm/main/docs/icon.png" width="32" alt="火"> | [**re: term**](https://github.com/artyr1997/ReTerm) | a terminal that reads like a conversation |
| <img src="https://raw.githubusercontent.com/artyr1997/ReNote/main/docs/icon.png" width="32" alt="気"> | [**re: note**](https://github.com/artyr1997/ReNote) *(this one)* | notes, in four quiet rooms |

## Install

Download **[ReSpace.dmg](https://getrespace.app/download/ReSpace.dmg)** from [getrespace.app](https://getrespace.app): all five apps, signed and notarized by Apple, so they open without a warning. Open it and drag each app into **Applications**.

Native Swift and AppKit. Runs on **macOS 13 Ventura or later**, on Apple silicon and Intel (one universal app).

## Keys

**Notes**

| Key | Does |
| :--- | :--- |
| ⌘N | new window |
| ⌘T or N | new note in the space |
| ⇧⌘D | favourite |
| ⇧⌘F | full |
| ⌘H | the notes list away / back |
| ⇧⌘I | info |
| ⇧↑ / ⇧↓ or ⌃Tab | the note before / next |
| ⇧← / ⇧→ | the favourites / the other notes |
| ⇧⌘↑ / ⇧⌘↓ | move the note up / down its column |
| ↑ / ↓ | through the list |
| ← / → | another space |
| F / B / M / S | Feel / Body / Mind / Soul |
| E / ↩ | edit |
| / or ⌘F | search |
| ⇧⌘⌫ or ⌫ | delete |

**A note**

| Key | Does |
| :--- | :--- |
| ⌘S | save |
| Esc | out of full, out of the writing |
| ⌘B | highlight |
| ⇧⌘↑ / ⇧⌘↓ | move the paragraph |
| ⌘Z | undo |
| ⇧⌘Z or ⌃Y | redo |

With [re: desk](https://github.com/artyr1997/ReDesk) running, every key here can be set to your own in its keys sheet (⌘/).

## Build from source

With Xcode's command-line tools (Swift 5.9 or later) on macOS 13 or later:

```bash
./build.sh             # build/ReNote.app, universal (arm64 + x86_64)
./build.sh --install   # and into Applications
```

`build/ReNote.app/Contents/MacOS/ReNote --render <folder>` draws its views into pictures, from made-up data.

How it is made, in detail: [docs/DETAILS.md](docs/DETAILS.md).

## Support

re: space is made by one person, slowly and with care. If it makes your days a little calmer, you can [buy me a coffee on Ko-fi](https://ko-fi.com/artursavytskyi).

## License

[MIT](LICENSE) © 2026 Artur Savytskyi. Security reports: see [SECURITY.md](SECURITY.md).
