// Проверка worker.js без Cloudflare: Durable Object имитируется Map-хранилищем. Запуск: node test.mjs
import assert from 'node:assert/strict';
import { createHmac } from 'node:crypto';
import worker, { LampHub, parseCurr, scaleForHue, hueForScale } from './worker.js';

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

// опрос по http без TLS: тело подписывается HMAC-SHA256 с ключом LAMP_TOKEN, сам токен по сети не идёт
{
  const body = 'CURR 0 1 1 1 0 1';
  const sign = (b, secret = env.LAMP_TOKEN) => createHmac('sha256', secret).update(b).digest('hex');
  const signed = (b, sig) => call('/lamp/poll', { method: 'POST', headers: sig === null ? {} : { 'x-lamp-signature': sig }, body: b });
  assert.equal((await signed(body, sign(body))).status, 200); // верная подпись
  assert.equal((await signed(body, sign(body).toUpperCase())).status, 200); // hex можно и прописными
  assert.equal((await signed(body, sign(body + ' '))).status, 401); // подпись от другого тела
  assert.equal((await signed(body, sign(body, 'wrong-secret'))).status, 401); // чужой ключ
  assert.equal((await signed(body, 'zz')).status, 401); // мусор вместо подписи
  assert.equal((await signed(body, null)).status, 401); // подписи нет
  // Bearer продолжает работать, а подпись с чужим токеном его не отменяет
  assert.equal((await call('/lamp/poll', { method: 'POST', headers: { authorization: 'Bearer lamp-secret', 'x-lamp-signature': sign(body, 'nope') }, body })).status, 200);
  // успешные опросы записали состояние и время связи - возвращаем облако к исходному виду
  storage.m.clear();
  storage.puts.length = 0;
  hub.lastSeen = 0;
  hub.seenSaved = 0;
  hub.savedState = null;
}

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
assert.equal(q.payload.devices.lamp1.currentModeSettings.effect, 'e46'); // в прошивке 42, ключ Google прежний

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
assert.deepEqual((await r.text()).split('\n'), ['BRI128', 'EFF82', 'BRI128', 'EFF1', 'SCA63', 'SPD255', 'BRI128', 'P_ON']);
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
  assert.equal(settings.length, 87);
  const names = settings.flatMap((x) => x.setting_values.find((v) => v.lang === 'ru').setting_synonym);
  assert.equal(new Set(names).size, names.length);
  assert.equal(settings.find((x) => x.setting_values[0].setting_synonym.includes('лава')).setting_name, 'e5');
  // у каждого эффекта есть английское название, русские произносимы (без цифр, латиницы, знаков), повторов нет
  for (const x of settings) {
    const ru = x.setting_values.find((v) => v.lang === 'ru').setting_synonym;
    assert.ok(x.setting_values.find((v) => v.lang === 'en')?.setting_synonym.length, x.setting_name);
    for (const n of ru) assert.match(n, /^[а-яё ]+$/, x.setting_name + ': ' + n);
  }
  const en = settings.flatMap((x) => x.setting_values.find((v) => v.lang === 'en').setting_synonym);
  assert.equal(new Set(en).size, en.length);
}

