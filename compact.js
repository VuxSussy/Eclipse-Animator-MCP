const R6 = ['Head', 'Left Arm', 'Left Leg', 'Right Arm', 'Right Leg', 'Torso']
const R15 = ['Head', 'UpperTorso', 'LowerTorso', ...['Left', 'Right'].flatMap(side =>
  ['UpperArm', 'LowerArm', 'Hand', 'UpperLeg', 'LowerLeg', 'Foot'].map(part => side + part),
)]

function hasParts(parts, standard) {
  return parts?.length === standard.length && standard.every(part => parts.includes(part))
}

export function compactRigs(rigs, { rig } = {}) {
  return rigs.filter(entry => rig === undefined || entry.rig_id === rig || entry.rig === rig ||
    entry.rig.split('.').at(-1).toLowerCase() === rig.toLowerCase(),
  ).map(({ rig: name, rig_id, r6, parts, bones, animations }) => {
    const type = r6 && hasParts(parts, R6) ? 'R6' : hasParts(parts, R15) ? 'R15' : 'custom'
    return {
      rig: name, rig_id, type,
      ...(type === 'custom' || rig !== undefined ? { parts } : {}),
      ...(bones === undefined ? {} : { bones }),
      animations,
    }
  })
}

function round(value, factor) {
  return Math.sign(value) * Math.round(Math.abs(value) * factor) / factor || 0
}

function roundedVector(vector, factor) {
  return vector.map(value => round(value, factor))
}

function compactPose({ pos, rot, easing, direction, weight }) {
  return {
    ...(pos?.some(v => Math.abs(v) >= 5e-4) ? { pos: roundedVector(pos, 1000) } : {}),
    ...(rot?.some(v => Math.abs(v) >= 0.05) ? { rot: roundedVector(rot, 10) } : {}),
    ...(easing && easing !== 'Linear' ? { easing } : {}),
    ...(direction && direction !== 'In' ? { direction } : {}),
    ...(weight === undefined ? {} : { weight }),
  }
}

const zero = [0, 0, 0]

function summary(keyframes) {
  const stats = new Map()
  const markers = []
  for (const { time, poses, markers: frameMarkers } of keyframes) {
    markers.push(...(frameMarkers ?? []).map(({ name, value }) => ({
      time, name, ...(value === undefined ? {} : { value }),
    })))
    for (const [part, { rot = zero, pos = zero, easing = 'Linear', direction = 'In' }] of Object.entries(poses)) {
      if (!stats.has(part)) {
        stats.set(part, { keys: 0, rot_min: [...rot], rot_max: [...rot], pos_min: [...pos], pos_max: [...pos], easings: new Set() })
      }
      const entry = stats.get(part)
      entry.keys++
      for (let axis = 0; axis < 3; axis++) {
        entry.rot_min[axis] = Math.min(entry.rot_min[axis], rot[axis])
        entry.rot_max[axis] = Math.max(entry.rot_max[axis], rot[axis])
        entry.pos_min[axis] = Math.min(entry.pos_min[axis], pos[axis])
        entry.pos_max[axis] = Math.max(entry.pos_max[axis], pos[axis])
      }
      if (easing !== 'Linear' || direction !== 'In') entry.easings.add(easing + ' ' + direction)
    }
  }
  const parts = Object.fromEntries([...stats].map(([part, { keys, rot_min, rot_max, pos_min, pos_max, easings }]) => [
    part, {
      keys, rot_min: roundedVector(rot_min, 10), rot_max: roundedVector(rot_max, 10),
      ...(pos_min.some(Boolean) || pos_max.some(Boolean) ? {
        pos_min: roundedVector(pos_min, 1000), pos_max: roundedVector(pos_max, 1000),
      } : {}),
      ...(easings.size ? { easings: [...easings] } : {}),
    },
  ]))
  const count = keyframes.length
  return {
    keyframe_count: count, parts, markers,
    note: `${count} keyframes, so this is a summary. Pass parts and from/to, or detail:"full".`,
  }
}

export function compactAnimation(anim, { parts, from = -Infinity, to = Infinity, detail = 'auto', maxKeyframes = 40 } = {}) {
  const { rig_id, loop, priority, vfx_cues, ignored, eclipse_project } = anim
  const source = Array.isArray(anim.keyframes) ? anim.keyframes : []
  const names = parts && new Set(parts.map(part => part.toLowerCase()))
  const keyframes = source.filter(({ time }) => time >= from && time <= to).map(({ time, name, poses, markers }) => ({
    time,
    ...(name && name !== 'Keyframe' ? { name } : {}),
    ...(markers?.length ? { markers } : {}),
    poses: Object.fromEntries(Object.entries(poses ?? {}).filter(([part]) => !names || names.has(part.toLowerCase()))),
  })).filter(frame => Object.keys(frame.poses).length || frame.markers?.length)
  const frames = detail === 'summary' || (detail === 'auto' && keyframes.length > maxKeyframes)
    ? summary(keyframes)
    : { keyframes: keyframes.map(frame => ({
      ...frame, poses: Object.fromEntries(Object.entries(frame.poses).map(([part, pose]) => [part, compactPose(pose)])),
    })) }
  return {
    rig_id, loop, priority, length: source.at(-1)?.time ?? 0, ...frames,
    ...(vfx_cues === undefined ? {} : { vfx_cues }),
    ...(ignored === undefined ? {} : { ignored }),
    ...(eclipse_project === undefined ? {} : { eclipse_project }),
  }
}

const studyAngles = ['lean', 'twist', 'tilt', 'nod', 'turn', 'raise', 'spread', 'swing']
const studyAxes = ['forward', 'up', 'right']

function roundFields(fields, names, factor, threshold) {
  for (const name of names) {
    const value = fields[name]
    if (typeof value !== 'number') continue
    if (Math.abs(value) < threshold) delete fields[name]
    else fields[name] = round(value, factor)
  }
}

export function compactStudy(result) {
  if (!Array.isArray(result.keys)) return result
  return {
    ...result,
    keys: result.keys.map(key => ({
      ...key,
      pose: Object.fromEntries(Object.entries(key.pose).map(([part, { pos, ...entry }]) => {
        roundFields(entry, studyAngles, 10, 0.05)
        if (pos) {
          const axes = { ...pos }
          roundFields(axes, studyAxes, 100, 0.005)
          if (Object.keys(axes).length) entry.pos = axes
        }
        return [part, entry]
      })),
    })),
  }
}
