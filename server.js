#!/usr/bin/env node
// Eclipse Animator MCP: stdio MCP server + a localhost bridge the Studio plugin long-polls.
import { McpServer } from '@modelcontextprotocol/sdk/server/mcp.js'
import { StdioServerTransport } from '@modelcontextprotocol/sdk/server/stdio.js'
import { z } from 'zod'
import { execFile } from 'node:child_process'
import { promisify } from 'node:util'
import { fileURLToPath } from 'node:url'
import fs from 'node:fs'
import os from 'node:os'
import path from 'node:path'
import { enhance } from './enhance.js'
import { createStudioBridge } from './studio-bridge.js'

const PORT = Number(process.env.ECLIPSE_MCP_PORT) || 44755
const call = await createStudioBridge(PORT)
const reply = value => ({ content: [{ type: 'text', text: JSON.stringify(value, null, 1) }] })
const text = (tool, seconds) => async (args, { signal }) => reply(await call(tool, args, seconds, signal))

const studio = z.string().min(1).optional().describe('Studio session ID from list_studio_sessions. Required if more than one window is connected.')
const overwrite = z.boolean().optional().describe('Allow replacing an existing clip in AnimSaves. Default false.')
const draft = z.boolean().optional().describe('Keep an in-memory draft for preview and save_animation_draft. Default false.')

const pose = z.object({
  pos: z.array(z.number()).length(3).optional().describe('Offset in studs from the joint rest pose. Default [0,0,0].'),
  rot: z.array(z.number()).length(3).optional().describe('Rotation in degrees, XYZ order (CFrame.Angles). Default [0,0,0].'),
  easing: z.enum(['Linear', 'Constant', 'Elastic', 'Cubic', 'Bounce', 'CubicV2']).optional().describe('Default Linear.'),
  direction: z.enum(['In', 'Out', 'InOut']).optional().describe('Default In.'),
  weight: z.number().min(0).max(1).optional().describe('Pose blend weight. Default 1.'),
})
const animation = {
  loop: z.boolean().optional(),
  priority: z.enum(['Core', 'Idle', 'Movement', 'Action', 'Action2', 'Action3', 'Action4']).optional().describe('Default Action.'),
  keyframes: z.array(z.object({
    time: z.number().min(0).describe('Seconds.'),
    name: z.string().optional().describe('Original keyframe name, when present.'),
    markers: z.array(z.object({ name: z.string(), value: z.string().optional() })).optional(),
    poses: z.record(z.string(), pose).describe('Keyed by part or bone name from list_rigs (e.g. "Head", "RightUpperArm", "Wing1_L"). Unlisted parts are not keyed at this time.'),
  })).min(1),
}
const rig = z.string().describe('Rig ID or full name from list_rigs (e.g. "Workspace.Rig"). A short name must be unique.')
const rigId = z.string().min(1).optional().describe('Rig ID from list_rigs. Takes priority over rig.')
const reduction = {
  rotation_error: z.number().min(0.1).max(15).optional().describe('Rotation tolerance in degrees. Default 2.'),
  position_error: z.number().min(0.001).max(0.5).optional().describe('Translation tolerance in studs. Default 0.025.'),
}

const here = path.dirname(fileURLToPath(import.meta.url))
const run = promisify(execFile)

async function videoFrames(file, fps, start, end, signal) {
  file = path.resolve(file.replace(/^~(?=\/|$)/, os.homedir()))
  if (!fs.existsSync(file)) throw new Error(`Video not found: ${file}`)
  let out
  try {
    out = await run('uv', ['run', '--quiet', '--with', 'mediapipe', 'python', '-I', path.join(here, 'video_pose.py'), file,
      '--fps', String(fps), '--start', String(start), '--end', String(end)], { maxBuffer: 1 << 28, signal })
  } catch (e) {
    signal?.throwIfAborted()
    if (e.code === 'ENOENT') throw new Error('Video import needs "uv" (https://docs.astral.sh/uv/) and ffmpeg. Run the installer again or install them.')
    throw new Error(`Could not read the video: ${e.stderr?.split('\n').filter(l => !/^[WI]\d{4}/.test(l)).join('\n').trim() || e.message}`)
  }
  const { frames, total } = JSON.parse(out.stdout)
  if (frames.length < 2) throw new Error(`No person found in the video (${total} frames checked). Use a clip where one whole body is clearly visible.`)
  // centered 5-frame moving average: pose detection jitters frame to frame
  return frames.map((f, i) => {
    const near = frames.slice(Math.max(0, i - 2), i + 3)
    const p = {}
    for (const n of Object.keys(f.p)) p[n] = [0, 1, 2].map(k => near.reduce((s, g) => s + g.p[n][k], 0) / near.length)
    return { t: Math.round((f.t - frames[0].t) * 1e4) / 1e4, p }
  })
}

