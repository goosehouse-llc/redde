// Chart.js in a page from a reply (2026-12-11): its text, lines and font as the chat's, before
// the page's own options. Chart.js draws grey text and near-black grid lines by default, which
// vanish on a dark chat; the page is drawn with the app's colours as CSS variables
// (`DesignPageView.html`), and a chart that sets its own colours keeps them.
(function () {
  if (!window.Chart || !window.Chart.defaults) return;
  var root = document.documentElement;
  var css = getComputedStyle(root);
  function token(name) { return (css.getPropertyValue(name) || '').trim(); }
  var text = token('--muted-foreground') || token('--foreground');
  var line = token('--border');
  var d = window.Chart.defaults;
  if (text) d.color = text;
  if (line) d.borderColor = line;
  var family = css.fontFamily;
  if (family && d.font) d.font.family = family;
})();
