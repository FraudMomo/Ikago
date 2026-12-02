// Shared by the fixture pages: a small string hash for the codes pages reveal.
function fnv(text) {
  let h = 0x811c9dc5;
  for (let i = 0; i < text.length; i++) { h ^= text.charCodeAt(i); h = Math.imul(h, 0x01000193) >>> 0; }
  return h.toString(36).toUpperCase().padStart(7, '0').slice(0, 7);
}
function footer() {
  return `<footer class="site-footer"><div class="cols">
    <div><strong>Company</strong><ul><li><a href="#">About</a></li><li><a href="#">Careers</a></li><li><a href="#">Press</a></li></ul></div>
    <div><strong>Help</strong><ul><li><a href="#">Shipping</a></li><li><a href="#">Returns</a></li><li><a href="#">Contact</a></li></ul></div>
    <div><strong>Legal</strong><ul><li><a href="#">Terms of use</a></li><li><a href="#">Privacy policy</a></li><li><a href="#">Accessibility</a></li></ul></div>
  </div><p style="max-width:1200px;margin:16px auto 0">&copy; 2026 Fixture Co. All rights reserved.</p></footer>`;
}