async function findPack(pack, signal) {
  const id = String(pack).match(/^\s*(\d+)\s*$|roblox\.com\/(?:[a-z-]+\/)?(?:bundles|catalog)\/(\d+)/i)
  if (id) return Number(id[1] ?? id[2])
  for (const creator of ['&CreatorName=Roblox', '']) {
    const res = await fetch(`https://catalog.roblox.com/v1/search/items/details?Category=12&Subcategory=38&Limit=10&Keyword=${encodeURIComponent(pack)}${creator}`, { signal })
    const hit = res.ok && (await res.json()).data?.[0]
    if (hit) return hit.id
  }
  throw new Error(`No animation pack found for "${pack}". Try the number in the pack's roblox.com/bundles/<id> link.`)
}

const { version } = JSON.parse(fs.readFileSync(path.join(here, 'package.json'), 'utf8'))
const server = new McpServer({ name: 'eclipse-animator', title: 'Eclipse Animator', version }, {
  instructions: `Eclipse Animator MCP makes Roblox animations in the open Roblox Studio place. Many users do not code: talk simply, avoid jargon, and do the steps for them.
- Start with list_rigs to find the rig and its animatable parts.
- After creating or changing an animation, call preview_animation so the user sees it move in the viewport, then ask if they want changes.
- Animations are saved in the rig's AnimSaves folder; the user opens them in Eclipse Animator to polish. Use overwrite only when asked to replace an existing clip. If multiple Studio windows are connected, call list_studio_sessions and pass the selected studio ID to each tool.
- To compare edits before saving, build with draft:true, preview by draft_id, and save with save_animation_draft. Preview the saved original by name.
- For hand-authored moves, place keys at pose changes and timing beats. For densely sampled clips, use optimize_animation to make a previewable reduced copy or set optimize:{} when saving sampled poses.
- Pose rot is in degrees around the joint's own axes, which differ between rigs: read an existing animation with get_animation to learn them, and check with preview_animation.
- Bone rigs (list_rigs shows bones, e.g. a phoenix or dragon): key bones by name like parts. A bone's rot and pos are in its own axes, often nothing like the world's: read an existing animation with get_animation first, and preview before building a whole clip.
- For camera framing, FOV, moving shots, or cutscenes, start with camera_guide. Use it alongside rig tools when timing a shot to an existing clip. Camera tracks are edited in Eclipse Animator.
- For effects, start with vfx_guide. Use list_vfx to find effects, add_vfx_cues to time them to a clip, and preview_animation to see them.
- For fight scenes or dramatic action cinematics, start with cinematic_guide.
- R6 rigs (list_rigs shows r6: true): use the R6 kit. Read r6_guide (overview, then posing) once per task. Reference first: study_animation on a similar existing animation before posing. Author with save_r6_animation (named angles + short slides, smooth weighted timing) and fix its audit notes until clean. Ready combat/movement clips: import_r6_kit. An R6 animation that looks stiff or floaty: smooth_r6_animation.`,
})

