// Real MCP clients exercise the HTTP bridge with fake Studio windows.
import { test } from 'node:test'
import assert from 'node:assert/strict'
import fs from 'node:fs'
import { setTimeout as delay } from 'node:timers/promises'
import { Client } from '@modelcontextprotocol/sdk/client/index.js'
import { StdioClientTransport } from '@modelcontextprotocol/sdk/client/stdio.js'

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
  const query = new URLSearchParams({ session: id, place, place_id: '123' })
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
  for (const name of ['list_rigs', 'list_studio_sessions', 'get_animation', 'optimize_animation', 'save_animation_draft', 'preview_animation', 'import_animation_pack', 'video_to_animation', 'r6_guide', 'save_r6_animation', 'smooth_r6_animation', 'study_animation', 'import_r6_kit', 'enhance_animation', 'save_animation']) {
    const entry = tools.find(item => item.name === name)
    assert.ok(entry?.title && entry.annotations, name)
  }

  const plugin = studio('one')
  const first = plugin.next()
  await ready(client, 1)
  const rigs = tool(client, 'list_rigs')
  await plugin.result(await first, [{ rig: 'Workspace.Rig', rig_id: 'rig:1' }])
  assert.deepEqual(data(await rigs), [{ rig: 'Workspace.Rig', rig_id: 'rig:1' }])

  const bad = tool(client, 'get_animation', { rig: 'Nope', name: 'Walk' })
  await plugin.result(await plugin.next(), null, 'rig not found: Nope')
  assert.match((await bad).content[0].text, /rig not found/)

  const guide = await tool(client, 'r6_guide', { topic: 'posing' })
  assert.match(guide.content[0].text, /save_r6_animation/)
  const { resources } = await client.listResources()
  assert.ok(resources.some(r => r.uri === 'r6-guide://overview'))

  const camera = tools.find(item => item.name === 'camera_guide')
  assert.equal(camera.annotations.readOnlyHint, true)
  assert.match((await tool(client, 'camera_guide')).content[0].text, /name: eclipse-camera/)
  const matchTopic = { 'eclipse-workflow': /Live Camera Previewer/, 'shot-design': /landing clip/, runtime: /CameraType.Scriptable/ }
  for (const [topic, match] of Object.entries(matchTopic)) {
    const uri = 'camera-guide://' + topic
    assert.ok(resources.some(resource => resource.uri === uri))
    const result = await tool(client, 'camera_guide', { topic })
    assert.match(result.content[0].text, match)
    const resource = await client.readResource({ uri })
    assert.equal(resource.contents[0].text, result.content[0].text)
  }
  const cameraPrompt = await client.getPrompt({ name: 'plan_camera', arguments: { scene: 'Landing shot' } })
  assert.match(cameraPrompt.messages[0].content.text, /Landing shot.*camera_guide/)

  for (const name of ['vfx_guide', 'list_vfx', 'add_vfx_cues']) {
    const entry = tools.find(item => item.name === name)
    assert.ok(entry?.title && entry.annotations, name)
  }
  for (const topic of ['overview', 'eclipse-workflow', 'timing', 'runtime']) {
    const uri = 'vfx-guide://' + topic
    assert.ok(resources.some(resource => resource.uri === uri))
    const file = topic === 'overview' ? 'SKILL.md' : 'references/' + topic + '.md'
    const result = await tool(client, 'vfx_guide', topic === 'overview' ? {} : { topic })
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
  assert.match(vfxPrompt.messages[0].content.text, /Dust on landing.*vfx_guide.*add_vfx_cues/)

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
  assert.equal(data(await vfx).draft_id, 'vfx-draft')
  const missingClip = tool(client, 'add_vfx_cues', { ...cueArgs, rig: 'Rig', rig_id: undefined, name: 'Missing' })
  await plugin.result(await plugin.next(), null, 'no animation named Missing on Rig')
  assert.match((await missingClip).content[0].text, /no animation named Missing/)

  const keys = [{ frame: 0, pose: { RightArm: { raise: 10, pos: { forward: 0.2 } } }, ease: { settle: 0.1 } }]
  const r6 = tool(client, 'save_r6_animation', { rig: 'rig:1', name: 'Wave', keys, weight: 'heavy' })
  const r6Command = await plugin.next()
  assert.deepEqual(r6Command.args.keys, keys)
  await plugin.result(r6Command, { saved: 'Wave' })
  assert.equal(data(await r6).saved, 'Wave')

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
  await plugin.result(save, { draft_id: 'draft-1' })
  assert.equal(data(await enhanced).draft_id, 'draft-1')

  const invalid = await tool(client, 'preview_animation', { rig: 'rig:1' })
  assert.equal(invalid.isError, true)
  const preview = tool(client, 'preview_animation', { rig: 'rig:1', draft_id: 'draft-1', at: 0, vfx: false })
  const play = await plugin.next()
  assert.equal(play.args.draft_id, 'draft-1')
  assert.equal(play.args.vfx, false)
  await plugin.result(play, { at: 0 })
  assert.equal(data(await preview).at, 0)

  const optimizeArgs = { rig: 'rig:1', name: 'Walk', draft: true, rotation_error: 2, position_error: 0.025 }
  const optimize = tool(client, 'optimize_animation', optimizeArgs)
  const optimizeCommand = await plugin.next()
  assert.equal(optimizeCommand.tool, 'optimize_animation')
  assert.deepEqual(optimizeCommand.args, optimizeArgs)
  await plugin.result(optimizeCommand, { draft_id: 'draft-2', optimization: { keyframes_before: 120, keyframes_after: 35 } })
  assert.equal(data(await optimize).optimization.keyframes_after, 35)
})

