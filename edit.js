const EPS = 1 / 240
const EASINGS = ['Linear', 'Constant', 'Elastic', 'Cubic', 'Bounce', 'CubicV2']
const DIRECTIONS = ['In', 'Out', 'InOut']
const SPEC_FIELDS = ['markers', 'lead', 'meta', 'loop', 'priority', 'curve', 'tension', 'weight', 'require_clean']

function round(value, digits) {
  const power = 10 ** digits
  const scaled = value * power
  return Number.isFinite(scaled) ? Math.round(scaled) / power || 0 : value
}

function number(value, field, min = -Infinity, max = Infinity) {
  if (!Number.isFinite(value) || value < min || value > max) {
    if (max !== Infinity) throw new Error(`${field} must be a number from ${min} to ${max}`)
    if (min === 0) throw new Error(`${field} must be a nonnegative number`)
    throw new Error(`${field} must be a finite number`)
  }
  return value
}

function name(value, field) {
  if (typeof value !== 'string' || !value.trim()) throw new Error(`${field} must be a nonempty string`)
  return value
}

function optionalBoolean(value, field) {
  if (value !== undefined && typeof value !== 'boolean') throw new Error(`${field} must be true or false`)
}

function vectorFields(op) {
  const fields = {}
  for (const field of ['rot', 'pos']) {
    const value = op[field]
    if (value === undefined) continue
    if (!Array.isArray(value) || value.length !== 3 || ![...value].every(Number.isFinite)) {
      throw new Error(`${field} must contain three finite numbers`)
    }
    fields[field] = value
  }
  return fields
}

function easingFields(op, required = false) {
  const fields = {}
  if (required || op.easing !== undefined) {
    if (!EASINGS.includes(op.easing)) throw new Error(`easing must be one of ${EASINGS.join(', ')}`)
    fields.easing = op.easing
  }
  if (op.direction !== undefined) {
    if (!DIRECTIONS.includes(op.direction)) throw new Error(`direction must be one of ${DIRECTIONS.join(', ')}`)
    fields.direction = op.direction
  }
  return fields
}

function mergeFrames(frames) {
  let count = 0
  for (const frame of frames.sort((a, b) => a.time - b.time)) {
    const previous = frames[count - 1]
    if (previous && frame.time <= previous.time + EPS) {
      previous.poses = { ...previous.poses, ...frame.poses }
      if (frame.name !== undefined) previous.name = frame.name
      if (frame.markers?.length) previous.markers = [...(previous.markers ?? []), ...frame.markers]
    } else {
      frames[count++] = frame
    }
  }
  frames.length = count
  return frames
}

function findFrame(frames, time) {
  let closest
  for (const frame of frames) {
    if (frame.time > time + EPS) break
    if (frame.time >= time - EPS && (!closest || Math.abs(frame.time - time) < Math.abs(closest.time - time))) {
      closest = frame
    }
  }
  return closest
}

function requireFrame(frames, time) {
  const frame = findFrame(frames, time)
  if (!frame) throw new Error(`no keyframe at ${round(time, 4)}s`)
  return frame
}

function getOrInsertFrame(frames, time) {
  const existing = findFrame(frames, time)
  if (existing) return existing

  const frame = { time, poses: {} }
  const index = frames.findIndex(key => key.time > time)
  frames.splice(index === -1 ? frames.length : index, 0, frame)
  return frame
}

function resolvePart(frames, part, allowNew = false) {
  name(part, 'part')
  const lower = part.toLowerCase()
  let match
  for (const { poses } of frames) {
    if (Object.hasOwn(poses, part)) return part
    match ??= Object.keys(poses).find(key => key.toLowerCase() === lower)
  }
  if (match !== undefined) return match
  if (allowNew) return part
  throw new Error(`unknown part ${part}`)
}

function range(op, defaultFrom, defaultTo) {
  const from = op.from === undefined ? defaultFrom : number(op.from, 'from', 0)
  const to = op.to === undefined ? defaultTo : number(op.to, 'to', 0)
  if (from > to) throw new Error('from must be at or before to')
  return [from, to]
}

function editPoses(frames, op, edit) {
  const part = op.part === undefined ? undefined : resolvePart(frames, op.part)
  const [from, to] = range(op, 0, Infinity)
  let count = 0
  for (const frame of frames) {
    if (frame.time < from - EPS || frame.time > to + EPS) continue
    for (const [key, pose] of Object.entries(frame.poses)) {
      if (part !== undefined && key !== part) continue
      edit(pose)
      count++
    }
  }
  if (!count) throw new Error('no poses matched')
  return { part, count }
}