server.registerTool('list_studio_sessions', {
  title: 'List Studio windows',
  annotations: { readOnlyHint: true, openWorldHint: false },
  description: 'List connected Studio windows, their place names, and the studio IDs used to target them.',
  inputSchema: {},
}, text('$sessions'))
server.registerTool('list_rigs', {
  title: 'List rigs',
  annotations: { readOnlyHint: true, openWorldHint: false },
  description: 'List animatable rigs in Workspace: their animatable parts, their bones (skinned creatures: wings, tails, spines; parents first) and their animations (AnimSaves, which Eclipse Animator lists and opens, plus any kept directly in the model).',
  inputSchema: { studio },
}, text('list_rigs'))
server.registerTool('list_vfx', {
  title: 'Find effects',
  annotations: { readOnlyHint: true, openWorldHint: false },
  description: 'Find effects in the open place. Returns their paths, emitter settings, and where they sit on a rig.',
  inputSchema: { studio, rig: rig.optional(), rig_id: rigId, root: z.string().min(1).optional().describe('Scan only this instance path.') },
}, text('list_vfx'))
server.registerTool('add_vfx_cues', {
  title: 'Add effects to an animation',
  annotations: { destructiveHint: true, idempotentHint: false, openWorldHint: false },
  description: 'Attach effects to a rig and time them to a saved clip. Use draft:true to preview before saving.',
  inputSchema: z.object({
    studio, rig: rig.optional(), rig_id: rigId, name: z.string().min(1), draft,
    replace: z.boolean().optional().describe('Replace cues with the same label. Default true.'),
    cues: z.array(z.object({
      effect: z.string().min(1).describe('Source path from list_vfx.'),
      part: z.string().min(1).describe('Part or bone name, or its full path.'),
      time: z.number().min(0).optional().describe('Seconds into the clip.'),
      marker: z.string().min(1).optional().describe('Use every time this marker or named keyframe appears.'),
      offset: z.object({
        pos: z.array(z.number()).length(3).optional().describe('XYZ position in studs on the part or bone.'),
        rot: z.array(z.number()).length(3).optional().describe('XYZ rotation in degrees.'),
      }).optional(),
      emit_count: z.number().int().min(0).optional().describe('Particles per burst.'),
      emit_delay: z.number().min(0).optional().describe('Seconds to wait after the cue.'),
      emit_duration: z.number().min(0).optional().describe('Seconds to keep the effect on.'),
      label: z.string().trim().min(1).max(100).optional().describe('Cue name. Defaults to the effect name.'),
    }).refine(cue => (cue.time === undefined) !== (cue.marker === undefined), 'Give each cue either time or marker.')).min(1).max(100),
  }).refine(args => Boolean(args.rig || args.rig_id), 'Provide rig or rig_id.'),
}, text('add_vfx_cues'))
server.registerTool('get_animation', {
  title: 'Read animation',
  annotations: { readOnlyHint: true, openWorldHint: false },
  description: 'Read a saved animation as JSON keyframes, including VFX cue labels and times. Poses no joint drives (e.g. an imported armature root) are left out and named in ignored.',
  inputSchema: { studio, rig, name: z.string() },
}, text('get_animation'))
server.registerTool('save_animation', {
  title: 'Save animation',
  annotations: { destructiveHint: true, idempotentHint: true, openWorldHint: false },
  description: 'Save keyframes to AnimSaves or create an in-memory draft for preview. Existing clips require overwrite:true.',
  inputSchema: {
    studio, rig, name: z.string().min(1), overwrite, draft, ...animation,
    optimize: z.object(reduction).optional().describe('Thin sampled linear motion. Omit for directly authored key poses.'),
  },
}, text('save_animation'))
server.registerTool('optimize_animation', {
  title: 'Optimize animation keyframes',
  annotations: { destructiveHint: true, idempotentHint: false, openWorldHint: false },
  description: 'Reduce dense, linearly sampled motion per joint. Keeps timing, marker frames, named keyframes and eased segments. Returns before/after counts. Save a new copy or use draft:true to preview first.',
  inputSchema: {
    studio, rig, name: z.string().min(1), new_name: z.string().min(1).optional().describe('Default "<name> Optimized".'),
    overwrite, draft, ...reduction,
  },
}, text('optimize_animation', 60))
const draftId = z.string().min(1).describe('Draft ID returned by a builder with draft:true.')
server.registerTool('save_animation_draft', {
  title: 'Save animation draft',
  annotations: { destructiveHint: true, idempotentHint: false, openWorldHint: false },
  description: 'Save a draft. An effects draft updates its original clip. Give a different name to save a copy.',
  inputSchema: { studio, rig, draft_id: draftId, name: z.string().min(1).optional(), overwrite },
}, text('save_animation_draft'))
server.registerTool('preview_animation', {
  title: 'Preview animation',
  annotations: { destructiveHint: false, idempotentHint: false, openWorldHint: false },
  description: 'Play a saved clip or draft with its effects in the Studio viewport, then restore the rig pose.',
  inputSchema: z.object({
    studio, rig, name: z.string().min(1).optional(), draft_id: draftId.optional(),
    seconds: z.number().min(1).max(60).optional().describe('Seconds to play or hold. Default 6.'),
    at: z.number().min(0).optional().describe('Hold the pose at this time in seconds.'),
    vfx: z.boolean().optional().describe('Show effects. Default true.'),
  }).refine(args => Boolean(args.name) !== Boolean(args.draft_id), 'Provide either name or draft_id.'),
}, text('preview_animation', 75))
server.registerTool('enhance_animation', {
  title: 'Enhance animation',
  annotations: { destructiveHint: true, idempotentHint: true, openWorldHint: false },
  description: 'Make an animation feel more alive: bigger poses, smooth easing, overshoot-and-settle on big moves, seamless loop. Saves the result as a new animation. For R6 rigs prefer smooth_r6_animation, which follows the R6 kit\'s timing.',
  inputSchema: {
    studio, rig, name: z.string().describe('Animation to enhance.'), overwrite, draft,
    new_name: z.string().optional().describe('Default "<name> Enhanced".'),
    exaggerate: z.number().min(0.5).max(2).optional().describe('Pose strength. 1 = unchanged, default 1.15.'),
    ease: z.boolean().optional().describe('Turn linear moves into smooth ease-in-out. Default true.'),
    overshoot: z.number().min(0).max(0.5).optional().describe('How far big moves swing past their target before settling. Default 0.15.'),
    speed: z.number().min(0.25).max(4).optional().describe('Playback speed. Default 1.'),
    fix_loop: z.boolean().optional().describe('For looping animations, make every animated part end where it starts. Default true.'),
  },
}, async ({ studio, rig, name, new_name, overwrite, draft, fix_loop, ...options }, { signal }) => {
  studio = await call('$select', { studio }, 30, signal)
  const anim = await call('get_animation', { studio, rig, name }, 30, signal)
  const { rig_id, keyframes, loop, priority } = enhance(anim, { ...options, fixLoop: fix_loop })
  return reply(await call('save_animation', {
    studio, rig: rig_id ?? rig, name: new_name || name + ' Enhanced', overwrite, draft, keyframes, loop, priority,
  }, 30, signal))
})
server.registerTool('import_animation_pack', {
  title: 'Import animation pack',
  annotations: { destructiveHint: true, idempotentHint: true, openWorldHint: true },
  description: 'Copy a Roblox animation pack (idle, walk, run, jump...) or a single animation onto the rig, adapting it when the rig is a different body type (e.g. an R15 pack onto an R6 rig). Saves each animation into AnimSaves.',
  inputSchema: { studio, rig, overwrite, pack: z.string().describe('Pack name (e.g. "Ninja", "Stylish", "Robot"), a roblox.com/bundles link, a bundle ID, or an animation asset ID.') },
}, async ({ studio, rig, pack, overwrite }, { signal }) => {
  studio = await call('$select', { studio }, 30, signal)
  return reply(await call('import_pack', { studio, rig, overwrite, id: await findPack(pack, signal) }, 300, signal))
})
server.registerTool('video_to_animation', {
  title: 'Animation from video',
  annotations: { destructiveHint: true, idempotentHint: true, openWorldHint: false },
  description: 'Turn a video of a person moving into an animation on the rig (body tracking with MediaPipe). Best with one person, whole body visible, steady camera, a few seconds long.',
  inputSchema: {
    studio, rig, overwrite, video_path: z.string().describe('Path to a video file on this computer (mp4, mov...).'),
    name: z.string().min(1),
    loop: z.boolean().optional(),
    fps: z.number().min(5).max(60).optional().describe('Keyframes per second. Default 30.'),
    start: z.number().min(0).optional().describe('Start time in seconds. Default 0.'),
    end: z.number().min(0).optional().describe('End time in seconds. Default: end of video.'),
    optimize: z.boolean().optional().describe('Reduce redundant sampled keys. Default true.'),
  },
}, async ({ studio, rig, overwrite, video_path, name, loop, fps = 30, start = 0, end = 0, optimize }, { signal }) => {
  if (end && end <= start) throw new Error('End time must be later than start time.')
  studio = await call('$select', { studio }, 30, signal)
  const frames = await videoFrames(video_path, fps, start, end, signal)
  return reply(await call('retarget', { studio, rig, overwrite, name, loop, frames, optimize }, 120, signal))
})

