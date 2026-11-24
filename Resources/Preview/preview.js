'use strict';
const renderer = createMoyeRenderer(marked, katex);
const article = document.getElementById('content');
let lastSource = null;
let outline = [];
let revision = 0;
let suppressedScrollUntil = 0;
const bridge = (name, body) => window.webkit?.messageHandlers[name]?.postMessage(body);

window.moye = {
  render(source, options = {}) {
    document.documentElement.dataset.theme = options.theme || 'light';
    document.documentElement.style.setProperty('--reading-size', `${options.fontSize || 16}px`);
    if (source === lastSource && !options.force) return;
    const currentRevision = ++revision;
    lastSource = source;
    const oldTop = window.scrollY;
    // Keep MathML and KaTeX's inline layout styles, but strip executable content.
    article.innerHTML = DOMPurify.sanitize(renderer.render(source), {
      FORBID_TAGS: ['style', 'script', 'iframe', 'object', 'embed', 'form', 'input', 'button', 'textarea', 'base', 'link', 'meta'],
      FORBID_ATTR: ['srcset', 'autofocus'],
      ADD_URI_SAFE_ATTR: ['xmlns']
    });
    if (!source.trim()) article.innerHTML = '<div class="empty"><div class="empty-symbol">文</div><h2>从一句话开始</h2><p>在左侧写下想法，这里会实时呈现。</p><p class="hint">Markdown · 数学公式 · 专注写作</p></div>';
    outline = [...article.querySelectorAll('h1,h2,h3,h4,h5,h6')].map((heading, index) => {
      heading.id = `heading-${index}`;
      return {title: heading.textContent, level: Number(heading.tagName[1]), id: heading.id};
    });
    article.querySelectorAll('img').forEach(img => {
      const source = img.getAttribute('src') || '';
      if (!/^(?:https?:|data:)/i.test(source)) {
        img.src = 'moye-asset://document/' + source.replace(/^\/+/, '');
      }
      img.loading = 'lazy';
    });
    article.querySelectorAll('a').forEach(a => {
      if (/^javascript:/i.test(a.getAttribute('href') || '')) a.removeAttribute('href');
    });
    suppressedScrollUntil = performance.now() + 100;
    window.scrollTo(0, oldTop);
    bridge('outline', outline);
    const status = {errors: article.querySelectorAll('.math-error').length, formulas: article.querySelectorAll('.math-inline,.math-display').length};
    bridge('rendered', status);
    // Force layout to initiate font requests before observing FontFaceSet.ready.
    void article.offsetHeight;
    document.fonts.ready.then(() => {
      if (currentRevision === revision) bridge('layoutReady', status);
    });
    return status;
  },
  scrollToFraction(fraction) {
    suppressedScrollUntil = performance.now() + 160;
    window.scrollTo({top: fraction * Math.max(0, document.documentElement.scrollHeight - innerHeight), behavior: 'instant'});
  },
  scrollToHeading(id) {
    document.getElementById(id)?.scrollIntoView({behavior: 'smooth', block: 'start'});
  },
  inspect() {
    return {formulas: article.querySelectorAll('.math-inline,.math-display').length, inline: article.querySelectorAll('.math-inline').length,
      display: article.querySelectorAll('.math-display').length, errors: article.querySelectorAll('.math-error').length,
      headings: outline.length, text: article.textContent, html: article.innerHTML,
      loadedFonts: document.fonts.status, overflow: document.documentElement.scrollWidth > innerWidth};
  }
};
document.addEventListener('click', event => {
  const anchor = event.target.closest('a');
  if (!anchor) return;
  event.preventDefault();
  const href = anchor.getAttribute('href');
  if (href?.startsWith('#')) {
    const id = decodeURIComponent(href.slice(1));
    const heading = outline.find(item => item.title.toLowerCase().replace(/\s+/g, '-') === id || item.id === id);
    document.getElementById(heading?.id || id)?.scrollIntoView({behavior:'smooth'});
  } else if (href) bridge('link', href);
});
let scrollPending = false;
window.addEventListener('scroll', () => {
  if (scrollPending || performance.now() < suppressedScrollUntil) return;
  scrollPending = true;
  requestAnimationFrame(() => {
    scrollPending = false;
    const maximum = document.documentElement.scrollHeight - innerHeight;
    bridge('scroll', maximum > 0 ? window.scrollY / maximum : 0);
  });
}, {passive:true});
bridge('ready', true);
