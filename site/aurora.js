const { sin, cos, exp } = Math

// A single ray of light, with a thin mint edge and a diffuse violet crown.
function makeRay() {
  const ray = document.createElement('canvas')
  ray.width = 48
  ray.height = 192
  const ctx = ray.getContext('2d')
  const pixels = ctx.createImageData(ray.width, ray.height)
  for (let y = 0; y < ray.height; y++) {
    const h = (165 - y) / 165
    for (let x = 0; x < ray.width; x++) {
      const d = (x - 23.5) / 2
      const edge = exp(-d*d / 10 - h*h * 430)
      const veil = exp(-d*d / 16 - h*h * (h < 0 ? 1800 : 11))
      const crown = exp(-d*d / 28 - (h - .46)**2 * 17)
      const glow = exp(-d*d / 48 - h*h * 80)
      const i = (y * ray.width + x) * 4
      // The ray is added to the sky, so black contributes no light.
      pixels.data[i] = 55*edge + 29*crown + 3*veil
      pixels.data[i+1] = 76*edge + 140*veil + 38*glow + 23*crown
      pixels.data[i+2] = 46*edge + 73*veil + 28*glow + 70*crown
      pixels.data[i+3] = 255
    }
  }
  ctx.putImageData(pixels, 0, 0)
  return ray
}

export function createAurora(canvas) {
  const ctx = canvas.getContext('2d')
  const sky = document.createElement('canvas')
  const ray = makeRay()
  let width, height, last = -1

  function resize(w, h) {
    const scale = Math.min(devicePixelRatio, 960 / w, 216 / h)
    width = sky.width = canvas.width = Math.round(w * scale)
    height = sky.height = canvas.height = Math.round(h * scale)
    const stars = sky.getContext('2d')
    const gradient = stars.createLinearGradient(0, 0, 0, height)
    gradient.addColorStop(0, '#050e29')
    gradient.addColorStop(1, '#041c3c')
    stars.fillStyle = gradient
    stars.fillRect(0, 0, width, height)
    stars.fillStyle = '#dcefff'
    for (let i = 0; i < width * height / 700; i++) {
      stars.globalAlpha = .15 + Math.random() * .65
      stars.beginPath()
      stars.arc(Math.random() * width, Math.random() * height, .25 + Math.random() ** 3, 0, 2 * Math.PI)
      stars.fill()
    }
    last = -1
  }

  // Follow each curtain along its length. Folds can turn back on themselves,
  // concentrating the light where several rays overlap in projection.
  function curtain(t, far) {
    const step = (far ? 2 : 1.5) / width
    const phase = far ? 3.6 : 0
    const radius = far ? 9 : 7
    const narrow = width < 3 * height
    let previous = -.1
    for (let u = -.1; u < 1.1; u += step) {
      const a = 9*u - .24*t + phase + .6*sin(5*u + .22*t)
      const b = 22*u + .38*t + .9*sin(a) + phase
      const c = 49*u - .55*t + .8*sin(b)
      const x = u + .054*sin(a) + .022*sin(b - .6) + .006*sin(c)
      const y = (far ? .51 : .26) + (narrow ? .24 : .38)*(2*u - 1)**2
        + .16*cos(a + .5) + .077*cos(b) + .018*sin(c) + .07*sin(4*u - .29*t)
      const light = .67 + .24*sin(16*u - .6*t + phase) + .12*sin(37*u + .44*t)
      const strands = .73 + .18*sin(179*u + 3*sin(c) - 1.5*t) + .09*cos(417*u + t + b)
      const length = height * (.28 + .57*light + .15*sin(33*u - .9*t + phase))
      const bottom = y * height
      const lean = .22 - .38*x + .04*sin(a)
      // Weight rays by projected spacing to soften folds viewed edge-on.
      const spacing = Math.min(1.6, Math.abs(x - previous) / step)
      previous = x
      // Leave a pocket of darker sky behind the title as the lights drift past.
      const shade = 1 - .6*exp(-11*(x - .5)**2 - 13*(y - .57)**2)
      ctx.globalAlpha = (far ? .115 : .39) * light * strands * (.16 + .84*spacing) * shade
      ctx.setTransform(1, 0, -lean, 1, x * width, bottom)
      ctx.drawImage(ray, -radius, -length * 165/192, 2*radius, length)
    }
  }

  function draw(time) {
    if (!width || time - last < .04) return
    last = time
    ctx.drawImage(sky, 0, 0)
    ctx.save()
    ctx.globalCompositeOperation = 'lighter'
    curtain(time, true)
    curtain(time, false)
    ctx.restore()
  }
  return { resize, draw }
}