const seconds = time => `${round(time, 4)}s`

const edits = {
  set(frames, op) {
    const time = number(op.time, 'time', 0)
    const part = resolvePart(frames, op.part, true)
    const fields = { ...vectorFields(op), ...easingFields(op) }
    if (!Object.keys(fields).length) throw new Error('give rot, pos, easing, or direction')
    const frame = getOrInsertFrame(frames, time)
    const pose = Object.hasOwn(frame.poses, part)
      ? frame.poses[part]
      : { rot: [0, 0, 0], pos: [0, 0, 0], easing: 'Linear', direction: 'In' }
    frame.poses = { ...frame.poses, [part]: { ...pose, ...fields } }
    return `set ${part} at ${seconds(frame.time)}`
  },

  add(frames, op) {
    name(op.part, 'part')
    const fields = Object.entries(vectorFields(op))
    if (!fields.length) throw new Error('give rot or pos')
    const { part, count } = editPoses(frames, op, pose => {
      for (const [field, offset] of fields) {
        pose[field] = offset.map((value, axis) => number(value + (pose[field]?.[axis] ?? 0), field))
      }
    })
    const offsets = fields.map(([field, value]) => `${field} [${value.join(',')}]`).join(' and ')
    return `added ${offsets} to ${part} on ${count} keys`
  },

  scale(frames, op) {
    const { factor } = op
    if (!Number.isFinite(factor) || factor <= 0 || factor > 4) {
      throw new Error('factor must be greater than 0 and at most 4')
    }
    optionalBoolean(op.pos, 'pos')
    const { part, count } = editPoses(frames, op, pose => {
      if (pose.rot !== undefined) pose.rot = pose.rot.map(value => number(value * factor, 'rot'))
      if (op.pos && pose.pos !== undefined) pose.pos = pose.pos.map(value => number(value * factor, 'pos'))
    })
    return `scaled ${count} poses${part === undefined ? '' : ` for ${part}`} x${factor}`
  },

  remove(frames, op) {
    const frame = requireFrame(frames, number(op.time, 'time', 0))
    if (op.part !== undefined) {
      const part = resolvePart(frames, op.part)
      if (!Object.hasOwn(frame.poses, part)) throw new Error(`no pose for ${part} at ${seconds(frame.time)}`)
      delete frame.poses[part]
      return `removed ${part} at ${seconds(frame.time)}`
    }
    if (frames.length === 1) throw new Error('cannot remove the last keyframe')
    frames.splice(frames.indexOf(frame), 1)
    return `removed keyframe at ${seconds(frame.time)}`
  },

  retime(frames, op) {
    const factor = number(op.factor, 'factor', 0.1, 10)
    const [from, to] = range(op, 0, frames.at(-1).time)
    if (from === to) throw new Error('from must be before to')
    if (frames.at(-1).time < from) throw new Error('no keyframes matched')
    const shift = (to - from) * (factor - 1)
    for (const frame of frames) {
      if (frame.time < from) continue
      const time = frame.time <= to ? from + (frame.time - from) * factor : frame.time + shift
      frame.time = number(time, 'new time', 0)
    }
    mergeFrames(frames)
    return `retimed ${round(from, 4)}-${seconds(to)} x${factor} (clip now ${seconds(frames.at(-1).time)})`
  },

  ease(frames, op) {
    const fields = easingFields(op, true)
    const { part, count } = editPoses(frames, op, pose => Object.assign(pose, fields))
    return `set ${fields.easing}${fields.direction ? ` ${fields.direction}` : ''} on ${count} poses${part === undefined ? '' : ` for ${part}`}`
  },

  copy(frames, op) {
    const from = requireFrame(frames, number(op.from_time, 'from_time', 0))
    const time = number(op.to_time, 'to_time', 0)
    let parts = Object.keys(from.poses)
    if (op.parts !== undefined) {
      if (!Array.isArray(op.parts) || !op.parts.length) throw new Error('parts must be a nonempty list of part names')
      parts = [...new Set([...op.parts].map(part => resolvePart(frames, part)))]
    }
    if (!parts.length) throw new Error('no poses to copy')
    const poses = Object.fromEntries(parts.map(part => {
      if (!Object.hasOwn(from.poses, part)) throw new Error(`no pose for ${part} at ${seconds(from.time)}`)
      return [part, structuredClone(from.poses[part])]
    }))
    const to = getOrInsertFrame(frames, time)
    to.poses = { ...to.poses, ...poses }
    return `copied ${parts.length} poses from ${seconds(from.time)} to ${seconds(to.time)}`
  },

  marker(frames, op) {
    const markerName = name(op.name, 'name')
    optionalBoolean(op.remove, 'remove')
    if (op.value !== undefined && typeof op.value !== 'string') throw new Error('value must be text')
    if (op.remove) {
      const targets = op.time === undefined ? frames : [requireFrame(frames, number(op.time, 'time', 0))]
      let count = 0
      for (const frame of targets) {
        if (!frame.markers) continue
        const remaining = frame.markers.filter(marker => marker.name !== markerName)
        count += frame.markers.length - remaining.length
        if (remaining.length) frame.markers = remaining
        else delete frame.markers
      }
      if (!count) throw new Error(`no marker named ${markerName} found`)
      return `removed ${count} markers named ${markerName}`
    }
    const frame = getOrInsertFrame(frames, number(op.time, 'time', 0))
    const marker = { name: markerName }
    if (op.value !== undefined) marker.value = op.value
    frame.markers ??= []
    frame.markers.push(marker)
    return `added marker ${markerName} at ${seconds(frame.time)}`
  },
}

