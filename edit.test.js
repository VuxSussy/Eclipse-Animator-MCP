import { test } from 'node:test'
import assert from 'node:assert/strict'
import { applyEdits, mergeR6 } from './edit.js'

const pose = (rot = [0, 0, 0], pos = [0, 0, 0]) => ({ rot, pos, easing: 'Linear', direction: 'In' })
const clip = {
  rig_id: 'Rig',
  loop: true,
  priority: 'Action',
  keyframes: [
    { time: 0, name: 'Start', poses: { Arm: { ...pose([1, 2, 3], [1, 0, 0]), weight: 0.5 }, Head: pose() } },
    { time: 0.5, poses: { Arm: pose([4, 5, 6], [2, 0, 0]) }, markers: [{ name: 'Hit', value: 'first' }] },
    { time: 1, poses: { Head: pose([10, 0, 0]) }, markers: [{ name: 'Hit' }, { name: 'End' }] },
  ],
}

test('set matches within EPS, updates only supplied fields, and inserts new parts and keys', () => {
  const out = applyEdits(clip, [
    { op: 'set', time: 0.003, part: 'arm', direction: 'Out' },
    { op: 'set', time: 0.8, part: 'NewPart', rot: [7, 0, 0] },
    { op: 'set', time: 0.2, part: 'head', easing: 'Elastic' },
    { op: 'set', time: 0.801, part: 'newpart', pos: [0, 1, 0] },
  ])
  assert.deepEqual(out.keyframes.map(frame => frame.time), [0, 0.2, 0.5, 0.8, 1])
  assert.deepEqual(out.keyframes[0].poses.Arm, { ...clip.keyframes[0].poses.Arm, direction: 'Out' })
  assert.deepEqual(out.keyframes[1].poses.Head, { ...pose(), easing: 'Elastic' })
  assert.deepEqual(out.keyframes[3].poses, { NewPart: pose([7, 0, 0], [0, 1, 0]) })
  assert.deepEqual(out.changes, ['set Arm at 0s', 'set NewPart at 0.8s', 'set Head at 0.2s', 'set NewPart at 0.8s'])
})

test('part lookup prefers an exact match anywhere in the clip', () => {
  const anim = { keyframes: [{ time: 0, poses: { arm: pose() } }, { time: 1, poses: { Arm: pose() } }] }
  const out = applyEdits(anim, [{ op: 'add', part: 'Arm', rot: [1, 0, 0] }])
  assert.deepEqual(out.keyframes[0].poses.arm.rot, [0, 0, 0])
  assert.deepEqual(out.keyframes[1].poses.Arm.rot, [1, 0, 0])
})

test('coincident source keys merge with the later name and pose', () => {
  const anim = {
    keyframes: [
      { time: 1, name: 'First', poses: { Arm: pose(), Head: pose() }, markers: [{ name: 'Cue' }] },
      { time: 1 + 1 / 240, name: 'Second', poses: { Arm: pose([1, 0, 0]) } },
    ],
  }
  assert.deepEqual(applyEdits(anim, []).keyframes, [
    { time: 1, name: 'Second', poses: { Arm: pose([1, 0, 0]), Head: pose() }, markers: [{ name: 'Cue' }] },
  ])
})

test('add and scale apply in order to existing poses in their ranges', () => {
  const out = applyEdits(clip, [
    { op: 'add', part: 'aRM', from: 0.502, to: 0.502, rot: [-2, 0, 1], pos: [0.5, 0, 0] },
    { op: 'scale', factor: 2, from: 0.5, pos: true },
    { op: 'scale', factor: 0.5, part: 'Arm', to: 0.5 },
  ])
  assert.deepEqual(out.keyframes[0].poses.Arm, { ...clip.keyframes[0].poses.Arm, rot: [0.5, 1, 1.5] })
  assert.deepEqual(out.keyframes[1].poses.Arm, pose([2, 5, 7], [5, 0, 0]))
  assert.deepEqual(out.keyframes[2].poses.Head.rot, [20, 0, 0])
  assert.equal(out.changes[0], 'added rot [-2,0,1] and pos [0.5,0,0] to Arm on 1 keys')
})

