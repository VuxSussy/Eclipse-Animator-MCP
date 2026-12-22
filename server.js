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
import { compactRigs, compactAnimation, compactStudy } from './compact.js'
import { applyEdits, mergeR6 } from './edit.js'
import { enhance } from './enhance.js'
import { createStudioBridge } from './studio-bridge.js'

const PORT = Number(process.env.ECLIPSE_MCP_PORT) || 44755
const call = await createStudioBridge(PORT)
const reply = value => ({ content: [{ type: 'text', text: JSON.stringify(value) }] })
const text = (tool, seconds) => async (args, { signal }) => reply(await call(tool, args, seconds, signal))

const preview = z.boolean().optional().describe('Default true.')

function previewResult({ tip, ...result }, afterSave = false) {
  if (afterSave) {
    delete result.playing
    delete result.at
    if (result.vfx_fired && !Object.keys(result.vfx_fired).length) delete result.vfx_fired
  }
  return result
}

const play = (tool, seconds) => async (args, { signal }) =>
  reply(previewResult(await call(tool, args, seconds, signal)))

const hasClip = result => !result?.skipped && (result?.saved || result?.draft_id)

async function withPreview(result, enabled, args, signal, scene = false) {
  if (!enabled || !hasClip(result)) return result
  try {
    const { studio, rig, name } = args
    const shown = scene
      ? await call('preview_scene', { studio, name, from: 0, speed: 1, loop: false, vfx: true }, 30, signal)
      : await call('preview_animation', {
        studio, rig: result.rig_id ?? rig,
        ...(result.draft_id ? { draft_id: result.draft_id } : { name }),
      }, 75, signal)
    return { ...result, preview: previewResult(shown, true) }
  } catch (error) {
    return { ...result, preview_error: error.message }
  }
}

const save = (tool, seconds = 30, options = {}) => async ({ studio, preview = options.defaultPreview ?? true, ...args }, { signal }) => {
  studio = await call('$select', { studio }, 30, signal)
  const result = await call(tool, { studio, ...args }, seconds, signal)
  const name = options.name ? options.name(args, result) : args.name
  return reply(await withPreview(result, preview, {
    studio, rig: args.rig_id ?? args.rig, name,
  }, signal, options.scene))
}

const studio = z.string().min(1).optional().describe('Studio ID; only with several windows.')
const overwrite = z.boolean().optional().describe('Default false.')
const draft = z.boolean().optional().describe('Default false.')

const easing = z.enum(['Linear', 'Constant', 'Elastic', 'Cubic', 'Bounce', 'CubicV2'])
const direction = z.enum(['In', 'Out', 'InOut'])
const poseDefaults = { easing: easing.optional(), direction: direction.optional() }
const vector = z.array(z.number()).length(3)
const time = z.number().min(0)
const window = { from: time.optional(), to: time.optional() }

const pose = z.object({
  pos: z.array(z.number()).length(3).optional().describe('Local XYZ studs. Default zero.'),
  rot: z.array(z.number()).length(3).optional().describe('Local XYZ degrees. Default zero.'),
  ...poseDefaults,
  weight: z.number().min(0).max(1).optional().describe('Pose blend weight. Default 1.'),
})
const animation = {
  loop: z.boolean().optional(),
  priority: z.enum(['Core', 'Idle', 'Movement', 'Action', 'Action2', 'Action3', 'Action4']).optional().describe('Default Action.'),
  keyframes: z.array(z.object({
    time: time.describe('Seconds.'),
    ...poseDefaults,
    name: z.string().optional(),
    markers: z.array(z.object({ name: z.string(), value: z.string().optional() })).optional(),
    poses: z.record(z.string(), pose).describe('Key by part or bone name.'),
  })).min(1),
}
const rig = z.string().describe('Rig name or rig_id from list_rigs.')
const rigId = z.string().min(1).optional().describe('Overrides rig.')
const reduction = {
  rotation_error: z.number().min(0.1).max(15).optional().describe('Degrees. Default 2.'),
  position_error: z.number().min(0.001).max(0.5).optional().describe('Studs. Default 0.025.'),
}

