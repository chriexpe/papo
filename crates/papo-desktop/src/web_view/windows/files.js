// Install in every frame before the provider runs. WebView2 has no equivalent
// of WebKit's file panel delegate. Keep the page's other input types intact.
(() => {
  const isFile = element => element instanceof HTMLInputElement && element.type === 'file';
  const stop = event => {
    if (isFile(event.target)) event.preventDefault();
  };
  window.addEventListener('click', stop, true);
  const show = HTMLInputElement.prototype.showPicker;
  if (show) {
    Object.defineProperty(HTMLInputElement.prototype, 'showPicker', {
      value() { if (!isFile(this)) return show.call(this); }
    });
  }
  for (const key of ['showOpenFilePicker', 'showSaveFilePicker', 'showDirectoryPicker']) {
    if (key in window) {
      Object.defineProperty(window, key, {
        value: () => Promise.reject(new DOMException('Cancelled', 'AbortError'))
      });
    }
  }
})();
