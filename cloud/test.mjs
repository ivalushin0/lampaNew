// Проверка worker.js без Cloudflare: Durable Object имитируется Map-хранилищем. Запуск: node test.mjs
import assert from 'node:assert/strict';
import worker, { LampHub, parseCurr } from './worker.js';

class Storage {
  m = new Map();
  puts = [];
  async get(k) { return structuredClone(this.m.get(k)); }
  async put(k, v) { this.puts.push(k); this.m.set(k, structuredClone(v)); }
  async delete(k) { this.m.delete(k); }
  async list() { return new Map(this.m); }
}
const env = { LAMP_TOKEN: 'lamp-secret', LINK_PASSWORD: 'link-pass', GOOGLE_CLIENT_ID: 'gid', GOOGLE_CLIENT_SECRET: 'gsecret' };
const storage = new Storage();
const hub = new LampHub({ storage }, env);
env.HUB = { idFromName: () => 'main', get: () => hub };
const B = 'https://lamp.example.workers.dev';
const call = (path, init) => worker.fetch(new Request(B + path, init), env);
const form = (o) => ({ method: 'POST', body: new URLSearchParams(o) });
const redirect = 'https://oauth-redirect.googleusercontent.com/r/project-id';

assert.deepEqual(parseCurr('CURR 85 120 226 8 1 1 1 0 1 21:00:00'), { effect: 85, brightness: 120, speed: 226, scale: 8, on: true });

// лампа без токена не принимается
assert.equal((await call('/lamp/poll', { method: 'POST', body: 'CURR 0 1 1 1 0 1' })).status, 401);

// привязка аккаунта
let r = await call(`/oauth/authorize?client_id=gid&redirect_uri=${encodeURIComponent(redirect)}&state=xyz&response_type=code`);
assert.equal(r.status, 200);
assert.match(await r.text(), /Привязать лампу/);
assert.equal((await call('/oauth/authorize', form({ client_id: 'gid', redirect_uri: redirect, state: 'xyz', password: 'bad' }))).status, 401);
assert.equal((await call('/oauth/authorize', form({ client_id: 'gid', redirect_uri: 'https://evil.example/', state: 'xyz', password: 'link-pass' }))).status, 400);
r = await call('/oauth/authorize', form({ client_id: 'gid', redirect_uri: redirect, state: 'xyz', password: 'link-pass' }));
assert.equal(r.status, 302);
const loc = new URL(r.headers.get('location'));
assert.equal(loc.searchParams.get('state'), 'xyz');
const code = loc.searchParams.get('code');

assert.equal((await call('/oauth/token', form({ client_id: 'gid', client_secret: 'nope', grant_type: 'authorization_code', code, redirect_uri: redirect }))).status, 401);
r = await call('/oauth/token', form({ client_id: 'gid', client_secret: 'gsecret', grant_type: 'authorization_code', code, redirect_uri: redirect }));
const tok = await r.json();
assert.ok(tok.access_token && tok.refresh_token);
// код одноразовый
assert.equal((await call('/oauth/token', form({ client_id: 'gid', client_secret: 'gsecret', grant_type: 'authorization_code', code, redirect_uri: redirect }))).status, 400);
r = await call('/oauth/token', form({ client_id: 'gid', client_secret: 'gsecret', grant_type: 'refresh_token', refresh_token: tok.refresh_token }));
assert.ok((await r.json()).access_token);

const google = (intent, payload) =>
  call('/fulfillment', { method: 'POST', headers: { authorization: 'Bearer ' + tok.access_token, 'content-type': 'application/json' }, body: JSON.stringify({ requestId: 'r1', inputs: [{ intent, payload }] }) }).then((x) => x.json());

assert.equal((await call('/fulfillment', { method: 'POST', body: '{}' })).status, 401);
const sync = await google('action.devices.SYNC');
assert.equal(sync.payload.devices[0].type, 'action.devices.types.LIGHT');
assert.ok(sync.payload.devices[0].attributes.availableModes[0].settings.some((s) => s.setting_name === 'e86'));

