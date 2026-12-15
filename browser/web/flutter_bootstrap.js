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
