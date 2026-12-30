# SRT to Text+

Turns subtitles in DaVinci Resolve into Text+ clips you can style and animate. One Lua file, made for the free version.

## Install

Download [`SRT to Text+.lua`](SRT%20to%20Text%2B.lua) and put it in this folder:

- **macOS:** `~/Library/Application Support/Blackmagic Design/DaVinci Resolve/Fusion/Scripts/Utility`
- **Windows:** `%APPDATA%\Blackmagic Design\DaVinci Resolve\Support\Fusion\Scripts\Utility`
- **Linux:** `~/.local/share/DaVinciResolve/Fusion/Scripts/Utility`

Restart Resolve if it was open.

## Use

1. Drag your `.srt` into the Media Pool, then onto the timeline.
2. Drag **Text+** onto the timeline, style it, then drag it into the Media Pool. This is the look every caption copies.
3. Run **Workspace > Scripts > SRT to Text+**.

The captions go on a new video track on top. Your other tracks stay as they are, except that the subtitle track is hidden if you leave that option on.

## Options

- Pick the subtitle track and the Text+ style from a list
- UPPERCASE or lowercase
- Close small gaps between captions, up to a number of frames you choose
- Put each caption on one line
- Remove commas and full stops at the end
- Hide the subtitle track when done

SRT formatting such as `<i>` and `{\an8}` is always removed.

## Limits of the free version

- Since Resolve 21.1, scripts in the free version cannot read files, so this one reads the subtitles from the timeline and not from the `.srt` itself.
- Custom script windows and control from outside Resolve need Studio, so this uses Resolve's simple built-in dialog.

## If something is off

- **Nothing opens:** put the playhead over a video clip and run it again. **Workspace > Console** shows any error.
- **Clips are a frame or two short:** the Text+ style was made in a project with another frame rate. Make it again from this timeline.

## Tests

On macOS, using the Lua that comes with Resolve:

```sh
"/Applications/DaVinci Resolve/DaVinci Resolve.app/Contents/Libraries/Fusion/fuscript" -l lua tests/run.lua
```

Inspired by [PeeJ's Fusion Scripts](https://github.com/peej-ent/Fusion-Scripts).
