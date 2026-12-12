// A React component from a reply, drawn live (2026-12-11): what Claude's artifacts draw, on the
// phone. The page holds the component's source (`#artifact-source`); this loads React and only
// the libraries it imports, from the app (`redde-web://assets/artifacts/`), compiles its JSX and
// TypeScript with Sucrase, and renders its default export. Nothing comes from the web: a page in
// a reply is sealed (`DesignDoc.sealed`). What it saves (`window.storage`) Redde keeps for it.
(function () {
  'use strict';
  var BASE = 'redde-web://assets/artifacts/';
  var root = document.getElementById('root');
  // Settled: drawn, and its charts done growing in. A picture or PDF of the page waits for it
  // (`DesignExport`), as the chat doesn't.
  var settle;
  window.__reddeReady = new Promise(function (resolve) { settle = resolve; });

  function show(message) {
    root.innerHTML = '';
    var box = document.createElement('div');
    box.className = 'redde-artifact-error';
    box.textContent = message;
    root.appendChild(box);
  }

  function load(file) {
    return new Promise(function (ok, fail) {
      var s = document.createElement('script');
      s.src = BASE + file;
      s.onload = ok;
      s.onerror = function () { fail(new Error('Redde couldn’t load ' + file + '.')); };
      document.head.appendChild(s);
    });
  }

  // The libraries Redde has, by the names a component imports them by.
  var LIBRARIES = {
    'recharts': ['recharts.min.js'],
    'lucide-react': ['lucide-react.min.js'],
    'lodash': ['lodash.min.js'],
    'd3': ['d3.min.js'],
    'chart.js': ['chart.umd.min.js'],
    'papaparse': ['papaparse.min.js'],
    'ui': ['ui.js'],
  };

  function library(name) {
    if (name === 'react' || name === 'react-dom' || name === 'react-dom/client' || name === 'react/jsx-runtime') return 'react';
    if (name.indexOf('@/components/ui/') === 0) return 'ui';
    if (name === 'lodash' || name.indexOf('lodash/') === 0) return 'lodash';
    if (name === 'd3' || /^d3-[a-z-]+$/.test(name)) return 'd3';
    if (name === 'chart.js' || name === 'chart.js/auto') return 'chart.js';
    if (LIBRARIES[name]) return name;
    return null;
  }

  function importsOf(source) {
    var names = [];
    var re = /\bfrom\s+['"]([^'"]+)['"]|^\s*import\s+['"]([^'"]+)['"]|\brequire\(\s*['"]([^'"]+)['"]\s*\)/gm;
    var m;
    while ((m = re.exec(source))) names.push(m[1] || m[2] || m[3]);
    return names;
  }

  // An icon Lucide no longer has under that name: a plain circle, not a page that fails.
  function icons() {
    var all = window.LucideReact || {};
    var fallback = all.CircleHelp || all.HelpCircle || all.Circle;
    return new Proxy(all, {
      get: function (target, name) {
        if (typeof name !== 'string') return target[name];
        if (name in target) return target[name];
        if (target[name + 'Icon']) return target[name + 'Icon'];
        if (name === '__esModule' || name === 'default') return undefined;
        return /^[A-Z]/.test(name) ? fallback : undefined;
      },
    });
  }

  function requireFor(name) {
    var R = window.React;
    switch (library(name)) {
      case 'react':
        if (name === 'react-dom' || name === 'react-dom/client') return window.ReactDOM;
        if (name === 'react/jsx-runtime') {
          var jsx = function (type, props, key) { var p = Object.assign({}, props); if (key !== undefined) p.key = key; return R.createElement(type, p); };
          return { jsx: jsx, jsxs: jsx, Fragment: R.Fragment };
        }
        return R;
      case 'recharts': return window.Recharts;
      case 'lucide-react': return icons();
      case 'lodash':
        if (name.indexOf('lodash/') === 0) return window._[name.slice(7)];
        return window._;
      case 'd3': return window.d3;
      case 'chart.js': return Object.assign({ Chart: window.Chart, default: window.Chart }, window.Chart);
      case 'papaparse': return window.Papa;
      case 'ui': return window.ReddeUI.module(name.slice('@/components/ui/'.length));
    }
    throw new Error('This uses “' + name + '”, which Redde doesn’t have.');
  }

  // The page's saved data: the same calls as a Claude artifact's, kept by Redde for this
  // component (by its name, or its source when it has none to go by).
  // (Redde works out which component this is from the source it drew, not from the page.)
  function ask(op, fields) {
    var h = window.webkit && window.webkit.messageHandlers && window.webkit.messageHandlers.reddeStorage;
    if (!h) return Promise.reject(new Error('Saving isn’t available here.'));
    return h.postMessage(Object.assign({ op: op }, fields)).then(function (reply) {
      if (reply && reply.error) throw new Error(reply.error);
      return reply;
    });
  }
  window.storage = {
    get: function (key, shared) { return ask('get', { key: String(key), shared: !!shared }); },
    set: function (key, value, shared) { return ask('set', { key: String(key), value: String(value), shared: !!shared }); },
    delete: function (key, shared) { return ask('delete', { key: String(key), shared: !!shared }); },
    list: function (prefix, shared) { return ask('list', { prefix: prefix == null ? '' : String(prefix), shared: !!shared }); },
  };
  window.claude = {
    complete: function () { return Promise.reject(new Error('Asking from inside a page isn’t in Redde yet: use window.hermes.send(prompt).')); },
  };

  var source;
  try { source = JSON.parse(document.getElementById('artifact-source').textContent); } catch (e) { show('Redde couldn’t read this component.'); settle(); return; }
  // A component with no export of its own: its App, as Claude draws it.
  if (!/\bexport\s+default\b/.test(source) && /\b(function|const|let|class)\s+App\b/.test(source)) source += '\nexport default App;';

  var wanted = {};
  importsOf(source).forEach(function (name) { var lib = library(name); if (lib && lib !== 'react') wanted[lib] = true; });
  var unknown = importsOf(source).filter(function (name) { return !library(name); });
  if (unknown.length) { show('This uses “' + unknown[0] + '”, which Redde doesn’t have.'); settle(); return; }
  var styled = /\bclassName\s*=/.test(source);

  load('react.production.min.js')
    .then(function () { return load('react-dom.production.min.js'); })
    .then(function () {
      var rest = [load('sucrase.min.js')];
      if (styled) rest.push(load('tailwind.min.js'));
      Object.keys(wanted).forEach(function (lib) { LIBRARIES[lib].forEach(function (f) { rest.push(load(f)); }); });
      return Promise.all(rest);
    })
    .then(function () {
      var code = window.sucrase.transform(source, {
        transforms: ['typescript', 'jsx', 'imports'],
        jsxRuntime: 'classic',
        production: true,
      }).code;
      // Run as a script of the page's own (its sealed policy allows those, not eval).
      var script = document.createElement('script');
      script.textContent = 'window.__reddeArtifact = function (require, module, exports, React) {\n' + code + '\n};';
      document.head.appendChild(script);
      if (typeof window.__reddeArtifact !== 'function') throw new Error('The component didn’t compile.');
      var module = { exports: {} };
      window.__reddeArtifact(requireFor, module, module.exports, window.React);
      var made = module.exports;
      var Component = made && (made.default || (typeof made === 'function' ? made : null));
      if (!Component) {
        var found = Object.keys(made || {}).map(function (k) { return made[k]; }).filter(function (v) { return typeof v === 'function'; });
        Component = found[0];
      }
      if (typeof Component !== 'function' && !(Component && Component.$$typeof)) throw new Error('This has no component to show (no default export).');
      var R = window.React;
      var Boundary = (function (Base) {
        function B(props) { Base.call(this, props); this.state = { error: null }; }
        B.prototype = Object.create(Base.prototype);
        B.prototype.constructor = B;
        B.getDerivedStateFromError = function (error) { return { error: error }; };
        B.prototype.render = function () {
          if (this.state.error) return R.createElement('div', { className: 'redde-artifact-error' }, 'This stopped: ' + (this.state.error.message || this.state.error));
          return this.props.children;
        };
        return B;
      })(R.Component);
      var reactRoot = window.ReactDOM.createRoot(root);
      window.ReactDOM.flushSync(function () { reactRoot.render(R.createElement(Boundary, null, R.createElement(Component))); });
      // Recharts grows its marks in over a second and a half.
      var growing = wanted['recharts'] ? 1700 : 60;
      // (Timers, not animation frames: a page drawn off screen to be saved gets no frames.)
      setTimeout(settle, growing);
    })
    .catch(function (error) { show('This didn’t run: ' + (error && error.message ? error.message : error)); settle(); });
})();
