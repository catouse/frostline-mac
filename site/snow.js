import { createAurora } from './aurora.js'

const { sin, cos, PI, random } = Math

// Keep the ledge in the same coordinate system at every window size.
const span = 640

function fit(canvas, width, height, scale) {
  canvas.width = Math.max(1, Math.round(width * scale))
  canvas.height = Math.max(1, Math.round(height * scale))
  const ctx = canvas.getContext('2d')
  ctx.scale(canvas.width / width, canvas.height / height)
  return ctx
}

function snowbank(canvas, truck, isPaused) {
  const cache = document.createElement('canvas')
  const dent = new Float32Array(span + 1)
  const rim = new Float32Array(span + 1)
  const top = new Float32Array(span + 1)
  let ctx, height, base, dirty, brushed, previous

  function resize(width, h) {
    height = h * span / width
    base = height - 7 * span / width + 1
    ctx = fit(canvas, span, height, Math.min(2, devicePixelRatio) * width / span)
    cache.width = canvas.width
    cache.height = canvas.height
    for (let x = 0; x <= span; x++) {
      const distance = Math.min(x, span - x)
      const u = x + (truck ? 0 : 127)
      const corner = 29 - Math.sqrt(29 ** 2 - Math.max(0, 29 - distance) ** 2)
      const frost = sin(u * 0.16) + 0.55 * sin(u * 0.43) + 0.6 * random()
      rim[x] = base + corner + 0.9 * sin(u / 8) + frost
      top[x] = base + corner - 25 - 3.1 * sin(u / 14) - 3 * sin(u / 44) + frost
    }
    dirty = true
  }

  // Rasterize the snow only when it changes. The truck and spray move independently.
  function paint() {
    const c = cache.getContext('2d')
    c.save()
    c.scale(cache.width / span, cache.height / height)
    c.clearRect(0, 0, span, height)
    c.beginPath()
    for (let x = 0; x <= span; x++) {
      c.lineTo(x, top[x] + (rim[x] - top[x]) * dent[x])
    }
    for (let x = span; x >= 0; x--) c.lineTo(x, rim[x])
    c.closePath()
    c.clip()
    const ice = c.createLinearGradient(0, base - 28, 0, base + 4)
    ice.addColorStop(0, '#fff')
    ice.addColorStop(0.44, '#eef5ff')
    ice.addColorStop(0.83, '#b1cbf4')
    ice.addColorStop(1, '#819fcd')
    c.fillStyle = ice
    c.fillRect(0, 0, span, height)
    c.scale(1, 0.44)
    for (let i = 0; i < 64; i++) {
      const x = (i * 73) % span
      const y = (base - 11 + 8 * sin(i * 13)) / 0.44
      const puff = c.createRadialGradient(x, y, 0, x, y, 15 + 9 * cos(i))
      puff.addColorStop(0, '#ffffffaf')
      puff.addColorStop(1, '#ffffff00')
      c.fillStyle = puff
      c.fillRect(x - 24, y - 24, 48, 48)
    }
    c.restore()
  }

  function brush(event) {
    if (!ctx || isPaused()) return
    const bounds = canvas.getBoundingClientRect()
    const x = (event.clientX - bounds.left) * span / bounds.width
    const y = (event.clientY - bounds.top) * height / bounds.height
    if (y < base - 39 || y > base + 9) {
      previous = undefined
      return
    }
    const from = Math.min(previous ?? x, x)
    const to = Math.max(previous ?? x, x)
    for (let i = Math.max(0, Math.floor(from - 26)); i <= Math.min(span, to + 26); i++) {
      const distance = Math.max(from - i, i - to, 0)
      dent[i] = Math.max(dent[i], 0.93 * Math.max(0, 1 - (distance / 26) ** 2))
    }
    previous = x
    brushed = true
  }
  canvas.addEventListener('pointerdown', brush)
  canvas.addEventListener('pointermove', brush)
  for (const event of ['pointerleave', 'pointerup', 'pointercancel']) {
    canvas.addEventListener(event, () => { previous = undefined })
  }

  function draw(t, dt) {
    if (!ctx || !(dirty || brushed || truck)) return
    if (dirty || brushed) paint()
    dirty = false
    if (brushed) {
      brushed = false
      for (let x = 0; x <= span; x++) {
        dent[x] = Math.max(0, dent[x] - dt / 4)
        if (dent[x]) brushed = true
      }
      if (!brushed) dirty = true
    }
    ctx.clearRect(0, 0, span, height)
    ctx.drawImage(cache, 0, 0, span, height)
    if (!truck?.naturalWidth) return
    const x = 436 + 9 * sin(t * 0.78)
    const rear = Math.round(x + 22), front = Math.round(x + 66)
    const y = Math.max(top[rear] + 19 * dent[rear], top[front] + 19 * dent[front]) + 6 + 0.5 * sin(t * 13)
    const h = Math.min(61, 116 * truck.naturalHeight / truck.naturalWidth)
    ctx.fillStyle = '#29427042'
    ctx.beginPath()
    ctx.ellipse(x + 52, y - 5, 46, 3, 0, 0, PI * 2)
    ctx.fill()
    ctx.drawImage(truck, x, y - h, 116, h)
    ctx.fillStyle = '#f1f7ff'
    for (let i = 0; i < 26; i++) {
      const p = (t * (1.25 + 0.24 * cos(i)) + i / 26) % 1
      ctx.beginPath()
      ctx.arc(x + 104 + p * (65 + 18 * sin(i)), y + p * 5 - sin(PI * p) * (21 + 12 * cos(i)),
        0.9 + 0.8 * sin(i * 3) + p, 0, PI * 2)
      ctx.fill()
    }
  }
  return { resize, draw }
}