const sceneName = z.string().min(1).max(100)
const sceneEases = ['linear', 'sineInOut', 'cubicIn', 'cubicOut', 'cubicInOut', 'expoIn', 'expoOut']
const sceneKey = {
  t: z.number(),
  ease: z.enum(sceneEases).optional(),
  cut: z.boolean().optional(),
}
const follow = z.object({
  target: z.string(), offset: vector.optional(),
  lag: z.number().optional(),
}).optional()
const scenePathKey = { ...sceneKey, pos: vector, yaw: z.number().optional() }
const scene = z.object({
  name: sceneName,
  length: z.number().optional().describe('Scene length in seconds.'),
  cast: z.array(z.object({
    rig, clip: z.string().describe('Saved clip name.'),
    start: z.number().optional().describe('Start on scene clock in seconds.'),
    path: z.array(z.object(scenePathKey)).optional(),
  })),
  props: z.array(z.object({
    part: z.string(),
    path: z.array(z.object({
      ...scenePathKey, pitch: z.number().optional(), roll: z.number().optional(),
      arc: z.number().optional().describe('Lift in studs into this key.'),
    })),
  })).optional(),
  camera: z.object({
    keys: z.array(z.object({
      ...sceneKey, ease: z.enum([...sceneEases, 'spline']).optional(),
      eye: vector.optional(), eye_at: follow, look: vector.optional(), look_at: follow,
      fov: z.number().optional(), roll: z.number().optional(), handheld: z.number().optional(),
    }).refine(key => Boolean(key.eye) !== Boolean(key.eye_at), 'Give each camera key either eye or eye_at.')
      .refine(key => Boolean(key.look) !== Boolean(key.look_at), 'Give each camera key either look or look_at.')),
  }).optional().describe('Keys need eye or eye_at, and look or look_at. Fights: guide camera combat.'),
  time: z.array(z.object({ t: sceneKey.t, rate: z.number().min(0.05).max(4) })).optional(),
  events: z.array(z.looseObject({
    t: sceneKey.t, type: z.enum(['Letterbox', 'Line', 'Shake', 'Kick', 'Flash', 'Impact', 'Grade']),
  })).optional(),
})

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
  instructions: `Eclipse Animator MCP animates rigs in Roblox Studio. Speak simply and do the steps for the user.
- Start with list_rigs. Pass rig to see its parts. Saves preview by default. Then ask what to change.
- Edit clips with edit_animation or save_r6_animation base. Replace a clip only when asked. Compare with draft:true, then save_animation_draft. Clips open in Eclipse Animator from AnimSaves.
- Key parts or bones by name. Rot is degrees and pos is studs in joint axes. Learn them from get_animation with parts or detail:summary. Preview before building the whole clip.
- Read guide once for R6 rigs (type R6), camera (shots and FOV), vfx (effects), or cinematic (fight, sports, story). Read extra topics as needed.
- R6: study_animation on a similar clip first, then save_r6_animation and fix audit notes. Ready clips: import_r6_kit. Stiff or floaty: smooth_r6_animation.
- Key pose changes and beats. Reduce sampled clips with optimize_animation or optimize:{} on save.
- Find effects with list_vfx and time them with add_vfx_cues.
- Cutscenes: build one clip per rig, then use save_scene for travel, props, camera and cues. Render video only when asked.
- Several windows: list_studio_sessions, then pass studio.`,
})

