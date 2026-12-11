// The page's own connection code against the real PC code: app/tests/test_link_web.py starts a relay and a PC,
// makes an invite link and an invite key, and runs   node link/test/e2e.mjs <relay ws url> <rid> <link secret> <key>
// It prints one line of JSON; the test reads it. (No WebRTC in Node: going straight to the PC is tried in a browser.)
import { Deck } from '../_/core/deck.js';

const [relay, rid, linkSecret, key] = process.argv.slice(2);
const memory = () => { let v = null; return { get: () => v, set: (x) => { v = JSON.parse(JSON.stringify(x)); }, clear: () => { v = null; } }; };
const intro = (name) => () => ({ name, browser: 'Node', os: 'Test', app: '0.0.0', build: 1 });

function until(deck, ...statuses) {
  return new Promise((resolve, reject) => {
    const t = setTimeout(() => reject(new Error('still ' + deck.status + ', wanted ' + statuses)), 8000);
    const check = () => { if (statuses.includes(deck.status)) { clearTimeout(t); off(); resolve(deck.status); } };
    const off = deck.on(check);
    check();
  });
}

const out = {};
const store = memory();
const a = new Deck({ rid, relay, store, intro: intro('Ploy'), invite: linkSecret });
a.start();
out.first = await until(a, 'join', 'key', 'offline');
out.pc = a.pc;
out.join = await a.join('link', linkSecret);
out.status = a.status;
out.device = a.member.device;
out.state = { role: a.state.role, link: a.state.link, name: a.state.name };
out.library = await a.paged('library', {}, 'videos');
out.play = (await a.cmd('play', { id: 'x' })).err;
out.remote = (await a.cmd('pauseAll', { paused: true })).err;
out.ping = (await a.session.ping()) >= 0;
a.stop();

const b = new Deck({ rid, relay, store, intro: intro('Ploy') });          // the same browser, later: its token
b.start();
out.back = await until(b, 'online', 'gone', 'key');
out.backDevice = b.member && b.member.device;
b.stop();

const c = new Deck({ rid, relay, store: memory(), intro: intro('Nan'), invite: linkSecret });   // another browser
c.start();
out.second = await until(c, 'join', 'key');
out.secondJoin = await c.join('link', linkSecret);
out.secondStatus = [c.status, c.why];
out.wrongKey = await c.join('key', 'ZZZZ-ZZZZ');
out.keyJoin = await c.join('key', key);
out.keyStatus = c.status;
out.keyDevice = c.member && c.member.device;
c.stop();

const stale = memory();
stale.set({ ...store.get(), token: 'AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA' });     // a member with a wrong token
const d = new Deck({ rid, relay, store: stale, intro: intro('Ploy') });
d.start();
out.stale = await until(d, 'gone', 'online', 'key');
out.staleKept = stale.get() !== null;
d.stop();

const e = new Deck({ rid: 'AAAAAAAAAAAAAAAAAAAAAA', relay, store: memory(), intro: intro('X') });   // nobody's address
e.start();
out.nobody = await until(e, 'offline', 'key', 'join');
e.stop();

console.log(JSON.stringify(out));
process.exit(0);