test('fight cinematic guide serves every page and its prompt', async t => {
  const client = await start(t)
  const { tools } = await client.listTools()
  const cinematic = tools.find(item => item.name === 'cinematic_guide')
  assert.equal(cinematic?.title, 'Fight cinematic guide')
  assert.equal(cinematic.annotations.readOnlyHint, true)

  const { resources } = await client.listResources()
  for (const topic of ['overview', 'breakdown', 'beats', 'impact', 'two-rigs']) {
    const uri = 'cinematic-guide://' + topic
    assert.ok(resources.some(resource => resource.uri === uri))
    const file = topic === 'overview' ? 'SKILL.md' : 'references/' + topic + '.md'
    const expected = fs.readFileSync(new URL('./cinematic-guide/' + file, import.meta.url), 'utf8')
    const result = await tool(client, 'cinematic_guide', { topic })
    assert.equal(result.isError, undefined)
    assert.equal(result.content[0].text, expected)
    assert.equal((await client.readResource({ uri })).contents[0].text, expected)
    if (topic === 'overview') {
      assert.equal((await tool(client, 'cinematic_guide')).content[0].text, expected)
    }
  }

  const { prompts } = await client.listPrompts()
  assert.equal(prompts.find(item => item.name === 'plan_fight_scene')?.title, 'Make a fight cinematic')
  const idea = 'A rooftop clash'
  const name = 'plan_fight_scene'
  const prompt = await client.getPrompt({ name, arguments: { idea } })
  assert.match(prompt.messages[0].content.text, /cinematic_guide.*A rooftop clash.*beat sheet.*preview_animation/)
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
  await first.result(firstCommand, ['ForestRig'])
  assert.deepEqual(data(await firstRigs), ['ForestRig'])
  queuedController.abort()
  await queued

  const secondRigs = tool(owner, 'list_rigs', { studio: 'second' })
  const secondCommand = await second.next()
  assert.equal(secondCommand.tool, 'list_rigs')
  await second.result(secondCommand, ['CaveRig'])
  assert.deepEqual(data(await secondRigs), ['CaveRig'])
})

test('the plugin model carries the R6 kit and VFX module', async () => {
  const { pluginModel } = await import('./plugin/model.js')
  const xml = pluginModel()
  for (const m of ['R6Bridge', 'R6Clip', 'R6Quality', 'R6Study', 'CombatMoves', 'Locomotion', 'Vfx']) assert.match(xml, new RegExp(`<string name="Name">${m}</string>`))
  assert.match(xml, /require\(script:WaitForChild\("R6"\)/)
})
