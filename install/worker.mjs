// sonar-install：把一个短地址变成「一句话安装」入口。
// 只做三件事：给出可复制的安装话术、转发 llms.txt、提供 macOS 安装脚本与下载镜像。

const REPO = "can4hou6joeng4/Sonar";
const HOST = "sonar.bobochang.cn";
const RAW_LLMS = `https://raw.githubusercontent.com/${REPO}/main/llms.txt`;
const RELEASE_ASSET = `https://github.com/${REPO}/releases/latest/download/SonarMac.dmg`;

const SENTENCE = `请阅读 https://${HOST}/llms.txt 为我安装 Sonar`;

export default {
  async fetch(request, env) {
    const { pathname } = new URL(request.url);
    switch (pathname) {
      case "/":
      case "/install":
        return html();
      case "/llms.txt":
        return llms();
      case "/install.sh":
        return installScript();
      case "/SonarMac.dmg":
        return serve(request, env, "releases/SonarMac.dmg", RELEASE_ASSET, 86400, "application/x-apple-diskimage");
      case "/SonarMac.dmg.sha256":
        return serve(request, env, "releases/SonarMac.dmg.sha256", `${RELEASE_ASSET}.sha256`, 300, "text/plain; charset=utf-8");
      default:
        return new Response("404 Not Found\n", {
          status: 404,
          headers: { "content-type": "text/plain; charset=utf-8" },
        });
    }
  },
};

const text = (body, maxAge = 300, type = "text/plain; charset=utf-8") =>
  new Response(body, {
    headers: { "content-type": type, "cache-control": `public, max-age=${maxAge}` },
  });

async function llms() {
  const upstream = await fetch(RAW_LLMS, {
    cf: { cacheEverything: true, cacheTtl: 300 },
  }).catch(() => null);
  if (!upstream?.ok) {
    return text(
      [
        "# Sonar",
        "",
        "> 上游说明暂时不可读，请直接访问仓库按 README 构建或安装。",
        "",
        `- 仓库：https://github.com/${REPO}`,
        `- 发行包：https://github.com/${REPO}/releases/latest`,
        `- 本机镜像：https://${HOST}/SonarMac.dmg`,
        "",
      ].join("\n"),
      30,
    );
  }
  return new Response(upstream.body, {
    headers: { "content-type": "text/plain; charset=utf-8", "cache-control": "public, max-age=300" },
  });
}

async function installScript() {
  const script = `#!/bin/sh
# Sonar macOS 安装脚本：下载 → 校验 → 挂载 → 复制 → 解除隔离 → 启动
# 可选环境变量：SONAR_INSTALL_DIR 指定安装目录；SONAR_NO_LAUNCH=1 只安装不启动
set -eu

MIRROR="https://${HOST}/SonarMac.dmg"
UPSTREAM="https://github.com/${REPO}/releases/latest/download/SonarMac.dmg"
DEST="${'${SONAR_INSTALL_DIR:-/Applications}'}"
TMP_DIR="$(mktemp -d)"
trap 'rm -rf "$TMP_DIR"' EXIT

[ "$(uname -s)" = "Darwin" ] || { echo "✗ 本脚本仅支持 macOS" >&2; exit 1; }

echo "→ 下载 SonarMac.dmg"
if ! curl -fL --retry 3 --retry-delay 2 -o "$TMP_DIR/SonarMac.dmg" "$MIRROR"; then
  echo "  镜像不可用，改用 GitHub"
  curl -fL --retry 3 --retry-delay 2 -o "$TMP_DIR/SonarMac.dmg" "$UPSTREAM"
fi

if curl -fsL --retry 2 -o "$TMP_DIR/SonarMac.dmg.sha256" "$MIRROR.sha256" \\
   || curl -fsL --retry 2 -o "$TMP_DIR/SonarMac.dmg.sha256" "$UPSTREAM.sha256"; then
  echo "→ 校验 SHA-256"
  (cd "$TMP_DIR" && shasum -a 256 -c SonarMac.dmg.sha256) || { echo "✗ 校验失败" >&2; exit 1; }
else
  echo "  跳过校验：未取到 SHA-256 文件"
fi

echo "→ 安装到 $DEST"
VOLUME="$(hdiutil attach "$TMP_DIR/SonarMac.dmg" -nobrowse -readonly | awk -F'\\t' '/\\/Volumes\\//{print $NF}' | tail -1)"
[ -n "$VOLUME" ] || { echo "✗ 挂载失败" >&2; exit 1; }
osascript -e 'quit app "SonarMac"' >/dev/null 2>&1 || true
if [ -e "$DEST" ] && [ ! -w "$DEST" ]; then
  DEST="$HOME/Applications"
  echo "  目标目录不可写，改到 ~/Applications"
fi
mkdir -p "$DEST" || { echo "✗ 无法创建安装目录" >&2; exit 1; }
rm -rf "$DEST/SonarMac.app"
cp -R "$VOLUME/SonarMac.app" "$DEST/"
hdiutil detach "$VOLUME" >/dev/null

APP="$DEST/SonarMac.app"
xattr -cr "$APP"
if [ "${'${SONAR_NO_LAUNCH:-0}'}" != "1" ]; then
  echo "→ 启动 $APP"
  open "$APP"
fi
echo "✓ 完成：${'${APP}'} （菜单栏出现图标即安装成功）"
`;
  return text(script, 300, "text/x-shellscript; charset=utf-8");
}

