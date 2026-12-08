import Foundation

/// Reports changes from an explicitly registered isolated context. No clock, network bridge or page-world code.
enum CEFPageStateScript {
    static let source = """
    \(MediaPlaybackScript.install)
    (() => {
      if (window.__ikagoPageState) return;
      let last = '', queued = false, theme = '', color = null, canvas, pip = 0;
      const themeColor = () => {
        for (const meta of document.querySelectorAll('meta[name="theme-color" i]')) {
          const media = meta.getAttribute('media');
          if (media && !window.matchMedia(media).matches) continue;
          const content = (meta.content || '').trim();
          if (content && CSS.supports('color', content)) return content;
        }
        return '';
      };
      const report = () => {
        queued = false;
        const value = themeColor();
        if (value !== theme) {
          theme = value; color = null;
          if (value) {
            canvas ||= document.createElement('canvas'); canvas.width = canvas.height = 1;
            const context = canvas.getContext('2d');
            context.clearRect(0, 0, 1, 1); context.fillStyle = value; context.fillRect(0, 0, 1, 1);
            color = [...context.getImageData(0, 0, 1, 1).data];
          }
        }
        const json = JSON.stringify({media: window.__ikagoMedia.state(), color, pip});
        if (json !== last) { last = json; window.__ikagoStateChanged(json); }
      };
      const changed = () => { if (!queued) { queued = true; queueMicrotask(report); } };
      window.__ikagoMediaChanged = changed;
      // Media this engine can't play, once per kind in each document: an `encrypted` event means protected media (DRM),
      // an `error` of "not supported" or "decode" means a stream it can't decode (H.264). Frames report too: an embedded
      // player counts toward the page's site.
      const problems = new Set();
      window.__ikagoMediaProblem = (type, media) => {
        const code = media.error?.code;
        const kind = type === 'encrypted' ? 'protected' : (code === 3 || code === 4) && (media.currentSrc || media.srcObject) ? 'undecodable' : '';
        if (!kind || problems.has(kind)) return;
        problems.add(kind);
        try { window.__ikagoStateChanged(JSON.stringify({mediaProblem: kind})); } catch (error) {}
      };
      // The page asked for Picture in Picture (YouTube's button): Ikago takes it into its own panel.
      document.addEventListener('enterpictureinpicture', () => { pip += 1; changed(); }, true);
      const observeHead = () => {
        if (document.head) new MutationObserver(changed).observe(document.head,
          {subtree: true, childList: true, characterData: true, attributes: true, attributeFilter: ['content', 'href', 'media']});
        changed();
      };
      if (document.head) observeHead();
      else document.addEventListener('DOMContentLoaded', observeHead, {once: true});
      window.matchMedia('(prefers-color-scheme: dark)').addEventListener('change', changed);
      // The page's Notification shim (page world) raises this event; relay it through the binding.
      window.addEventListener('\(NotificationShim.event)', event => {
        try { window.__ikagoStateChanged(JSON.stringify({notify: String(event.detail)})); } catch (error) {}
      }, true);
      \(ShiftClickPeek.listener(post: "href => window.__ikagoStateChanged(JSON.stringify({peek: href}))"))
      \(TypedInput.listener(post: "() => window.__ikagoStateChanged(JSON.stringify({typed: true}))"))
      window.__ikagoPageState = true;
      report();
    })();
    """
}
