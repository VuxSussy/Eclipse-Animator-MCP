import { test } from 'node:test'
import assert from 'node:assert/strict'
import { compactRigs, compactAnimation, compactStudy } from './compact.js'

const r6Parts = ['Head', 'Left Arm', 'Left Leg', 'Right Arm', 'Right Leg', 'Torso']
const r15Parts = ['Head', 'LeftFoot', 'LeftHand', 'LeftLowerArm', 'LeftLowerLeg', 'LeftUpperArm',
  'LeftUpperLeg', 'LowerTorso', 'RightFoot', 'RightHand', 'RightLowerArm', 'RightLowerLeg',
  'RightUpperArm', 'RightUpperLeg', 'UpperTorso']
const rigs = [
  { rig: 'Workspace.A.Hero', rig_id: 'a', r6: true, parts: r6Parts, animations: ['Walk'] },
  { rig: 'Workspace.B.Hero', rig_id: 'b', r6: false, parts: r15Parts, animations: [] },
  { rig: 'Workspace.Bird', rig_id: 'c', parts: ['Head'], bones: ['Spine', 'Wing'], animations: [] },
  { rig: 'Workspace.Extra', rig_id: 'd', r6: true, parts: [...r6Parts, 'Tail'], animations: [] },
]

test('compactRigs keeps only custom parts by default', () => {
  assert.deepEqual(compactRigs(rigs), [
    { rig: 'Workspace.A.Hero', rig_id: 'a', type: 'R6', animations: ['Walk'] },
    { rig: 'Workspace.B.Hero', rig_id: 'b', type: 'R15', animations: [] },
    { rig: 'Workspace.Bird', rig_id: 'c', type: 'custom', parts: ['Head'], bones: ['Spine', 'Wing'], animations: [] },
    { rig: 'Workspace.Extra', rig_id: 'd', type: 'custom', parts: [...r6Parts, 'Tail'], animations: [] },
  ])
})

test('compactRigs filters by ID, exact path or case-insensitive short name and includes parts', () => {
  assert.deepEqual(compactRigs(rigs, { rig: 'a' }), [
    { rig: 'Workspace.A.Hero', rig_id: 'a', type: 'R6', parts: r6Parts, animations: ['Walk'] },
  ])
  assert.equal(compactRigs(rigs, { rig: 'Workspace.B.Hero' })[0].type, 'R15')
  assert.deepEqual(compactRigs(rigs, { rig: 'hErO' }).map(rig => rig.parts), [r6Parts, r15Parts])
  assert.deepEqual(compactRigs(rigs, { rig: 'workspace.b.hero' }), [])
})

const anim = {
  rig_id: 'a', loop: false, priority: 'Action',
  vfx_cues: [{ label: 'Dust' }], ignored: ['Root'], eclipse_project: true,
  keyframes: [
    { time: 0, name: 'Keyframe', poses: {
      Head: { rot: [0.049, 0, 0], pos: [-0.00049, 0, 0], easing: 'Linear', direction: 'In' },
      Arm: { rot: [1.24, -3.66, -0.05], pos: [0.01234, -0.0005, 0], easing: 'Cubic', direction: 'InOut', weight: 0.5 },
    } },
    { time: 1, name: '', markers: [{ name: 'Step', value: 'left' }], poses: {} },
    { time: 2, name: 'End', poses: { Arm: { rot: [3, -5, 1], easing: 'Cubic', direction: 'InOut' }, Leg: {} } },
  ],
}

test('compactAnimation omits defaults, rounds transforms and keeps keyed rest poses and metadata', () => {
  const full = compactAnimation(anim)
  assert.deepEqual(full, {
    rig_id: 'a', loop: false, priority: 'Action', length: 2,
    keyframes: [
      { time: 0, poses: {
        Head: {}, Arm: { rot: [1.2, -3.7, -0.1], pos: [0.012, -0.001, 0], easing: 'Cubic', direction: 'InOut', weight: 0.5 },
      } },
      { time: 1, markers: [{ name: 'Step', value: 'left' }], poses: {} },
      { time: 2, name: 'End', poses: anim.keyframes[2].poses },
    ],
    vfx_cues: anim.vfx_cues, ignored: ['Root'], eclipse_project: true,
  })
  assert.deepEqual(compactAnimation({ ...anim, keyframes: full.keyframes }), full)
  assert.equal(anim.keyframes[0].poses.Head.rot[0], 0.049)
})

