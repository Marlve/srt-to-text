# SRT to Text+

Turns subtitles in DaVinci Resolve into Text+ clips you can style and animate. One Lua file, made for the free version.

## Install

Download [`SRT to Text+.lua`](SRT%20to%20Text%2B.lua) and put it in this folder:

- **macOS:** `~/Library/Application Support/Blackmagic Design/DaVinci Resolve/Fusion/Scripts/Utility`
- **Windows:** `%APPDATA%\Blackmagic Design\DaVinci Resolve\Support\Fusion\Scripts\Utility`
- **Linux:** `~/.local/share/DaVinciResolve/Fusion/Scripts/Utility`

Restart Resolve if it was open.

## Use

1. Drag **Text+** onto the timeline, style it, then drag it into the Media Pool. This is the look every caption copies.
2. Run **Workspace > Scripts > SRT to Text+** and choose your `.srt`.

If the timeline already has a subtitle track, you can pick that instead of a file. It gets hidden afterwards so the captions don't show twice.

The captions go on a new video track on top.

## Options

- **Captions:** a subtitle track or an SRT file
- **Style:** any Text+ in your Media Pool
- **Letters:** as typed, UPPER or lower
- **Close gaps:** joins captions that are up to this many frames apart
- **One line:** removes line breaks
- **Trim end , .:** removes a comma or full stop at the end

Your choices are remembered for next time. SRT formatting such as `<i>` and `{\an8}` is always removed.

## Limits of the free version

Custom script windows and control from outside Resolve need Studio, so this uses Resolve's built-in dialog and file picker.

## If something is off

- **Nothing opens:** put the playhead over a video clip and run it again. **Workspace > Console** shows any error.
- **Clips are a frame or two short:** the Text+ style was made in a project with another frame rate. Make it again from this timeline.

## Tests

On macOS, using the Lua that comes with Resolve:

```sh
"/Applications/DaVinci Resolve/DaVinci Resolve.app/Contents/Libraries/Fusion/fuscript" -l lua tests/run.lua
```

Inspired by [PeeJ's Fusion Scripts](https://github.com/peej-ent/Fusion-Scripts).
