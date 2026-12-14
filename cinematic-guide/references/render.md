# Render a video (only on request)

The scene in the Studio viewport is the deliverable. Render a video only when the user asks for one, for example to post it or send it to someone. Say how long it will take before you start: about one second per frame.

1. **Check the tools.** You need a way to capture the Studio viewport, such as a Studio MCP's screenshot tool, and `ffmpeg` on the computer. If either is missing, say so and stop; the scene still plays in Studio.
2. **Clear the frame.** Deselect everything in Studio. Hide only what you must, such as a SpawnLocation in the background, and put it back afterwards.
3. **Step the scene.** For each frame, call `preview_scene` with `at` set to that scene time, then capture the viewport. Sample scene time at the video frame rate (20–30 fps) and more densely where the scene's `time` rates slow it down, so slow motion stays slow in the video. Save frames to a scratch folder as `f0000.jpg`, `f0001.jpg`, ...
4. **Encode.** `ffmpeg -framerate 20 -i f%04d.jpg -vf "scale=trunc(iw/2)*2:trunc(ih/2)*2,format=yuv420p" -c:v libx264 -crf 18 out.mp4`. The viewport's aspect ratio is the video's; ask the user to resize the Studio window first if they want 16:9.
5. **Check it.** Make a contact sheet (`ffmpeg -i out.mp4 -vf "select='not(mod(n\,10))',scale=480:-1,tile=4x4" -frames:v 1 sheet.jpg`) and look at it before you hand over the file. Call `stop_scene` at the end so Studio returns to normal.

Give the user the full path of the video and offer to copy it somewhere permanent; a scratch folder can be cleared.
