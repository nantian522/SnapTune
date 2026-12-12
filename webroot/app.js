/* FPS144 控制台 - KernelSU callback 桥接 */
(function () {
  'use strict';
  const CONTROL = '/data/adb/modules/fps144/script/control.sh';
  const CPUCTL  = '/data/adb/modules/fps144/script/cpuctl.sh';
  const THERMALCTL = '/data/adb/modules/fps144/script/thermalctl.sh';
  const ADVCTL   = '/data/adb/modules/fps144/script/advctl.sh';
  const TURBOCTL = '/data/adb/modules/fps144/script/turbo.sh';
  const MON      = '/data/adb/modules/fps144/script/mon.sh';
  let seq = 0;
  let turboOn = false;
  let perfWatch = null;

  const $ = id => document.getElementById(id);

  function log(msg, isErr) {
    const el = $('log');
    const span = document.createElement('span');
    if (isErr) span.className = 'err';
    span.textContent = (isErr ? '✗ ' : '') + msg + '\n';
    el.appendChild(span);
    el.scrollTop = el.scrollHeight;
  }

  function exec(cmd, timeoutMs) {
    return new Promise((resolve, reject) => {
      if (!window.ksu || typeof window.ksu.exec !== 'function') {
        return reject(new Error('未检测到 KernelSU 桥接，请通过 KernelSU 管理器打开'));
      }
      const name = '__fps144_' + Date.now() + '_' + (seq++);
      let done = false;
      const cleanup = () => { try { delete window[name]; } catch (_) { window[name] = undefined; } };
      const timer = setTimeout(() => {
        if (done) return; done = true; cleanup();
        reject(new Error('执行超时'));
      }, timeoutMs || 60000);

      window[name] = function (errno, stdout, stderr) {
        if (done) return;
        done = true; clearTimeout(timer); cleanup();
        const code = Number(errno);
        if (!isFinite(code) || code !== 0) {
          reject(new Error(String(stderr || stdout || ('退出码 ' + errno)).trim()));
        } else resolve(String(stdout || ''));
      };
      try { window.ksu.exec(cmd, '{}', name); }
      catch (e) { if (!done) { done = true; clearTimeout(timer); cleanup(); reject(e); } }
    });
  }

  function shq(v) { return "'" + String(v).replace(/'/g, "'\\''") + "'"; }

  function run(script, action, extra) {
    let cmd = 'sh ' + script + ' ' + action;
    if (extra) cmd += ' ' + extra;
    log('$ ' + cmd);
    return exec(cmd, 90000);
  }

  function runQ(script, action, extra) {
    let cmd = 'sh ' + script + ' ' + action;
    if (extra) cmd += ' ' + extra;
    return exec(cmd, 90000);
  }

  function kv(text) {
    const m = {};
    String(text).split(/\r?\n/).forEach(l => {
      const i = l.indexOf('=');
      if (i > 0) m[l.slice(0, i).trim()] = l.slice(i + 1).trim();
    });
    return m;
  }

  /* ───── 标签切换 ───── */
  function switchTab(name) {
    document.querySelectorAll('.tab').forEach(t => {
      t.classList.toggle('active', t.dataset.tab === name);
    });
    document.querySelectorAll('.pane').forEach(p => {
      p.classList.toggle('active', p.id === 'tab-' + name);
    });
    if (name === 'perf') {
      refreshPerf(); refreshTurbo(); refreshThermal(); refreshAdvanced();
      startPerfWatch();
    } else {
      stopPerfWatch();
    }
  }

  /* ───── 帧率页 ───── */
  /* ───── 自动档位识别 ───── */
  function fpsTier(mode) {
    const m = String(mode || '').match(/vsyncRate=([\d.]+)/);
    if (!m) return { name: '未知', pct: 0, cls: '' };
    const hz = Math.round(Number(m[1]));
    const pct = Math.min(100, Math.round(hz / 144 * 100));
    if (hz >= 144) return { name: '144 Hz', pct, cls: '' };
    if (hz >= 120) return { name: '120 Hz', pct, cls: '' };
    if (hz >= 90)  return { name: '90 Hz',  pct, cls: 'warn' };
    return { name: hz + ' Hz', pct, cls: 'warn' };
  }

  function cpuTier(s) {
    const parts = String(s.C7 || '').split('/');
    const mn = Number(parts[1] || 0);
    const mx = Number(parts[2] || 0);
    if (!mx) return { name: '未知', key: '' };
    if (mx >= 2600000 && mn >= mx * 0.9) return { name: '极速', key: 'crazy' };
    if (mx >= 2600000) return { name: '性能', key: 'performance' };
    if (mx >= 2000000) return { name: '均衡', key: 'balance' };
    return { name: '省电', key: 'powersave' };
  }

  function highlightPreset(key) {
    ['powersave', 'balance', 'performance', 'crazy'].forEach(function (k) {
      const b = $('btn-' + k);
      if (b) b.classList.toggle('tier-active', k === key);
    });
  }

  function gpuTier(g) {
    const f = Number((g || '').split('/')[2] || 0);
    if (!f) return { name: '未知' };
    const mhz = Math.round(f / 1000000);
    const table = [680, 615, 550, 475, 401, 348, 295, 220];
    let best = table[0];
    for (const t of table) if (Math.abs(t - mhz) < Math.abs(best - mhz)) best = t;
    return { name: best + ' MHz' };
  }

  function flashIfChanged(el, text) {
    if (!el || el.textContent === text) return;
    el.textContent = text;
    el.classList.remove('flash');
    void el.offsetWidth;
    el.classList.add('flash');
  }

  function paintFps(s) {
    const en = $('s-enable'), mode = $('s-mode'), ov = $('s-override'), auto = $('s-auto');
    en.textContent = s.ENABLE || '未知';
    en.className = s.ENABLE === 'true' ? '' : 'warn';

    if (s.MODE) {
      const m = s.MODE.replace('vsyncRate=', '');
      mode.textContent = m;
      mode.className = /144/.test(m) ? '' : 'warn';
    } else { mode.textContent = '未知'; mode.className = 'off'; }

    ov.textContent = s.OVERRIDE || '未设置';
    ov.className = s.OVERRIDE ? '' : 'warn';
    auto.textContent = s.AUTO || '未知';
    auto.className = s.AUTO === 'on' ? '' : 'warn';

    const sc = $('s-scene');
    if (sc) {
      if (s.SCENE === 'ready') { sc.textContent = '已就绪'; sc.className = ''; }
      else { sc.textContent = '未安装'; sc.className = 'off'; }
    }

    const ft = fpsTier(s.MODE);
    flashIfChanged($('fps-tier'), ft.name);
    const fte = $('fps-tier');
    if (fte) fte.className = 'tier-value ' + ft.cls;
    const bar = $('fps-bar');
    if (bar) bar.style.width = ft.pct + '%';
  }

  async function refreshFps() {
    try { paintFps(kv(await run(CONTROL, 'status'))); }
    catch (e) { log(e.message, true); }
  }

  async function resolveUid(pkg) {
    if (!pkg) return '';
    const uid = (await run(CONTROL, 'uid', shq(pkg))).trim();
    if (!/^\d+$/.test(uid)) throw new Error('未找到包名 ' + pkg + ' 的 uid');
    log('uid = ' + uid);
    return uid;
  }

  async function on144() {
    try {
      const uid = await resolveUid($('pkg').value.trim());
      await run(CONTROL, 'on', uid);
      await refreshFps();
    } catch (e) { log(e.message, true); }
  }
  async function off144() {
    try { await run(CONTROL, 'off'); await refreshFps(); }
    catch (e) { log(e.message, true); }
  }
  async function enableSwitch() {
    try { log('启用开关并重启 SF（屏幕短暂变黑）…'); await run(CONTROL, 'enable'); await refreshFps(); }
    catch (e) { log(e.message, true); }
  }
  async function toggleAuto() {
    try {
      const cur = $('s-auto').textContent.trim();
      await run(CONTROL, 'auto', cur === 'on' ? 'off' : 'on');
      await refreshFps();
    } catch (e) { log(e.message, true); }
  }
  async function applyFps() {
    try {
      const pkg = $('pkg').value.trim();
      if (!pkg) { log('请填写包名', true); return; }
      const uid = await resolveUid(pkg);
      await run(CONTROL, 'on', uid);
      await refreshFps();
    } catch (e) { log(e.message, true); }
  }
  async function listApps() {
    try {
      const out = await run(CONTROL, 'apps');
      log('—— 已安装第三方应用 ——');
      log(out.trim() || '(空)');
    } catch (e) { log(e.message, true); }
  }

  /* ───── 性能页 ───── */
  function fmtHz(v) {
    const n = Number(v);
    if (!isFinite(n) || n <= 0) return '-';
    return (n / 1000000).toFixed(2) + ' GHz';
  }

  function fmtMhz(v) {
    const n = Number(v);
    if (!isFinite(n) || n <= 0) return '-';
    return (n / 1000000).toFixed(0) + ' MHz';
  }

  function paintPerf(s) {
    for (const [key, id] of [['C0','p-c0'], ['C3','p-c3'], ['C7','p-c7']]) {
      const v = s[key];
      const el = $(id);
      if (!v) { el.textContent = '未知'; el.className = 'off'; continue; }
      const p = v.split('/');
      el.textContent = fmtHz(p[0]) + '  [' + fmtHz(p[1]).replace(' GHz','') + '~' + fmtHz(p[2]) + ']  ' + (p[3] || '');
      el.className = '';
    }
    const g = s.GPU;
    const ge = $('p-gpu');
    if (!g) { ge.textContent = '未知'; ge.className = 'off'; }
    else {
      const p = g.split('/');
      ge.textContent = fmtMhz(p[0]) + '  [' + fmtMhz(p[1]).replace(' MHz','') + '~' + fmtMhz(p[2]) + ']';
      ge.className = '';
    }

    const tc = cpuTier(s);
    flashIfChanged($('p-tc'), tc.name);
    const tce = $('p-tc');
    if (tce) tce.className = 'tm-value';
    flashIfChanged($('p-tg'), gpuTier(s.GPU).name);
    const tge = $('p-tg');
    if (tge) tge.className = 'tm-value';
    highlightPreset(tc.key);
  }

  async function refreshPerf() {
    try { paintPerf(kv(await run(CPUCTL, 'status'))); }
    catch (e) { log(e.message, true); }
  }

  async function setPreset(name) {
    try {
      await run(CPUCTL, 'preset', name);
      await refreshPerf();
      log('✓ 已应用预设: ' + name);
    } catch (e) { log(e.message, true); }
  }

  async function setCpu() {
    try {
      const c = $('cpu-cluster').value.trim();
      const mn = $('cpu-min').value.trim();
      const mx = $('cpu-max').value.trim();
      if (!c || !mn || !mx) { log('簇号、最小、最大都要填', true); return; }
      await run(CPUCTL, 'cpu', c + ' ' + mn + ' ' + mx);
      await refreshPerf();
    } catch (e) { log(e.message, true); }
  }

  async function setGpu() {
    try {
      const mn = $('gpu-min').value.trim();
      const mx = $('gpu-max').value.trim();
      if (!mn || !mx) { log('最小、最大都要填', true); return; }
      await run(CPUCTL, 'gpu', mn + ' ' + mx);
      await refreshPerf();
    } catch (e) { log(e.message, true); }
  }

  async function showFreqs() {
    try {
      const c = $('cpu-cluster').value.trim() || '0';
      const out = await run(CPUCTL, 'freqs', c);
      log('—— 簇 ' + c + ' 可用频率 ——');
      log(out.trim());
    } catch (e) { log(e.message, true); }
  }

  async function showGpuFreqs() {
    try {
      const out = await run(CPUCTL, 'gpufreqs');
      log('—— GPU 可用频率 ——');
      log(out.trim());
    } catch (e) { log(e.message, true); }
  }

  /* ───── 温控 ───── */
  async function refreshThermal() {
    try {
      const s = kv(await run(THERMALCTL, 'status'));
      const el = $('t-status');
      if (!el) return;
      el.textContent = s.THERMAL === 'off' ? '已禁用' : '生效中';
      el.className = s.THERMAL === 'off' ? 'warn' : '';
      const info = $('t-info');
      if (info) {
        const base = (s.OFF || '?') + ' / ' + (s.TOTAL || '?') + ' 已解除';
        info.textContent = s.DAEMON === 'running' ? (base + ' · 守护中') : base;
      }
    } catch (e) { log(e.message, true); }
  }

  async function thermalOff() {
    try {
      log('禁用全部温控中…');
      await run(THERMALCTL, 'off');
      await refreshThermal();
      log('✓ 温控已禁用（背光未受影响）');
    } catch (e) { log(e.message, true); }
  }

  async function thermalOn() {
    try {
      log('恢复温控中…');
      await run(THERMALCTL, 'on');
      await refreshThermal();
      log('✓ 温控已恢复');
    } catch (e) { log(e.message, true); }
  }

  /* ───── 火力全开 ───── */
  function paintTurbo(s) {
    const st = $('tb-state');
    if (!st) return;
    turboOn = (s.TURBO === 'on');
    st.textContent = turboOn ? '开启' : '关闭';
    st.className = turboOn ? 'on' : '';

    const tg = $('tb-target');
    if (tg) {
      const cpu = String(s.CPU || '').split('/');
      const c7 = cpu.length === 3 ? Number(cpu[2]) : 0;
      const gp = Number(s.GPU || 0);
      tg.textContent = (c7 ? Math.round(c7 / 1000) + ' MHz' : '-') + ' / ' + (gp ? Math.round(gp / 1000000) + ' MHz' : '-');
    }
    const dm = $('tb-daemon');
    if (dm) {
      dm.textContent = s.DAEMON === 'running' ? '运行中' : '已停止';
      dm.className = s.DAEMON === 'running' ? 'on' : '';
    }
    const hl = $('tb-hal');
    if (hl) {
      hl.textContent = s.HAL === 'running' ? '运行中' : (s.HAL === 'stopped' ? '已停止' : (s.HAL || '—'));
    }
    const btn = $('tb-btn');
    if (btn) {
      btn.textContent = turboOn ? '关闭火力全开' : '开启火力全开';
      btn.classList.toggle('on', turboOn);
    }
    const card = $('turbo-card');
    if (card) card.classList.toggle('active', turboOn);
  }

  async function refreshTurbo() {
    try { paintTurbo(kv(await run(TURBOCTL, 'status'))); }
    catch (e) { log(e.message, true); }
  }

  async function refreshTurboQuiet() {
    try { paintTurbo(kv(await runQ(TURBOCTL, 'status'))); } catch (_) {}
  }

  async function refreshPerfQuiet() {
    try { paintPerf(kv(await runQ(CPUCTL, 'status'))); } catch (_) {}
  }

  function startPerfWatch() {
    if (perfWatch) return;
    perfWatch = setInterval(function () {
      const pane = $('tab-perf');
      if (!pane || !pane.classList.contains('active')) return;
      refreshPerfQuiet();
      refreshTurboQuiet();
    }, 2500);
  }

  function stopPerfWatch() {
    if (perfWatch) { clearInterval(perfWatch); perfWatch = null; }
  }

  async function monSnapshot() {
    try {
      log('$ sh mon.sh --once --no-color');
      const out = await runQ(MON, '--once --no-color');
      log('—— 监控快照 ——');
      log(String(out).replace(/\s+$/, ''));
    } catch (e) { log(e.message, true); }
  }

  function monHelp() {
    log('用法：');
    log('  sh mon.sh              每秒刷新');
    log('  sh mon.sh 0.5          0.5 秒刷新');
    log('  sh mon.sh --once       只输出一次');
    log('  sh mon.sh --no-color   禁用颜色');
    log('  Ctrl+C 退出实时模式');
  }

  async function toggleTurbo() {
    if (turboOn) {
      if (!confirm('关闭火力全开？\n\n将恢复 schedutil 调度、CPU/GPU 默认频率上限，并重新启用温控。')) return;
      try {
        log('关闭火力全开…');
        await run(TURBOCTL, 'off');
        await refreshPerfQuiet();
        await refreshTurboQuiet();
        log('✓ 火力全开已关闭');
      } catch (e) { log(e.message, true); }
      return;
    }

    if (!confirm('⚠ 警告 1/3\n\n火力全开会解除所有温度保护，GPU 温度可能超过 90°C。\n\n确定继续？')) return;
    if (!confirm('⚠ 警告 2/3\n\n长期高温会加速电池老化、屏幕残影、主板焊点疲劳。\n\n仍要继续？')) return;
    if (!confirm('⚠ 警告 3/3（最终确认）\n\n开启后设备可能过热关机，甚至造成不可逆的硬件损伤。\n本操作风险完全自负。\n\n确定开启火力全开？')) return;

    try {
      log('正在开启火力全开…');
      await run(TURBOCTL, 'on');
      await refreshPerfQuiet();
      await refreshTurboQuiet();
      log('✓ 火力全开已开启（0.2s 守护中）');
    } catch (e) { log(e.message, true); }
  }

  /* ───── 高级参数 ───── */
  async function refreshAdvanced() {
    try {
      const s = kv(await run(ADVCTL, 'status'));
      const pe = $('a-perfmgr');
      if (!pe) return;
      pe.textContent = s.PERFMGR === '1' ? '开' : '关';
      pe.className = s.PERFMGR === '1' ? '' : 'off';
      $('a-limit').textContent = s.LIMIT || '-';
      $('a-pwr').textContent = s.PWRLEVEL || '-';
      const t = Number(s.TEMP);
      const te = $('a-temp');
      if (isFinite(t) && t > 0) {
        te.textContent = (t / 1000).toFixed(1) + '°C';
        te.className = t >= 80000 ? 'off' : (t >= 70000 ? 'warn' : '');
      } else { te.textContent = '-'; }
    } catch (e) { log(e.message, true); }
  }

  async function advPerfmgr(v) {
    try {
      await run(ADVCTL, 'perfmgr', String(v));
      await refreshAdvanced();
      log(v === 1 ? '✓ perfmgr 已开启（温控恢复）' : '⚠ perfmgr 已关闭（温控将失效）');
    } catch (e) { log(e.message, true); }
  }

  async function advLimit(v) {
    try {
      await run(ADVCTL, 'limit', String(v));
      await refreshAdvanced();
      log('✓ limit_level = ' + v);
    } catch (e) { log(e.message, true); }
  }

  async function advPwr() {
    try {
      const v = $('adv-pwr').value.trim();
      if (!/^[0-7]$/.test(v)) { log('pwrlevel 只能是 0-7', true); return; }
      await run(ADVCTL, 'pwr', v);
      await refreshAdvanced();
      log('✓ 已尝试设置 pwrlevel=' + v + '（可能被驱动覆盖）');
    } catch (e) { log(e.message, true); }
  }

  Object.assign(window, {
    switchTab, on144, off144, enableSwitch, toggleAuto, applyFps, listApps,
    setPreset, setCpu, setGpu, showFreqs, showGpuFreqs,
    thermalOff, thermalOn,
    advPerfmgr, advLimit, advPwr,
    toggleTurbo, monSnapshot, monHelp
  });

  document.addEventListener('DOMContentLoaded', refreshFps);
  if (document.readyState !== 'loading') setTimeout(refreshFps, 80);
})();
