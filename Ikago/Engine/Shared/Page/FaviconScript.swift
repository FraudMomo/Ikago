import Foundation

/// Picks the page's icon for Ikago's light or dark appearance. Sites can offer one per mode with
/// `<link rel="icon" media="(prefers-color-scheme: dark)">`; the icon sits on Ikago's sidebar, so Ikago's mode
/// decides, not the page's. Runs in the engine's isolated world. It answers with both: the icon for Ikago's mode now,
/// then the other mode's, so a tab that sleeps through a switch to light or dark still has its icon for it.
enum FaviconScript {
    static func pick(dark: Bool) -> String {
        """
        [\(dark), !\(dark)].map((dark) => {
          const links = [...document.querySelectorAll('link[rel~="icon"], link[rel="apple-touch-icon"]')];
          const isIcon = l => /(^|\\s)icon(\\s|$)/i.test(l.rel);
          const fits = l => {
            const media = (l.media || '').toLowerCase();
            if (!media || media === 'all') return true;
            if (media.includes('prefers-color-scheme')) return media.includes('dark') === dark;
            try { return matchMedia(l.media).matches; } catch { return true; }
          };
          // The sharpest icon the page offers: a vector one, else the largest declared size. Icons are drawn up to 28 pt
          // (2x on screen, and grown under the icon sidebar's Magnify), so a 16 px one beside a 192 px one is blurry.
          const area = l => {
            const sizes = (l.getAttribute('sizes') || '').toLowerCase();
            if (sizes.includes('any') || /\\.svg(\\?|#|$)/i.test(l.href)) return 1e6;
            return Math.max(0, ...sizes.split(/\\s+/).map(s => parseInt(s, 10) || 0));
          };
          const best = list => list.reduce((a, l) => (a && area(a) >= area(l) ? a : l), null);
          const link = best(links.filter(l => isIcon(l) && l.media && fits(l))) || best(links.filter(l => isIcon(l) && fits(l)))
            || links.find(fits);
          return link ? link.href : null;
        })
        """
    }
}
