import http from 'node:http'
import { randomUUID } from 'node:crypto'
import { setTimeout as delay } from 'node:timers/promises'

const SESSION_IDLE_MS = 45_000
const POLL_MS = 20_000
const MAX_BODY_BYTES = 32 * 1024 * 1024
export const REQUIRED_PROTOCOL = 2

async function readJSON(req) {
  const chunks = []
  let size = 0
  for await (const chunk of req) {
    size += chunk.length
    if (size > MAX_BODY_BYTES) throw new Error('Studio bridge payload exceeds 32 MiB')
    chunks.push(chunk)
  }
  return JSON.parse(Buffer.concat(chunks).toString('utf8'))
}

export async function createStudioBridge(port) {
  const sessions = new Map()
  const pending = new Map()

  function liveSessions() {
    const now = Date.now()
    for (const [id, session] of sessions) {
      if (!session.poll && !session.queue.length && session.busyUntil < now && session.lastSeen + SESSION_IDLE_MS < now) {
        sessions.delete(id)
      }
    }
    return [...sessions.values()]
  }

  function dispatch(session) {
    if (!session.poll || !session.queue.length) return
    const job = session.queue.shift()
    job.delivered = true
    session.busyUntil = job.command.deadline
    session.poll(job.command)
  }

  async function run(tool, args, seconds, signal) {
    signal?.throwIfAborted()
    let studios = liveSessions()
    if (tool === '$sessions') return studios.map(({ id, place, placeId, protocol }) => ({ studio: id, place, place_id: placeId, plugin_protocol: protocol }))
    // Studio retries its long poll every two seconds while the server starts.
    if (!args.studio && studios.length === 0) {
      const until = Date.now() + 2500
      while (studios.length === 0 && Date.now() < until) {
        await delay(100, undefined, { signal })
        studios = liveSessions()
      }
    }
    const session = args.studio ? sessions.get(args.studio) : studios.length === 1 ? studios[0] : undefined
    if (!session) {
      if (args.studio) throw new Error('That Studio session disconnected. Call list_studio_sessions and select the place again.')
      if (studios.length > 1) throw new Error('Multiple Studio windows are connected. Call list_studio_sessions and pass the studio ID.')
      throw new Error('Roblox Studio is not connected. Open Studio with the current Eclipse Animator MCP plugin and allow HTTP requests.')
    }
    if (session.protocol < REQUIRED_PROTOCOL) {
      throw new Error('The Eclipse Animator MCP plugin in Studio is out of date. Run the installer again (install.command / install.bat, or node setup.js), then restart Studio.')
    }
    if (tool === '$select') return session.id

    const id = randomUUID()
    const command = { id, tool, args, deadline: Date.now() + seconds * 1000 }
    return new Promise((resolve, reject) => {
      const finish = (error, value) => {
        clearTimeout(timer)
        signal?.removeEventListener('abort', abort)
        pending.delete(id)
        const index = session.queue.indexOf(job)
        if (index >= 0) session.queue.splice(index, 1)
        if (error) reject(error)
        else resolve(value)
      }
      const abort = () => finish(signal.reason ?? new Error('Studio request cancelled'))
      const job = { command, session, finish, delivered: false }
      const timer = setTimeout(() => finish(new Error(job.delivered
        ? `Roblox Studio did not finish in ${seconds}s. Check which clips were saved before retrying.`
        : `Roblox Studio did not pick up the command in ${seconds}s. Check the selected window.`)), seconds * 1000)
      pending.set(id, job)
      signal?.addEventListener('abort', abort, { once: true })
      session.queue.push(job)
      dispatch(session)
    })
  }

  const bridge = http.createServer(async (req, res) => {
    const url = new URL(req.url, 'http://localhost')
    const sessionId = url.searchParams.get('session')
    const respond = (code, value) => {
      if (res.destroyed) return
      res.setHeader('cache-control', 'no-store')
      if (value === undefined) res.writeHead(code).end()
      else res.writeHead(code, { 'content-type': 'application/json' }).end(JSON.stringify(value))
    }
    try {
      if (req.method === 'GET' && url.pathname === '/poll') {
        if (!sessionId || sessionId.length > 100) return respond(400)
        liveSessions()
        let session = sessions.get(sessionId)
        if (!session) {
          session = { id: sessionId, queue: [], busyUntil: 0 }
          sessions.set(sessionId, session)
        }
        session.place = (url.searchParams.get('place') || 'Untitled').slice(0, 200)
        session.placeId = url.searchParams.get('place_id') || '0'
        const protocol = Number(url.searchParams.get('protocol'))
        session.protocol = Number.isFinite(protocol) ? protocol : 0
        session.lastSeen = Date.now()
        session.busyUntil = 0
        session.poll?.()
        const complete = command => {
          clearTimeout(idle)
          if (session.poll === complete) session.poll = null
          respond(command ? 200 : 204, command)
        }
        const idle = setTimeout(complete, POLL_MS)
        res.on('close', () => {
          clearTimeout(idle)
          if (session.poll === complete) session.poll = null
        })
        session.poll = complete
        dispatch(session)
        return
      }
      if (req.method === 'GET' && url.pathname === '/permit') {
        const job = pending.get(url.searchParams.get('id'))
        if (job?.delivered && job.session.id === sessionId && Date.now() < job.command.deadline) return respond(204)
        return respond(409)
      }
      if (req.method === 'POST' && url.pathname === '/result') {
        const { id, ok, result, error } = await readJSON(req)
        const job = pending.get(id)
        if (job?.delivered && job.session.id === sessionId && typeof ok === 'boolean') {
          job.session.lastSeen = Date.now()
          job.session.busyUntil = 0
          job.finish(ok ? null : new Error(String(error || 'Studio command failed')), result)
        }
        return respond(204)
      }
      if (req.method === 'POST' && url.pathname === '/send') {
        const controller = new AbortController()
        res.on('close', () => controller.abort())
        const { tool, args = {}, seconds = 30 } = await readJSON(req)
        if (typeof tool !== 'string' || !args || typeof args !== 'object' || !Number.isFinite(seconds) || seconds <= 0 || seconds > 300) {
          return respond(400)
        }
        try {
          return respond(200, { ok: true, result: await run(tool, args, seconds, controller.signal) })
        } catch (error) {
          return respond(200, { ok: false, error: error.message })
        }
      }
      return respond(404)
    } catch {
      return respond(400)
    }
  })

  let listening
  function listen() {
    if (bridge.listening) return Promise.resolve(true)
    if (!listening) {
      listening = new Promise((resolve, reject) => {
        const onError = error => {
          bridge.off('listening', onListening)
          if (error.code === 'EADDRINUSE') resolve(false)
          else reject(error)
        }
        const onListening = () => { bridge.off('error', onError); resolve(true) }
        bridge.once('error', onError).once('listening', onListening).listen(port, '127.0.0.1')
      }).finally(() => { listening = undefined })
    }
    return listening
  }
  await listen()

  return async (tool, args, seconds = 30, signal) => {
    signal?.throwIfAborted()
    if (await listen()) return run(tool, args, seconds, signal)
    const controller = new AbortController()
    const abort = () => controller.abort(signal.reason)
    signal?.throwIfAborted()
    signal?.addEventListener('abort', abort, { once: true })
    const timer = setTimeout(() => controller.abort(new Error('Studio bridge relay timed out. Check Studio before retrying.')), (seconds + 2) * 1000)
    try {
      const response = await fetch(`http://127.0.0.1:${port}/send`, {
        method: 'POST',
        body: JSON.stringify({ tool, args, seconds }),
        signal: controller.signal,
      })
      const out = await response.json().catch(() => null)
      controller.signal.throwIfAborted()
      if (!out) throw new Error(`Port ${port} is busy with another program. Set matching ports in the MCP server and the Studio plugin.`)
      if (!out.ok) throw new Error(out.error)
      return out.result
    } finally {
      clearTimeout(timer)
      signal?.removeEventListener('abort', abort)
    }
  }
}