test('remove can drop a pose without dropping its key, or drop the whole key', () => {
  const out = applyEdits(clip, [
    { op: 'remove', time: 0.501, part: 'arm' },
    { op: 'remove', time: 1 },
  ])
  assert.deepEqual(out.keyframes, [
    clip.keyframes[0],
    { time: 0.5, poses: {}, markers: [{ name: 'Hit', value: 'first' }] },
  ])
  assert.throws(() => applyEdits(out, [
    { op: 'remove', time: 0 },
    { op: 'remove', time: 0.5 },
  ]), /ops\[1\] \(remove\): cannot remove the last keyframe/)
})

test('retime compresses the selected section and shifts later keys with their markers', () => {
  const out = applyEdits(clip, [{ op: 'retime', factor: 0.5, from: 0.2, to: 0.6 }])
  assert.deepEqual(out.keyframes.map(frame => frame.time), [0, 0.35, 0.8])
  assert.deepEqual(out.keyframes[2].markers, clip.keyframes[2].markers)
  assert.deepEqual(out.changes, ['retimed 0.2-0.6s x0.5 (clip now 0.8s)'])
  assert.deepEqual(applyEdits(clip, [{ op: 'retime', factor: 2 }]).keyframes.map(frame => frame.time), [0, 1, 2])
})

test('retime merges nearby keys, keeping later poses and all markers for the next edit', () => {
  const anim = {
    keyframes: [
      { time: 0, name: 'Start', poses: { Arm: pose(), Head: pose() }, markers: [{ name: 'First' }] },
      { time: 0.02, poses: { Arm: pose([1, 2, 3]) }, markers: [{ name: 'Second' }] },
      { time: 0.2, poses: {} },
    ],
  }
  const out = applyEdits(anim, [
    { op: 'retime', factor: 0.1 },
    { op: 'add', part: 'Arm', rot: [10, 0, 0], to: 0 },
  ])
  assert.deepEqual(out.keyframes, [
    { time: 0, name: 'Start', poses: { Arm: pose([11, 2, 3]), Head: pose() }, markers: [{ name: 'First' }, { name: 'Second' }] },
    { time: 0.02, poses: {} },
  ])
})

test('ease updates selected poses and preserves direction when omitted', () => {
  const out = applyEdits(clip, [
    { op: 'ease', easing: 'CubicV2', direction: 'InOut', from: 0.5 },
    { op: 'ease', part: 'Arm', easing: 'Constant', from: 0.5 },
  ])
  assert.equal(out.keyframes[0].poses.Arm.easing, 'Linear')
  assert.equal(out.keyframes[1].poses.Arm.easing, 'Constant')
  assert.equal(out.keyframes[1].poses.Arm.direction, 'InOut')
  assert.equal(out.keyframes[2].poses.Head.easing, 'CubicV2')
})

test('copy replaces selected poses, preserves other data, and can create a loop key', () => {
  const out = applyEdits(clip, [
    { op: 'copy', from_time: 0.001, to_time: 0.5, parts: ['hEAD'] },
    { op: 'copy', from_time: 0, to_time: 2 },
    { op: 'add', part: 'Arm', to: 0, rot: [1, 0, 0] },
  ])
  assert.deepEqual(out.keyframes[1], { ...clip.keyframes[1], poses: { ...clip.keyframes[1].poses, Head: pose() } })
  assert.deepEqual(out.keyframes[3], { time: 2, poses: clip.keyframes[0].poses })
  assert.notStrictEqual(out.keyframes[3].poses.Head.rot, out.keyframes[0].poses.Head.rot)
})