// R6 kit (github.com/VuxSussy/ultimate-r6-animation-design, vendored in plugin/R6 and r6-guide)
const KIT = ["Stance","Jab","Cross","Hook","Uppercut","Kick","DashForward","DashBack","DashLeft","DashRight","Block","HitLight","HitHeavy","Idle","Walk","Run","Climb","Jump","Fall","Land","LandShort","LandLong","WallRunRight","WallRunLeft"]
const GUIDE = path.join(here, 'r6-guide')
const TOPICS = ['overview', ...fs.readdirSync(path.join(GUIDE, 'references')).filter(f => f.endsWith('.md')).map(f => f.slice(0, -3))]
const guideFile = topic => path.join(GUIDE, topic === 'overview' ? 'SKILL.md' : path.join('references', topic + '.md'))
const GUIDE_NOTE = `> In Eclipse Animator MCP the kit runs inside the Studio plugin. Where this guide says:
> R6Clip keys / clip:bake() / R6Quality.audit -> save_r6_animation (it bakes, audits and saves; fix the audit notes and save again)
> lune run study / --keys / --fit -> study_animation (frames / fit)
> CombatMoves.build() / Locomotion.build() -> import_r6_kit
> a clip that glides or stops at every key -> smooth_r6_animation
> R15 pack onto R6 -> import_animation_pack
> Lune-only tools (mocap, compare, house, pack, check) are not available here; say so when the guide asks for them.

`