// лампа не в сети - команда возвращает deviceOffline
let ex = await google('action.devices.EXECUTE', { commands: [{ devices: [{ id: 'lamp1' }], execution: [{ command: 'action.devices.commands.OnOff', params: { on: true } }] }] });
assert.equal(ex.payload.commands[0].errorCode, 'deviceOffline');

// лампа выходит на связь
r = await call('/lamp/poll', { method: 'POST', headers: { authorization: 'Bearer lamp-secret' }, body: 'CURR 42 128 200 50 0 1 1 0 1 21:00:00' });
assert.equal(await r.text(), '');
let q = await google('action.devices.QUERY', { devices: [{ id: 'lamp1' }] });
assert.equal(q.payload.devices.lamp1.online, true);
assert.equal(q.payload.devices.lamp1.on, false);
assert.equal(q.payload.devices.lamp1.currentModeSettings.effect, 'e42');

ex = await google('action.devices.EXECUTE', {
  commands: [{ devices: [{ id: 'lamp1' }], execution: [
    { command: 'action.devices.commands.OnOff', params: { on: true } },
    { command: 'action.devices.commands.BrightnessAbsolute', params: { brightness: 50 } },
    { command: 'action.devices.commands.SetModes', params: { updateModeSettings: { effect: 'e86' } } },
    { command: 'action.devices.commands.ColorAbsolute', params: { color: { spectrumHSV: { hue: 240, saturation: 1, value: 1 } } } },
  ] }],
});
assert.equal(ex.payload.commands[0].status, 'SUCCESS');
// лампа ещё выключена: её состояние пришло до выполнения команд и не должно затереть результат команды
r = await call('/lamp/poll', { method: 'POST', headers: { authorization: 'Bearer lamp-secret' }, body: 'CURR 42 128 200 50 0 1 1 0 1 21:00:00' });
assert.deepEqual((await r.text()).split('\n'), ['P_ON', 'BRI128', 'P_ON', 'EFF86', 'BRI128', 'P_ON', 'EFF1', 'SCA67', 'BRI128', 'P_ON']);
q = await google('action.devices.QUERY', { devices: [{ id: 'lamp1' }] });
assert.equal(q.payload.devices.lamp1.on, true);
assert.equal(q.payload.devices.lamp1.brightness, 50);
// очередь очищается после выдачи
r = await call('/lamp/poll', { method: 'POST', headers: { authorization: 'Bearer lamp-secret' }, body: 'CURR 1 128 200 67 1 1 1 0 1 21:00:00' });
assert.equal(await r.text(), '');

// одинаковые опросы не тратят записи хранилища: состояние пишется при изменении, время связи - раз в минуту
storage.puts.length = 0;
for (let i = 0; i < 5; i++) {
  r = await call('/lamp/poll', { method: 'POST', headers: { authorization: 'Bearer lamp-secret' }, body: 'CURR 1 128 200 67 1 1 1 0 1 21:00:00' });
  assert.equal(r.status, 200);
}
assert.deepEqual(storage.puts, []);
r = await call('/lamp/poll', { method: 'POST', headers: { authorization: 'Bearer lamp-secret' }, body: 'CURR 1 128 200 67 0 1 1 0 1 21:00:01' });
assert.deepEqual(storage.puts, ['state']); // лампу выключили кнопкой - записано
q = await google('action.devices.QUERY', { devices: [{ id: 'lamp1' }] });
assert.equal(q.payload.devices.lamp1.online, true);
assert.equal(q.payload.devices.lamp1.on, false);

// в Google Home видны все эффекты приложения, названия не повторяются
{
  const sync = await google('action.devices.SYNC');
  const settings = sync.payload.devices[0].attributes.availableModes[0].settings;
  assert.equal(settings.length, 91);
  const names = settings.flatMap((x) => x.setting_values.find((v) => v.lang === 'ru').setting_synonym);
  assert.equal(new Set(names).size, names.length);
  assert.equal(settings.find((x) => x.setting_values[0].setting_synonym.includes('лава')).setting_name, 'e5');
}

await google('action.devices.DISCONNECT');
assert.equal((await call('/fulfillment', { method: 'POST', headers: { authorization: 'Bearer ' + tok.access_token }, body: '{}' })).status, 401);
console.log('worker: все проверки прошли');
