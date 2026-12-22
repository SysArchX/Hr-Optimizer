/* Hr-Optimizer WebUI - app.js
 * Robust bridge for KernelSU (ksu.exec) and MMRL.
 * Protocol: first line "STATUS ok|err", then "key value" lines.
 */
(function () {
  'use strict';

  var MODDIR = '/data/adb/modules/hr_optimizer';
  var WEBUI_SH = MODDIR + '/common/webui.sh';

  // ---------- bridge ----------
  function getBridge() {
    if (typeof ksu !== 'undefined' && ksu && typeof ksu.exec === 'function') return { type: 'ksu', api: ksu };
    if (window.ksu && typeof window.ksu.exec === 'function') return { type: 'ksu', api: window.ksu };
    if (typeof mmrl !== 'undefined' && mmrl && typeof mmrl.exec === 'function') return { type: 'mmrl', api: mmrl };
    if (window.mmrl && typeof window.mmrl.exec === 'function') return { type: 'mmrl', api: window.mmrl };
    return null;
  }

  function execCmd(cmd, timeoutMs) {
    timeoutMs = timeoutMs || 15000;
    return new Promise(function (resolve) {
      var b = getBridge();
      if (!b) {
        resolve({ errno: -1, stdout: '', stderr: 'bridge indisponível (abra pelo KernelSU/MMRL)' });
        return;
      }
      var done = false;
      var timer = null;
      function finish(errno, stdout, stderr) {
        if (done) return;
        done = true;
        if (timer) clearTimeout(timer);
        var out = (stdout == null) ? '' : String(stdout);
        var err = (stderr == null) ? '' : String(stderr);
        var code = (typeof errno === 'number') ? errno : (parseInt(errno, 10) || 0);
        resolve({ errno: code, stdout: out, stderr: err });
      }
      timer = setTimeout(function () { finish(1, '', 'timeout'); }, timeoutMs);

      function fromObj(x) {
        if (x && typeof x === 'object') {
          var code = (x.errno !== undefined) ? x.errno : (x.code !== undefined ? x.code : 0);
          var out = (x.stdout !== undefined) ? x.stdout : (x.output !== undefined ? x.output : '');
          var err = (x.stderr !== undefined) ? x.stderr : (x.error !== undefined ? x.error : '');
          finish(code, out, err);
          return true;
        }
        if (typeof x === 'string') { finish(0, x, ''); return true; }
        return false;
      }
      function handleResult(r) {
        if (r && typeof r === 'object' && typeof r.then === 'function') {
          r.then(function (x) {
            if (!fromObj(x)) finish(0, x == null ? '' : String(x), '');
          }).catch(function (e) { finish(1, '', String(e && e.message ? e.message : e)); });
          return true;
        }
        return fromObj(r);
      }

      // 1) Modern KernelSU: ksu.exec(cmd) or ksu.exec(cmd, options) returning Promise/{errno,stdout,stderr}
      try {
        var r1 = b.api.exec(cmd);
        if (handleResult(r1)) return;
        // If undefined, some implementations are callback-only; fall through to callback style below
      } catch (e1) {
        // ignore and try callback styles
      }

      // 2) Callback style: ksu.exec(cmd, "{}", "cbName") or ksu.exec(cmd, {}, cb)
      try {
        var cbName = '__hr_cb_' + Date.now() + '_' + Math.random().toString(36).slice(2);
        window[cbName] = function (a, b2, c) {
          try { delete window[cbName]; } catch (e) { window[cbName] = undefined; }
          // Common: (errno, stdout, stderr)
          if (typeof c !== 'undefined' || typeof b2 !== 'undefined') {
            // Some implementations swap args; detect
            if (typeof a === 'number' || (typeof a === 'string' && /^-?\d+$/.test(a))) {
              finish(a, b2, c);
            } else {
              // (stdout, stderr) or (stdout)
              finish(0, a, b2);
            }
            return;
          }
          // Single arg
          if (fromObj(a)) return;
          finish(0, a == null ? '' : String(a), '');
        };

        var r2;
        try {
          r2 = b.api.exec(cmd, JSON.stringify({}), cbName);
        } catch (e2a) {
          try {
            r2 = b.api.exec(cmd, {}, window[cbName]);
          } catch (e2b) {
            r2 = undefined;
          }
        }
        if (handleResult(r2)) {
          try { delete window[cbName]; } catch (e) { window[cbName] = undefined; }
          return;
        }
        // wait for callback
        return;
      } catch (e3) {
        // 3) Last resort
        try {
          var r3 = b.api.exec(cmd);
          if (!handleResult(r3)) finish(1, '', 'exec retornou vazio');
        } catch (e4) {
          finish(1, '', String(e4 && e4.message ? e4.message : e4));
        }
      }
    });
  }

  // ---------- protocol ----------
  function parseProtocol(text) {
    var lines = String(text || '').replace(/\r/g, '').split('\n');
    var clean = [];
    for (var i = 0; i < lines.length; i++) {
      if (lines[i].length > 0) clean.push(lines[i]);
    }
    if (clean.length === 0) return { status: 'err', error: 'saída vazia' };
    var first = clean[0].trim();
    var status = 'ok';
    if (first.indexOf('STATUS ') === 0) status = first.slice(7).trim();
    else if (first.indexOf('STATUS') === 0) status = first.replace('STATUS', '').trim() || 'ok';
    var obj = { status: status };
    var items = [];
    for (var j = 1; j < clean.length; j++) {
      var l = clean[j];
      var sp = l.indexOf(' ');
      if (sp < 0) continue;
      var key = l.slice(0, sp).trim();
      var val = l.slice(sp + 1);
      if (key === 'item') items.push(val);
      else if (key) obj[key] = val;
    }
    if (items.length) obj.items = items;
    return obj;
  }

  function sh(args) {
    // Quote args simply
    var cmd = 'sh ' + WEBUI_SH;
    for (var i = 0; i < args.length; i++) {
      var a = String(args[i]);
      // basic safe quoting
      if (/^[A-Za-z0-9._:\/=\-]+$/.test(a)) cmd += ' ' + a;
      else cmd += " '" + a.replace(/'/g, "'\\''") + "'";
    }
    return cmd;
  }

  function run(args, timeoutMs) {
    return execCmd(sh(args), timeoutMs).then(function (res) {
      var out = String(res.stdout || '').trim();
      var err = String(res.stderr || '').trim();
      if (!out && err) return { status: 'err', error: err, err: err, _raw: res };
      var p = parseProtocol(out);
      // normalize error field (webui.sh uses "err" key)
      if (!p.error && p.err) p.error = p.err;
      if (p.status !== 'ok' && !p.error) p.error = err || p.err || ('exit ' + (res.errno || 0));
      if (p.status !== 'ok' && !p.err) p.err = p.error;
      p._raw = res;
      return p;
    });
  }

  // ---------- UI helpers ----------
  var $ = function (id) { return document.getElementById(id); };
  function toast(msg, type) {
    var root = $('toast-root');
    if (!root) return;
    var el = document.createElement('div');
    el.className = 'toast ' + (type || '');
    el.textContent = msg;
    root.appendChild(el);
    requestAnimationFrame(function () { el.classList.add('show'); });
    setTimeout(function () {
      el.classList.remove('show');
      setTimeout(function () { if (el.parentNode) el.parentNode.removeChild(el); }, 300);
    }, 2600);
  }

  function setText(id, v) { var el = $(id); if (el) el.textContent = (v == null || v === '') ? '--' : v; }
  function esc(s) { return String(s).replace(/&/g,'&amp;').replace(/</g,'&lt;').replace(/>/g,'&gt;').replace(/"/g,'&quot;'); }

  // ---------- state ----------
  var state = { init: null, db: null, games: [], rates: [], busy: false, pollTimer: null, chart: [] };

  // ---------- rendering ----------
  function renderInit(p) {
    state.init = p;
    setText('hdr-model', p.model || 'Dispositivo');
    var oem = (p.brand || '') + (p.oem_key ? ' / ' + p.oem_key : '');
    setText('hdr-oem', oem.trim() || '--');
    setText('hdr-android', 'Android ' + (p.android || '?') + ' (SDK ' + (p.sdk || '?') + ')');
    var status = p.status || 'desconhecido';
    var badge = $('hdr-status');
    if (badge) {
      badge.textContent = status;
      badge.className = 'status-badge ' + (status.indexOf('Ativo') >= 0 ? 'ok' : status.indexOf('Dry') >= 0 ? 'warn' : status.indexOf('Watchdog') >= 0 ? 'err' : '');
    }
    setText('pill-profile', p.profile || 'balanced');
    setText('pill-dry', (p.dry_run === '1' || p.dry_run === 'true') ? 'ON' : 'OFF');
    setText('pill-overdrive', (p.overdrive === '1' || p.overdrive === 'true') ? 'ON' : 'OFF');
    // profile select
    var sel = $('profile-select');
    if (sel && p.profile) sel.value = p.profile;
  }

  function renderTelemetry(p) {
    // memory
    var total = parseInt(p['mem_total_kb'], 10) || 0;
    var avail = parseInt(p['mem_available_kb'], 10) || 0;
    var used = Math.max(0, total - avail);
    var pct = total > 0 ? Math.round((used / total) * 100) : 0;
    setText('mem-used', fmtKb(used));
    setText('mem-total', fmtKb(total));
    setText('mem-pct', pct + '%');
    setBar('mem-bar', pct);

    // battery
    setText('batt-level', (p['battery_level'] && p['battery_level'] !== 'null') ? p['battery_level'] + '%' : '--');
    setText('batt-temp', (p['battery_temp'] && p['battery_temp'] !== 'null') ? p['battery_temp'] + '°C' : '--');
    setText('batt-status', (p['battery_status'] && p['battery_status'] !== 'null') ? p['battery_status'] : '--');

    // refresh
    var hz = p['refresh_hz'] && p['refresh_hz'] !== 'null' ? p['refresh_hz'] : '--';
    var maxhz = p['refresh_max_hz'] && p['refresh_max_hz'] !== 'null' ? p['refresh_max_hz'] : '--';
    setText('refresh-now', hz + (hz !== '--' ? ' Hz' : ''));
    setText('refresh-max', maxhz + (maxhz !== '--' ? ' Hz' : ''));

    // cpu
    var cpuLines = [];
    var raw = (p._raw && p._raw.stdout) ? p._raw.stdout : '';
    // parse cpu lines from raw
    var lines = String(raw).split('\n');
    var loads = [];
    for (var i = 0; i < lines.length; i++) {
      var m = lines[i].match(/^cpu\s+(\S+)\s+governor\s+(\S+)\s+min\s+(\S+)\s+max\s+(\S+)\s+cur\s+(\S+)\s+load\s+(\S+)/);
      if (m) {
        cpuLines.push({ name: m[1], gov: m[2], min: m[3], max: m[4], cur: m[5], load: parseInt(m[6],10)||0 });
        loads.push(parseInt(m[6],10)||0);
      }
    }
    renderCpu(cpuLines);
    var avgLoad = loads.length ? Math.round(loads.reduce(function(a,b){return a+b;},0)/loads.length) : 0;
    setText('cpu-load-avg', avgLoad + '%');
    pushChart(avgLoad);
    drawChart();
  }

  function renderCpu(list) {
    var box = $('cpu-list');
    if (!box) return;
    if (!list.length) { box.innerHTML = '<div class="muted small">Sem dados de CPU</div>'; return; }
    var html = '';
    for (var i = 0; i < list.length; i++) {
      var c = list[i];
      var cur = fmtHz(c.cur);
      var max = fmtHz(c.max);
      html += '<div class="cpu-row">' +
        '<div class="cpu-row-top"><span class="mono">' + esc(c.name) + '</span><span class="muted small">' + esc(c.gov) + '</span></div>' +
        '<div class="bar-track"><div class="bar-fill" style="width:' + Math.min(100,c.load) + '%"></div></div>' +
        '<div class="cpu-row-meta"><span>' + cur + ' / ' + max + '</span><span class="mono">' + c.load + '%</span></div>' +
      '</div>';
    }
    box.innerHTML = html;
  }

  function pushChart(v) {
    state.chart.push(v);
    if (state.chart.length > 40) state.chart.shift();
  }
  function drawChart() {
    var svg = $('cpu-chart');
    if (!svg) return;
    var d = state.chart;
    var w = 300, h = 80, pad = 4;
    if (d.length < 2) {
      svg.innerHTML = '<polyline fill="none" stroke="rgba(79,140,255,0.35)" stroke-width="2" points="0,'+(h-pad)+' '+w+','+(h-pad)+'"/>';
      return;
    }
    var pts = [];
    for (var i = 0; i < d.length; i++) {
      var x = (i / (d.length - 1)) * w;
      var y = h - pad - ((Math.min(100, d[i]) / 100) * (h - pad*2));
      pts.push(x.toFixed(1) + ',' + y.toFixed(1));
    }
    var area = '0,'+h+' ' + pts.join(' ') + ' ' + w + ',' + h;
    svg.innerHTML =
      '<defs><linearGradient id="cg" x1="0" x2="0" y1="0" y2="1"><stop offset="0%" stop-color="#4F8CFF" stop-opacity="0.35"/><stop offset="100%" stop-color="#4F8CFF" stop-opacity="0"/></linearGradient></defs>' +
      '<polygon points="' + area + '" fill="url(#cg)"></polygon>' +
      '<polyline points="' + pts.join(' ') + '" fill="none" stroke="#4F8CFF" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/>';
  }

  function setBar(id, pct) {
    var el = $(id);
    if (el) el.style.width = Math.max(0, Math.min(100, pct)) + '%';
  }
  function fmtKb(kb) {
    if (kb >= 1048576) return (kb/1048576).toFixed(1) + ' GB';
    if (kb >= 1024) return Math.round(kb/1024) + ' MB';
    return kb + ' KB';
  }
  function fmtHz(v) {
    if (!v || v === 'none') return '--';
    var n = parseInt(v, 10);
    if (isNaN(n)) return v;
    if (n > 100000) return (n/1000000).toFixed(2) + ' GHz';
    if (n > 1000) return Math.round(n/1000) + ' MHz';
    return n + ' KHz';
  }

  // ---------- actions ----------
  function refreshAll() {
    var initRes = null;
    return run(['init'], 20000).then(function (p) {
      initRes = p;
      if (p.status !== 'ok') {
        var msg = p.error || p.err || 'init falhou';
        var e = new Error(msg);
        // Attach raw details for diagnostics
        var raw = p._raw || {};
        var detail = 'errno=' + (raw.errno != null ? raw.errno : '?');
        if (raw.stderr) detail += ' stderr=' + String(raw.stderr).slice(0,180);
        if (raw.stdout) detail += ' stdout=' + String(raw.stdout).slice(0,180);
        e._detail = detail;
        throw e;
      }
      renderInit(p);
      return run(['telemetry'], 15000);
    }).then(function (t) {
      if (t && t.status === 'ok') renderTelemetry(t);
      return loadGames();
    }).catch(function (e) {
      toast('Erro: ' + (e && e.message ? e.message : String(e)), 'err');
      // show fatal with detail
      var errObj = (e && typeof e === 'object') ? e : { message: String(e) };
      if (!errObj._detail && initRes && initRes._raw) {
        var raw = initRes._raw;
        errObj._detail = 'errno=' + (raw.errno != null ? raw.errno : '?') + (raw.stderr ? ' stderr=' + String(raw.stderr).slice(0,180) : '') + (raw.stdout ? ' stdout=' + String(raw.stdout).slice(0,180) : '');
      }
      showFatal(errObj);
    });
  }

  function refreshTelemetry() {
    return run(['telemetry']).then(function (t) {
      if (t.status === 'ok') renderTelemetry(t);
    }).catch(function () {});
  }

  function showFatal(e) {
    var box = $('fatal');
    if (!box) return;
    var msg = (e && e.message) ? e.message : String(e);
    var detail = '';
    if (e && e._detail) detail = e._detail;
    box.style.display = 'block';
    box.innerHTML = '<div class="fatal-title">Falha ao inicializar</div>' +
      '<div class="fatal-msg">' + esc(msg) + '</div>' +
      (detail ? '<div class="fatal-msg muted small mono">' + esc(detail) + '</div>' : '') +
      '<div class="fatal-msg muted small">Verifique se o módulo está instalado e se a WebUI foi aberta pelo KernelSU/Magisk (botão WebUI do módulo). Se o erro persistir, abra a aba Logs após tentar novamente.</div>' +
      '<button class="btn primary" id="btn-retry">Tentar novamente</button>';
    var r = $('btn-retry');
    if (r) r.addEventListener('click', function () { box.style.display='none'; refreshAll(); });
  }

  function loadGames() {
    return run(['games']).then(function (p) {
      if (p.status !== 'ok') return;
      // parse games from raw lines: "detected ..." "manual ..." "rate ..."
      var raw = (p._raw && p._raw.stdout) || '';
      var detected = [], manual = [], rates = [];
      raw.split('\n').forEach(function (line) {
        var m;
        if ((m = line.match(/^detected\s+(.+)/))) detected.push(m[1].trim());
        else if ((m = line.match(/^manual\s+(.+)/))) manual.push(m[1].trim());
        else if ((m = line.match(/^rate\s+(.+)/))) rates.push(m[1].trim());
      });
      state.games = detected.concat(manual.filter(function(x){ return detected.indexOf(x) < 0; }));
      state.rates = rates;
      renderGames(p);
      renderRates(rates);
    });
  }

  function renderGames(p) {
    var box = $('game-list');
    if (!box) return;
    var list = state.games;
    var active = (p && p.active && p.active !== 'none') ? p.active : null;
    if (!list.length) {
      box.innerHTML = '<div class="muted small">Nenhum jogo detectado. Adicione manualmente pelo pacote.</div>';
      return;
    }
    var html = '';
    for (var i = 0; i < list.length; i++) {
      var g = list[i];
      var isActive = active === g;
      html += '<div class="list-item">' +
        '<div class="list-main"><div class="list-title mono">' + esc(g) + '</div>' +
        '<div class="list-sub">' + (isActive ? '<span class="chip ok">ativo</span>' : '<span class="chip">jogo</span>') + '</div></div>' +
        '<div class="list-actions">' +
          '<button class="btn small" data-game-start="' + esc(g) + '">Iniciar</button>' +
        '</div></div>';
    }
    box.innerHTML = html;
    box.querySelectorAll('[data-game-start]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        var pkg = btn.getAttribute('data-game-start');
        doAction(['game_start', pkg], 'Iniciando sessão...');
      });
    });
    setText('game-active', active || 'nenhum');
  }

  function renderRates(rates) {
    var sel = $('refresh-select');
    if (!sel) return;
    var cur = sel.value;
    sel.innerHTML = '<option value="auto">Auto</option><option value="max">Máximo</option>';
    for (var i = 0; i < rates.length; i++) {
      var r = rates[i];
      var opt = document.createElement('option');
      opt.value = r;
      opt.textContent = r + ' Hz';
      sel.appendChild(opt);
    }
    if (cur) sel.value = cur;
  }

  function doAction(args, pendingMsg) {
    if (state.busy) { toast('Aguarde a ação anterior...', 'warn'); return Promise.resolve(); }
    state.busy = true;
    if (pendingMsg) toast(pendingMsg, '');
    return run(args, 30000).then(function (p) {
      state.busy = false;
      if (p.status === 'ok') {
        toast(p.msg || 'Concluído', 'ok');
        // refresh relevant bits
        refreshAll();
      } else {
        toast(p.error || p.err || 'Falha', 'err');
      }
      return p;
    }).catch(function (e) {
      state.busy = false;
      toast(String(e), 'err');
    });
  }

  // ---------- tabs / navigation ----------
  function bindTabs() {
    var tabs = document.querySelectorAll('.nav-btn[data-tab]');
    tabs.forEach(function (btn) {
      btn.addEventListener('click', function () {
        var name = btn.getAttribute('data-tab');
        switchTab(name);
      });
    });
  }

  function switchTab(name) {
    var panes = document.querySelectorAll('.tab-pane');
    panes.forEach(function (p) {
      var match = p.id === 'tab-' + name;
      if (match) {
        p.classList.add('active');
      } else {
        p.classList.remove('active');
      }
    });
    document.querySelectorAll('.nav-btn[data-tab]').forEach(function (b) {
      b.classList.toggle('active', b.getAttribute('data-tab') === name);
    });
    // subtle haptic-like visual feedback is handled by CSS
  }

  // ---------- log ----------
  function loadLog() {
    return execCmd('sh ' + WEBUI_SH + " log_tail 80", 10000).then(function (res) {
      var box = $('log-output');
      if (!box) return;
      var out = String(res.stdout || '').trim();
      // log_tail returns raw lines (no STATUS protocol)
      if (!out) {
        // fallback: try reading file directly
        return execCmd('tail -n 80 /data/adb/hr-optimizer/hr.log 2>/dev/null', 10000).then(function(r2){
          var out2 = String(r2.stdout||'').trim();
          box.textContent = out2 || '(log vazio)';
          box.scrollTop = box.scrollHeight;
        });
      }
      box.textContent = out;
      box.scrollTop = box.scrollHeight;
    }).catch(function(){
      var box = $('log-output');
      if (box) box.textContent = '(não foi possível ler o log)';
    });
  }

  // ---------- binds ----------
  function bindActions() {
    var b;

    b = $('btn-apply-profile');
    if (b) b.addEventListener('click', function () {
      var sel = $('profile-select');
      var v = sel ? sel.value : 'balanced';
      doAction(['profile', v], 'Aplicando perfil ' + v + '...');
    });

    b = $('btn-refresh');
    if (b) b.addEventListener('click', function () { b.classList.add('spinning'); refreshAll().finally(function(){ b.classList.remove('spinning'); }); });

    b = $('btn-clean');
    if (b) b.addEventListener('click', function () { doAction(['clean'], 'Limpando...'); });

    b = $('btn-fstrim');
    if (b) b.addEventListener('click', function () { doAction(['optimize'], 'Otimizando...'); });

    b = $('btn-dns-apply');
    if (b) b.addEventListener('click', function () {
      var v = $('dns-select').value;
      doAction(['dns', v], 'Aplicando DNS...');
    });

    b = $('btn-anim-apply');
    if (b) b.addEventListener('click', function () {
      var v = $('anim-select').value;
      doAction(['anim', v], 'Aplicando animação...');
    });

    b = $('btn-smooth-ui');
    if (b) b.addEventListener('click', function () {
      doAction(['smooth_ui'], 'Aplicando modo relaxado (Xiaomi)...');
    });

    b = $('btn-dry-toggle');
    if (b) b.addEventListener('click', function () {
      var cur = (state.init && (state.init.dry_run === '1' || state.init.dry_run === 'true')) ? '1' : '0';
      doAction(['dry_run', cur === '1' ? '0' : '1'], 'Alternando dry-run...');
    });

    b = $('btn-game-refresh');
    if (b) b.addEventListener('click', function () { loadGames().then(function(){ toast('Lista atualizada','ok'); }); });

    b = $('btn-game-add');
    if (b) b.addEventListener('click', function () {
      var inp = $('game-pkg-input');
      var pkg = inp ? inp.value.trim() : '';
      if (!pkg) { toast('Informe o pacote do jogo', 'warn'); return; }
      doAction(['game_add', pkg], 'Adicionando...');
      if (inp) inp.value = '';
    });

    b = $('btn-game-stop');
    if (b) b.addEventListener('click', function () { doAction(['game_stop'], 'Parando sessão...'); });

    b = $('btn-touch-on');
    if (b) b.addEventListener('click', function () { doAction(['touch', 'on'], 'Ativando touch boost...'); });
    b = $('btn-touch-off');
    if (b) b.addEventListener('click', function () { doAction(['touch', 'off'], 'Desativando touch boost...'); });

    b = $('btn-refresh-apply');
    if (b) b.addEventListener('click', function () {
      var v = $('refresh-select').value;
      doAction(['refresh_rate', v], 'Aplicando taxa de atualização...');
    });

    b = $('btn-log-refresh');
    if (b) b.addEventListener('click', function () { loadLog(); });
    b = $('btn-log-clear');
    if (b) b.addEventListener('click', function () { doAction(['log_clear'], 'Limpando log...').then(loadLog); });
    b = $('btn-log-export');
    if (b) b.addEventListener('click', function () { doAction(['log_export'], 'Exportando log...'); });

    // console toggle
    b = $('console-toggle');
    if (b) b.addEventListener('click', function () {
      var p = $('console-panel');
      if (!p) return;
      p.classList.toggle('open');
      b.textContent = p.classList.contains('open') ? 'Fechar console' : 'Console';
    });
  }

  // ---------- debloat: unified OEM-aware database ----------
  var OEM_LABELS = {
    samsung: 'Samsung', xiaomi: 'Xiaomi / Redmi / POCO', motorola: 'Motorola',
    oplus: 'OPPO / realme / OnePlus', vivo: 'vivo / iQOO', transsion: 'Infinix / Tecno / itel',
    huawei: 'Huawei', honor: 'Honor', asus: 'ASUS / ROG', google: 'Google',
    oneui: 'Samsung (One UI)', miui: 'Xiaomi (MIUI)', hyperos: 'Xiaomi (HyperOS)',
    coloros: 'OPPO (ColorOS)', oxygenos: 'OnePlus', realmeui: 'realme UI',
    funtouch: 'vivo (Funtouch OS)', originos: 'vivo (OriginOS)', xos: 'Infinix (XOS)',
    hios: 'Tecno/itel (HiOS)', emui: 'Huawei (EMUI)', magicui: 'Honor (MagicOS)',
    nothing: 'Nothing', pixel: 'Google Pixel', generic: 'Genérico', all: 'Todos'
  };

  function oemKeysForCurrentDevice() {
    var keys = ['all', 'generic'];
    if (state.init) {
      var family = (state.init.oem_family || '').toLowerCase();
      var key = (state.init.oem_key || '').toLowerCase();
      if (family) keys.push(family);
      if (key) keys.push(key);
    }
    return keys.filter(function (v, i, a) { return a.indexOf(v) === i; });
  }

  function normalizeOemList(p) {
    var arr = [];
    if (!p) return arr;
    if (Array.isArray(p.oem)) arr = p.oem.slice();
    else if (typeof p.oem === 'string') arr = p.oem.split(/[,\s]+/);
    if (Array.isArray(p.tags)) arr = arr.concat(p.tags);
    if (Array.isArray(p.oems)) arr = arr.concat(p.oems);
    if (Array.isArray(p.brands)) arr = arr.concat(p.brands);
    return arr.map(function (x) { return String(x || '').toLowerCase().trim(); }).filter(Boolean);
  }

  function pkgMatchesOem(p, oemKey) {
    var keys = normalizeOemList(p);
    if (!oemKey || oemKey === 'all') return true;
    if (keys.indexOf('all') >= 0) return true;
    if (keys.indexOf(oemKey) >= 0) return true;
    var pn = String(p.package || '').toLowerCase();
    var nm = String(p.name || '').toLowerCase();
    var hints = {
      samsung: ['com.samsung.', 'com.sec.', 'samsung', 'oneui'],
      xiaomi: ['com.miui.', 'com.xiaomi.', 'miui', 'hyperos', 'redmi', 'poco'],
      motorola: ['com.motorola.', 'moto'],
      oplus: ['com.oppo.', 'com.coloros.', 'com.oplus.', 'com.realme.', 'com.oneplus.'],
      vivo: ['com.vivo.', 'com.iqoo.', 'vivo', 'funtouch', 'originos'],
      transsion: ['com.transsion.', 'infinix', 'tecno', 'itel'],
      huawei: ['com.huawei.', 'huawei', 'emui'],
      honor: ['com.hihonor.', 'honor'],
      asus: ['com.asus.', 'com.rog.'],
      google: ['com.google.android.', 'com.google.']
    };
    var h = hints[oemKey] || [];
    for (var i = 0; i < h.length; i++) {
      if (pn.indexOf(h[i]) >= 0 || nm.indexOf(h[i]) >= 0) return true;
    }
    return false;
  }

  function loadDebloat() {
    // Load unified database from the shell API (supports local + remote DB)
    return run(['db']).catch(function () {
      return execCmd('cat ' + MODDIR + '/common/debloat_db.json 2>/dev/null', 20000);
    }).then(function (res) {
      var txt = '';
      if (res && typeof res.stdout === 'string') txt = res.stdout;
      else if (res && res._raw && typeof res._raw.stdout === 'string') txt = res._raw.stdout;
      txt = txt.trim();
      if (!txt) { $('debloat-list').innerHTML = '<div class="muted small">Banco de debloat não encontrado.</div>'; return; }
      var db;
      try { db = JSON.parse(txt); } catch (e) { $('debloat-list').innerHTML = '<div class="muted small">Erro ao ler banco de debloat (JSON inválido).</div>'; return; }
      state.db = db;
      populateOemFilter(db);
      renderDebloat(db);
    });
  }

  function populateOemFilter(db) {
    var sel = $('debloat-oem-filter');
    if (!sel) return;
    var keys = ['auto'];
    var pkgs = (db && db.packages) ? db.packages : [];
    pkgs.forEach(function (p) {
      normalizeOemList(p).forEach(function (k) { if (keys.indexOf(k) < 0) keys.push(k); });
    });
    sel.innerHTML = '';
    keys.forEach(function (k) {
      var opt = document.createElement('option');
      opt.value = k;
      opt.textContent = k === 'auto' ? 'Automático (meu dispositivo)' : (OEM_LABELS[k] || k);
      sel.appendChild(opt);
    });
    sel.value = 'auto';
  }

  function selectedOemKey() {
    var sel = $('debloat-oem-filter');
    if (!sel) return 'auto';
    var v = sel.value || 'auto';
    if (v !== 'auto') return v;
    var keys = oemKeysForCurrentDevice();
    // prefer concrete family/key over generic/all when possible
    for (var i = keys.length - 1; i >= 0; i--) {
      if (keys[i] !== 'all' && keys[i] !== 'generic') return keys[i];
    }
    return 'all';
  }

  function renderDebloat(db) {
    var box = $('debloat-list');
    if (!box) return;
    var pkgs = (db && db.packages) ? db.packages : [];
    var q = ($('debloat-search') ? $('debloat-search').value : '').toLowerCase().trim();
    var oem = selectedOemKey();
    var auto = (!$('debloat-oem-filter') || $('debloat-oem-filter').value === 'auto');
    var limit = 120;
    var shown = 0, totalMatching = 0;
    var html = '';
    for (var i = 0; i < pkgs.length; i++) {
      var p = pkgs[i];
      var name = String(p.name || p.package || '').toLowerCase();
      var pkg = String(p.package || '').toLowerCase();
      if (q && name.indexOf(q) < 0 && pkg.indexOf(q) < 0) continue;
      var match = pkgMatchesOem(p, oem);
      if (auto && oem !== 'all' && !match) {
        // in auto mode also include truly generic packages
        var keys = normalizeOemList(p);
        if (!(keys.indexOf('all') >= 0 || keys.indexOf('generic') >= 0)) continue;
      } else if (!auto && !match) continue;
      totalMatching++;
      if (shown >= limit) continue;
      var risk = p.risk || 'safe';
      var riskClass = risk === 'safe' ? 'ok' : (risk === 'caution' ? 'warn' : 'err');
      var oemTags = normalizeOemList(p).slice(0, 3).map(function(k){ return OEM_LABELS[k] || k; }).join(', ');
      html += '<div class="list-item">' +
        '<div class="list-main">' +
          '<div class="list-title">' + esc(p.name || p.package) + '</div>' +
          '<div class="list-sub mono small">' + esc(p.package || '') + (oemTags ? ' • ' + esc(oemTags) : '') + '</div>' +
        '</div>' +
        '<div class="list-actions"><span class="chip ' + riskClass + '">' + esc(risk) + '</span>' +
        '<button class="btn small ghost" data-pkg-disable="' + esc(p.package) + '">Desativar</button></div>' +
      '</div>';
      shown++;
    }
    if (!html) html = '<div class="muted small">Nenhum pacote encontrado para o filtro atual.</div>';
    if (totalMatching > shown) html += '<div class="muted small" style="padding:8px;">Mostrando ' + shown + ' de ' + totalMatching + ' pacotes. Use a busca para filtrar.</div>';
    box.innerHTML = html;
    box.querySelectorAll('[data-pkg-disable]').forEach(function (btn) {
      btn.addEventListener('click', function () {
        var pkg = btn.getAttribute('data-pkg-disable');
        if (!confirm('Desativar ' + pkg + '?')) return;
        doAction(['disable_pkg', pkg], 'Desativando ' + pkg + '...');
      });
    });
  }

  function bindDebloat() {
    var s = $('debloat-search');
    if (s) s.addEventListener('input', function () { renderDebloat(state.db || {packages:[]}); });
    var f = $('debloat-oem-filter');
    if (f) f.addEventListener('change', function () { renderDebloat(state.db || {packages:[]}); });
    var r = $('btn-debloat-refresh');
    if (r) r.addEventListener('click', function () { loadDebloat(); });
  }

  // ---------- polling ----------
  function startPolling() {
    if (state.pollTimer) clearInterval(state.pollTimer);
    state.pollTimer = setInterval(function () {
      if (document.hidden) return;
      var consolePanel = $('console-panel');
      if (consolePanel && consolePanel.classList.contains('open')) return;
      refreshTelemetry();
    }, 3000);
  }

  // ---------- init ----------
  function init() {
    bindTabs();
    bindActions();
    bindDebloat();
    // initial skeleton state is in HTML; load real data
    refreshAll().then(function () {
      loadLog();
      loadDebloat();
    });
    startPolling();
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init);
  else init();

})();