const angle = z.number().optional()
const r6Entry = z.looseObject({
  lean: angle, twist: angle, tilt: angle, nod: angle, turn: angle, raise: angle, spread: angle, swing: angle,
  pos: z.object({ forward: z.number().optional(), up: z.number().optional(), right: z.number().optional() }).optional()
    .describe('Studs. Torso: body against the root (drop, lunge). Limb/head: slide out of the socket (arms <= 1.0, legs <= 1.5, head <= 0.15).'),
  space: z.literal('root').optional().describe('Legs: hang from the pelvis so a twisting torso never crosses the legs.'),
  ground: z.boolean().optional().describe('Legs: slide to keep the sole on the floor every frame.'),
  hips: z.number().optional(),
  ease: z.any().optional().describe('Overrides the key\'s ease for this part.'),
}).describe('Named angles in degrees: Torso lean/twist/tilt, Head nod/turn/tilt, limbs raise/spread/swing/twist.')
const ease = z.union([z.string(), z.record(z.string(), z.any())]).optional()
  .describe('Shapes the segment LEAVING this key: "snap", "sineInOut", "quadIn", "heavyIn", "heavyOut", "heavy", "auto", { settle: 0.1 }, { recover: 0.1 }...')

server.registerTool('r6_guide', {
  title: 'R6 animation guide',
  description: `The R6 animation design guide: how to pose, time and weight R6 animations so they hit with force instead of looking stiff or floaty. Read "overview" once per R6 task, then the topic you need (posing before keying). Topics: ${TOPICS.join(', ')}.`,
  annotations: { readOnlyHint: true, openWorldHint: false },
  inputSchema: { topic: z.enum(TOPICS).optional().describe('Default "overview".') },
}, async ({ topic = 'overview' }) => ({ content: [{ type: 'text', text: GUIDE_NOTE + fs.readFileSync(guideFile(topic), 'utf8') }] }))