const UA = `SonarInstall/1.0 (+https://${HOST})`;

// 优先从 R2 镜像取（GitHub 的发行包边缘偶发 504，Worker 直接回源并不可靠），
// 只有在镜像缺对象时才尽力回源 GitHub。
async function serve(request, env, key, fallbackUrl, maxAge, contentType) {
  const rangeHeader = request.headers.get("range");
  const object = env.MIRROR
    ? await env.MIRROR.get(key, rangeHeader ? { range: request.headers } : undefined).catch(() => null)
    : null;

  if (object) {
    const headers = new Headers({
      "content-type": object.httpMetadata?.contentType || contentType,
      "cache-control": `public, max-age=${maxAge}`,
      "accept-ranges": "bytes",
      etag: object.httpEtag,
    });
    let status = 200;
    if (object.range && rangeHeader) {
      const start = object.range.offset ?? 0;
      const length = object.range.length ?? Math.max(object.size - start, 0);
      headers.set("content-length", String(length));
      headers.set("content-range", `bytes ${start}-${start + length - 1}/${object.size}`);
      status = 206;
    } else {
      headers.set("content-length", String(object.size));
    }
    return new Response(request.method === "HEAD" ? null : object.body, { status, headers });
  }

  return mirror(request, fallbackUrl, maxAge);
}

// 回源 GitHub：重试三次，仍失败就如实返回 503，让客户端改走原始地址。
async function mirror(request, source, cacheTtl) {
  const method = request.method === "HEAD" ? "HEAD" : "GET";
  const range = request.headers.get("range");
  let upstream = null;
  for (let attempt = 0; attempt < 3 && !upstream; attempt++) {
    if (attempt) await new Promise((resolve) => setTimeout(resolve, 300 * attempt));
    const headers = new Headers({ "user-agent": UA, accept: "*/*" });
    if (range) headers.set("range", range);
    const response = await fetch(source, {
      method,
      headers,
      cf: { cacheEverything: true, cacheTtl },
    }).catch(() => null);
    if (response && (response.ok || response.status === 206)) upstream = response;
  }

  if (!upstream) {
    return new Response(
      JSON.stringify({ error: "upstream_unavailable", retry: true, origin: source }, null, 2) + "\n",
      {
        status: 503,
        headers: {
          "content-type": "application/json; charset=utf-8",
          "cache-control": "no-store",
          "retry-after": "30",
        },
      },
    );
  }

  const out = new Headers(upstream.headers);
  out.delete("set-cookie");
  out.set("cache-control", `public, max-age=${cacheTtl}`);
  return new Response(method === "HEAD" ? null : upstream.body, {
    status: upstream.status,
    headers: out,
  });
}

