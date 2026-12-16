/* Hr-Optimizer WebUI - app.js
 * Bridge wrapper for ksu.exec / mmrl.exec.
 * Protocol from webui.sh: first line "STATUS ok|err",
 * then "key value" lines; "item x" for list items.
 */
(function () {
  'use strict';

  var MODDIR = '/data/adb/modules/hr_optimizer';
  var WEBUI_SH = MODDIR + '/common/webui.sh';
  var HR_DATA = MODDIR + '/data';

  // ---------- bridge helpers ----------

  function bridge() {
    return window.ksu || window.mmrl || null;
  }

  function base64wrap(cmd) {
    // wrap command output through base64 because the bridge
    // may truncate multi-line output
    return '( ' + cmd + ' 2>&1; printf "\\n__HR_END__\\n" ) | base64 | tr -d "\\n"';
  }

  function execRaw(cmd) {
    // returns a promise for {exitCode, stdout, stderr}
    return new Promise(function (resolve) {
      var ks = bridge();
      if (!ks || typeof ks.exec !== 'function') {
        resolve({exitCode: -1, stdout: '', stderr: 'no bridge'});
        return;
      }
      // use the callback form: ksu.exec(cmd, options, callbackName)
      function __hr_b64_cb(exitCode, stdout, stderr) {
        resolve({exitCode: exitCode, stdout: stdout || '', stderr: stderr || ''});
      }
      window.__hr_b64_cb = __hr_b64_cb;
      var opts = '{}';
      ks.exec(base64wrap(cmd), opts, '__hr_b64_cb');
    });
  }

  function execText(cmd) {
    // single command, sync bridge preferred
    return new Promise(function (resolve) {
      var ks = bridge();
      if (!ks || typeof ks.exec !== 'function') {
        resolve({exitCode: -1, stdout: '', stderr: 'no bridge'});
        return;
      }
      var done = false;
      function finish(exitCode, stdout, stderr) {
        if (done) return;
        done = true;
        resolve({exitCode: exitCode, stdout: stdout || '', stderr: stderr || ''});
      }
      function onResult(r) {
        if (r && r && typeof r.then === 'function') {
          r.then(function (res) {
            if (res && typeof res === 'object') {
              finish(res.exitCode !== undefined ? res.exitCode : 0, res.stdout || '', res.stderr || '');
            } else {
              finish(0, String(r), '');
            }
          }, function () { finish(1, '', 'exec failed'); });
          return;
        }
        if (typeof r === 'string') {
          finish(0, r, '');
        } else if (r && typeof r === 'object') {
          finish(r.exitCode !== undefined ? r.exitCode : 0, r.stdout || '', r.stderr || '');
        } else {
          finish(0, String(r), '');
        }
      }
      try {
        onResult(ks.exec(cmd));
      } catch (e) {
        finish(1, '', String(e));
      }
    });
  }

  // ---------- protocol parser ----------

  function parseProtocol(text) {
    var lines = String(text || '').split('\n').filter(function (l) { return l.length > 0; });
    if (lines.length === 0) {
      return {status: 'err', error: 'empty output'};
    }
    var status = lines[0].indexOf(' ') >= 0 ? lines[0].split(' ')[1] : 'ok';
    var obj = {status: status};
    var items = [];
    for (var i = 1; i < lines.length; i++) {
      var l = lines[i];
      if (l.indexOf(' ') < 0) continue;
      var sp = l.indexOf(' ');
      var key = l.slice(0, sp);
      var val = l.slice(sp + 1);
      if (key === 'item') {
        items.push(val);
      } else {
        obj[key] = val;
      }
    }
    if (items.length > 0) obj.items = items;
    return obj;
  }

  function shCmd(args) {
    return 'sh ' + WEBUI_SH + ' ' + args.join(' ');
  }

  function webuiCmd(args) {
    return shCmd(args);
  }

  function parseOut(res) {
    if (!res || res.exitCode !== 0) {
      return {status: 'err', error: (res && (res.stderr || 'command failed')) || 'command failed'};
    }
    return parseProtocol(res.stdout);
  }

  // ---------- toasts / console ----------

  function toast(msg) {
    var el = document.createElement('div');
    el.className = 'toast';
    el.textContent = msg;
    document.getElementById('toast-root').appendChild(el);
    setTimeout(function () { el.parentNode.removeChild(el); }, 3000);
  }

  // ---------- state ----------

  var state = {
    init: null,
    telemetry: null,
    db: null,
    games: [],
    history: [],
    polling: false,
    consoleOpen: false
  };

  function isVisible() {
    return document.visibilityState === 'visible';
  }

  // simple helper: returns true if console is not open
  function consoleIsClosed() {
    var c = document.getElementById('console-root');
    if (!c) return true;
    return c.style.display === 'none';
  }

  // ---------- API functions ----------

  function apiInit() {
    return execText(webuiCmd(['init'])).then(function (res) {
      var p = parseOut(res);
      if (p.status !== 'ok') throw new Error(p.error || 'init failed');
      state.init = p;
      setHeader(p);
      return p;
    });
  }

  function setHeader(p) {
    document.getElementById('hdr-model').textContent = p.model || '--';
    document.getElementById('hdr-oem').textContent = p.oem_key ? (p.oem_key + ' / ' + p.oem_family) : '--';
    document.getElementById('hdr-android').textContent = (p.android || '--') + ' / sdk ' + (p.sdk || '--');
    var d = document.getElementById('hdr-daemon');
    d.textContent = 'daemon: ' + (p.status || 'unknown');
  }

  function apiTelemetry() {
    return execText(webuiCmd(['telemetry'])).then(function (res) {
      var p = parseOut(res);
      if (p.status !== 'ok') throw new Error(p.error || 'telemetry failed');
      state.telemetry = p;
      renderTelemetry(p);
      return p;
    });
  }

  function apiDb() {
    // db output is multi-line: wrap in base64
    return execRaw(shCmd(['db'])).then(function (res) {
      if (res.exitCode !== 0) throw new Error(res.stderr || 'db failed');
      var b64 = String(res.stdout || '').replace(/\n__HR_END__\n$/, '').trim();
      var bin = atob(b64);
      var text = decodeURIComponent(escape(bin));
      var json;
      try { json = JSON.parse(text); } catch (e) { throw new Error('invalid db json'); }
      state.db = json;
      renderDb(json);
      return json;
    });
  }

  function apiPackages() {
    return execText(webuiCmd(['packages'])).then(function (res) {
      return parseOut(res);
    });
  }

  function apiPreset(name, pkgs) {
    return execText(webuiCmd(['apply_preset', name].concat(pkgs || []))).then(function (res) {
      var p = parseOut(res);
      if (p.status === 'ok') toast('Preset ' + name + ': ' + (p.msg || 'ok'));
      return p;
    });
  }

  function apiGameAction(action, arg) {
    var args = [action];
    if (arg) args.push(arg);
    return execText(webuiCmd(args)).then(function (res) {
      var p = parseOut(res);
      if (p.status === 'ok') toast(p.msg || 'ok');
      return p;
    });
  }

  function apiSimple(args) {
    return execText(webuiCmd(args)).then(function (res) {
      return parseOut(res);
    });
  }

  // ---------- rendering ----------

  function renderTelemetry(p) {
    // cpu entries: lines "cpu policy0 governor ... min ... max ... cur ... load ..."
    var cpus = [];
    var keys = ['cpu_total', 'mem_total_kb', 'mem_available_kb', 'battery_temp', 'battery_voltage', 'battery_level', 'refresh_hz', 'refresh_max_hz'];
    for (var i = 0; i < keys.length; i++) {
      if (p[keys[i]] !== undefined) cpus.push({key: keys[i], value: p[keys[i]]});
    }
    // load history for chart
    if (p.cpu && p.cpu.length > 0) {
      for (var j = 0; j < p.cpu.length; j++) {
        var parts = p.cpu[j].split(' ');
        // cpu policy0 governor schedutil min none max none cur none load 0
        var load = 0;
        for (var k = 0; k < parts.length; k++) {
          if (parts[k] === 'load') { load = parseInt(parts[k + 1], 10) || 0; break; }
        }
        state.history.push({t: Date.now(), load: load});
      }
    }
    drawChart();
  }

  function drawChart() {
    var svg = document.getElementById('cpu-load-chart');
    if (!svg) return;
    var pts = state.history.slice(-30);
    if (pts.length < 2) return;
    var w = 300, h = 80;
    var max = 100;
    var step = Math.max(1, Math.floor(pts.length / 20));
    var d = '';
    for (var i = 0; i < pts.length; i += step) {
      var x = (i / (pts.length - 1)) * w;
      var y = h - ((pts[i].load / max) * h);
      d += (i === 0 ? 'M' : 'L') + x + ' ' + y + ' ';
    }
    svg.innerHTML = '<polyline points="' + d + '" fill="none" stroke="#4F8CFF" stroke-width="2"/>';
  }

  function renderDb(db) {
    if (!db || !db.packages) return;
    var box = document.getElementById('pkg-list');
    box.innerHTML = '';
    var search = document.getElementById('pkg-search');
    var filter = search ? search.value.toLowerCase() : '';
    db.packages.forEach(function (pkg) {
      if (filter && pkg.name.toLowerCase().indexOf(filter) < 0 && pkg.package.toLowerCase().indexOf(filter) < 0) return;
      var div = document.createElement('div');
      div.className = 'pkg-item';
      div.innerHTML = '<span>' + (pkg.package || pkg.name) + '</span><span>' + (pkg.category || '') + '/' + (pkg.risk || '') + '</span>';
      box.appendChild(div);
    });
  }

  function renderGames() {
    var box = document.getElementById('games-list');
    if (!box) return;
    var games = state.games || [];
    box.innerHTML = '';
    games.forEach(function (g) {
      var div = document.createElement('div');
      div.className = 'pkg-item';
      div.innerHTML = '<span>' + g + '</span>';
      box.appendChild(div);
    });
  }

  // ---------- polling ----------

  function startPolling() {
    if (state.polling) return;
    state.polling = true;
    setInterval(function () {
      if (!isVisible()) return;
      if (!consoleIsClosed()) return;
      apiTelemetry().catch(function () {});
    }, 2000);
  }

  function stopPolling() {
    state.polling = false;
  }

  // ---------- UI wiring ----------

  function bindTabs() {
    var tabs = document.querySelectorAll('#bottom-nav button');
    for (var i = 0; i < tabs.length; i++) {
      tabs[i].addEventListener('click', function () {
        var tab = this.getAttribute('data-tab');
        var panes = document.querySelectorAll('.tab-pane');
        for (var j = 0; j < panes.length; j++) {
          panes[j].classList.remove('active');
        }
        var target = document.getElementById('tab-' + tab);
        if (target) target.classList.add('active');
        for (var k = 0; k < tabs.length; k++) {
          tabs[k].classList.toggle('active', tabs[k].getAttribute('data-tab') === tab);
        }
      });
    }
  }

  function initAll() {
    apiInit().then(function () {
      return apiDb();
    }).then(function () {
      return apiPackages();
    }).then(function () {
      return apiGames();
    }).then(function () {
      startPolling();
    }).catch(function (e) {
      toast('erro: ' + (e && e.message ? e.message : e));
    });
  }

  function apiGames() {
    return execText(webuiCmd(['games'])).then(function (res) {
      var p = parseOut(res);
      if (p.status !== 'ok') throw new Error(p.error || 'games failed');
      state.games = (p.items || []).slice();
      renderGames();
      return p;
    });
  }

  function bindButtons() {
    var b;
    b = document.getElementById('btn-preset-safe');
    if (b) b.addEventListener('click', function () {
      return apiPreset('safe').catch(function (e) { toast(e.message); });
    });
    b = document.getElementById('btn-preset-intermediate');
    if (b) b.addEventListener('click', function () {
      return apiPreset('intermediate').catch(function (e) { toast(e.message); });
    });
    b = document.getElementById('btn-preset-google');
    if (b) b.addEventListener('click', function () {
      return apiPreset('google').catch(function (e) { toast(e.message); });
    });
    b = document.getElementById('btn-clean');
    if (b) b.addEventListener('click', function () {
      return apiSimple(['clean']).then(function (p) {
        if (p.status === 'ok') toast(p.msg || 'clean ok');
      });
    });
    b = document.getElementById('btn-optimize');
    if (b) b.addEventListener('click', function () {
      return apiSimple(['optimize']).then(function (p) {
        if (p.status === 'ok') toast('otimizacao: ' + (p.step_count || ''));
      });
    });
    b = document.getElementById('btn-undo');
    if (b) b.addEventListener('click', function () {
      return execText(webuiCmd(['undo_last'])).then(function (res) {
        var p = parseOut(res);
        if (p.status === 'ok') toast(p.msg || 'undo ok');
      });
    });
    b = document.getElementById('btn-export-disabled');
    if (b) b.addEventListener('click', function () {
      return execText(webuiCmd(['export_disabled'])).then(function (res) {
        var p = parseOut(res);
        if (p.status === 'ok') toast('exportado: ' + (p.path || ''));
      });
    });
    b = document.getElementById('btn-restore-all');
    if (b) b.addEventListener('click', function () {
      return execText(webuiCmd(['restore_all'])).then(function (res) {
        var p = parseOut(res);
        if (p.status === 'ok') toast(p.msg || 'restaurado');
      });
    });
    b = document.getElementById('btn-log-tail');
    if (b) b.addEventListener('click', function () {
      return execText(webuiCmd(['log_tail', '50'])).then(function (res) {
        var p = parseOut(res);
        if (p.status === 'ok') toast((p.msg || 'log tail') + ' linhas=' + (p.count || ''));
      });
    });
    b = document.getElementById('btn-log-export');
    if (b) b.addEventListener('click', function () {
      return execText(webuiCmd(['log_export'])).then(function (res) {
        var p = parseOut(res);
        if (p.status === 'ok') toast(p.msg || 'log exportado');
      });
    });
  }

  function wire() {
    bindTabs();
    bindButtons();
    var search = document.getElementById('pkg-search');
    if (search) {
      search.addEventListener('input', function () { renderDb(state.db); });
    }
    var ct = document.getElementById('console-toggle');
    if (ct) {
      ct.addEventListener('click', function () {
        var c = document.getElementById('console-root');
        if (c.style.display === 'none') { c.style.display = 'block'; }
        else { c.style.display = 'none'; }
      });
    }
  }

  window.addEventListener('load', function () {
    wire();
    initAll();
  });
})();