server.registerTool('save_r6_animation', {
  title: 'Save R6 animation',
  annotations: { destructiveHint: true, idempotentHint: true, openWorldHint: false },
  description: 'Build an R6 animation from key poses written as named angles plus short slides (no IK), on a smooth curve through the keys with weighted timing, check it with the R6 audit (pops, hit timing, commitment, slide budgets, crossed legs, floor contact, thighs in the torso) and save it to AnimSaves. Returns the audit notes: fix them and save again until it is clean. Only for six-part R6 rigs (list_rigs shows r6: true). Read r6_guide first.',
  inputSchema: {
    studio, rig, name: z.string().min(1), overwrite, draft,
    keys: z.array(z.object({
      frame: z.number().int().min(0).describe('60 fps.'),
      pose: z.record(z.string(), r6Entry).describe('Keyed by part: Torso, Head, RightArm, LeftArm, RightLeg, LeftLeg. Parts left out are not keyed here.'),
      ease,
    })).min(1),
    markers: z.array(z.object({ frame: z.number().int().min(0), name: z.string(), value: z.string().optional() })).optional().describe('e.g. { frame: 10, name: "Hit" }.'),
    lead: z.record(z.string(), z.number()).optional().describe('Overlap in frames per part: Torso 1 (moves first), free arm -1, Head -2 (trails).'),
    meta: z.record(z.string(), z.any()).optional().describe('For the audit and timing: limb (striking part), strike [from,to], hit, cancel, tip [x,y,z] for a weapon, stride (walk/run), airborne, impact...'),
    loop: z.boolean().optional(),
    priority: animation.priority,
    curve: z.enum(['auto', 'none']).optional().describe('auto (default): in-betweens follow a smooth curve through the keys.'),
    tension: z.number().min(0).max(1).optional().describe('How much the body slows into each key. 0 glides (floaty), 0.45 default, 1 stops at every key.'),
    weight: z.enum(['light', 'medium', 'heavy', 'none']).optional().describe('Timing contrast: slow wind-up, fast strike, slow recovery. Default medium; loops keep their timing.'),
    require_clean: z.boolean().optional().describe('Refuse to save when the audit finds problems. Default false.'),
  },
}, text('save_r6_animation', 60))

server.registerTool('study_animation', {
  title: 'Study animation',
  annotations: { readOnlyHint: true, openWorldHint: false },
  description: 'Measure a saved R6 animation to imitate it: length, chamber and hit frames, release and hold, torso twist/lean/drop/lunge at contact, how far each limb leaves its socket. With frames or fit it also returns key poses ready for save_r6_animation. Use it on reference animations before posing a new one.',
  inputSchema: {
    studio, rig, name: z.string(),
    frames: z.array(z.number().int().min(0)).optional().describe('Return the poses at these frames (60 fps).'),
    fit: z.number().min(0.5).max(20).optional().describe('Return the fewest keys that rebuild the clip within this many degrees (e.g. 4).'),
    root_legs: z.boolean().optional().describe('Write legs on the pelvis (space root, grounded), the way save_r6_animation keys them best.'),
    tip: z.tuple([z.string(), z.number(), z.number(), z.number()]).optional().describe('Measure strikes from a weapon tip: [part, x, y, z] in that part\'s space, e.g. ["Right Arm", 0, -1, -4].'),
  },
}, text('study_animation', 60))

server.registerTool('smooth_r6_animation', {
  title: 'Smooth R6 animation',
  annotations: { destructiveHint: true, idempotentHint: true, openWorldHint: false },
  description: 'Make an existing R6 animation flow: rebuild it from its key poses on a smooth curve with weight (it surges between poses and settles into each instead of gliding or stopping at every key), audit it and save it as a new animation. Keeps the length and markers unless weight is set.',
  inputSchema: {
    studio, rig, name: z.string().describe('Animation to smooth.'), overwrite, draft,
    new_name: z.string().optional().describe('Default "<name> Smooth".'),
    tension: z.number().min(0).max(1).optional().describe('Default 0.45.'),
    weight: z.enum(['light', 'medium', 'heavy']).optional().describe('Also stretch the wind-up and recovery (changes the length).'),
    tolerance: z.number().min(0.5).max(20).optional().describe('Degrees the rebuilt keys may differ from the original. Default 3.'),
  },
}, text('smooth_r6_animation', 60))

