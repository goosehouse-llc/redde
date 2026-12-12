// Babel in a page from a reply (2026-12-11): a page that loads Babel from a CDN to run its
// `<script type="text/babel">` (React written as JSX, the way Claude writes a page with React in
// it) gets this instead, with Sucrase doing the compiling (`sucrase.min.js` is loaded first).
// The scripts run in order once the page is read, as Babel's own do; `Babel.transform` is there
// for a page that calls it itself.
(function () {
  'use strict';
  if (!window.sucrase) return;

  function compile(code, presets) {
    var transforms = ['jsx'];
    if (/typescript|tsx/i.test(presets || '')) transforms.push('typescript');
    return window.sucrase.transform(code, { transforms: transforms, jsxRuntime: 'classic', production: true }).code;
  }

  function said(error) {
    var box = document.createElement('div');
    box.style.cssText = 'font:12px ui-monospace,monospace;color:#c0392b;white-space:pre-wrap;padding:4px';
    box.textContent = 'This didn’t run: ' + (error && error.message ? error.message : error);
    (document.body || document.documentElement).appendChild(box);
  }

  if (!window.Babel) {
    window.Babel = {
      transform: function (code, options) {
        var presets = options && options.presets ? [].concat(options.presets).map(String).join(',') : '';
        return { code: compile(code, presets) };
      },
      availablePresets: {},
      availablePlugins: {},
    };
  }

  function run() {
    var scripts = document.querySelectorAll('script[type="text/babel"], script[type="text/jsx"]');
    for (var i = 0; i < scripts.length; i++) {
      var s = scripts[i];
      if (s.__reddeRan) continue;
      s.__reddeRan = true;
      var code;
      try {
        code = compile(s.textContent || '', (s.getAttribute('data-presets') || '') + ',' + (s.getAttribute('data-type') || '') + ',' + (s.getAttribute('lang') || ''));
      } catch (e) {
        said(e);
        continue;
      }
      // A script of the page's own: its sealed policy allows those, not eval.
      var el = document.createElement('script');
      el.textContent = code;
      s.parentNode.insertBefore(el, s.nextSibling);
    }
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', run);
  else run();
})();
