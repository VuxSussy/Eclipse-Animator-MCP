# Camera workflow in Eclipse Animator

1. Open the animation project and confirm its FPS. Decide which landmark stays visible during the shot, such as the face, a hand, or the point of contact.
2. Use Eclipse's Live Camera Previewer for composition. The creator's tutorial demonstrates opening camera view at 3:12 and displaying the grid at 3:18. At 3:30 it demonstrates adjusting FOV. Follow the selection and viewport focus shown in the video. The FOV action shares a key with object rotation in a different context.
3. Establish a still composition before adding camera movement. Test a short camera move at constant FOV. Test FOV separately at a fixed viewpoint if you want to compare the perspective changes.
4. For a moving shot, place the start and end using the camera workflow shown in the installed version. Add an intermediate key if a particular beat needs a different view. Inspect the midpoint, the most extended character pose, and the frame on either side of each cut. Play at normal speed to catch distracting acceleration.
5. Save and reopen the editable project to confirm the camera work persists. If the shot must run in a place or another application, inspect the actual export and test it in that destination. Eclipse lists a Module Exporter for animations and cutscenes. Check whether the chosen export preserves camera transforms, FOV, cuts, and timing for this project before building around its output.

A pose shown by MCP `preview_animation` can help locate the right beat before composing the Eclipse view. An editor reference video is useful for comparison. Verify publication or recording using the actual output workflow.

[Eclipse Animator on Roblox Creator Store](https://create.roblox.com/store/asset/86116556258301/Eclipse) · [Creator camera-view chapter](https://www.youtube.com/watch?v=kBKwmw2hcSk&t=192s) · [Creator FOV chapter](https://www.youtube.com/watch?v=kBKwmw2hcSk&t=210s)
