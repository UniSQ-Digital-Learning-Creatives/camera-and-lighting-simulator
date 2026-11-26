// Frame timing of a camera-sim web export in its own Chrome, away from your
// browser (whose tab gets throttled when it isn't in front).
//
// 1. Export with the GPU, NOT --headless (a headless export skips the shader
//    baker, and the browser then translates every shader at run time):
//      xvfb-run -a <fork editor> --path . --rendering-driver vulkan \
//          --export-release "Web" /some/dir/index.html
// 2. Run (vsync is off, so the numbers are uncapped speed; Xvfb has no real
//    refresh rate to pace against):
//      xvfb-run -a -s "-screen 0 1700x1000x24" node tools/web_bench.mjs \
//          --dir /some/dir --flags ";dircontact;ssil,ssao" [--secs 8] [--gaps] [--profile]
//    Each ;-separated set is a fresh load with ?perf=<set> ("" = as shipped);
//    main.gd (_apply_perf_flags) lists the flags. --profile adds a CPU profile
//    (function names only with a debug_symbols template).
// Uses the godotwebgpu fork's Playwright install.
import { createServer } from 'http';
import { readFileSync, existsSync, statSync, mkdtempSync } from 'fs';
import { join, extname, resolve } from 'path';
import { tmpdir } from 'os';
const arg = (n, d) => { const i = process.argv.indexOf(`--${n}`); return i !== -1 ? process.argv[i + 1] : d; };
const DIR = resolve(arg('dir')), SECS = +arg('secs', 10), SETTLE = +arg('settle', 12), PROFILE = process.argv.includes('--profile');
const SETS = arg('flags', '').split(';');
const MIME = { '.html': 'text/html', '.js': 'text/javascript', '.wasm': 'application/wasm', '.png': 'image/png' };
const server = createServer((req, res) => {
	const p = decodeURIComponent(req.url.split('?')[0]); const f = join(DIR, p === '/' ? 'index.html' : p);
	if (!existsSync(f) || !statSync(f).isFile()) { res.writeHead(404); res.end(); return; }
	res.writeHead(200, { 'Content-Type': MIME[extname(f)] || 'application/octet-stream', 'Content-Length': statSync(f).size }); res.end(readFileSync(f));
});
await new Promise((r) => server.listen(0, '127.0.0.1', r));
const { chromium } = await import('/mnt/109313D2109313D2/godot-editors/godotwebgpu/webgpu_tests/scene_smoketest/node_modules/playwright/index.mjs');
const ctx = await chromium.launchPersistentContext(mkdtempSync(join(tmpdir(), 'cs-bench-')), { headless: false, executablePath: '/usr/bin/google-chrome-stable', ignoreDefaultArgs: ['--enable-unsafe-swiftshader'], args: ['--enable-unsafe-webgpu', '--enable-features=Vulkan', '--use-vulkan', '--ignore-gpu-blocklist', '--disable-gpu-vsync', '--disable-frame-rate-limit', '--disable-background-timer-throttling', '--disable-renderer-backgrounding', '--disable-backgrounding-occluded-windows'], viewport: { width: 1656, height: 968 } });
for (const set of SETS) {
	const page = await ctx.newPage();
	const logs = []; page.on('console', (m) => { const t = m.text(); if (/perf flags|error|ERROR/i.test(t)) logs.push(t.slice(0, 160)); });
	await page.goto(`http://127.0.0.1:${server.address().port}/index.html${set ? '?perf=' + set : ''}`);
	await page.locator('button', { hasText: 'Start' }).click({ timeout: 30000 }).catch(() => {});
	{ const t0 = Date.now(); while (Date.now() - t0 < 120000 && !(await page.evaluate(() => window.godotWebGPUFrameStats?.frames > 0))) await new Promise((r) => setTimeout(r, 500)); }
	await new Promise((r) => setTimeout(r, SETTLE * 1000));
	let cdp; if (PROFILE) { cdp = await ctx.newCDPSession(page); await cdp.send('Profiler.enable'); await cdp.send('Profiler.setSamplingInterval', { interval: 200 }); await cdp.send('Profiler.start'); }
	const r = await page.evaluate(async (secs) => {
		const fr = []; let last = performance.now(); const end = last + secs * 1000;
		await new Promise((res) => { function f(t) { fr.push(t - last); last = t; if (t < end) requestAnimationFrame(f); else res(); } requestAnimationFrame(f); });
		fr.shift(); const s = [...fr].sort((a, b) => a - b), q = (p) => s[Math.min(s.length - 1, Math.floor(s.length * p))];
		const gaps = []; { let t = 0; for (const d of fr) { t += d; if (d > 20) gaps.push(Math.round(t) + ':' + Math.round(d)); } }
		return { gaps: gaps.slice(0, 30).join(' '), fps: (fr.length / (fr.reduce((a, b) => a + b, 0) / 1000)).toFixed(1), med: q(0.5).toFixed(2), p90: q(0.9).toFixed(2), p99: q(0.99).toFixed(1), stats: window.godotWebGPUFrameStats, sh: { baked: godotWebGPUShaderStats.baked, translated: godotWebGPUShaderStats.translated } };
	}, SECS);
	console.log(`[${set || 'baseline'}] fps ${r.fps}  median ${r.med} ms  p90 ${r.p90}  p99 ${r.p99}  draws ${r.stats.drawCalls} passes ${r.stats.renderPasses}  baked ${r.sh.baked} translated ${r.sh.translated}  ${logs.join(' | ')}`); if (process.argv.includes('--gaps')) console.log('  gaps ' + r.gaps);
	if (PROFILE) {
		const { profile } = await cdp.send('Profiler.stop');
		const nodes = new Map(profile.nodes.map((n) => [n.id, n])); const self = new Map(); let total = 0;
		profile.samples.forEach((id, i) => { const dt = (profile.timeDeltas[i] || 0) / 1000; total += dt; const cf = nodes.get(id).callFrame; const k = (cf.functionName || '(anon)') + ' ' + (cf.url || '').split('/').pop(); self.set(k, (self.get(k) || 0) + dt); });
		console.log(`  profile total ${total.toFixed(0)} ms`); [...self].sort((a, b) => b[1] - a[1]).slice(0, 25).forEach(([k, v]) => console.log(`  ${(100 * v / total).toFixed(1).padStart(5)}%  ${k.slice(0, 110)}`));
	}
	await page.close();
}
await ctx.close(); server.close();
