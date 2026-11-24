/* Math is tokenized before Markdown consumes backslashes or underscores. */
(function (root, factory) {
  if (typeof module === 'object' && module.exports) module.exports = factory;
  else root.createMoyeRenderer = factory;
})(typeof globalThis !== 'undefined' ? globalThis : this, function (marked, katex) {
  'use strict';
  const escape = value => value.replace(/[&<>"']/g, c => ({'&':'&amp;','<':'&lt;','>':'&gt;','"':'&quot;',"'":'&#39;'}[c]));
  // Doubled backslashes also occur in notes copied from escaped text.
  const delimiters = [
    {open: '\\\\(', close: '\\\\)', display: false},
    {open: '\\\\[', close: '\\\\]', display: true},
    {open: '\\(', close: '\\)', display: false},
    {open: '\\[', close: '\\]', display: true},
    {open: '$$', close: '$$', display: false}
  ];
  function read(source) {
    const delimiter = delimiters.find(d => source.startsWith(d.open));
    if (!delimiter) return;
    let index = delimiter.open.length;
    while ((index = source.indexOf(delimiter.close, index)) !== -1) {
      let slashes = 0;
      for (let p = index - 1; p >= 0 && source[p] === '\\'; p--) slashes++;
      if (slashes % 2 === 0) {
        const body = source.slice(delimiter.open.length, index);
        if (!body.trim()) return;
        const multilineDollars = delimiter.open === '$$' && /^\s*\n/.test(body);
        if (delimiter.open === '$$' && !multilineDollars && body.includes('\n')) return;
        return {raw: source.slice(0, index + delimiter.close.length), math: body.trim(), display: delimiter.display || multilineDollars};
      }
      index += delimiter.close.length;
    }
  }
  function start(source) {
    const positions = delimiters.map(d => source.indexOf(d.open)).filter(n => n >= 0);
    return positions.length ? Math.min(...positions) : undefined;
  }
  function render(token) {
    let content;
    try {
      content = katex.renderToString(token.math, {
        displayMode: token.display, throwOnError: true, strict: 'ignore',
        trust: false, maxExpand: 1000, maxSize: 20, output: 'htmlAndMathml'
      });
    } catch (error) {
      return `<code class="math-error" title="${escape(error.message)}">${escape(token.raw)}</code>`;
    }
    return `<span class="${token.display ? 'math-display' : 'math-inline'}">${content}</span>`;
  }
  const parser = new marked.Marked({gfm: true, breaks: false});
  parser.use({renderer: {
    checkbox({checked}) { return `<span class="task-check" role="checkbox" aria-checked="${checked}">${checked ? '☑' : '☐'}</span> `; }
  }, extensions: [
    {
      name: 'moyeBlockMath', level: 'block',
      start(source) { return source.match(/(?:^|\n) {0,3}(?:\$\$\s*\n|\\{1,2}\[)/)?.index; },
      tokenizer(source) {
        const indent = source.match(/^ {0,3}/)[0];
        const token = read(source.slice(indent.length));
        if (!token?.display) return;
        const tail = source.slice(indent.length + token.raw.length);
        const ending = tail.match(/^[ \t]*(?:\n|$)/);
        if (!ending) return;
        return {...token, type: 'moyeBlockMath', raw: indent + token.raw + ending[0]};
      },
      renderer: render
    },
    {
      name: 'moyeInlineMath', level: 'inline', start,
      tokenizer(source) {
        // An odd escaped dollar/backslash is handled by Markdown's escape rule.
        const token = read(source);
        if (token) return {...token, type: 'moyeInlineMath'};
      },
      renderer: render
    }
  ]});
  return {render: source => parser.parse(source), readMath: read};
});