server.registerTool('list_studio_sessions', {
  title: 'List Studio windows',
  annotations: { readOnlyHint: true, openWorldHint: false },
  description: 'List Studio windows and IDs.',
  inputSchema: {},
}, text('$sessions'))
server.registerTool('list_rigs', {
  title: 'List rigs',
  annotations: { readOnlyHint: true, openWorldHint: false },
  description: 'List rigs and clips. Pass rig to see its parts. Bones are parents-first.',
  inputSchema: { studio, rig: rig.optional() },
}, async ({ studio, rig }, { signal }) => {
  const raw = await call('list_rigs', { studio }, 30, signal)
  const rigs = Array.isArray(raw) ? raw : []
  const result = compactRigs(rigs, { rig })
  if (rig !== undefined && !result.length) {
    throw new Error(`No rig matches "${rig}". Available rigs: ${rigs.map(entry => entry.rig).join(', ') || 'none'}.`)
  }
  return reply(result)
})
server.registerTool('list_vfx', {
  title: 'Find effects',
  annotations: { readOnlyHint: true, openWorldHint: false },
  description: 'Find effect paths and emitter settings.',
  inputSchema: { studio, rig: rig.optional(), rig_id: rigId, root: z.string().min(1).optional().describe('Scan this path only.') },
}, text('list_vfx'))
server.registerTool('add_vfx_cues', {
  title: 'Add effects to an animation',
  annotations: { destructiveHint: true, idempotentHint: false, openWorldHint: false },
  description: 'Time effects to a saved clip. Give rig or rig_id, and time or marker per cue.',
  inputSchema: z.object({
    studio, rig: rig.optional(), rig_id: rigId, name: z.string().min(1), draft, preview,
    replace: z.boolean().optional().describe('Replace cues with the same label. Default true.'),
    cues: z.array(z.object({
      effect: z.string().min(1).describe('Source path from list_vfx.'),
      part: z.string().min(1).describe('Part or bone name, or its full path.'),
      time: z.number().min(0).optional().describe('Seconds into the clip.'),
      marker: z.string().min(1).optional().describe('Match marker or keyframe name.'),
      offset: z.object({
        pos: z.array(z.number()).length(3).optional().describe('Local XYZ studs.'),
        rot: z.array(z.number()).length(3).optional().describe('Local XYZ degrees.'),
      }).optional(),
      emit_count: z.number().int().min(0).optional().describe('Particles per burst.'),
      emit_delay: z.number().min(0).optional().describe('Delay in seconds.'),
      emit_duration: z.number().min(0).optional().describe('Duration in seconds.'),
      label: z.string().trim().min(1).max(100).optional().describe('Defaults to effect name.'),
    }).refine(cue => (cue.time === undefined) !== (cue.marker === undefined), 'Give each cue either time or marker.')).min(1).max(100),
  }).refine(args => Boolean(args.rig || args.rig_id), 'Provide rig or rig_id.'),
}, save('add_vfx_cues'))
server.registerTool('get_animation', {
  title: 'Read animation',
  annotations: { readOnlyHint: true, openWorldHint: false },
  description: 'Read poses and markers. Auto summarizes over 40 keys. Filters use part names and seconds.',
  inputSchema: {
    studio, rig, name: z.string(), parts: z.array(z.string()).optional(),
    ...window, detail: z.enum(['auto', 'full', 'summary']).optional(),
  },
}, async ({ studio, rig, name, ...options }, { signal }) =>
  reply(compactAnimation(await call('get_animation', { studio, rig, name }, 30, signal), options)))
server.registerTool('save_animation', {
  title: 'Save animation',
  annotations: { destructiveHint: true, idempotentHint: true, openWorldHint: false },
  description: 'Save keyframes to AnimSaves. Easing and direction inherit from pose, keyframe, then clip (Linear/In by default).',
  inputSchema: {
    studio, rig, name: z.string().min(1), overwrite, draft, preview, ...animation, ...poseDefaults,
    optimize: z.object(reduction).optional().describe('Thin sampled keys only.'),
  },
}, ({ easing, direction, keyframes, ...args }, context) => save('save_animation')({
  ...args,
  keyframes: keyframes.map(({ easing: frameEasing = easing, direction: frameDirection = direction, poses, ...frame }) => ({
    ...frame,
    poses: Object.fromEntries(Object.entries(poses).map(([part, pose]) => [
      part, { easing: frameEasing, direction: frameDirection, ...pose },
    ])),
  })),
}, context))

const part = z.string().min(1)
const ops = z.array(z.object({
  op: z.enum(['set', 'add', 'scale', 'remove', 'retime', 'ease', 'copy', 'marker']),
  time: time.optional(), part: part.optional(), parts: z.array(part).min(1).optional(),
  rot: vector.optional(), pos: z.union([vector, z.boolean()]).optional(),
  ...window, factor: z.number().optional(), ...poseDefaults,
  from_time: time.optional(), to_time: time.optional(),
  name: part.optional(), value: z.string().optional(), remove: z.boolean().optional(),
})).describe('set {time,part,rot?,pos?,easing?,direction?} | add {part,rot?,pos?,from?,to?} | scale {factor,part?,pos?:true,from?,to?} | remove {time,part?} | retime {factor,from?,to?} (0.5 = twice as fast) | ease {easing,direction?,part?,from?,to?} | copy {from_time,to_time,parts?} | marker {name,time?,value?,remove?} (time required to add, omit to remove all matches)')

