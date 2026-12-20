import { chromium } from '/tmp/pw/node_modules/playwright-core/index.mjs';
const selector = process.argv[2];
const browser = await chromium.launch({ executablePath: `${process.env.HOME}/.cache/ms-playwright/chromium-1234/chrome-linux64/chrome` });
const page = await browser.newPage();
await page.setContent(`<textarea id=chat></textarea><input id=text><input id=range type=range><input id=check type=checkbox>
<div contenteditable id=ce><span id=inner>x</span></div><div contenteditable=false id=nce></div><button id=btn>b</button><select id=sel></select><video id=vid></video>`);
const result = await page.evaluate((sel) => Object.fromEntries(
  ['chat','text','range','check','inner','nce','btn','sel','vid'].map((id) => [id, !!document.getElementById(id).closest(sel)])), selector);
console.log(JSON.stringify(result));
await browser.close();