export function startSnow({ sky, aurora, ledges, truck, paused }) {
  let width, height, ctx, flakes, frame, last, time = 0
  const lights = createAurora(aurora)
  const banks = new Map(Array.from(ledges, (canvas, i) =>
    [canvas, snowbank(canvas, i ? null : truck, () => paused)]))
  function draw(dt) {
    time += dt
    lights.draw(time)
    if (ctx) {
      ctx.clearRect(0, 0, width, height)
      ctx.fillStyle = '#e0edff'
      for (const f of flakes) {
        f.y = (f.y + dt * (15 + 21 * f.r)) % (height + 10)
        f.x = (f.x + dt * (7 + 5 * f.r)) % (width + 24)
        ctx.globalAlpha = f.alpha
        ctx.beginPath()
        ctx.arc(f.x - 12 + 8 * sin(f.phase + time), f.y - 5, f.r, 0, PI * 2)
        ctx.fill()
      }
    }
    for (const bank of banks.values()) bank.draw(time, dt)
  }
  const observer = new ResizeObserver(entries => {
    for (const { target, contentRect: size } of entries) {
      if (!size.width || !size.height) continue
      if (target === aurora) {
        lights.resize(size.width, size.height)
      } else if (target === sky) {
        width = size.width
        height = size.height
        ctx = fit(sky, width, height, Math.min(devicePixelRatio, 1.5, 2300 / width))
        flakes = Array.from({ length: Math.min(360, width * height / 5000) }, () => ({
          x: random() * (width + 24), y: random() * (height + 10),
          phase: random() * 2 * PI, r: 0.55 + random() ** 3 * 2.3, alpha: 0.32 + random() * 0.6,
        }))
      } else {
        banks.get(target).resize(size.width, size.height)
      }
    }
    draw(0)
  })
  for (const canvas of [sky, aurora, ...ledges]) observer.observe(canvas)
  truck.addEventListener('load', () => draw(0), { once: true })

  function tick(now) {
    frame = requestAnimationFrame(tick)
    const elapsed = now - last
    if (elapsed < 32) return
    last = now
    draw(Math.min(0.1, elapsed / 1000))
  }
  function update() {
    cancelAnimationFrame(frame)
    if (!paused && !document.hidden) {
      last = performance.now()
      frame = requestAnimationFrame(tick)
    }
  }
  document.addEventListener('visibilitychange', update)
  update()
  return value => {
    paused = value
    update()
  }
}
