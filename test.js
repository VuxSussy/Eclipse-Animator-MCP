// Real MCP clients exercise the HTTP bridge with fake Studio windows.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import { setTimeout as delay } from 'node:timers/promises'
import { Client } from '@modelcontextprotocol/sdk/client/index.js'
import { StdioClientTransport } from '@modelcontextprotocol/sdk/client/stdio.js'

const TOOLS_BUDGET = 26500
const PORT = '44799'
const BRIDGE_URL = `http://127.0.0.1:${PORT}`

async function start(t) {
  const client = new Client({ name: 'test', version: '0' })
  const transport = new StdioClientTransport({ command: process.execPath, args: ['server.js'], env: { ...process.env, ECLIPSE_MCP_PORT: PORT } })
  t.after(() => client.close())
  await client.connect(transport)
  return client
}

function tool(client, name, args = {}, options) {
  return client.callTool({ name, arguments: args }, undefined, options)
}

function data(output) {
  assert.equal(output.isError, undefined, output.content[0]?.text)
  return JSON.parse(output.content[0].text)
}

function studio(id, place = 'Test Place') {
  const query = new URLSearchParams({ session: id, place, place_id: '123', protocol: '2' })
  return {
    async next() {
      const res = await fetch(`${BRIDGE_URL}/poll?${query}`, { signal: AbortSignal.timeout(5000) })
      assert.equal(res.status, 200)
      return res.json()
    },
    async result(cmd, result, error) {
      const res = await fetch(`${BRIDGE_URL}/result?${query}`, {
        method: 'POST',
        body: JSON.stringify(error ? { id: cmd.id, ok: false, error } : { id: cmd.id, ok: true, result }),
      })
      assert.equal(res.status, 204)
    },
    permit(cmd) {
      return fetch(`${BRIDGE_URL}/permit?${query}&id=${cmd.id}`).then(res => res.status)
    },
  }
}

async function waitFor(check) {
  for (let attempt = 0; attempt < 100; attempt++) {
    if (await check()) return
    await delay(20)
  }
  assert.fail('Condition did not become true')
}

async function ready(client, count) {
  await waitFor(async () => data(await tool(client, 'list_studio_sessions')).length === count)
}