server.registerTool('import_r6_kit', {
  title: 'Import R6 animation kit',
  annotations: { destructiveHint: true, idempotentHint: true, openWorldHint: false },
  description: 'Import reference-measured R6 clips. Reports the full motion and body-clearance audit and skips flagged clips by default.',
  inputSchema: {
    studio, rig, overwrite, draft, names: z.array(z.enum(KIT)).min(1).optional().describe('Default: check all 24, save those passing the full audit. Draft mode takes one name.'),
    allow_audit_warnings: z.boolean().optional().describe('Import clips that fail the full audit for manual cleanup. Default false.'),
  },
}, async (args, { signal }) => {
  if (args.draft && args.names?.length !== 1) throw new Error('Choose one R6 clip name for a draft.')
  return reply(await call('import_r6_kit', args, 180, signal))
})

for (const topic of TOPICS) {
  server.registerResource(`r6-guide-${topic}`, `r6-guide://${topic}`, { title: `R6 guide: ${topic}`, mimeType: 'text/markdown' },
    async uri => ({ contents: [{ uri: uri.href, text: fs.readFileSync(guideFile(topic), 'utf8') }] }))
}

const cameraGuide = path.join(here, 'camera-guide')
const cameraTopics = ['overview', 'eclipse-workflow', 'shot-design', 'runtime']
const cameraText = topic => fs.readFileSync(path.join(cameraGuide,
  topic === 'overview' ? 'SKILL.md' : path.join('references', topic + '.md')), 'utf8')
server.registerTool('camera_guide', {
  title: 'Eclipse camera guide',
  description: 'Plan and frame camera shots in Eclipse Animator, use its camera preview and FOV controls, sync cinematic beats with rig animation, or hand a shot off to Roblox runtime.',
  annotations: { readOnlyHint: true, openWorldHint: false },
  inputSchema: { topic: z.enum(cameraTopics).optional().describe('Default overview. Other topics: eclipse-workflow, shot-design, runtime.') },
}, async ({ topic = 'overview' }) => ({ content: [{ type: 'text', text: cameraText(topic) }] }))
for (const topic of cameraTopics) {
  server.registerResource(`camera-guide-${topic}`, `camera-guide://${topic}`, { title: `Eclipse camera: ${topic}`, mimeType: 'text/markdown' },
    async uri => ({ contents: [{ uri: uri.href, text: cameraText(topic) }] }))
}

const vfxTopics = ['overview', 'eclipse-workflow', 'timing', 'runtime']
function vfxText(topic) {
  try {
    return fs.readFileSync(path.join(here, 'vfx-guide',
      topic === 'overview' ? 'SKILL.md' : path.join('references', topic + '.md')), 'utf8')
  } catch (error) {
    if (error.code === 'ENOENT') throw new Error('This VFX guide page is missing. Update Eclipse Animator MCP to get the guide.')
    throw error
  }
}
server.registerTool('vfx_guide', {
  title: 'Eclipse VFX guide',
  description: 'Find, attach, time, and preview effects in Eclipse Animator, or play them in a Roblox game.',
  annotations: { readOnlyHint: true, openWorldHint: false },
  inputSchema: { topic: z.enum(vfxTopics).optional().describe('Default overview. Other topics: eclipse-workflow, timing, runtime.') },
}, async ({ topic = 'overview' }) => ({ content: [{ type: 'text', text: vfxText(topic) }] }))
for (const topic of vfxTopics) {
  server.registerResource(`vfx-guide-${topic}`, `vfx-guide://${topic}`, { title: `Eclipse VFX: ${topic}`, mimeType: 'text/markdown' },
    async uri => ({ contents: [{ uri: uri.href, text: vfxText(topic) }] }))
}