server.registerTool('edit_animation', {
  title: 'Edit animation',
  annotations: { destructiveHint: true, idempotentHint: false, openWorldHint: false },
  description: 'Edit in place (Studio undo) or copy with new_name. Times in seconds, rot in degrees, pos in studs.',
  inputSchema: {
    studio, rig, name: z.string(), ops, new_name: z.string().min(1).optional(),
    overwrite, draft, preview, loop: animation.loop, priority: animation.priority,
  },
}, async ({ studio, rig, name, ops, new_name, overwrite, draft, preview = true, loop, priority }, { signal }) => {
  studio = await call('$select', { studio }, 30, signal)
  const raw = await call('get_animation', { studio, rig, name }, 30, signal)
  if (raw.eclipse_project && (!new_name || new_name === name)) {
    throw new Error(`${name} is an Eclipse Animator project. Pass new_name to save the edit as a new clip.`)
  }
  const { changes, ...animation } = applyEdits(raw, ops, { loop, priority })
  const target = { studio, rig: raw.rig_id ?? rig, name: new_name || name }
  const result = await call('save_animation', { ...target, overwrite: new_name ? overwrite : true, draft, ...animation }, 30, signal)
  return reply({ ...await withPreview(result, preview, target, signal), changes })
})
server.registerTool('optimize_animation', {
  title: 'Optimize animation keyframes',
  annotations: { destructiveHint: true, idempotentHint: false, openWorldHint: false },
  description: 'Thin sampled linear keys. Keep timing, markers, names and eased segments.',
  inputSchema: {
    studio, rig, name: z.string().min(1), new_name: z.string().min(1).optional().describe('Default "<name> Optimized".'),
    overwrite, draft, preview, ...reduction,
  },
}, save('optimize_animation', 60, { name: args => args.new_name ?? args.name + ' Optimized' }))
const draftId = z.string().min(1).describe('ID from a draft save.')
server.registerTool('save_animation_draft', {
  title: 'Save animation draft',
  annotations: { destructiveHint: true, idempotentHint: false, openWorldHint: false },
  description: 'Save a draft. Effects drafts update the original clip unless renamed.',
  inputSchema: {
    studio, rig, draft_id: draftId, name: z.string().min(1).optional(), overwrite,
    preview: z.boolean().optional().describe('Preview the saved clip. Default false.'),
  },
}, save('save_animation_draft', 30, {
  defaultPreview: false,
  name: (args, result) => args.name ?? result?.saved?.split('.').at(-1),
}))
server.registerTool('preview_animation', {
  title: 'Preview animation',
  annotations: { destructiveHint: false, idempotentHint: false, openWorldHint: false },
  description: 'Play a clip or draft in Studio, then restore its pose. Give name or draft_id.',
  inputSchema: z.object({
    studio, rig, name: z.string().min(1).optional(), draft_id: draftId.optional(),
    seconds: z.number().min(1).max(60).optional().describe('Seconds to play or hold. Default 6.'),
    at: z.number().min(0).optional().describe('Hold this time in seconds.'),
    vfx: z.boolean().optional().describe('Show effects. Default true.'),
  }).refine(args => Boolean(args.name) !== Boolean(args.draft_id), 'Provide either name or draft_id.'),
}, play('preview_animation', 75))
server.registerTool('save_scene', {
  title: 'Save scene',
  annotations: { destructiveHint: true, idempotentHint: true, openWorldHint: false },
  description: 'Save to ServerStorage.EclipseAnimatorScenes and start playback. t is seconds on the scene clock; positions are XYZ studs.',
  inputSchema: { studio, scene, overwrite, preview },
}, save('save_scene', 30, { name: args => args.scene.name, scene: true }))
server.registerTool('get_scene', {
  title: 'Read scene',
  annotations: { readOnlyHint: true, openWorldHint: false },
  description: 'Read a saved scene.',
  inputSchema: { studio, name: sceneName },
}, text('get_scene'))
server.registerTool('list_scenes', {
  title: 'List scenes',
  annotations: { readOnlyHint: true, openWorldHint: false },
  description: 'List scenes and their cast.',
  inputSchema: { studio },
}, text('list_scenes'))
server.registerTool('preview_scene', {
  title: 'Preview scene',
  annotations: { destructiveHint: false, idempotentHint: false, openWorldHint: false },
  description: 'Play a saved scene in Studio. Returns at once.',
  inputSchema: {
    studio, name: sceneName,
    from: z.number().default(0).describe('Start time in seconds.'),
    to: z.number().optional().describe('End in seconds. Default scene length.'),
    at: z.number().optional().describe('Hold at this scene time in seconds.'),
    speed: z.number().default(1),
    loop: z.boolean().default(false),
    seconds: z.number().optional().describe('Play or hold duration. Hold defaults to 60.'),
    vfx: z.boolean().default(true).describe('Show effects.'),
  },
}, play('preview_scene'))
server.registerTool('stop_scene', {
  title: 'Stop scene',
  annotations: { destructiveHint: false, idempotentHint: true, openWorldHint: false },
  description: 'Stop the scene preview.',
  inputSchema: { studio },
}, text('stop_scene'))
server.registerTool('enhance_animation', {
  title: 'Enhance animation',
  annotations: { destructiveHint: true, idempotentHint: true, openWorldHint: false },
  description: 'Polish poses, easing and loops in a new copy. For R6 use smooth_r6_animation.',
  inputSchema: {
    studio, rig, name: z.string(), overwrite, draft, preview,
    new_name: z.string().optional().describe('Default "<name> Enhanced".'),
    exaggerate: z.number().min(0.5).max(2).optional().describe('Pose strength. Default 1.15.'),
    ease: z.boolean().optional().describe('Ease linear moves. Default true.'),
    overshoot: z.number().min(0).max(0.5).optional().describe('Overshoot fraction. Default 0.15.'),
    speed: z.number().min(0.25).max(4).optional().describe('Playback speed. Default 1.'),
    fix_loop: z.boolean().optional().describe('Match start and end poses on loops. Default true.'),
  },
}, async ({ studio, rig, name, new_name, overwrite, draft, preview = true, fix_loop, ...options }, { signal }) => {
  studio = await call('$select', { studio }, 30, signal)
  const anim = await call('get_animation', { studio, rig, name }, 30, signal)
  const { rig_id, keyframes, loop, priority } = enhance(anim, { ...options, fixLoop: fix_loop })
  const target = { studio, rig: rig_id ?? rig, name: new_name || name + ' Enhanced' }
  const result = await call('save_animation', { ...target, overwrite, draft, keyframes, loop, priority }, 30, signal)
  return reply(await withPreview(result, preview, target, signal))
})
server.registerTool('import_animation_pack', {
  title: 'Import animation pack',
  annotations: { destructiveHint: true, idempotentHint: true, openWorldHint: true },
  description: 'Import a Roblox pack or clip to AnimSaves, adapting to the rig.',
  inputSchema: { studio, rig, overwrite, pack: z.string().describe('Pack name, Roblox bundle link or ID, or animation asset ID.') },
}, async ({ studio, rig, pack, overwrite }, { signal }) => {
  studio = await call('$select', { studio }, 30, signal)
  return reply(await call('import_pack', { studio, rig, overwrite, id: await findPack(pack, signal) }, 300, signal))
})
server.registerTool('video_to_animation', {
  title: 'Animation from video',
  annotations: { destructiveHint: true, idempotentHint: true, openWorldHint: false },
  description: 'Track one person in a video. Use a steady shot with the whole body visible.',
  inputSchema: {
    studio, rig, overwrite, video_path: z.string().describe('Local video path.'),
    name: z.string().min(1),
    loop: z.boolean().optional(),
    fps: z.number().min(5).max(60).optional().describe('Keyframes per second. Default 30.'),
    start: z.number().min(0).optional().describe('Start time in seconds. Default 0.'),
    end: z.number().min(0).optional().describe('End in seconds. Default video end.'),
    optimize: z.boolean().optional().describe('Thin sampled keys. Default true.'),
  },
}, async ({ studio, rig, overwrite, video_path, name, loop, fps = 30, start = 0, end = 0, optimize }, { signal }) => {
  if (end && end <= start) throw new Error('End time must be later than start time.')
  studio = await call('$select', { studio }, 30, signal)
  const frames = await videoFrames(video_path, fps, start, end, signal)
  return reply(await call('retarget', { studio, rig, overwrite, name, loop, frames, optimize }, 120, signal))
})

