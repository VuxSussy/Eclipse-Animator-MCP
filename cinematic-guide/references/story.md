# Story and dialogue scenes

## Name the change

Write what the viewer and each character know before the scene. Write what
each knows by the end. Pick whose view leads the scene. You can stay with
the listener while someone else speaks.

## Give each character a visible choice

For each character, write their objective, what they notice, what they
decide, and what they do where the viewer can see it.

Use a head or torso turn to show what they notice. Shift their weight,
change the distance between them, or give them a prop to handle. With R6,
you have no elbows or knees to bend. Use straight-arm silhouettes and turn
the torso and head to show the choice.

## Place the characters before you place the camera

Mark where both characters stand and enter. Mark the landmarks, the line
between the characters, and where the player ends up when control returns.
Start with one wide shot that shows both characters and the place. Add a
close-up or a reverse angle when it shows something the wide cannot.

Finish this sentence for every shot. “Look here, because...” A fixed
camera or a held shot can give the viewer time to read the action.

Cut when a new view adds information, emotion, or rhythm. Watch the same
beat with a hold and with a cut. Give the listener time to react. A planted
stance with the head turned toward the speaker can make stillness read
as listening.

## Leave room to read and to move

Show each subtitle for at least **1.5 s** or **0.06 s per character**,
whichever is longer. Keep heads, hands, and props above the bottom letterbox
bar where the captions sit.

End with a view that points where the player will go next. Blend back to
the player camera over about **0.5 s**. Test normal end, skip, and death.

## Eight-second example

The player wants to take the blue door and learns it is locked. The
shopkeeper knows the door is locked and sees the player reach for it.
The viewer learns the warning with the player, whose reaction leads the scene.

Set the counter beside the entrance, the blue door ahead, and the stairs
to its right. The shopkeeper sets down a ledger to warn the player. The
player pulls back and ends at the foot of the stairs, facing up.

Use **60 fps**, starting at **frame 0**. Times below are in seconds.

| Time | Player | NPC | Line | Camera/cut | Effects |
|---|---|---|---|---|---|
| 0.00–1.50 (0–90) | Enters and reaches for the blue door | Looks up from the ledger | — | Hold wide on both, the door, and the stairs | Letterbox in |
| 1.50–2.90 (90–174) | Stops with hand short of the handle | Sets down the ledger and turns toward the door | “The blue door is locked.” Show for 1.8 s | Hold wide so the warning and the stopped hand read together | Caption starts at 1.50 |
| 2.90–4.10 (174–246) | Pulls back the hand and turns toward the shopkeeper | Holds the player's gaze | First line clears at 3.30 | Cut closer to show the hand drop and the player's turn | — |
| 4.10–5.90 (246–354) | Follows the gesture with a head turn | Points up the stairs | “Take the stairs.” Show for 1.8 s | Cut behind the player to reveal where the gesture leads | Caption starts at 4.10 |
| 5.90–8.00 (354–480) | Steps to the foot of the stairs and faces up | Returns to the ledger | — | Hold on the stairs, then blend back to play | Letterbox out at handoff |

## Build it with MCP

Use `save_r6_animation` for R6 or `save_animation` for other rigs. Save
one clip per rig. Put a `Line` marker on the speaking rig at each line
start. Here the shopkeeper's markers go at frames **90** and **246**.

Build the camera in Eclipse or use `save_animation` to key an Eclipse
camera rig's `CamPart`. See the [README camera section](../../README.md#camera-moving-shots-on-an-eclipse-camera-rig).
For in-game playback, use [CutscenePlayer.luau](../../examples/CutscenePlayer.luau).
It reads markers from the first cast clip. If the player clip is first,
add timed `Line` events at **1.50 s** and **4.10 s** for the shopkeeper.

Directing approach adapted from the fwjelaa (FWJ STUDIOS) cutscene method.
