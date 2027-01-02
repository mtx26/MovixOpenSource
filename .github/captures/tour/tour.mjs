import { createRequire } from 'node:module';
const { V } = createRequire(import.meta.url)('./routes.cjs');

const compte = { ...V, tv_account: { token: 'x.e30.x', userType: 'oauth', userId: 'fictif', profileId: 'p1', name: 'Camille', avatar: null, age: 0 } };
const texte = (x) => x.p.evaluate(() => (document.activeElement?.innerText || document.activeElement?.textContent || '').replace(/\n/g, ' ').slice(0, 90));
const dit = async (x, n) => console.log('  focus', n, ':', await texte(x));
const va = async (x, mot, touche) => { for (let i = 0; i < 14; i++) { if (mot.test(await texte(x))) return true; await x.k(touche); } console.log('  introuvable', mot); return false; };
const liste = async (x) => { await x.wait(2500); await x.menu('À voir'); await x.wait(2500); };
const carte = (x, n) => x.p.locator('.card.post').nth(n).evaluate((e) => e.focus());
export default {
const ouvre = async (x, n) => { await liste(x); await carte(x, n); await x.k('Enter'); await x.wait(5000); await dit(x, 'fiche'); };
export default {
  'di-encore': [compte, async (x) => { await ouvre(x, 0); await va(x, /Encore/, 'ArrowRight'); await dit(x, 'version'); await x.photo('di-encore');
    await x.k('ArrowUp'); await dit(x, 'résumé'); await x.photo('di-resume'); await x.k('Enter'); await x.wait(800); await x.photo('di-resume-entier');
    await x.k('Escape'); await x.wait(800); await dit(x, 'après fermeture'); }],
  'di-cache': [compte, async (x) => { await ouvre(x, 1); await x.k('ArrowUp'); await dit(x, 'résumé caché'); await x.photo('di-cache'); await x.k('Enter'); await x.wait(800); await dit(x, 'résumé montré'); await x.photo('di-montre'); }],
  'di-personne': [compte, async (x) => { await ouvre(x, 0); await x.p.locator('.card', { hasText: 'Scarlett Johansson' }).first().evaluate((e) => (e.focus(), e.click())); await x.wait(5000); await x.photo('di-personne'); }],
};