test('marker adds on new and existing keys and removes at one time or everywhere', () => {
  const out = applyEdits(clip, [
    { op: 'marker', name: 'Cue', time: 0.25, value: '' },
    { op: 'marker', name: 'Cue', time: 0.501 },
    { op: 'marker', name: 'Hit', time: 1, remove: true },
    { op: 'marker', name: 'Cue', remove: true },
    { op: 'marker', name: 'Ready', time: 0.25 },
  ])
  assert.deepEqual(out.keyframes[1], { time: 0.25, poses: {}, markers: [{ name: 'Ready' }] })
  assert.deepEqual(out.keyframes[2].markers, [{ name: 'Hit', value: 'first' }])
  assert.deepEqual(out.keyframes[3].markers, [{ name: 'End' }])
})

test('invalid edits report their index, operation, and reason', () => {
  const cases = [
    [{ op: 'set', time: -1, part: 'Arm', pos: [1, 2, 3] }, 'time must be a nonnegative number'],
    [{ op: 'set', time: 0, part: 'Arm' }, 'give rot, pos, easing, or direction'],
    [{ op: 'set', time: 0, part: 'Arm', rot: [0, NaN, 0] }, 'rot must contain three finite numbers'],
    [{ op: 'add', part: 'Arm', from: 0.8, pos: [0, 1, 0] }, 'no poses matched'],
    [{ op: 'add', part: 'Leg', pos: [0, 1, 0] }, 'unknown part Leg'],
    [{ op: 'scale', factor: 0 }, 'factor must be greater than 0 and at most 4'],
    [{ op: 'scale', factor: 2, pos: 'yes' }, 'pos must be true or false'],
    [{ op: 'scale', factor: 2, from: 0.8, to: 0.9 }, 'no poses matched'],
    [{ op: 'remove', time: 0.3 }, 'no keyframe at 0.3s'],
    [{ op: 'remove', time: 0.5, part: 'Head' }, 'no pose for Head at 0.5s'],
    [{ op: 'retime', factor: Infinity }, 'factor must be a number from 0.1 to 10'],
    [{ op: 'retime', factor: 2, from: 0.5, to: 0.5 }, 'from must be before to'],
    [{ op: 'ease', easing: 'Smooth' }, 'easing must be one of Linear, Constant, Elastic, Cubic, Bounce, CubicV2'],
    [{ op: 'ease', easing: 'Linear', direction: 'Up' }, 'direction must be one of In, Out, InOut'],
    [{ op: 'copy', from_time: 0.25, to_time: 1 }, 'no keyframe at 0.25s'],
    [{ op: 'copy', from_time: 0.5, to_time: 1, parts: ['Head'] }, 'no pose for Head at 0.5s'],
    [{ op: 'marker', name: 'Missing', remove: true }, 'no marker named Missing found'],
    [{ op: 'marker', name: 'Cue' }, 'time must be a nonnegative number'],
    [{ op: 'marker', name: 'Cue', time: 0, value: 7 }, 'value must be text'],
    [{ op: 'toString' }, 'unknown edit'],
    [{}, 'give an edit name'],
  ]
  for (const [op, reason] of cases) {
    assert.throws(() => applyEdits(clip, [{ op: 'marker', name: 'Cue', time: 0 }, op]), {
      message: `ops[1] (${op.op}): ${reason}`,
    })
  }
})

test('rounds output, merges keys that round within EPS, and applies clip options', () => {
  const out = applyEdits(clip, [
    { op: 'set', time: 0.123456, part: 'Arm', rot: [1.23456, -2.34567, -0.00001], pos: [1.123456, -2.234567, 0] },
    { op: 'set', time: 0.12764, part: 'Arm', rot: [11.11111, 0, 0] },
  ], { loop: false, priority: 'Movement' })
  assert.deepEqual(out.keyframes.map(frame => frame.time), [0, 0.1235, 0.5, 1])
  assert.deepEqual(out.keyframes[1].poses.Arm, pose([11.111, 0, 0]))
  assert.equal(out.loop, false)
  assert.equal(out.priority, 'Movement')
  const rounded = applyEdits(clip, [
    { op: 'set', time: 0.123456, part: 'Arm', rot: [1.23456, -2.34567, -0.00001], pos: [1.123456, -2.234567, 0] },
  ], { loop: undefined, priority: undefined })
  assert.deepEqual(rounded.keyframes[1].poses.Arm, pose([1.235, -2.346, 0], [1.1235, -2.2346, 0]))
  assert.equal(rounded.loop, true)
  assert.equal(rounded.priority, 'Action')
})