// оттенки белого из карточки Google Home приходят цветовой температурой
{
  const sync = await google('action.devices.SYNC');
  assert.deepEqual(sync.payload.devices[0].attributes.colorTemperatureRange, { temperatureMinK: 2000, temperatureMaxK: 6500 });
  const color = async (c) => {
    const ex = await google('action.devices.EXECUTE', { commands: [{ devices: [{ id: 'lamp1' }], execution: [{ command: 'action.devices.commands.ColorAbsolute', params: { color: c } }] }] });
    assert.equal(ex.payload.commands[0].status, 'SUCCESS');
    const r = await call('/lamp/poll', { method: 'POST', headers: { authorization: 'Bearer lamp-secret' }, body: 'CURR 1 128 200 67 1 1 1 0 1 21:00:00' });
    return { ex, cmds: (await r.text()).split('\n') };
  };
  let { ex, cmds } = await color({ name: 'Тёплый белый', temperature: 2700 });
  assert.deepEqual(cmds, ['EFF1', 'SCA11', 'SPD169', 'BRI128', 'P_ON']);
  assert.deepEqual(ex.payload.commands[0].states.color, { temperatureK: 2700 });
  ({ cmds } = await color({ temperature: 6500 }));
  assert.ok(cmds.includes('SPD0')); // холодный - чисто белый
  // лампа сообщила, что она на «Цвете» с масштабом 11 - Google видит выбранный белый
  await call('/lamp/poll', { method: 'POST', headers: { authorization: 'Bearer lamp-secret' }, body: 'CURR 1 128 0 11 1 1 1 0 1 21:00:02' });
  let q = await google('action.devices.QUERY', { devices: [{ id: 'lamp1' }] });
  assert.deepEqual(q.payload.devices.lamp1.color, { temperatureK: 6500 });
  // выбрали обычный цвет - снова оттенок
  ({ cmds } = await color({ spectrumHSV: { hue: 120, saturation: 1, value: 1 } }));
  assert.ok(cmds.includes('SPD255'));
}

// оттенок Google <-> радуга FastLED: красный, зелёный и синий остаются собой
assert.equal(scaleForHue(0), 1);
assert.equal(scaleForHue(120), 38); // FastLED 96 - зелёный
assert.equal(scaleForHue(240), 63); // FastLED 160 - синий
for (const h of [0, 30, 60, 120, 200, 240, 300]) assert.ok(Math.abs(hueForScale(scaleForHue(h)) - h) <= 4, 'оттенок ' + h);

// на горящую лампу «включить» не шлётся: прошивка заново разожгла бы её с нуля (мигание)
await call('/lamp/poll', { method: 'POST', headers: { authorization: 'Bearer lamp-secret' }, body: 'CURR 0 128 200 50 1 1 1 0 1 21:00:05' });
await google('action.devices.EXECUTE', { commands: [{ devices: [{ id: 'lamp1' }], execution: [{ command: 'action.devices.commands.ColorAbsolute', params: { color: { spectrumHSV: { hue: 0, saturation: 1, value: 1 } } } }] }] });
r = await call('/lamp/poll', { method: 'POST', headers: { authorization: 'Bearer lamp-secret' }, body: 'CURR 0 128 200 50 1 1 1 0 1 21:00:06' });
assert.deepEqual((await r.text()).split('\n'), ['EFF1', 'SCA1', 'SPD255', 'BRI128']);

// на эффекте (не «Цвет») цвет в Google не передаётся
await call('/lamp/poll', { method: 'POST', headers: { authorization: 'Bearer lamp-secret' }, body: 'CURR 82 128 200 50 1 1 1 0 1 21:00:07' });
q = await google('action.devices.QUERY', { devices: [{ id: 'lamp1' }] });
assert.equal(q.payload.devices.lamp1.color, undefined);
assert.equal(q.payload.devices.lamp1.currentModeSettings.effect, 'e86');

// ключ убранного эффекта (e42, старый «Огонь») включает «Огонь 2021» - в прошивке он 18
await google('action.devices.EXECUTE', { commands: [{ devices: [{ id: 'lamp1' }], execution: [{ command: 'action.devices.commands.SetModes', params: { updateModeSettings: { effect: 'e42' } } }] }] });
r = await call('/lamp/poll', { method: 'POST', headers: { authorization: 'Bearer lamp-secret' }, body: 'CURR 82 128 200 50 1 1 1 0 1 21:00:08' });
assert.deepEqual((await r.text()).split('\n'), ['EFF18', 'BRI128']);
await call('/lamp/poll', { method: 'POST', headers: { authorization: 'Bearer lamp-secret' }, body: 'CURR 18 128 200 50 1 1 1 0 1 21:00:09' });
q = await google('action.devices.QUERY', { devices: [{ id: 'lamp1' }] });
assert.equal(q.payload.devices.lamp1.currentModeSettings.effect, 'e19');

await google('action.devices.DISCONNECT');
assert.equal((await call('/fulfillment', { method: 'POST', headers: { authorization: 'Bearer ' + tok.access_token }, body: '{}' })).status, 401);
console.log('worker: все проверки прошли');