const cinematicTopics = ['overview', 'breakdown', 'beats', 'impact', 'two-rigs']
function cinematicText(topic) {
  try {
    return fs.readFileSync(path.join(here, 'cinematic-guide',
      topic === 'overview' ? 'SKILL.md' : path.join('references', topic + '.md')), 'utf8')
  } catch (error) {
    if (error.code === 'ENOENT') throw new Error('This fight cinematic guide page is missing. Update Eclipse Animator MCP to get the guide.')
    throw error
  }
}
server.registerTool('cinematic_guide', {
  title: 'Fight cinematic guide',
  description: 'Plan a Roblox fight scene, time the hits on both rigs, and finish the cuts and impact frames in Eclipse Animator.',
  annotations: { readOnlyHint: true, openWorldHint: false },
  inputSchema: { topic: z.enum(cinematicTopics).optional().describe('Default overview. Other topics: breakdown, beats, impact, two-rigs.') },
}, async ({ topic = 'overview' }) => ({ content: [{ type: 'text', text: cinematicText(topic) }] }))
for (const topic of cinematicTopics) {
  server.registerResource(`cinematic-guide-${topic}`, `cinematic-guide://${topic}`, { title: `Fight cinematic: ${topic}`, mimeType: 'text/markdown' },
    async uri => ({ contents: [{ uri: uri.href, text: cinematicText(topic) }] }))
}

const prompt = (name, title, description, argsSchema, body) =>
  server.registerPrompt(name, { title, description, argsSchema }, args => ({ messages: [{ role: 'user', content: { type: 'text', text: body(args) } }] }))
prompt('animate', 'Make an animation', 'Describe a move in your own words and get it on your rig.', { idea: z.string() },
  ({ idea }) => `Using the eclipse-animator tools, make this animation on my rig: ${idea}. Find the rig with list_rigs, build it with save_animation (on an R6 rig: read r6_guide and use save_r6_animation), show it with preview_animation, then ask me what to change. Reply in my language, simply.`)
prompt('enhance', 'Enhance an animation', 'Make an existing animation smoother and more alive.', { animation: z.string() },
  ({ animation }) => `Using the eclipse-animator tools, enhance my animation "${animation}" with enhance_animation (smooth_r6_animation if the rig is R6), preview the result, and tell me simply what changed. Reply in my language.`)
prompt('from_video', 'Animation from a video', 'Copy a person\'s movement from a video file.', { video_path: z.string() },
  ({ video_path }) => `Using the eclipse-animator tools, turn the video at ${video_path} into an animation on my rig with video_to_animation, preview it, and offer to enhance it. Reply in my language, simply.`)
prompt('from_pack', 'Use an animation pack', 'Put a Roblox animation pack (Ninja, Stylish, Robot...) on your rig.', { pack: z.string() },
  ({ pack }) => `Using the eclipse-animator tools, import the "${pack}" animation pack onto my rig with import_animation_pack, preview one of the animations, and list what was added. Reply in my language, simply.`)
prompt('plan_camera', 'Plan an Eclipse camera shot', 'Turn a scene idea or a rig animation into a timed camera shot and preview plan.', { scene: z.string() },
  ({ scene }) => `Plan an Eclipse Animator camera shot for this scene: ${scene}. Start with camera_guide, then read the relevant topics. If I reference a saved clip, use its marker times where available. Give me shot beats and an Eclipse preview checklist. Include Roblox runtime steps if requested. Reply in my language.`)

prompt('plan_vfx', 'Add VFX to an animation', 'Describe the effects you want and see them on your rig.', { idea: z.string() },
  ({ idea }) => `Add these effects to my animation: ${idea}. Start with vfx_guide, find the effects with list_vfx, time them with add_vfx_cues in a draft, and show me with preview_animation. Reply in my language, simply.`)

prompt('plan_fight_scene', 'Make a fight cinematic', 'Describe a short fight between two characters and share a reference if you have one.', {
  idea: z.string(),
  reference: z.string().optional().describe('Video path or link.'),
}, ({ idea, reference }) => `Start with cinematic_guide. Make this fight scene: ${idea}.${reference ? ` Break down this reference video first: ${reference}.` : ''} Write a beat sheet in seconds. Build one clip per rig with save_r6_animation or save_animation. Use list_vfx and add_vfx_cues at the contact markers, then preview both rigs at the same contact time with preview_animation. Give me an Eclipse checklist for the camera, cuts, and impact frames. Reply in my language, simply.`)

await server.connect(new StdioServerTransport())
