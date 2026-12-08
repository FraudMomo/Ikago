import Foundation

/// The person typed into the page since it loaded: a field, an editor, a frame of another site. Sleeping the tab to
/// save memory would lose what they wrote, so the page stays awake until it loads another document (Chrome keeps tabs
/// with form interaction the same way). Only the person's own input counts, never a page's script. Runs in Ikago's
/// isolated world of every frame and reports once per document, again when the document comes back from the
/// back-forward cache (its tab forgot it on the navigation away).
enum TypedInput {
    /// A listener that calls `post` (a JavaScript function expression taking no arguments) when the person types.
    static func listener(post: String) -> String {
        """
        (() => {
          let typed = false;
          const report = () => { try { (\(post))(); } catch (error) {} };
          const heard = event => {
            if (typed || !event.isTrusted) return;
            typed = true;
            report();
          };
          window.addEventListener('input', heard, true);
          window.addEventListener('change', heard, true);
          window.addEventListener('pageshow', event => { if (event.persisted && typed) report(); });
        })();
        """
    }
}