// R6 kit (github.com/VuxSussy/ultimate-r6-animation-design, vendored in plugin/R6 and r6-guide)
const KIT = ["Stance","Jab","Cross","Hook","Uppercut","Kick","DashForward","DashBack","DashLeft","DashRight","Block","HitLight","HitHeavy","Idle","Walk","Run","Climb","Jump","Fall","Land","LandShort","LandLong","WallRunRight","WallRunLeft"]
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
    .describe('Studs. Torso relative to root. Slide limits: arm 1, leg 1.5, head 0.15.'),
  space: z.literal('root').optional().describe('Keep legs in pelvis space.'),
  ground: z.boolean().optional().describe('Keep soles on the floor.'),
  hips: z.number().optional(),
  ease: z.any().optional().describe('Part ease override.'),
}).describe('Degrees: torso lean/twist/tilt, head nod/turn/tilt, limbs raise/spread/swing/twist.')
const ease = z.union([z.string(), z.record(z.string(), z.any())]).optional()
  .describe('Outgoing ease, e.g. snap, sineInOut, heavy, auto, or {settle:0.1}. Null clears with base.')

const r6Specs = new Map()

server.registerTool('save_r6_animation', {
  title: 'Save R6 animation',
  annotations: { destructiveHint: true, idempotentHint: true, openWorldHint: false },
  description: 'Bake named poses for R6. Read guide r6 first. Fix audit notes and save again. Give keys or base.',
  inputSchema: z.object({
    studio, rig, name: z.string().min(1), overwrite, draft, preview,
    base: z.string().min(1).optional().describe('Reuse keys from this clip.'),
    remove_frames: z.array(z.number().int().min(0)).optional().describe('Drop these frames from base.'),
    keys: z.array(z.object({
      frame: z.number().int().min(0).describe('60 fps.'),
      pose: z.record(z.string(), r6Entry.nullable()).optional().describe('Torso, Head, RightArm, LeftArm, RightLeg, LeftLeg. Null deletes with base.'),
      ease: ease.nullable(),
    })).min(1).optional(),
    markers: z.array(z.object({ frame: z.number().int().min(0), name: z.string(), value: z.string().optional() })).optional(),
    lead: z.record(z.string(), z.number()).optional().describe('Lead in frames per part. Negative trails.'),
    meta: z.record(z.string(), z.any()).optional().describe('Audit hints: limb, strike [from,to], hit, cancel, weapon tip [x,y,z], stride, airborne, impact.'),
    loop: z.boolean().optional(),
    priority: animation.priority,
    curve: z.enum(['auto', 'none']).optional().describe('Smooth between keys by default.'),
    tension: z.number().min(0).max(1).optional().describe('0 glides, 1 stops at keys. Default 0.45.'),
    weight: z.enum(['light', 'medium', 'heavy', 'none']).optional().describe('Timing contrast. Default none with markers, else medium. Loops keep timing.'),
    require_clean: z.boolean().optional().describe('Require a clean audit. Default false.'),
  }).refine(args => args.base || args.keys, 'Provide keys or base.')
    .refine(args => args.base || args.keys?.every(key => key.pose && key.ease !== null && Object.values(key.pose).every(pose => pose !== null)),
      'Each key needs a pose. Use null only with base.'),
}, async ({ studio, rig, name, overwrite, draft, preview = true, base, remove_frames, ...patch }, { signal }) => {
  studio = await call('$select', { studio }, 30, signal)
  const cached = base && r6Specs.get(`${studio}\n${base}`)
  if (base && !cached) {
    throw new Error(`No keys kept for "${base}" in this chat. Send all keys, or read them with study_animation fit.`)
  }
  const spec = base ? mergeR6(cached, { ...patch, remove_frames }) : patch
  if (spec.weight === undefined && spec.markers?.length) spec.weight = 'none'
  const target = { studio, rig, name }
  const result = await call('save_r6_animation', { ...spec, ...target, overwrite, draft }, 60, signal)
  if (hasClip(result)) {
    const key = `${studio}\n${name}`
    r6Specs.delete(key)
    r6Specs.set(key, { ...spec, rig })
    if (r6Specs.size > 50) r6Specs.delete(r6Specs.keys().next().value)
  }
  return reply(await withPreview(result, preview, target, signal))
})

