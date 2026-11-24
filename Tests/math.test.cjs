const {test} = require('node:test');
const assert = require('node:assert/strict');
const marked = require('../Resources/Preview/vendor/marked.umd.js');
const katex = require('../Resources/Preview/vendor/katex.min.js');
const {render} = require('../Resources/Preview/math.js')(marked, katex);
const count = (html, token) => (html.match(new RegExp(`class="${token}"`, 'g')) || []).length;

test('dollars on one line stay inline, including an otherwise empty paragraph', () => {
  for (const source of ['before $$x^2$$ after', '$$x$$']) {
    const html = render(source); assert.equal(count(html, 'math-inline'), 1); assert.equal(count(html, 'math-display'), 0);
  }
});
test('mixed dollars and LaTeX delimiters retain subscripts and backslashes', () => {
  const html = render(String.raw`概率 $$p_i$$ 与 \(\frac{a_b}{c_d}\) 同行，\[\sum_{i=1}^n i\] 独立显示。`);
  assert.equal(count(html, 'math-inline'), 2); assert.equal(count(html, 'math-display'), 1); assert.equal(count(html, 'math-error'), 0);
});
test('double-escaped LaTeX delimiters from copied text also work', () => {
  const html = render(String.raw`混用 \\(x_1\\) 和 \\[x^2\\]。`);
  assert.equal(count(html, 'math-inline'), 1); assert.equal(count(html, 'math-display'), 1);
});
test('multiline dollar fences and bracket equations are display math', () => {
  const html = render('$$\n\\int_0^1 x\\,dx\n$$\n\n\\[\n\\begin{aligned} a &= b \\\\ c &= d \\end{aligned}\n\\]');
  assert.equal(count(html, 'math-display'), 2); assert.equal(count(html, 'math-error'), 0);
});
test('inline code, fenced code and indented code remain literal', () => {
  const html = render('`$$x$$` and `\\(y\\)`\n\n```tex\n$$x$$ \\[z\\]\n```\n\n    $$x$$\n');
  assert.equal(count(html, 'math-inline'), 0); assert.equal(count(html, 'math-display'), 0); assert.match(html, /<code>\$\$x\$\$<\/code>/);
});
test('math works in headings, emphasis, lists, quotes, and tables', () => {
  const html = render('# 标题 $$x$$\n\n**结果 \\(a_b\\)**\n\n- $$y$$\n\n> \\[z\\]\n\n| 公式 |\n| --- |\n| $$x^2$$ |');
  assert.equal(count(html, 'math-inline'), 4); assert.equal(count(html, 'math-display'), 1);
});
test('currency, escaped dollars, and unmatched delimiters remain text', () => {
  for (const source of ['$5 and $10', String.raw`\$\$x\$\$`, '$$unclosed', String.raw`\(unclosed`, 'abc $$ $$ def']) {
    assert.equal(count(render(source), 'math-inline'), 0);
  }
});
test('bad TeX stays visible and does not break the following formula', () => {
  const html = render(String.raw`$$\notARealCommand{x}$$ then $$y$$`);
  assert.equal(count(html, 'math-error'), 1); assert.equal(count(html, 'math-inline'), 1); assert.match(html, /notARealCommand/);
});
test('link destinations and HTML attributes are not parsed as math', () => {
  const html = render('[link](https://example.com/$$x$$) <span title="$$y$$">text</span>');
  assert.equal(count(html, 'math-inline'), 0);
});
test('escaped formula content cannot create executable HTML', () => {
  const html = render('$$\\notARealCommand{<img src=x onerror=alert(1)>}$$');
  assert.ok(!html.includes('<img')); assert.match(html, /&lt;img/);
});
test('LaTeX inline delimiters tolerate source line wrapping', () => {
  const html = render('文本 \\(a_b +\n c_d\\) 继续');
  assert.equal(count(html, 'math-inline'), 1); assert.equal(count(html, 'math-error'), 0);
});
test('task lists retain checked and unchecked state without live form inputs', () => {
  const html = render('- [x] 已完成\n- [ ] 待办');
  assert.match(html, /aria-checked="true"/); assert.match(html, /aria-checked="false"/);
  assert.ok(!html.includes('<input'));
});
