const { chromium } = require('playwright-core');
const fs = require('fs');
const out = '../artifacts';
const slug = s => (s || 'x').replace(/[^\p{L}\p{N}]+/gu, '-').slice(0, 30);
(async () => {
  const browser = await chromium.connectOverCDP('http://127.0.0.1:9222');
  const pages = browser.contexts().flatMap(c => c.pages());
  fs.writeFileSync(out + '/pages.txt', pages.map(p => p.url()).join('\n'));
  const page = pages.find(p => !/devtools/.test(p.url())) || pages[0];
  const log = [];
  let n = 0;
  async function snap(label) {
    n++; const name = String(n).padStart(2, '0') + '-' + slug(label);
    await page.waitForTimeout(1200);
    await page.screenshot({ path: `${out}/${name}.png` }).catch(e => log.push('shot fail ' + name + ' ' + e.message));
    const text = await page.evaluate(() => document.body.innerText).catch(() => '');
    log.push({ n, label, url: page.url(), text: text.slice(0, 3500) });
    fs.writeFileSync(out + '/pages.json', JSON.stringify(log, null, 1));
  }
  await page.waitForTimeout(2000);
  const vp = await page.evaluate(() => [innerWidth, innerHeight]);
  log.push({ viewport: vp, title: await page.title(), url: page.url() });
  await snap('first-screen');
  const btns = await page.evaluate(() => [...document.querySelectorAll('button,a,[role=button],[role=tab],[role=link]')].map(e => ({ t: (e.innerText || e.getAttribute('aria-label') || e.title || '').trim().slice(0, 40), h: e.getAttribute('href'), tag: e.tagName })).filter(x => x.t || x.h));
  fs.writeFileSync(out + '/clickables-first.json', JSON.stringify(btns, null, 1));
  // try to pass a welcome screen without any key
  for (const re of [/start|ابدأ|بدء|get started/i, /skip|تخطي|later|لاحقا/i, /continue|متابعة|next|التالي/i]) {
    const b = page.locator('button, a').filter({ hasText: re }).first();
    if (await b.count()) { await b.click({ timeout: 3000 }).catch(() => {}); await snap('after-' + re.source.slice(0, 8)); }
  }
  // walk the navigation
  const seen = new Set();
  for (let round = 0; round < 2; round++) {
    const links = await page.evaluate(() => [...document.querySelectorAll('nav a, aside a, [role=navigation] a, nav button, aside button, a[href^="#/"], a[href^="/"]')].map((e, i) => ({ i, t: (e.innerText || e.getAttribute('aria-label') || e.title || '').trim().replace(/\s+/g, ' ').slice(0, 30), h: e.getAttribute('href') })));
    for (const l of links) {
      const key = (l.h || '') + '|' + l.t;
      if (seen.has(key) || (!l.t && !l.h)) continue;
      seen.add(key);
      const loc = page.locator('nav a, aside a, [role=navigation] a, nav button, aside button, a[href^="#/"], a[href^="/"]').nth(l.i);
      await loc.click({ timeout: 3000 }).catch(e => log.push('click fail ' + key));
      await snap(l.t || l.h);
      if (seen.size > 25) break;
    }
  }
  await page.keyboard.press('Control+k'); await snap('ctrl-k'); await page.keyboard.press('Escape');
  fs.writeFileSync(out + '/pages.json', JSON.stringify(log, null, 1));
  await browser.close();
})().catch(e => { console.error(e); fs.writeFileSync(out + '/explore-error.txt', String(e)); });