function html() {
  const page = `<!doctype html>
<html lang="zh-CN">
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Sonar · 在深水里靠声音辨路</title>
<style>
  :root {
    color-scheme: dark;
    --ease-out: cubic-bezier(0.22, 1, 0.36, 1);
    --accent: #8fd3cf;
    --accent-soft: rgba(143, 211, 207, 0.22);
  }
  * { box-sizing: border-box }
  body { margin: 0; min-height: 100vh; display: grid; grid-template-columns: minmax(0, 1fr);
         place-items: center; padding: 40px 20px;
         background: radial-gradient(120% 75% at 50% 0%, #12303a 0%, #080d0f 52%, #050608 100%);
         color: #e8f1f2; font: 15px/1.65 -apple-system, BlinkMacSystemFont, "PingFang SC", "Helvetica Neue", sans-serif;
         -webkit-font-smoothing: antialiased }
  main { width: 100%; max-width: 880px; display: flex; flex-direction: column; gap: 28px }
  .sr-only { position: absolute; width: 1px; height: 1px; padding: 0; margin: -1px; overflow: hidden;
             clip: rect(0, 0, 0, 0); white-space: nowrap; border: 0 }
  .reveal { animation: sonar-rise 480ms var(--ease-out) var(--delay, 0ms) both }
  @keyframes sonar-rise { from { opacity: 0; transform: translateY(10px) } to { opacity: 1; transform: translateY(0) } }
  .hero { display: grid; grid-template-columns: minmax(0, 1.25fr) minmax(0, 1fr); gap: 24px; align-items: center }
  @media (max-width: 740px) { .hero { grid-template-columns: minmax(0, 1fr) } }
  .eyebrow { display: inline-flex; flex-wrap: wrap; align-items: center; gap: 8px; padding: 4px 11px; border-radius: 999px;
             background: rgba(143,211,207,.10); border: 1px solid rgba(143,211,207,.24);
             color: #8fd3cf; font: 11px/1.4 ui-monospace, SFMono-Regular, Menlo, monospace; letter-spacing: .04em }
  .eyebrow i { width: 6px; height: 6px; border-radius: 999px; background: var(--accent); display: inline-block;
               transition: background-color 420ms var(--ease-out) }
  h1 { margin: 12px 0 8px; font-size: clamp(28px, 4vw, 38px); line-height: 1.18; letter-spacing: -.015em; text-wrap: balance }
  h1 span { color: var(--accent); transition: color 420ms var(--ease-out) }
  p.lead { margin: 0 0 14px; color: #9fb3b6; font-size: 15px }
  .tags { display: flex; flex-wrap: wrap; gap: 8px }
  .tag { padding: 4px 10px; border-radius: 7px; background: rgba(255,255,255,.045); border: 1px solid rgba(255,255,255,.09);
         font: 11px/1.4 ui-monospace, SFMono-Regular, Menlo, monospace; color: rgba(232,241,242,.82) }
  .player { position: relative; overflow: hidden; border-radius: 18px; padding: 16px;
            background: #0d1012; border: 1px solid rgba(255,255,255,.11);
            box-shadow: 0 20px 50px rgba(0,0,0,.42), inset 0 1px 0 rgba(255,255,255,.05) }
  .player-glow { position: absolute; inset: 0; pointer-events: none;
                 background: radial-gradient(circle at 18% 18%, var(--accent-soft), transparent 64%) }
  .player-inner { position: relative; z-index: 1; display: flex; flex-direction: column; gap: 14px }
  .player-top { display: flex; align-items: center; gap: 12px }
  .cover { width: 56px; height: 56px; border-radius: 11px; flex: none; border: 1px solid rgba(255,255,255,.14);
           background: linear-gradient(135deg,#8fd3cf,#13363f) }
  .meta { min-width: 0; flex: 1 }
  .meta .t { font-size: 14px; font-weight: 600; color: #fff; white-space: nowrap; overflow: hidden; text-overflow: ellipsis }
  .meta .a { font-size: 12px; color: #9fb3b6; white-space: nowrap; overflow: hidden; text-overflow: ellipsis }
  .meta .b { font: 10px/1.4 ui-monospace, SFMono-Regular, Menlo, monospace; color: var(--accent); margin-top: 2px;
             transition: color 420ms var(--ease-out) }
  button { position: relative; display: inline-flex; align-items: center; justify-content: center;
           font: inherit; cursor: pointer; touch-action: manipulation;
           transition: background-color 220ms var(--ease-out), border-color 220ms var(--ease-out),
                       color 220ms var(--ease-out), transform 180ms var(--ease-out), filter 180ms var(--ease-out) }
  button:active { transform: scale(0.96); transition-duration: 90ms }
  button:focus-visible { outline: 2px solid var(--accent); outline-offset: 2px }
  .like-btn { width: 36px; height: 36px; padding: 0; border-radius: 999px; flex: none; align-self: center;
              border: 1px solid rgba(255,255,255,.12); background: rgba(255,255,255,.06); color: #e8f1f2 }
  .like-btn:hover { background: rgba(255,255,255,.12); border-color: rgba(255,255,255,.22); transition-duration: 120ms }
  .like-btn[data-liked="1"] { color: var(--accent); border-color: var(--accent-soft) }
  .like-glyph { line-height: 1 }
  .burst-dot { position: absolute; left: 50%; top: 50%; margin: -2px 0 0 -2px;
               width: 4px; height: 4px; border-radius: 999px; pointer-events: none;
               animation: dot-pop 460ms var(--ease-out) forwards }
  @keyframes dot-pop { from { transform: translate(0,0) scale(1); opacity: 1 }
                       to { transform: translate(var(--dx),var(--dy)) scale(.15); opacity: 0 } }
  .bar { height: 3px; border-radius: 999px; background: rgba(255,255,255,.12); overflow: hidden }
  .bar > i { display: block; height: 100%; width: 38%; background: var(--accent);
             transition: width 420ms var(--ease-out), background-color 420ms var(--ease-out) }
  .player-foot { display: flex; align-items: center; justify-content: space-between }
  .time { font: 11px/1 ui-monospace, SFMono-Regular, Menlo, monospace; font-variant-numeric: tabular-nums; color: #9fb3b6 }
  .ctrls { display: flex; align-items: center; gap: 7px }
  .ctrl { width: 32px; height: 32px; padding: 0; border-radius: 999px; flex: none; align-self: center;
          border: 1px solid rgba(255,255,255,.10); background: rgba(255,255,255,.06); color: #e8f1f2; font-size: 12px }
  .ctrl:hover { background: rgba(255,255,255,.14); border-color: rgba(255,255,255,.20); transition-duration: 120ms }
  .ctrl.play { width: 36px; height: 36px; background: var(--accent); border-color: transparent; color: #071114; font-weight: 700 }
  .ctrl.play:hover { background: var(--accent); filter: brightness(1.08); transition-duration: 120ms }
  .grid-3 { display: grid; grid-template-columns: repeat(3, minmax(0, 1fr)); gap: 12px }
  @media (max-width: 740px) { .grid-3 { grid-template-columns: minmax(0, 1fr) } }
  .feat { padding: 14px 16px; border-radius: 14px; background: rgba(255,255,255,.035); border: 1px solid rgba(255,255,255,.08) }
  .feat .k { font: 11px/1.4 ui-monospace, SFMono-Regular, Menlo, monospace; color: #8fd3cf }
  .feat .h { margin: 4px 0 3px; font-size: 14px; font-weight: 600; color: #f1f6f7 }
  .feat p { margin: 0; font-size: 12.5px; color: #9fb3b6 }
  .install-grid { display: grid; grid-template-columns: repeat(2, minmax(0, 1fr)); gap: 14px }
  @media (max-width: 740px) { .install-grid { grid-template-columns: minmax(0, 1fr) } }
  .card { background: rgba(255,255,255,.045); border: 1px solid rgba(255,255,255,.09);
          border-radius: 16px; padding: 18px 18px 14px; display: flex; flex-direction: column;
          box-shadow: 0 8px 30px rgba(0,0,0,.22), inset 0 1px 0 rgba(255,255,255,.04) }
  .card h2 { margin: 0 0 10px; font-size: 13px; font-weight: 600; color: #8fd3cf; letter-spacing: .04em }
  pre { margin: 0 0 12px; padding: 12px 14px; border-radius: 10px; background: #060b0d; flex: 1;
        border: 1px solid rgba(255,255,255,.07); overflow-x: auto;
        font: 13px/1.6 ui-monospace, SFMono-Regular, Menlo, monospace; color: #cfeedc; white-space: pre-wrap; word-break: break-word }
  button[data-copy] { gap: 7px; align-self: flex-start; border: 1px solid rgba(143,211,207,.35);
                      background: rgba(143,211,207,.12); color: #b8f0ec; padding: 8px 14px;
                      border-radius: 9px; font-size: 13px }
  button[data-copy]:hover { background: rgba(143,211,207,.2); border-color: rgba(143,211,207,.5); transition-duration: 120ms }
  button[data-copy][data-state="copied"] { border-color: rgba(120,220,150,.55); background: rgba(120,220,150,.14); color: #a7f3c4 }
  button[data-copy][data-state="error"] { border-color: rgba(232,167,122,.55); background: rgba(232,167,122,.14); color: #f5c9a8 }
  .icon-swap { position: relative; width: 14px; height: 14px; flex: none }
  .icon-swap svg { position: absolute; inset: 0; width: 14px; height: 14px;
                   transition: opacity 220ms var(--ease-out), transform 220ms var(--ease-out), filter 220ms var(--ease-out) }
  .icon-swap .ic-copy { opacity: 1; transform: scale(1); filter: blur(0) }
  .icon-swap .ic-check { opacity: 0; transform: scale(0.45); filter: blur(2px) }
  button[data-state="copied"] .icon-swap .ic-copy { opacity: 0; transform: scale(0.45); filter: blur(2px) }
  button[data-state="copied"] .icon-swap .ic-check { opacity: 1; transform: scale(1); filter: blur(0) }
  .label-swap { display: inline-grid; overflow: hidden }
  .label-swap span { grid-area: 1 / 1;
                     transition: opacity 180ms var(--ease-out), transform 180ms var(--ease-out), filter 180ms var(--ease-out) }
  .label-swap .lbl-done { opacity: 0; transform: translateY(4px); filter: blur(2px) }
  button[data-state] .label-swap .lbl-idle { opacity: 0; transform: translateY(-4px); filter: blur(2px) }
  button[data-state] .label-swap .lbl-done { opacity: 1; transform: translateY(0); filter: blur(0) }
  footer { color: #6f8386; font-size: 13px; border-top: 1px solid rgba(255,255,255,.07); padding-top: 16px }
  a { color: #8fd3cf }
  @media (prefers-reduced-motion: reduce) {
    .reveal { opacity: 1; transform: none; animation: none }
    button:active { transform: none }
    button, .eyebrow i, h1 span, .meta .b, .icon-swap svg, .label-swap span, .bar > i, .burst-dot {
      transition: none !important; animation: none !important;
    }
  }
</style>
<main>
  <section class="hero reveal" style="--delay:0ms">
    <div>
      <div class="eyebrow"><i></i>iOS · macOS · Android · GPL-3.0</div>
      <h1>Sonar<span>.</span> 在深水里靠声音辨路</h1>
      <p class="lead">原生多端音乐播放器，以暖炭黑编辑部视觉、逐字卡拉 OK 歌词与桌面刘海播控，让搜索、收藏与聆听回归纯粹。</p>
      <div class="tags">
        <span class="tag">SwiftUI 原生</span>
        <span class="tag">Jetpack Compose</span>
        <span class="tag">零广告 · 零遥测</span>
      </div>
    </div>

    <section class="player" aria-label="Sonar 交互预览播放器">
      <div class="player-glow" aria-hidden="true"></div>
      <div class="player-inner">
        <div class="player-top">
          <div class="cover" id="p-cover"></div>
          <div class="meta">
            <div class="t" id="p-title">深水回声 (Midnight Dub)</div>
            <div class="a" id="p-artist">Sonar Studio · Demo Reel</div>
            <div class="b">LIVE PREVIEW · SQ</div>
          </div>
          <button type="button" class="like-btn" id="p-like" aria-pressed="false" aria-label="收藏示例曲目">
            <span class="like-glyph" aria-hidden="true">♡</span>
          </button>
        </div>
        <div class="bar"><i id="p-bar"></i></div>
        <div class="player-foot">
          <span class="time" id="p-time">01:32 / 04:14</span>
          <div class="ctrls">
            <button type="button" class="ctrl" id="p-prev" aria-label="上一首">⏮</button>
            <button type="button" class="ctrl play" id="p-play" aria-pressed="true" aria-label="暂停示例播放">❚❚</button>
            <button type="button" class="ctrl" id="p-next" aria-label="下一首">⏭</button>
          </div>
        </div>
      </div>
    </section>
  </section>

  <section class="grid-3 reveal" style="--delay:90ms">
    <div class="feat">
      <div class="k">iOS 17+</div>
      <div class="h">编辑部封套舞台</div>
      <p>ON AIR 首页、共享元素封面转场、逐字卡拉 OK 歌词与桌面小组件。</p>
    </div>
    <div class="feat">
      <div class="k">macOS 14+</div>
      <div class="h">刘海播控 + 状态栏面板</div>
      <p>无主窗口轻量常驻，暖炭黑统一视觉与封面微光，即用即走。</p>
    </div>
    <div class="feat">
      <div class="k">Android 8.0+</div>
      <div class="h">Jetpack Compose 原生</div>
      <p>对齐 iOS 三底栏与封面取色体系，支持歌单备份与本地离线缓存。</p>
    </div>
  </section>

  <section class="install-grid reveal" style="--delay:160ms">
    <div class="card">
      <h2>最省事：交给你的 AI</h2>
      <pre id="sentence">${SENTENCE}</pre>
      <button type="button" data-copy="sentence">
        <span class="icon-swap" aria-hidden="true">
          <svg class="ic-copy" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="5.5" y="5.5" width="8" height="8" rx="1.75"/><path d="M10.5 5.5V4a1.5 1.5 0 0 0-1.5-1.5H4A1.5 1.5 0 0 0 2.5 4v5A1.5 1.5 0 0 0 4 10.5h1.5"/></svg>
          <svg class="ic-check" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="M3.5 8.5 6.5 11.5 12.5 4.5"/></svg>
        </span>
        <span class="label-swap">
          <span class="lbl-idle">复制这句话</span>
          <span class="lbl-done" aria-hidden="true">已复制</span>
        </span>
      </button>
    </div>

    <div class="card">
      <h2>或者：终端一行安装 macOS</h2>
      <pre id="cmd">curl -fsSL https://${HOST}/install.sh | sh</pre>
      <button type="button" data-copy="cmd">
        <span class="icon-swap" aria-hidden="true">
          <svg class="ic-copy" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"><rect x="5.5" y="5.5" width="8" height="8" rx="1.75"/><path d="M10.5 5.5V4a1.5 1.5 0 0 0-1.5-1.5H4A1.5 1.5 0 0 0 2.5 4v5A1.5 1.5 0 0 0 4 10.5h1.5"/></svg>
          <svg class="ic-check" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round"><path d="M3.5 8.5 6.5 11.5 12.5 4.5"/></svg>
        </span>
        <span class="label-swap">
          <span class="lbl-idle">复制命令</span>
          <span class="lbl-done" aria-hidden="true">已复制</span>
        </span>
      </button>
    </div>
  </section>

  <span id="copy-status" class="sr-only" role="status" aria-live="polite"></span>

  <footer class="reveal" style="--delay:220ms">
    安装包为 ad-hoc 签名、未公证；脚本会校验 SHA-256 并解除 Gatekeeper 隔离。
    也可以直接下载 <a href="/SonarMac.dmg">SonarMac.dmg</a>，或从
    <a href="https://github.com/${REPO}/releases/latest">GitHub Releases</a> 获取。
    源码按 GPL-3.0 发布。
  </footer>
</main>
<script>
  const tracks = [
    { t: "深水回声 (Midnight Dub)", a: "Sonar Studio · Demo Reel", c: "#8fd3cf", s: "rgba(143,211,207,.22)", g: "linear-gradient(135deg,#8fd3cf,#13363f)", w: "38%", tm: "01:32 / 04:14" },
    { t: "暖带磁声 (Warm Tape)", a: "Lowfreq Session · Tape 02", c: "#E8A77A", s: "rgba(232,167,122,.22)", g: "linear-gradient(135deg,#E8A77A,#3A2418)", w: "64%", tm: "02:41 / 04:12" },
    { t: "午夜港湾 (Harbor Pulse)", a: "Deepwater Radio · Live", c: "#9EB6FF", s: "rgba(158,182,255,.22)", g: "linear-gradient(135deg,#9EB6FF,#182342)", w: "25%", tm: "00:58 / 03:54" }
  ];
  let idx = 0, playing = true, liked = false;
  const root = document.documentElement;
  function syncPlayer() {
    const x = tracks[idx];
    root.style.setProperty("--accent", x.c);
    root.style.setProperty("--accent-soft", x.s);
    document.getElementById("p-title").textContent = x.t;
    document.getElementById("p-artist").textContent = x.a;
    document.getElementById("p-cover").style.background = x.g;
    document.getElementById("p-bar").style.width = x.w;
    document.getElementById("p-time").textContent = x.tm;
  }
  document.getElementById("p-prev").addEventListener("click", () => { idx = (idx + tracks.length - 1) % tracks.length; syncPlayer(); });
  document.getElementById("p-next").addEventListener("click", () => { idx = (idx + 1) % tracks.length; syncPlayer(); });
  document.getElementById("p-play").addEventListener("click", (e) => {
    playing = !playing;
    const btn = e.currentTarget;
    btn.textContent = playing ? "❚❚" : "▶";
    btn.setAttribute("aria-pressed", String(playing));
    btn.setAttribute("aria-label", playing ? "暂停示例播放" : "继续示例播放");
  });
  document.getElementById("p-like").addEventListener("click", (e) => {
    liked = !liked;
    const btn = e.currentTarget;
    btn.querySelector(".like-glyph").textContent = liked ? "♥" : "♡";
    btn.dataset.liked = liked ? "1" : "0";
    btn.setAttribute("aria-pressed", String(liked));
    btn.setAttribute("aria-label", liked ? "取消收藏示例曲目" : "收藏示例曲目");
    if (liked && !matchMedia("(prefers-reduced-motion: reduce)").matches) {
      for (let i = 0; i < 6; i++) {
        const ang = (i / 6) * Math.PI * 2 - Math.PI / 2;
        const dot = document.createElement("span");
        dot.className = "burst-dot";
        dot.style.background = tracks[idx].c;
        dot.style.setProperty("--dx", Math.cos(ang) * 18 + "px");
        dot.style.setProperty("--dy", Math.sin(ang) * 18 + "px");
        btn.appendChild(dot);
        setTimeout(() => dot.remove(), 480);
      }
    }
  });
  const timers = new WeakMap();
  const statusEl = document.getElementById("copy-status");
  for (const button of document.querySelectorAll("button[data-copy]")) {
    button.addEventListener("click", async () => {
      const target = document.getElementById(button.dataset.copy);
      const doneLabel = button.querySelector(".lbl-done");
      clearTimeout(timers.get(button));
      let nextState = "copied";
      let nextMsg = "已复制";
      try {
        await navigator.clipboard.writeText(target.textContent.trim());
      } catch {
        nextState = "error";
        nextMsg = "请手动选择复制";
      }
      clearTimeout(timers.get(button));
      doneLabel.textContent = nextMsg;
      button.dataset.state = nextState;
      statusEl.textContent = nextState === "copied" ? "已复制到剪贴板" : "复制失败，请手动选择复制";
      timers.set(button, setTimeout(() => {
        delete button.dataset.state;
        doneLabel.textContent = "已复制";
        statusEl.textContent = "";
      }, 2000));
    });
  }
</script>
</html>
`;
  return new Response(page, {
    headers: { "content-type": "text/html; charset=utf-8", "cache-control": "public, max-age=300" },
  });
}