test('tool calls round-trip through Studio and preserve clip metadata', { timeout: 10000 }, async t => {
  const client = await start(t)
  const { tools } = await client.listTools()
  for (const name of ['list_rigs', 'list_studio_sessions', 'get_animation', 'optimize_animation', 'save_animation_draft', 'preview_animation', 'import_animation_pack', 'video_to_animation', 'guide', 'edit_animation', 'save_r6_animation', 'smooth_r6_animation', 'study_animation', 'import_r6_kit', 'enhance_animation', 'save_animation']) {
    const entry = tools.find(item => item.name === name)
    assert.ok(entry?.title && entry.annotations, name)
  }

  const plugin = studio('one')
  const first = plugin.next()
  await ready(client, 1)
  const rigs = tool(client, 'list_rigs')
  const parts = ['Head', 'Left Arm', 'Left Leg', 'Right Arm', 'Right Leg', 'Torso']
  const rawRig = { rig: 'Workspace.Rig', rig_id: 'rig:1', r6: true, parts, animations: ['Walk'] }
  const compactRig = { rig: rawRig.rig, rig_id: rawRig.rig_id, type: 'R6', animations: ['Walk'] }
  await plugin.result(await first, [rawRig])
  const listing = await rigs
  assert.deepEqual(data(listing), [compactRig])
  assert.equal(listing.content[0].text, JSON.stringify([compactRig]))
  const oneRig = tool(client, 'list_rigs', { rig: 'rIG' })
  const inspect = await plugin.next()
  assert.deepEqual(inspect.args, {})
  await plugin.result(inspect, [rawRig])
  assert.deepEqual(data(await oneRig), [{ ...compactRig, parts }])
  const noRig = tool(client, 'list_rigs', { rig: 'Missing' })
  await plugin.result(await plugin.next(), [rawRig])
  assert.match((await noRig).content[0].text, /Missing.*Available rigs: Workspace\.Rig/)

  const bad = tool(client, 'get_animation', { rig: 'Nope', name: 'Walk' })
  await plugin.result(await plugin.next(), null, 'rig not found: Nope')
  assert.match((await bad).content[0].text, /rig not found/)

  const guide = tools.find(item => item.name === 'guide')
  assert.equal(guide.annotations.readOnlyHint, true)
  for (const name of ['r6_guide', 'camera_guide', 'vfx_guide', 'cinematic_guide']) {
    assert.ok(!tools.some(entry => entry.name === name))
  }
  const { resources } = await client.listResources()
  assert.ok(resources.some(r => r.uri === 'r6-guide://overview'))
  const quick = new URL('./r6-guide/quick.md', import.meta.url)
  const r6Default = await tool(client, 'guide', { name: 'r6' })
  if (fs.existsSync(quick)) {
    assert.ok(resources.some(r => r.uri === 'r6-guide://quick'))
    assert.equal(r6Default.content[0].text, fs.readFileSync(quick, 'utf8'))
    assert.equal((await client.readResource({ uri: 'r6-guide://quick' })).contents[0].text, r6Default.content[0].text)
  } else {
    assert.equal(r6Default.content[0].text, (await tool(client, 'guide', { name: 'r6', topic: 'overview' })).content[0].text)
    assert.match(r6Default.content[0].text, /^> In Eclipse Animator MCP/)
  }
  const posing = { name: 'r6', topic: 'posing' }
  assert.match((await tool(client, 'guide', posing)).content[0].text, /^> In Eclipse Animator MCP/)
  const partEntries = (await tool(client, 'guide', { ...posing, section: 'part entries' })).content[0].text
  assert.match(partEntries, /^> In Eclipse Animator MCP/)
  assert.match(partEntries, /^### How keys interpolate/m)
  assert.doesNotMatch(partEntries, /^## 3\. Slides/m)
  assert.match((await tool(client, 'guide', { name: 'camera' })).content[0].text, /name: eclipse-camera/)
  const sectionArgs = { name: 'camera', topic: 'shot-design', section: 'CHECKS with' }
  const section = await tool(client, 'guide', sectionArgs)
  assert.match(section.content[0].text, /^## Checks with numbers/)
  assert.doesNotMatch(section.content[0].text, /# Shot design/)
  const missingSection = await tool(client, 'guide', { ...sectionArgs, section: 'missing' })
  assert.equal(missingSection.isError, true)
  assert.match(missingSection.content[0].text, /Sections: Checks with numbers/)
  const missingTopic = await tool(client, 'guide', { name: 'camera', topic: 'missing' })
  assert.equal(missingTopic.isError, true)
  assert.match(missingTopic.content[0].text, /Topics: overview, eclipse-workflow, shot-design, combat, runtime/)
  const matchTopic = { 'eclipse-workflow': /Live Camera Previewer/, 'shot-design': /landing clip/, combat: /Cut on the swing/, runtime: /CameraType.Scriptable/ }
  for (const [topic, match] of Object.entries(matchTopic)) {
    const uri = 'camera-guide://' + topic
    assert.ok(resources.some(resource => resource.uri === uri))
    const result = await tool(client, 'guide', { name: 'camera', topic })
    assert.match(result.content[0].text, match)
    const resource = await client.readResource({ uri })
    assert.equal(resource.contents[0].text, result.content[0].text)
  }
  const cameraPrompt = await client.getPrompt({ name: 'plan_camera', arguments: { scene: 'Landing shot' } })
  assert.match(cameraPrompt.messages[0].content.text, /Landing shot.*guide camera/)

  for (const name of ['list_vfx', 'add_vfx_cues']) {
    const entry = tools.find(item => item.name === name)
    assert.ok(entry?.title && entry.annotations, name)
  }
  for (const topic of ['overview', 'eclipse-workflow', 'timing', 'runtime']) {
    const uri = 'vfx-guide://' + topic
    assert.ok(resources.some(resource => resource.uri === uri))
    const file = topic === 'overview' ? 'SKILL.md' : 'references/' + topic + '.md'
    const result = await tool(client, 'guide', { name: 'vfx', topic: topic === 'overview' ? undefined : topic })
    if (fs.existsSync(new URL('./vfx-guide/' + file, import.meta.url))) {
      const expected = fs.readFileSync(new URL('./vfx-guide/' + file, import.meta.url), 'utf8')
      assert.equal(result.content[0].text, expected)
      assert.equal((await client.readResource({ uri })).contents[0].text, expected)
    } else {
      assert.equal(result.isError, true)
      assert.match(result.content[0].text, /VFX guide page is missing/)
      await assert.rejects(client.readResource({ uri }), /VFX guide page is missing/)
    }
  }
  const vfxPrompt = await client.getPrompt({ name: 'plan_vfx', arguments: { idea: 'Dust on landing' } })
  assert.match(vfxPrompt.messages[0].content.text, /Dust on landing.*guide vfx.*add_vfx_cues/)

  const listArgs = { studio: 'one', rig_id: 'rig:1', root: 'Workspace.Rig' }
  const effects = tool(client, 'list_vfx', listArgs)
  const list = await plugin.next()
  assert.equal(list.tool, 'list_vfx')
  assert.deepEqual(list.args, listArgs)
  await plugin.result(list, { effects: [{ path: 'Workspace.Rig.Foot.Dust' }], truncated: false })
  assert.equal(data(await effects).effects[0].path, 'Workspace.Rig.Foot.Dust')
  const noRoot = tool(client, 'list_vfx', { root: 'Workspace.Missing' })
  await plugin.result(await plugin.next(), null, 'Effect path not found: Workspace.Missing')
  assert.match((await noRoot).content[0].text, /Effect path not found/)

  const dust = { effect: 'ReplicatedStorage.Dust', part: 'Foot', marker: 'Land', label: 'Dust',
    offset: { pos: [0, -1, 0], rot: [0, 90, 0] }, emit_count: 8, emit_delay: 0.05, emit_duration: 0.2 }
  const cueArgs = { studio: 'one', rig_id: 'rig:1', name: 'Walk', cues: [dust], replace: false, draft: true }
  assert.equal((await tool(client, 'add_vfx_cues', { ...cueArgs, rig_id: undefined })).isError, true)
  assert.equal((await tool(client, 'add_vfx_cues', { ...cueArgs, cues: [{ ...dust, time: 0 }] })).isError, true)
  const vfx = tool(client, 'add_vfx_cues', cueArgs)
  const add = await plugin.next()
  assert.equal(add.tool, 'add_vfx_cues')
  assert.deepEqual(add.args, cueArgs)
  await plugin.result(add, { draft_id: 'vfx-draft', cues: [{ label: 'Dust', times: [0.5] }] })
  const effectPreview = await plugin.next()
  assert.equal(effectPreview.tool, 'preview_animation')
  assert.deepEqual(effectPreview.args, { studio: 'one', rig: 'rig:1', draft_id: 'vfx-draft' })
  await plugin.result(effectPreview, { playing: 'Walk', vfx_fired: ['Dust'] })
  assert.deepEqual(data(await vfx).preview, { vfx_fired: ['Dust'] })
  const missingClip = tool(client, 'add_vfx_cues', { ...cueArgs, rig: 'Rig', rig_id: undefined, name: 'Missing' })
  await plugin.result(await plugin.next(), null, 'no animation named Missing on Rig')
  assert.match((await missingClip).content[0].text, /no animation named Missing/)

  const keys = [{ frame: 0, pose: { RightArm: { raise: 10, pos: { forward: 0.2 } } }, ease: { settle: 0.1 } }]
  const markers = [{ frame: 156, name: 'Kick' }]
  for (const [options, weight] of [
    [{ markers }, 'none'],
    [{ markers, weight: 'heavy' }, 'heavy'],
    [{ weight: 'light' }, 'light'],
    [{ markers: [] }, undefined],
    [{}, undefined],
  ]) {
    const args = { rig: 'rig:1', name: 'Wave', keys, ...options }
    const r6 = tool(client, 'save_r6_animation', { ...args, preview: false })
    const command = await plugin.next()
    assert.equal(command.tool, 'save_r6_animation')
    const expected = weight === undefined ? args : { ...args, weight }
    assert.deepEqual(command.args, { studio: 'one', ...expected })
    await plugin.result(command, { saved: 'Wave' })
    assert.equal(data(await r6).saved, 'Wave')
  }

  const enhanced = tool(client, 'enhance_animation', {
    rig: 'Workspace.Rig', name: 'Walk', draft: true, speed: 2, overshoot: 0,
  })
  const read = await plugin.next()
  assert.equal(read.args.studio, 'one')
  await plugin.result(read, {
    rig_id: 'rig:1', loop: false, priority: 'Movement',
    keyframes: [
      { time: 0, name: 'Start', poses: { Arm: { rot: [10, 0, 0], weight: 0.5 } } },
      { time: 1, name: 'End', poses: {}, markers: [{ name: 'Step', value: 'left' }] },
    ],
  })
  const save = await plugin.next()
  assert.equal(save.args.studio, 'one')
  assert.equal(save.args.rig, 'rig:1')
  assert.equal(save.args.draft, true)
  assert.equal(save.args.keyframes[0].poses.Arm.weight, 0.5)
  assert.deepEqual(save.args.keyframes[1], { time: 0.5, name: 'End', poses: {}, markers: [{ name: 'Step', value: 'left' }] })
  assert.equal(save.args.name, 'Walk Enhanced')
  await plugin.result(save, { draft_id: 'draft-1' })
  const enhancedPreview = await plugin.next()
  assert.equal(enhancedPreview.tool, 'preview_animation')
  assert.deepEqual(enhancedPreview.args, { studio: 'one', rig: 'rig:1', draft_id: 'draft-1' })
  await plugin.result(enhancedPreview, { playing: 'Walk Enhanced', seconds: 6 })
  assert.deepEqual(data(await enhanced), { draft_id: 'draft-1', preview: { seconds: 6 } })

  const invalid = await tool(client, 'preview_animation', { rig: 'rig:1' })
  assert.equal(invalid.isError, true)
  const preview = tool(client, 'preview_animation', { rig: 'rig:1', draft_id: 'draft-1', at: 0, vfx: false })
  const play = await plugin.next()
  assert.equal(play.args.draft_id, 'draft-1')
  assert.equal(play.args.vfx, false)
  await plugin.result(play, { at: 0, tip: 'Look at Studio.' })
  assert.deepEqual(data(await preview), { at: 0 })

  const optimizeArgs = { rig: 'rig:1', name: 'Walk', draft: true, rotation_error: 2, position_error: 0.025 }
  const optimize = tool(client, 'optimize_animation', optimizeArgs)
  const optimizeCommand = await plugin.next()
  assert.equal(optimizeCommand.tool, 'optimize_animation')
  assert.deepEqual(optimizeCommand.args, { studio: 'one', ...optimizeArgs })
  await plugin.result(optimizeCommand, { draft_id: 'draft-2', optimization: { keyframes_before: 120, keyframes_after: 35 } })
  const optimizedPreview = await plugin.next()
  assert.equal(optimizedPreview.tool, 'preview_animation')
  assert.deepEqual(optimizedPreview.args, { studio: 'one', rig: 'rig:1', draft_id: 'draft-2' })
  await plugin.result(optimizedPreview, { playing: 'Walk Optimized' })
  assert.equal(data(await optimize).optimization.keyframes_after, 35)
})

test('scene tools validate input and round-trip through Studio', { timeout: 10000 }, async t => {
  const client = await start(t)
  const { tools } = await client.listTools()
  const inputs = {
    save_scene: ['scene', 'overwrite', 'preview'], get_scene: ['name'], list_scenes: [],
    preview_scene: ['name', 'from', 'to', 'at', 'speed', 'loop', 'seconds', 'vfx'], stop_scene: [],
  }
  for (const [name, fields] of Object.entries(inputs)) {
    const entry = tools.find(item => item.name === name)
    assert.ok(entry?.title && entry.description, name)
    assert.deepEqual(Object.keys(entry.inputSchema.properties ?? {}).sort(), ['studio', ...fields].sort())
    const required = fields.filter(field => field === 'name' || field === 'scene')
    assert.deepEqual(entry.inputSchema.required ?? [], required)
    if (name === 'save_scene') {
      assert.match(entry.description, /t is seconds on the scene clock; positions are XYZ studs/)
      assert.doesNotMatch(JSON.stringify(entry.inputSchema), /Scene time in seconds|XYZ in studs/)
    }
    if (name === 'get_scene' || name === 'list_scenes') assert.equal(entry.annotations.readOnlyHint, true)
    if (name === 'preview_scene' || name === 'stop_scene') assert.equal(entry.annotations.destructiveHint, false)
  }

  const scene = {
    name: 'Kickoff', length: 2,
    cast: [{ rig: 'Workspace.Player', clip: 'Kick', start: 0.1, path: [{ t: 0, pos: [0, 0, 0], yaw: 90, ease: 'linear' }] }],
    props: [{ part: 'Workspace.Ball', path: [{ t: 1, pos: [1, 0, 0], yaw: 0, pitch: 10, roll: 20, arc: 2, ease: 'cubicOut', cut: true }] }],
    camera: { keys: [
      { t: 0, eye: [0, 2, 6], look: [0, 1, 0], fov: 40 },
      { t: 1, eye: [2, 2, 6], look_at: { target: 'Workspace.Ball', offset: [0, 1, 0] }, ease: 'sineInOut' },
      { t: 1.5, eye_at: { target: 'Workspace.Ball', offset: [4, 1, 0], lag: 0.1 }, look: [0, 1, 0], ease: 'spline', roll: -8, handheld: 0.6 },
    ] },
    time: [{ t: 0, rate: 0.05 }, { t: 1, rate: 4 }],
    events: [{ t: 1, type: 'Line', text: 'Go!', duration: 1 }, { t: 1, type: 'Kick', push: [0, 0, -1], fov: -8 }],
  }
  for (const [invalid, message] of [
    [{ ...scene, camera: { keys: [{ t: 0, eye: [0, 0, 0] }] } }, /look or look_at/],
    [{ ...scene, camera: { keys: [{ ...scene.camera.keys[0], look_at: { target: 'Ball' } }] } }, /look or look_at/],
    [{ ...scene, camera: { keys: [{ t: 0, look: [0, 0, 0] }] } }, /eye or eye_at/],
    [{ ...scene, cast: [{ ...scene.cast[0], path: [{ t: 0, pos: [0, 0, 0], ease: 'spline' }] }] }, /path\[0\]\.ease/],
    [{ ...scene, time: [{ t: 0, rate: 0.04 }] }, /scene\.time\[0\]\.rate/],
    [{ ...scene, time: [{ t: 0, rate: 4.01 }] }, /scene\.time\[0\]\.rate/],
    [{ ...scene, camera: { keys: [{ ...scene.camera.keys[0], ease: 'bounce' }] } }, /scene\.camera\.keys\[0\]\.ease/],
  ]) {
    const result = await tool(client, 'save_scene', { scene: invalid })
    assert.equal(result.isError, true)
    assert.match(result.content[0].text, message)
  }

  const plugin = studio('scene')
  const { name, length, cast } = scene
  const saved = `ServerStorage.EclipseAnimatorScenes.${name}`
  for (const [toolName, args, expected, forwarded] of [
    ['save_scene', { scene, overwrite: true }, { saved, length, warnings: [] }, { studio: 'scene', scene, overwrite: true }],
    ['get_scene', { name }, { scene, length }],
    ['list_scenes', {}, [{ name, length, cast }]],
    ['preview_scene', { name }, { playing: name, length, from: 0, to: length, warnings: [], tip: 'Replay from the plugin.' },
      { name, from: 0, speed: 1, loop: false, vfx: true }],
    ['preview_scene', { name, from: 0.5, to: 1.5, at: 1, speed: 2, loop: true, seconds: 3, vfx: false },
      { playing: name, length, from: 0.5, to: 1.5, at: 1, warnings: [], tip: 'Replay from the plugin.' }],
    ['stop_scene', {}, { stopped: name }],
    ['stop_scene', {}, { stopped: null }],
  ]) {
    const next = plugin.next()
    await ready(client, 1)
    const result = tool(client, toolName, args)
    const command = await next
    assert.equal(command.tool, toolName)
    assert.deepEqual(command.args, forwarded ?? args)
    await plugin.result(command, expected)
    if (toolName === 'save_scene') {
      const command = await plugin.next()
      assert.equal(command.tool, 'preview_scene')
      assert.deepEqual(command.args, { studio: 'scene', name, from: 0, speed: 1, loop: false, vfx: true })
      await plugin.result(command, { playing: name, length, warnings: [], tip: 'Replay from the plugin.' })
      assert.deepEqual(data(await result), { ...expected, preview: { length, warnings: [] } })
    } else if (toolName === 'preview_scene') {
      const { tip, ...output } = expected
      assert.deepEqual(data(await result), output)
    } else {
      assert.deepEqual(data(await result), expected)
    }
  }
})

test('fight cinematic guide serves every page and its prompt', async t => {
  const client = await start(t)
  const { tools } = await client.listTools()
  const guide = tools.find(item => item.name === 'guide')
  assert.match(guide.description, /cinematic.*two-rigs/)

  const { resources } = await client.listResources()
  for (const topic of ['overview', 'beats', 'breakdown', 'impact', 'render', 'scene', 'story', 'two-rigs']) {
    const uri = 'cinematic-guide://' + topic
    assert.ok(resources.some(resource => resource.uri === uri))
    const file = topic === 'overview' ? 'SKILL.md' : 'references/' + topic + '.md'
    const expected = fs.readFileSync(new URL('./cinematic-guide/' + file, import.meta.url), 'utf8')
    const result = await tool(client, 'guide', { name: 'cinematic', topic })
    assert.equal(result.isError, undefined)
    assert.equal(result.content[0].text, expected)
    assert.equal((await client.readResource({ uri })).contents[0].text, expected)
    if (topic === 'overview') {
      assert.equal((await tool(client, 'guide', { name: 'cinematic' })).content[0].text, expected)
    }
  }

  const { prompts } = await client.listPrompts()
  assert.equal(prompts.find(item => item.name === 'plan_fight_scene')?.title, 'Make a fight cinematic')
  const idea = 'A rooftop clash'
  const name = 'plan_fight_scene'
  const prompt = await client.getPrompt({ name, arguments: { idea } })
  assert.match(prompt.messages[0].content.text, /guide cinematic.*A rooftop clash.*beat sheet.*save_scene.*preview_scene/)
  const withReference = await client.getPrompt({ name, arguments: { idea, reference: 'fight.mp4' } })
  assert.match(withReference.messages[0].content.text, /Break down.*fight\.mp4.*beat sheet/)
})

test('sessions isolate commands across MCP clients and revoke cancelled writes', { timeout: 10000 }, async t => {
  const owner = await start(t)
  const client = await start(t)
  const first = studio('first', 'Forest')
  const second = studio('second', 'Cave')
  const forest = first.next()
  const cave = second.next()
  await ready(client, 2)
  const sessions = data(await tool(client, 'list_studio_sessions'))
  assert.deepEqual(sessions.map(s => s.place).sort(), ['Cave', 'Forest'])
  const ambiguous = await tool(client, 'list_rigs')
  assert.match(ambiguous.content[0].text, /Multiple Studio windows/)

  const controller = new AbortController()
  const target = { studio: 'second', rig: 'Rig', name: 'Walk', keyframes: [{ time: 0, poses: {} }] }
  const running = tool(client, 'save_animation', target, { signal: controller.signal })
  const cancelled = assert.rejects(running)
  const command = await cave
  assert.equal(command.tool, 'save_animation')
  assert.equal(await first.permit(command), 409)
  assert.equal(await second.permit(command), 204)
  controller.abort()
  await cancelled
  await waitFor(async () => (await second.permit(command)) === 409)
  await second.result(command, { saved: 'late' })

  const queuedController = new AbortController()
  const queued = assert.rejects(tool(owner, 'save_animation', target, { signal: queuedController.signal }))
  const firstRigs = tool(owner, 'list_rigs', { studio: 'first' })
  const firstCommand = await forest
  assert.equal(firstCommand.tool, 'list_rigs')
  await first.result(firstCommand, [{ rig: 'ForestRig', rig_id: 'rig:forest', parts: ['Head'], animations: [] }])
  assert.deepEqual(data(await firstRigs), [{ rig: 'ForestRig', rig_id: 'rig:forest', type: 'custom', parts: ['Head'], animations: [] }])
  queuedController.abort()
  await queued

  const secondRigs = tool(owner, 'list_rigs', { studio: 'second' })
  const secondCommand = await second.next()
  assert.equal(secondCommand.tool, 'list_rigs')
  await second.result(secondCommand, [])
  assert.deepEqual(data(await secondRigs), [])
})

test('Studio bridge rejects outdated plugins and accepts protocol 2', { timeout: 10000 }, async t => {
  const client = await start(t)
  const controller = new AbortController()
  const poll = fetch(`${BRIDGE_URL}/poll?session=one`, { signal: controller.signal })
  const closed = assert.rejects(poll, { name: 'AbortError' })
  try {
    await ready(client, 1)
    const [session] = data(await tool(client, 'list_studio_sessions'))
    assert.equal(session.plugin_protocol, 0)
    const outdated = await tool(client, 'list_rigs', { studio: 'one' })
    assert.equal(outdated.isError, true)
    assert.equal(outdated.content[0].text, 'The Eclipse Animator MCP plugin in Studio is out of date. Run the installer again (install.command / install.bat, or node setup.js), then restart Studio.')
  } finally {
    controller.abort()
    await closed
  }

  const plugin = studio('one')
  const next = plugin.next()
  await waitFor(async () => data(await tool(client, 'list_studio_sessions'))[0]?.plugin_protocol === 2)
  const rigs = tool(client, 'list_rigs', { studio: 'one' })
  const command = await next
  assert.equal(command.tool, 'list_rigs')
  await plugin.result(command, [])
  assert.deepEqual(data(await rigs), [])
})

test('the plugin model carries the R6 kit and VFX module', async () => {
  const { pluginModel } = await import('./plugin/model.js')
  const xml = pluginModel()
  for (const m of ['R6Bridge', 'R6Clip', 'R6Quality', 'R6Study', 'CombatMoves', 'Locomotion', 'Vfx']) assert.match(xml, new RegExp(`<string name="Name">${m}</string>`))
  assert.match(xml, /require\(script:WaitForChild\("R6"\)/)
})

test('tool definitions and instructions stay within their size budgets', async t => {
  const client = await start(t)
  const { tools } = await client.listTools()
  for (const { name, inputSchema, ...tool } of tools) {
    assert.equal(Object.hasOwn(inputSchema, '$schema'), false, name)
    assert.equal(Object.hasOwn(tool, 'execution'), false, name)
  }
  const size = JSON.stringify(tools).length
  assert.ok(size <= TOOLS_BUDGET, `tools/list has ${size} characters (budget ${TOOLS_BUDGET})`)
  const instructions = client.getInstructions()
  assert.ok(instructions?.length && instructions.length <= 1400, `Instructions have ${instructions?.length} characters`)
})

const rawAnimation = {
  rig_id: 'rig:1', priority: 'Movement', loop: false,
  keyframes: [
    { time: 0, name: 'Keyframe', poses: { Head: { pos: [0, 0, 0], rot: [0, 0, 0], easing: 'Linear', direction: 'In' } } },
    { time: 0.5, name: 'Step', poses: { Head: { rot: [10.04, 0, 0], weight: 0.5 }, Arm: { rot: [5, 0, 0] } },
      markers: [{ name: 'Step', value: 'left' }] },
    { time: 1, name: 'Keyframe', poses: { Arm: {} } },
  ],
  ignored: ['Root'],
}

test('get_animation compacts poses and applies read filters on the server', { timeout: 10000 }, async t => {
  const client = await start(t)
  const plugin = studio('read')
  let queued = plugin.next()
  await ready(client, 1)
  const target = { rig: 'Rig', name: 'Walk' }
  let full
  for (const [params, check] of [
    [{}, result => {
      assert.deepEqual(result.keyframes[0], { time: 0, poses: { Head: {} } })
      full = result
    }],
    [{ parts: ['head'], from: 0.5, to: 0.5 }, result => assert.deepEqual(result.keyframes, [
      { time: 0.5, name: 'Step', poses: { Head: { rot: [10, 0, 0], weight: 0.5 } }, markers: [{ name: 'Step', value: 'left' }] },
    ])],
    [{ detail: 'summary' }, result => {
      assert.equal(result.keyframe_count, 3)
      assert.equal(result.parts.Head.keys, 2)
      assert.deepEqual(result.markers, [{ time: 0.5, name: 'Step', value: 'left' }])
      assert.equal(result.keyframes, undefined)
    }],
  ]) {
    const result = tool(client, 'get_animation', { ...target, ...params })
    const command = await (queued ?? plugin.next())
    queued = undefined
    assert.equal(command.tool, 'get_animation')
    assert.deepEqual(command.args, target)
    await plugin.result(command, rawAnimation)
    const clip = data(await result)
    assert.equal(clip.length, 1)
    assert.deepEqual(clip.ignored, ['Root'])
    check(clip)
  }

  const roundTrip = tool(client, 'save_animation', { ...full, rig: 'Rig', name: 'Walk Copy', preview: false })
  const write = await plugin.next()
  assert.equal(write.tool, 'save_animation')
  assert.deepEqual(write.args.keyframes, full.keyframes)
  await plugin.result(write, { saved: 'Walk Copy' })
  assert.deepEqual(data(await roundTrip), { saved: 'Walk Copy' })
})

test('save_animation expands defaults and previews in the same window even when preview fails', { timeout: 10000 }, async t => {
  const client = await start(t)
  const plugin = studio('write')
  const first = plugin.next()
  await ready(client, 1)
  const target = { rig: 'Rig', name: 'Walk' }
  const saved = 'Workspace.Rig.AnimSaves.Walk'
  const write = tool(client, 'save_animation', {
    ...target, easing: 'Cubic', direction: 'InOut',
    keyframes: [
      { time: 0, easing: 'Bounce', poses: { Head: { direction: 'Out' }, Arm: {} } },
      { time: 1, direction: 'In', poses: { Head: { easing: 'Linear' }, Arm: {} } },
      { time: 2, poses: { Head: {} } },
    ],
  })
  const command = await first
  assert.equal(command.tool, 'save_animation')
  assert.deepEqual(command.args, { studio: 'write', ...target, keyframes: [
    { time: 0, poses: { Head: { easing: 'Bounce', direction: 'Out' }, Arm: { easing: 'Bounce', direction: 'InOut' } } },
    { time: 1, poses: { Head: { easing: 'Linear', direction: 'In' }, Arm: { easing: 'Cubic', direction: 'In' } } },
    { time: 2, poses: { Head: { easing: 'Cubic', direction: 'InOut' } } },
  ] })
  await plugin.result(command, { saved, rig_id: 'rig:1' })

  const other = studio('other')
  const pending = other.next()
  await ready(client, 2)
  const play = await plugin.next()
  assert.equal(play.tool, 'preview_animation')
  assert.deepEqual(play.args, { studio: 'write', rig: 'rig:1', name: 'Walk' })
  await plugin.result(play, { playing: 'Walk', at: 0, tip: 'Look at Studio.', seconds: 6, vfx_fired: [] })
  assert.deepEqual(data(await write), { saved, rig_id: 'rig:1', preview: { seconds: 6 } })

  const failing = tool(client, 'save_animation', { studio: 'write', ...target, keyframes: [{ time: 0, poses: { Head: {} } }] })
  const second = await plugin.next()
  assert.deepEqual(second.args.keyframes, [{ time: 0, poses: { Head: {} } }])
  await plugin.result(second, { saved })
  const badPlay = await plugin.next()
  assert.deepEqual(badPlay.args, { studio: 'write', ...target })
  await plugin.result(badPlay, null, 'Preview unavailable')
  assert.deepEqual(data(await failing), { saved, preview_error: 'Preview unavailable' })

  const list = tool(client, 'list_rigs', { studio: 'other' })
  await other.result(await pending, [])
  assert.deepEqual(data(await list), [])
})

test('edit_animation edits raw keys in place, saves copies and protects Eclipse projects', { timeout: 10000 }, async t => {
  const client = await start(t)
  const plugin = studio('edit')
  const first = plugin.next()
  await ready(client, 1)
  const target = { rig: 'Rig', name: 'Walk' }
  const ops = [
    { op: 'add', part: 'head', rot: [2, 0, 0], pos: [0, 0.5, 0], from: 0.5 },
    { op: 'scale', part: 'head', factor: 2, pos: true, from: 0.5 },
  ]
  const edit = tool(client, 'edit_animation', { ...target, ops, loop: true, priority: 'Action' })
  const read = await first
  assert.equal(read.tool, 'get_animation')
  assert.deepEqual(read.args, { studio: 'edit', ...target })
  await plugin.result(read, rawAnimation)
  const save = await plugin.next()
  assert.equal(save.tool, 'save_animation')
  assert.deepEqual(save.args, {
    studio: 'edit', rig: 'rig:1', name: 'Walk', overwrite: true, loop: true, priority: 'Action',
    keyframes: rawAnimation.keyframes.map(frame => frame.time !== 0.5 ? frame : {
      ...frame, poses: { ...frame.poses, Head: { rot: [24.08, 0, 0], pos: [0, 1, 0], weight: 0.5 } },
    }),
  })
  await plugin.result(save, { saved: 'Walk' })
  const play = await plugin.next()
  assert.equal(play.tool, 'preview_animation')
  assert.deepEqual(play.args, { studio: 'edit', rig: 'rig:1', name: 'Walk' })
  await plugin.result(play, { seconds: 6 })
  const result = data(await edit)
  assert.deepEqual(result.preview, { seconds: 6 })
  assert.match(result.changes[0], /Head/)

  const invalid = tool(client, 'edit_animation', { ...target, ops: [{ op: 'retime' }] })
  const invalidRead = await plugin.next()
  assert.equal(invalidRead.tool, 'get_animation')
  await plugin.result(invalidRead, rawAnimation)
  const error = await invalid
  assert.equal(error.isError, true)
  assert.equal(error.content[0].text, 'ops[0] (retime): factor must be a number from 0.1 to 10')

  const project = { ...rawAnimation, eclipse_project: true }
  const protect = tool(client, 'edit_animation', { ...target, ops })
  await plugin.result(await plugin.next(), project)
  const blocked = await protect
  assert.equal(blocked.isError, true)
  assert.equal(blocked.content[0].text, 'Walk is an Eclipse Animator project. Pass new_name to save the edit as a new clip.')

  const copy = tool(client, 'edit_animation', { ...target, ops, new_name: 'Walk 2', overwrite: false, preview: false })
  await plugin.result(await plugin.next(), project)
  const copySave = await plugin.next()
  assert.equal(copySave.tool, 'save_animation')
  assert.equal(copySave.args.name, 'Walk 2')
  assert.equal(copySave.args.overwrite, false)
  assert.equal(copySave.args.preview, undefined)
  await plugin.result(copySave, { saved: 'Walk 2' })
  assert.equal(data(await copy).saved, 'Walk 2')
})

test('study_animation compacts returned keys and keeps report data', { timeout: 10000 }, async t => {
  const client = await start(t)
  const plugin = studio('study')
  const first = plugin.next()
  await ready(client, 1)
  const args = { rig: 'Rig', name: 'Walk', frames: [0, 30] }
  const study = tool(client, 'study_animation', args)
  const command = await first
  assert.equal(command.tool, 'study_animation')
  assert.deepEqual(command.args, args)
  const report = {
    text: 'Walk', length: 0.5, markers: [{ frame: 30, name: 'Step' }], vfx_cues: [{ label: 'Dust' }],
    keys: [
      { frame: 0, pose: { Torso: { lean: 0.04, pos: { up: 0.004 } } } },
      { frame: 30, pose: { RightLeg: { swing: -3.66, pos: { forward: 0.125, right: -0.004 }, space: 'root' } } },
    ],
  }
  await plugin.result(command, report)
  assert.deepEqual(data(await study), {
    ...report,
    keys: [
      { frame: 0, pose: { Torso: {} } },
      { frame: 30, pose: { RightLeg: { swing: -3.7, pos: { forward: 0.13 }, space: 'root' } } },
    ],
  })
})

test('R6 saves keep effective specs and apply base patches before preview', { timeout: 10000 }, async t => {
  const client = await start(t)
  const plugin = studio('r6')
  const first = plugin.next()
  await ready(client, 1)
  const keys = [
    { frame: 0, pose: { Torso: { lean: 1 }, RightArm: { raise: 10 } }, ease: 'heavy' },
    { frame: 5, pose: { Head: { nod: 1 } } },
    { frame: 10, pose: { Torso: { lean: 0 } }, ease: 'snap' },
  ]
  const initial = tool(client, 'save_r6_animation', { rig: 'Rig', name: 'Wave', keys, preview: false, draft: true })
  const init = await first
  assert.deepEqual(init.args, { studio: 'r6', rig: 'Rig', name: 'Wave', keys, draft: true })
  await plugin.result(init, { draft_id: 'wave' })
  assert.equal(data(await initial).draft_id, 'wave')

  const markers = [{ frame: 10, name: 'Hit' }]
  const update = tool(client, 'save_r6_animation', {
    rig: 'Rig', name: 'Wave 2', base: 'Wave', remove_frames: [5], markers,
    keys: [{ frame: 0, pose: { RightArm: { raise: 20 } } }, { frame: 10, pose: { Torso: null }, ease: null }],
  })
  const patch = await plugin.next()
  assert.equal(patch.tool, 'save_r6_animation')
  assert.deepEqual(patch.args, {
    studio: 'r6', rig: 'Rig', name: 'Wave 2', markers, weight: 'none',
    keys: [{ frame: 0, pose: { Torso: { lean: 1 }, RightArm: { raise: 20 } }, ease: 'heavy' }, { frame: 10, pose: {} }],
  })
  await plugin.result(patch, { saved: 'Wave 2' })
  const play = await plugin.next()
  assert.equal(play.tool, 'preview_animation')
  assert.deepEqual(play.args, { studio: 'r6', rig: 'Rig', name: 'Wave 2' })
  await plugin.result(play, { seconds: 6 })
  assert.deepEqual(data(await update), { saved: 'Wave 2', preview: { seconds: 6 } })

  const missing = await tool(client, 'save_r6_animation', { rig: 'Rig', name: 'Wave 3', base: 'Unknown' })
  assert.equal(missing.isError, true)
  assert.equal(missing.content[0].text, 'No keys kept for "Unknown" in this chat. Send all keys, or read them with study_animation fit.')
  const noKeys = await tool(client, 'save_r6_animation', { rig: 'Rig', name: 'Empty' })
  assert.equal(noKeys.isError, true)
  assert.match(noKeys.content[0].text, /Provide keys or base/)
})

test('draft commit previews only when requested and smooth uses its default name', { timeout: 10000 }, async t => {
  const client = await start(t)
  const plugin = studio('draft')
  const first = plugin.next()
  await ready(client, 1)
  const args = { rig: 'Rig', draft_id: 'wave' }
  const saved = 'Workspace.Rig.AnimSaves.Wave'
  const draft = tool(client, 'save_animation_draft', args)
  const write = await first
  assert.equal(write.tool, 'save_animation_draft')
  assert.deepEqual(write.args, { studio: 'draft', ...args })
  await plugin.result(write, { saved })
  assert.deepEqual(data(await draft), { saved })

  const show = tool(client, 'save_animation_draft', { ...args, preview: true })
  await plugin.result(await plugin.next(), { saved })
  const play = await plugin.next()
  assert.equal(play.tool, 'preview_animation')
  assert.deepEqual(play.args, { studio: 'draft', rig: 'Rig', name: 'Wave' })
  await plugin.result(play, { seconds: 6, vfx_fired: {} })
  assert.deepEqual(data(await show), { saved, preview: { seconds: 6 } })

  const smooth = tool(client, 'smooth_r6_animation', { rig: 'Rig', name: 'Wave' })
  const smoothSave = await plugin.next()
  assert.equal(smoothSave.tool, 'smooth_r6_animation')
  await plugin.result(smoothSave, { saved: 'Wave Smooth' })
  const smoothPlay = await plugin.next()
  assert.deepEqual(smoothPlay.args, { studio: 'draft', rig: 'Rig', name: 'Wave Smooth' })
  await plugin.result(smoothPlay, { seconds: 6 })
  assert.equal(data(await smooth).preview.seconds, 6)

  const skipped = tool(client, 'optimize_animation', { rig: 'Rig', name: 'Wave' })
  await plugin.result(await plugin.next(), { skipped: 'Wave Optimized' })
  assert.deepEqual(data(await skipped), { skipped: 'Wave Optimized' })
})
