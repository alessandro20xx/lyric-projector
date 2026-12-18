<div align="center">
  <img src="docs/icon.png" width="180" alt="Lyric Projector app icon: a white music note throwing a light streak">
  <h1>Lyric Projector</h1>
  <p>A Metal lyric visualizer that shines light through each word as it's sung.</p>
</div>

![Lyric Projector playing phobie d’impulsion by glaive](docs/screenshot.png)

A native macOS version of the [Lyric Projector exploration](https://www.ales.lat/explorations/lyric-projector) from my site. The lyrics sit on a tilted plane, and a projector off in the bottom-left corner shines light through each word as it's sung.

The light is the web version's shaders brought over to Metal: a mask of the lyrics, a rim light around each letter, a blur on that rim, and a composite that marches every ray 48 steps toward the light and paints the streaks.

It's still pretty rough, more of a testing platform and visualizer than a finished app. If you know your way around Metal, I'd love to hear your thoughts. Feel free to open an issue or reach out at [hi@ales.lat](mailto:hi@ales.lat).

## Running it

You'll need macOS 26 or later, since the controls use Liquid Glass. The project is generated with [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```sh
xcodegen generate
open LyricProjector.xcodeproj
```

If you'd rather stay in the terminal:

```sh
xcodebuild -project LyricProjector.xcodeproj -scheme LyricProjector -derivedDataPath build build
open "build/Build/Products/Debug/Lyric Projector.app"
```

The shaders in `LyricProjector/Resources/Shaders/Projector.metal` compile when the app launches, so you don't need the Metal toolchain installed.

## Keys

| Key | Action |
| --- | --- |
| Space | Play / pause |
| M | Mute |
| ← / → | Back / forward 5 seconds |
| ↑ / ↓ | Previous / next song |
| ⌘1 – ⌘9 | Pick one of the first nine songs |
| T | Show the controls panel |
| ⌃⌘F | Full screen |

The controls fade out after a couple of seconds without any input, and moving your mouse around the scene moves the light.

## Adding songs

The app doesn't come with any songs, so you'll need to bring your own. Everything stays on your machine.

Each song is an audio file and a TTML file with the same name, dropped into the `Songs/` folder at the root of the repo. Cover art is optional, but it's worth adding, since the light and the background pull their colors from it.

```
Songs/
├── Artist - Title.mp3     the audio
├── Artist - Title.ttml    the timed lyrics
└── Artist - Title.jpg     optional cover art
```

- **Audio:** `.mp3`, `.m4a`, `.aac`, `.wav`, `.aiff`, `.flac` or `.caf`
- **Lyrics:** a `.ttml` file, in the format below
- **Cover art:** `.jpg`, `.png` or `.heic`. Without one, the song falls back to the default night palette.

Name your files `Artist - Title` and the app picks up the artist and title from there. If there's no ` - ` in the name, the whole thing is used as the title.

Songs get copied into the app when it builds, so you'll need to build again after adding or changing one. Everything in `Songs/` is ignored by git, so you won't accidentally commit your music.

### The TTML format

TTML is the XML format behind the word-by-word lyrics in Apple Music. The app only needs a small part of it: each `<p>` is a line, and each `<span>` is a word.

```xml
<?xml version="1.0" encoding="UTF-8"?>
<tt xmlns="http://www.w3.org/ns/ttml" xmlns:ttm="http://www.w3.org/ns/ttml#metadata" xml:lang="en">
  <head>
    <metadata>
      <ttm:title>Song Title</ttm:title>
    </metadata>
  </head>
  <body>
    <div>
      <p begin="0:12.400" end="0:15.100">
        <span begin="0:12.400" end="0:12.700">Bite</span>
        <span begin="0:12.700" end="0:12.900">my</span>
        <span begin="0:12.900" end="0:13.300">ton</span><span begin="0:13.300" end="0:13.600">gue</span>
      </p>
    </div>
  </body>
</tt>
```

A few things worth knowing:

- **Times** count from the start of the audio file, and most formats work: `0:12.400`, `00:00:12.400`, `12.4`, `12.4s` or `12400ms`.
- **Syllables:** spans with no space between them (like `ton` and `gue` above) are treated as one word, so `tongue` lights up from the start of its first syllable to the end of its last.
- **Line timing only:** if you only have timing for each line, that works too. The app spreads the line's time across its words, so the light just won't be quite as precise.
- **Skipped:** background vocals (`ttm:role="x-bg"`), translations (`x-translation`) and romanizations (`x-roman`).
- **Title:** `<ttm:title>` is optional. If it's there, it replaces the title from the file name.

## FAQ

### My song isn't showing up

Double check that the audio and TTML files have the exact same name, that the TTML is valid XML with at least one timed line, and that you built the app again after adding them. Songs only get picked up at build time.

### Can it play from Apple Music or Spotify?

No, it only plays local files from the `Songs/` folder. Streaming services don't give you access to the raw audio or the timed lyrics, which the projector needs to line the light up with each word.

### Does it work with LRC or other lyric formats?

Not right now, it only reads TTML. If your lyrics only have line timing, you can still put them in a TTML file and the app will spread each line's time across its words.

### Why does every song have a different color?

The light and the background take their colors from the song's cover art. Without cover art, a song uses the default night palette, the same one from the web version.

### Why does it need macOS 26?

The controls use Liquid Glass, which only exists on macOS 26 and later.

### Is there a web version?

Yes, the original lives on my site as an [exploration](https://www.ales.lat/explorations/lyric-projector). It runs on WebGPU with Vercel's vgpu, and you can toggle each layer of the effect on and off to see how it all comes together.

### Can I contribute?

Definitely. Issues and pull requests are welcome, especially from anyone who knows Metal well. I'm still working to perfect it, so any tips help.
