// Catalogue, cart and header shared by the shop pages.
const MATERIALS = ['Ceramic', 'Steel', 'Copper', 'Oak', 'Linen', 'Cast Iron', 'Glass', 'Walnut'];
const ITEMS = ['Mug', 'Teapot', 'Cutting Board', 'Dutch Oven', 'Colander', 'Trivet', 'Whisk', 'Tea Towel', 'Mixing Bowl', 'Spice Rack'];
const SIZED = new Set(['Mug', 'Teapot', 'Dutch Oven', 'Colander', 'Mixing Bowl', 'Cutting Board']);
const SPECIAL = { 21: 'Copper Pour-Over Kettle Stand', 33: 'Copper Gooseneck Kettle', 57: 'Copper Pour-Over Kettle', 70: 'Stainless Pour-Over Kettle' };

const PRODUCTS = [];
for (let i = 0; i < 80; i++) {
  const material = MATERIALS[i % MATERIALS.length], item = ITEMS[Math.floor(i / MATERIALS.length)];
  const name = SPECIAL[i] || `${material} ${item}`;
  const sized = SPECIAL[i] ? (i === 21 ? false : true) : SIZED.has(item);
  PRODUCTS.push({
    id: 'p' + String(i + 1).padStart(2, '0'), name,
    price: 12 + ((i * 37) % 90) + (i % 3) * 0.5,
    rating: (3.6 + ((i * 7) % 15) / 10).toFixed(1), reviews: 8 + ((i * 53) % 400),
    sizes: sized ? ['Small', 'Medium', 'Large'] : ['One size'],
  });
}

function cart() { try { return JSON.parse(localStorage.getItem('cart') || '[]'); } catch { return []; } }
function saveCart(c) { localStorage.setItem('cart', JSON.stringify(c)); }
function cartCount() { return cart().reduce((n, l) => n + l.qty, 0); }

function header(query = '') {
  return `<header class="site-header"><div class="bar">
    <a class="logo" href="index.html">Hearth &amp; Pantry</a>
    <form class="site-search" action="index.html" role="search"><input type="search" name="q" value="${query}" placeholder="Search products" aria-label="Search products"><button type="submit">Search</button></form>
    <nav class="utility" aria-label="Account"><a href="#">Account</a><a href="#">Wishlist</a><a href="cart.html">Cart (<span id="cart-count">${cartCount()}</span>)</a></nav>
  </div>
  <nav class="site-nav" aria-label="Departments"><ul>${['Kitchen', 'Dining', 'Cookware', 'Bakeware', 'Tea &amp; Coffee', 'Linens', 'Storage', 'Gifts', 'Sale', 'New arrivals'].map(t => `<li><a href="#">${t}</a></li>`).join('')}</ul></nav></header>`;
}
