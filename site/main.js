import { startSnow } from './snow.js';

const $ = selector => document.querySelector(selector);
const truck = new Image();
truck.src = '/assets/plow.webp';
const motion = $('#motion');
const reduced = matchMedia('(prefers-reduced-motion: reduce)');
let paused = reduced.matches;
const setPaused = startSnow({
  sky: $('#sky'), aurora: $('#aurora'), ledges: document.querySelectorAll('.ledge'),
  plow: $('#plow'), truck, paused
});

function toggleSnow(value) {
  paused = value;
  motion.classList.toggle('paused', paused);
  const label = paused ? motion.dataset.resume : motion.dataset.pause;
  motion.setAttribute('aria-label', label);
  motion.title = label;
  setPaused(paused || !!$('dialog[open]'));
}
toggleSnow(paused);
motion.onclick = () => toggleSnow(!paused);
reduced.addEventListener('change', () => toggleSnow(reduced.matches));

const video = $('video');
function show(dialog) {
  setPaused(true);
  dialog.showModal();
}
$('#watch').onclick = () => {
  show($('#video'));
  video.play().catch(() => {}); // Native controls remain available if autoplay is restricted.
};
$('#help').onclick = () => show($('#install'));
for (const dialog of document.querySelectorAll('dialog')) {
  dialog.querySelector('.close').onclick = () => dialog.close();
  dialog.addEventListener('click', event => {
    if (event.target !== dialog) return;
    const r = dialog.getBoundingClientRect();
    if (event.clientX < r.left || event.clientX > r.right || event.clientY < r.top || event.clientY > r.bottom) dialog.close();
  });
  dialog.addEventListener('close', () => {
    if (dialog.id === 'video') {
      video.pause();
      video.currentTime = 0;
    }
    setPaused(paused);
  });
}

let feedbackTimer;
async function share() {
  try {
    if (navigator.share) {
      await navigator.share({title: document.title, url: location.href});
      return;
    }
    await navigator.clipboard.writeText(location.href);
    const notice = $('#notice');
    notice.textContent = notice.dataset.copied;
    clearTimeout(feedbackTimer);
    feedbackTimer = setTimeout(() => { notice.textContent = ''; }, 2100);
  } catch (error) {
    if (error.name !== 'AbortError') window.prompt(document.title, location.href);
  }
}

// Keep the window tops reachable, even when dragged to the edge of the page.
const windows = document.querySelectorAll('.window');
const scene = $('.scene');
for (const panel of windows) {
  const bar = panel.querySelector('.titlebar');
  panel.querySelector('.share').onclick = share;
  panel.onpointerdown = () => {
    for (const win of windows) win.classList.toggle('front', panel === win);
  };
  let drag;
  bar.onpointerdown = e => {
    if (e.button !== 0 || !e.isPrimary || e.target.closest('button')) return;
    bar.setPointerCapture(e.pointerId);
    const bounds = panel.getBoundingClientRect();
    drag = { x: e.clientX - bounds.left, y: e.clientY - bounds.top,
      left: scene.getBoundingClientRect().left + panel.offsetLeft,
      top: scene.getBoundingClientRect().top + panel.offsetTop,
      minY: $('.requirements').getBoundingClientRect().bottom + bounds.width * .14,
      maxY: document.body.getBoundingClientRect().bottom - bar.offsetHeight - 12,
      maxX: document.documentElement.clientWidth - bounds.width - 6 };
  };
  bar.onpointermove = e => {
    if (!drag || !bar.hasPointerCapture(e.pointerId)) return;
    const x = Math.max(6, Math.min(drag.maxX, e.clientX - drag.x)) - drag.left;
    const y = Math.max(drag.minY, Math.min(drag.maxY, e.clientY - drag.y)) - drag.top;
    panel.style.transform = 'translate(' + x + 'px,' + y + 'px)';
  };
  bar.onlostpointercapture = () => { drag = null; };
  bar.ondblclick = () => { panel.style.transform = ''; };
  window.addEventListener('resize', () => { panel.style.transform = ''; });
}