server.registerTool('study_animation', {
  title: 'Study animation',
  annotations: { readOnlyHint: true, openWorldHint: false },
  description: 'Measure a reference R6 clip. Use frames or fit to extract keys.',
  inputSchema: {
    studio, rig, name: z.string(),
    frames: z.array(z.number().int().min(0)).optional().describe('Sample frames at 60 fps.'),
    fit: z.number().min(0.5).max(20).optional().describe('Fit keys within this many degrees.'),
    root_legs: z.boolean().optional().describe('Fit legs in pelvis space, grounded.'),
    tip: z.tuple([z.string(), z.number(), z.number(), z.number()]).optional().describe('Weapon tip [part, x, y, z] in part space.'),
  },
}, async (args, { signal }) => reply(compactStudy(await call('study_animation', args, 60, signal))))

server.registerTool('smooth_r6_animation', {
  title: 'Smooth R6 animation',
  annotations: { destructiveHint: true, idempotentHint: true, openWorldHint: false },
  description: 'Smooth an R6 clip. Keeps length and markers unless you set weight.',
  inputSchema: {
    studio, rig, name: z.string(), overwrite, draft, preview,
    new_name: z.string().optional().describe('Default "<name> Smooth".'),
    tension: z.number().min(0).max(1).optional().describe('Default 0.45.'),
    weight: z.enum(['light', 'medium', 'heavy']).optional().describe('Stretch wind-up and recovery.'),
    tolerance: z.number().min(0.5).max(20).optional().describe('Fit tolerance in degrees. Default 3.'),
  },
}, save('smooth_r6_animation', 60, { name: args => args.new_name ?? args.name + ' Smooth' }))

