import { basename } from "node:path";

const portfolio = process.argv[2];
const output = process.argv[3];
const songs = await import(`${portfolio}/explorations/lyric-projector/song.ts`);

const entries = [
  { id: "phobie", song: songs.PHOBIE, theme: songs.NIGHT, holdLight: true },
  { id: "christmas", song: songs.BABY_PLEASE_COME_HOME, theme: songs.CHRISTMAS, holdLight: false },
  { id: "michael", song: songs.ME_AND_MRS_JONES, theme: songs.CALL_ME_IRRESPONSIBLE, holdLight: true },
  { id: "evangelion", song: songs.KOMM_SUSSER_TOD, theme: songs.END_OF_EVANGELION, holdLight: true },
];

const rgb = (text: string) => text.split(",").map(Number);

const library = entries.map(({ id, song, theme, holdLight }) => ({
  id,
  title: song.title,
  artist: song.artist,
  audio: decodeURIComponent(basename(song.src)),
  offsetMs: song.offsetMs,
  durationMs: song.durationMs,
  holdLight,
  theme: {
    flare: theme.palette.flare,
    tail: theme.palette.tail,
    base: theme.palette.base,
    paint: theme.palette.paint,
    ink: rgb(theme.ink.text),
    glow: rgb(theme.ink.glow),
  },
  lines: song.lines.map((line: [string, number, number][]) => line.map(([text, start, duration]) => ({ text, start, duration }))),
}));

await Bun.write(output, `${JSON.stringify(library, null, 2)}\n`);
for (const entry of library) console.log(entry.id, entry.lines.length, "lines", entry.audio);