test('applyEdits leaves both inputs independent of the returned frames', () => {
  const anim = structuredClone(clip)
  const ops = [{ op: 'set', part: 'Arm', time: 0, rot: [1, 2, 3] }]
  const originalOps = structuredClone(ops)
  const out = applyEdits(anim, ops)
  out.keyframes[0].poses.Arm.rot[0] = 999
  out.keyframes[0].poses.Arm.pos[0] = 999
  out.keyframes[1].markers[0].name = 'Changed'
  assert.deepEqual(anim, clip)
  assert.deepEqual(ops, originalOps)
})

test('mergeR6 replaces parts and clears null parts, ease, and spec fields', () => {
  const base = {
    name: 'saved', studio: 'local', overwrite: true,
    keys: [
      { frame: 10, pose: { Head: { nod: 5 } } },
      { frame: 0, pose: { Torso: { lean: 10, twist: 15 }, RightArm: { swing: 20 }, Head: { nod: 5 } }, ease: 'snap' },
      { frame: 4, pose: { RightArm: { swing: 40 } }, ease: 'heavy' },
      { frame: 6, pose: { LeftArm: { raise: 30 } }, ease: 'auto' },
    ],
    markers: [{ frame: 10, name: 'Old' }],
    lead: { Torso: 1 },
    loop: true,
    priority: 'Action',
    meta: { hit: 10 },
  }
  const patch = {
    remove_frames: [10],
    keys: [
      { frame: 2, pose: { Head: { nod: 10 }, RightLeg: null }, ease: 'sineInOut' },
      { frame: 0, pose: { Torso: { twist: 30 }, RightArm: null }, ease: { settle: 0.1 } },
      { frame: 4, pose: {}, ease: null },
      { frame: 6, pose: { RightArm: { raise: 20 } } },
    ],
    markers: [{ frame: 4, name: 'New' }],
    lead: null,
    loop: false,
    priority: undefined,
    require_clean: true,
    draft: true,
    preview: true,
    base: 'stored',
  }
  const originalBase = structuredClone(base)
  const originalPatch = structuredClone(patch)
  const merged = mergeR6(base, patch)
  assert.deepEqual(merged, {
    keys: [
      { frame: 0, pose: { Torso: { twist: 30 }, Head: { nod: 5 } }, ease: { settle: 0.1 } },
      { frame: 2, pose: { Head: { nod: 10 } }, ease: 'sineInOut' },
      { frame: 4, pose: { RightArm: { swing: 40 } } },
      { frame: 6, pose: { LeftArm: { raise: 30 }, RightArm: { raise: 20 } }, ease: 'auto' },
    ],
    markers: [{ frame: 4, name: 'New' }],
    loop: false,
    priority: 'Action',
    meta: { hit: 10 },
    require_clean: true,
  })
  merged.keys[0].pose.Torso.twist = 0
  merged.keys[0].pose.Head.nod = 0
  merged.keys[0].ease.settle = 0
  merged.markers[0].name = 'Changed'
  merged.meta.hit = 0
  assert.deepEqual(base, originalBase)
  assert.deepEqual(patch, originalPatch)
})

test('mergeR6 removes frames before applying patch keys and errors on missing or empty keys', () => {
  const base = { keys: [{ frame: 0, pose: { Head: { nod: 10 } }, ease: 'snap' }] }
  assert.deepEqual(mergeR6(base, {
    remove_frames: [0],
    keys: [{ frame: 0, pose: { LeftLeg: { raise: 10 } }, ease: null }],
  }), { keys: [{ frame: 0, pose: { LeftLeg: { raise: 10 } } }] })
  assert.throws(() => mergeR6(base, { remove_frames: [1] }), /no key at frame 1/)
  assert.throws(() => mergeR6(base, { remove_frames: [0] }), /animation needs at least one key/)
})
