// Build from the repo root with node site/build.mjs. No npm dependencies.
import { cpSync, copyFileSync, mkdirSync, readFileSync, writeFileSync } from 'node:fs';
import { createHash } from 'node:crypto';

const root = new URL('../build/site/', import.meta.url);
const repo = 'https://github.com/catouse/frostline-mac';
const version = '1.0.0';
const release = repo + '/releases/tag/v' + version;
const download = repo + '/releases/download/v' + version + '/Frostline-' + version + '-macOS-arm64.zip';

mkdirSync(new URL('zh/', root), {recursive: true});
cpSync(new URL('assets/', import.meta.url), new URL('assets/', root), {recursive: true});
copyFileSync(new URL('_headers', import.meta.url), new URL('_headers', root));

// Keep the stylesheet and relative module imports on the same cached revision.
const clientFiles = ['style.css', 'main.js', 'snow.js', 'aurora.js'];
const hash = createHash('sha256');
for (const file of clientFiles) hash.update(readFileSync(new URL(file, import.meta.url)));
const client = 'ui-' + hash.digest('hex').slice(0, 12);
mkdirSync(new URL(client, root), {recursive: true});
for (const file of clientFiles) {
  copyFileSync(new URL(file, import.meta.url), new URL(client + '/' + file, root));
}
for (const file of ['frostline.mp4', 'preview-still.webp']) {
  copyFileSync(new URL('../docs/media/' + file, import.meta.url), new URL('assets/' + file, root));
}

const template = readFileSync(new URL('index.html', import.meta.url), 'utf8');
const translations = {
  en: {
    lang: 'en', path: '/', otherLang: 'zh-Hans', otherPath: '/zh/', language: '简体中文',
    title: 'Frostline — Snow on your Mac', heading: 'Snow on your Mac.',
    description: 'Snow settles on your windows. Brush it off or send in the plows.',
    downloadLabel: 'Download for Mac', demo: 'Watch demo', hardware: 'Apple silicon',
    info: 'Installation help', close: 'Close', pause: 'Pause animation', resume: 'Resume animation',
    share: 'Share Frostline', copied: 'Link copied', move: 'Drag to move', plow: 'Send in the snowplows',
    install: 'Install Frostline', notes: 'Release notes & checksum',
    steps: 'Unzip the download, move Frostline.app to Applications and open it. Click the snowflake in the menu bar to adjust the snowfall.',
    signing: 'Frostline 1.0 uses an ad hoc signature and hasn’t been notarized by Apple. If macOS can’t verify the developer, read',
    guidance: 'Apple’s guidance', appleLocale: 'en-us', punctuation: '.',
  },
  zh: {
    lang: 'zh-Hans', path: '/zh/', otherLang: 'en', otherPath: '/', language: 'English',
    title: 'Frostline — 让 Mac 桌面下雪', heading: '让 Mac 桌面下雪',
    description: '用指针扫开窗沿的积雪，或派出一队铲雪车。',
    downloadLabel: '下载 Mac 版', demo: '观看演示', hardware: 'Apple 芯片',
    info: '安装说明', close: '关闭', pause: '暂停动画', resume: '继续动画',
    share: '分享 Frostline', copied: '链接已复制', move: '拖动窗口', plow: '派出铲雪车',
    install: '安装 Frostline', notes: '发布说明与校验值',
    steps: '解压后，将 Frostline.app 移到「应用程序」并打开。点击菜单栏的雪花就能调整雪景。',
    signing: 'Frostline 1.0 采用 ad hoc 签名，未经 Apple 公证。如果 macOS 提示无法验证开发者，请参阅',
    guidance: 'Apple 的说明', appleLocale: 'zh-cn', punctuation: '。',
  }
};

for (const strings of Object.values(translations)) {
  const data = { ...strings, version, release, repo, download, client };
  const html = template.replace(/{{(\w+)}}/g, (_, key) => {
    if (!(key in data)) throw new Error('Missing translation for ' + key);
    return data[key];
  });
  writeFileSync(new URL(strings.path.slice(1) + 'index.html', root), html);
}