test('compactAnimation filters case-insensitively in an inclusive window and keeps marker-only frames', () => {
  assert.deepEqual(compactAnimation(anim, { parts: ['HEAD'], from: 0, to: 1 }).keyframes, [
    { time: 0, poses: { Head: {} } },
    { time: 1, markers: [{ name: 'Step', value: 'left' }], poses: {} },
  ])
  const filtered = compactAnimation(anim, { parts: ['Leg'], from: 0.5, to: 1.5 })
  assert.equal(filtered.length, 2)
  assert.deepEqual(filtered.keyframes, [{ time: 1, markers: [{ name: 'Step', value: 'left' }], poses: {} }])
  assert.equal(compactAnimation(anim, { parts: ['Head'], maxKeyframes: 2 }).keyframes.length, 2)
})

test('compactAnimation summarizes on request or after the key limit', () => {
  const result = compactAnimation(anim, { detail: 'summary' })
  assert.deepEqual(result, compactAnimation(anim, { maxKeyframes: 2 }))
  assert.equal(result.keyframes, undefined)
  assert.equal(result.length, 2)
  assert.equal(result.keyframe_count, 3)
  assert.deepEqual(result.parts.Arm, {
    keys: 2, rot_min: [1.2, -5, -0.1], rot_max: [3, -3.7, 1],
    pos_min: [0, -0.001, 0], pos_max: [0.012, 0, 0], easings: ['Cubic InOut'],
  })
  assert.deepEqual(result.parts.Leg, { keys: 1, rot_min: [0, 0, 0], rot_max: [0, 0, 0] })
  assert.deepEqual(result.markers, [{ time: 1, name: 'Step', value: 'left' }])
  assert.match(result.note, /^3 keyframes.*detail:"full"/)
  assert.deepEqual(compactAnimation(anim, { detail: 'full', maxKeyframes: 2 }), compactAnimation(anim))
  const many = { ...anim, keyframes: Array.from({ length: 41 }, (_, time) => ({ time, poses: { Leg: {} } })) }
  assert.equal(compactAnimation(many).keyframe_count, 41)
})

test('compactStudy rounds named pose fields, omits near-zero values and keeps other data', () => {
  const study = {
    text: 'Reference', length: 1, markers: [{ frame: 30, name: 'Step' }], vfx_cues: [{ label: 'Dust' }],
    keys: [
      { frame: 0, ease: 'snap', pose: {
        Torso: { lean: -0.05, twist: 0.049, tilt: 1.24, pos: { forward: -0.005, up: 0.0049, right: 0.017 } },
        Head: { nod: -0.049, turn: 0.05, pos: { right: -0.0049 } },
        RightLeg: { raise: 10.16, spread: 0, swing: -3.66, space: 'root', ground: true, hips: 0.354, ease: { settle: 0.123 } },
      } },
      { frame: 60, pose: { Torso: { lean: 0, pos: {} } } },
    ],
  }
  const original = structuredClone(study)
  const compact = compactStudy(study)
  assert.deepEqual(compact, {
    ...study,
    keys: [
      { frame: 0, ease: 'snap', pose: {
        Torso: { lean: -0.1, tilt: 1.2, pos: { forward: -0.01, right: 0.02 } },
        Head: { turn: 0.1 },
        RightLeg: { raise: 10.2, swing: -3.7, space: 'root', ground: true, hips: 0.354, ease: { settle: 0.123 } },
      } },
      { frame: 60, pose: { Torso: {} } },
    ],
  })
  assert.deepEqual(study, original)
  assert.deepEqual(compactStudy(compact), compact)
})

test('compactStudy leaves reports without keys alone', () => {
  const report = { text: 'Reference', length: 1 }
  assert.equal(compactStudy(report), report)
  assert.deepEqual(compactStudy({ ...report, keys: [] }), { ...report, keys: [] })
})
