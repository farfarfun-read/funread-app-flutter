// The APK serves the same shell for the old landing page, Vue bookmarks and uploader.
// Canonicalize before Flutter reads the initial route, without adding a back-stack entry.
(() => {
  // The editor needs first refusal on both halves of a shortcut. Otherwise
  // Flutter activates the focused control before a bound Enter reaches it.
  const shortcut = event => window.funreadSourceShortcut?.(event);
  window.addEventListener('keydown', shortcut, true);
  window.addEventListener('keyup', shortcut, true);

  const path = location.pathname.replace(/\/(?:index\.html)?$/, '');
  const routes = ['/', '/chapter', '/bookSource', '/rssSource', '/navigation', '/uploadBook'];
  const fragment = location.hash.slice(1).split(/[?#]/, 1)[0].replace(/\/$/, '') || '/';
  const route = routes.find(value => value.toLowerCase() === fragment.toLowerCase());
  const destination = new URL(document.baseURI);
  destination.search = location.search;
  destination.hash = path === '/uploadBook' ? '/uploadBook'
    : !path && !location.hash ? '/navigation' : route || '/';
  if (destination.href !== location.href) history.replaceState(history.state, '', destination.href);
})();
{{flutter_js}}
{{flutter_build_config}}
window.readLocalFont = async name => {
  const fonts = await window.queryLocalFonts();
  const face = fonts.find(font => [font.family, font.fullName, font.postscriptName].includes(name));
  if (!face) throw new Error('字体不存在');
  return (await face.blob()).arrayBuffer();
};
_flutter.loader.load({
  config: {fontFallbackBaseUrl: new URL('assets/fonts/', document.baseURI).href}
});