server.registerTool('import_r6_kit', {
  title: 'Import R6 animation kit',
  annotations: { destructiveHint: true, idempotentHint: true, openWorldHint: false },
  description: 'Import reference R6 clips. Skips clips that fail the audit by default.',
  inputSchema: {
    studio, rig, overwrite, draft, names: z.array(z.enum(KIT)).min(1).optional().describe('Default all 24. Draft takes one name.'),
    allow_audit_warnings: z.boolean().optional().describe('Keep failed audit clips. Default false.'),
  },
}, async (args, { signal }) => {
  if (args.draft && args.names?.length !== 1) throw new Error('Choose one R6 clip name for a draft.')
  return reply(await call('import_r6_kit', args, 180, signal))
})

function referenceTopics(name) {
  return fs.readdirSync(path.join(here, name + '-guide', 'references'))
    .filter(file => file.endsWith('.md')).map(file => file.slice(0, -3)).sort()
}

const guides = {
  r6: ['quick', 'overview', ...referenceTopics('r6')],
  camera: ['overview', 'eclipse-workflow', 'shot-design', 'combat', 'runtime'],
  vfx: ['overview', 'eclipse-workflow', 'timing', 'runtime'],
  cinematic: ['overview', ...referenceTopics('cinematic')],
}
const guideTitles = { r6: 'R6 guide', camera: 'Eclipse camera', vfx: 'Eclipse VFX', cinematic: 'Cinematic' }

function guideFile(name, topic) {
  const file = topic === 'overview' ? 'SKILL.md' : topic === 'quick' ? 'quick.md' : path.join('references', topic + '.md')
  return path.join(here, name + '-guide', file)
}

function guideText(name, topic) {
  try {
    return fs.readFileSync(guideFile(name, topic), 'utf8')
  } catch (error) {
    if (error.code !== 'ENOENT') throw error
    const label = name === 'cinematic' ? 'fight cinematic' : name === 'vfx' ? 'VFX' : name
    throw new Error(`This ${label} guide page is missing. Update Eclipse Animator MCP to get the guide.`)
  }
}