export function applyEdits(anim, ops, options = {}) {
  if (!Array.isArray(anim.keyframes) || !anim.keyframes.length) throw new Error('animation needs at least one keyframe')
  if (!Array.isArray(ops)) throw new Error('ops must be a list of edits')

  const keyframes = mergeFrames(structuredClone(anim.keyframes).map(({ time, name, markers, poses }) => ({
    time: number(time, 'keyframe time', 0),
    ...(name === undefined ? {} : { name }),
    ...(markers === undefined ? {} : { markers }),
    poses: { ...poses },
  })))
  const changes = []
  for (const [index, op] of ops.entries()) {
    const kind = op?.op
    try {
      if (!op || typeof op !== 'object' || Array.isArray(op)) throw new Error('edit must be an object')
      if (typeof kind !== 'string' || !kind) throw new Error('give an edit name')
      if (!Object.hasOwn(edits, kind)) throw new Error('unknown edit')
      changes.push(edits[kind](keyframes, structuredClone(op)))
    } catch (error) {
      const label = typeof kind === 'object' && kind !== null ? 'invalid op' : String(kind)
      throw new Error(`ops[${index}] (${label}): ${error.message}`)
    }
  }

  for (const frame of keyframes) frame.time = round(frame.time, 4)
  mergeFrames(keyframes)
  for (const { poses } of keyframes) {
    for (const pose of Object.values(poses)) {
      if (pose.rot !== undefined) pose.rot = pose.rot.map(value => round(value, 3))
      if (pose.pos !== undefined) pose.pos = pose.pos.map(value => round(value, 4))
    }
  }
  return {
    keyframes,
    loop: options.loop === undefined ? anim.loop : options.loop,
    priority: options.priority === undefined ? anim.priority : options.priority,
    changes,
  }
}

export function mergeR6(base, patch) {
  const keys = new Map((base.keys ?? []).map(key => [key.frame, structuredClone(key)]))
  for (const frame of new Set(patch.remove_frames ?? [])) {
    if (!keys.delete(frame)) throw new Error(`no key at frame ${frame}`)
  }

  for (const patchKey of patch.keys ?? []) {
    const { frame, pose, ease } = structuredClone(patchKey)
    const key = keys.get(frame) ?? { frame, pose: {} }
    const parts = { ...key.pose, ...pose }
    for (const [part, entry] of Object.entries(parts)) {
      if (entry === null) delete parts[part]
    }
    key.pose = parts
    if (Object.hasOwn(patchKey, 'ease')) {
      if (ease === null) delete key.ease
      else key.ease = ease
    }
    keys.set(frame, key)
  }

  if (!keys.size) throw new Error('animation needs at least one key')
  const spec = { keys: [...keys.values()].sort((a, b) => a.frame - b.frame) }
  for (const field of SPEC_FIELDS) {
    const value = patch[field] === undefined ? base[field] : patch[field]
    if (value !== undefined && value !== null) spec[field] = structuredClone(value)
  }
  return spec
}