function guideSection(page, section) {
  const lines = page.split(/\r?\n/)
  const headings = []
  let fence
  for (const [index, line] of lines.entries()) {
    const delimiter = line.match(/^ {0,3}(`{3,}|~{3,})/)?.[1]
    if (fence) {
      if (delimiter?.[0] === fence[0] && delimiter.length >= fence.length) fence = undefined
      continue
    }
    if (delimiter) {
      fence = delimiter
      continue
    }
    const heading = line.match(/^ {0,3}(#{1,6})[ \t]+(.+)$/)
    if (heading) headings.push({ index, level: heading[1].length, title: heading[2].replace(/[ \t]+#+\s*$/, '').trim() })
  }
  const match = headings.findIndex(({ title }) => title.toLowerCase().includes(section.toLowerCase()))
  if (match === -1) {
    const sections = headings.filter(({ level }) => level === 2 || level === 3).map(({ title }) => title)
    throw new Error(`No section matches "${section}". Sections: ${sections.join(', ') || 'none'}.`)
  }
  const start = headings[match]
  const end = headings.slice(match + 1).find(heading => heading.level <= start.level)
  return lines.slice(start.index, end?.index).join('\n').trimEnd()
}

server.registerTool('guide', {
  title: 'Animation guides',
  description: Object.entries(guides).map(([name, topics]) =>
    `${name} (default ${topics[0]}): ${topics.slice(1).join(', ')}`).join('\n'),
  annotations: { readOnlyHint: true, openWorldHint: false },
  inputSchema: {
    name: z.enum(['r6', 'camera', 'vfx', 'cinematic']),
    topic: z.string().optional(),
    section: z.string().optional().describe('Match a heading by text.'),
  },
}, async ({ name, topic = guides[name][0], section }) => {
  if (!guides[name].includes(topic)) throw new Error(`Unknown ${name} topic "${topic}". Topics: ${guides[name].join(', ')}.`)
  if (name === 'r6' && topic === 'quick' && !fs.existsSync(guideFile(name, topic))) topic = 'overview'
  const page = guideText(name, topic)
  const note = name === 'r6' && topic !== 'quick' ? GUIDE_NOTE : ''
  return { content: [{ type: 'text', text: note + (section === undefined ? page : guideSection(page, section)) }] }
})

for (const [name, topics] of Object.entries(guides)) {
  for (const topic of topics) {
    if (topic === 'quick' && !fs.existsSync(guideFile(name, topic))) continue
    server.registerResource(`${name}-guide-${topic}`, `${name}-guide://${topic}`, {
      title: `${guideTitles[name]}: ${topic}`, mimeType: 'text/markdown',
    }, async uri => ({ contents: [{ uri: uri.href, text: guideText(name, topic) }] }))
  }
}

const prompt = (name, title, description, argsSchema, body) =>
  server.registerPrompt(name, { title, description, argsSchema }, args => ({ messages: [{ role: 'user', content: { type: 'text', text: body(args) } }] }))
prompt('animate', 'Make an animation', 'Put a move on your rig.', { idea: z.string() },
  ({ idea }) => `Make this move: ${idea}. Start with list_rigs. For R6, read guide r6 and use save_r6_animation. Otherwise use save_animation. Show me the save preview and ask what to change. Reply simply in my language.`)
prompt('enhance', 'Enhance an animation', 'Polish a saved clip.', { animation: z.string() },
  ({ animation }) => `Polish "${animation}" with enhance_animation or smooth_r6_animation for R6. Use the save preview and explain what changed in my language.`)
prompt('from_video', 'Animation from a video', 'Copy movement from a video.', { video_path: z.string() },
  ({ video_path }) => `Use video_to_animation on ${video_path}, then preview_animation. Offer to enhance it. Reply simply in my language.`)
prompt('from_pack', 'Use an animation pack', 'Put a Roblox pack on your rig.', { pack: z.string() },
  ({ pack }) => `Use import_animation_pack for "${pack}", preview one clip with preview_animation, and list what was added in my language.`)
prompt('plan_camera', 'Plan an Eclipse camera shot', 'Time and frame a camera shot.', { scene: z.string() },
  ({ scene }) => `Plan this camera shot: ${scene}. Read guide camera and time shots to clip markers where possible. Give shot beats and preview steps in my language.`)
prompt('plan_vfx', 'Add VFX to an animation', 'Time effects on your rig.', { idea: z.string() },
  ({ idea }) => `Add these effects: ${idea}. Read guide vfx, find effects with list_vfx, and use add_vfx_cues with draft:true and its save preview. Reply simply in my language.`)
prompt('plan_fight_scene', 'Make a fight cinematic', 'Plan a fight with an optional reference.', {
  idea: z.string(), reference: z.string().optional().describe('Video path or link.'),
}, ({ idea, reference }) => `Read guide cinematic. Make this fight: ${idea}.${reference ? ` Break down ${reference} first.` : ''} Write a beat sheet in seconds. Save one clip per rig, time effects to contacts, then use save_scene and its preview. Check contacts with preview_scene at their times. Reply simply in my language.`)

// Drop redundant fields from tools/list to save tokens.
const handlers = server.server._requestHandlers
const listTools = handlers instanceof Map && handlers.get('tools/list')
if (typeof listTools === 'function') {
  handlers.set('tools/list', async (request, extra) => {
    const result = await listTools(request, extra)
    return {
      ...result,
      tools: result.tools.map(({ execution, inputSchema: { $schema, ...inputSchema }, ...tool }) => ({
        ...tool, inputSchema,
      })),
    }
  })
}

await server.connect(new StdioServerTransport())
