// Облачный посредник: Google Home <-> лампа.
//
// Google Home вызывает /fulfillment (SYNC / QUERY / EXECUTE / DISCONNECT) и привязывает аккаунт через /oauth/*.
// Лампа раз в несколько секунд делает POST /lamp/poll: отправляет своё состояние строкой "CURR ..."
// (тот же формат, что в UDP) и получает в ответ команды для выполнения, по одной на строку ("P_ON", "BRI128", "EFF85").
//
// Всё состояние хранится в одном Durable Object (строгая согласованность, бесплатный тариф Workers).

const DEVICE_ID = 'lamp1';
const ONLINE_MS = 30_000; // лампа считается в сети, если опрашивала облако не позже 30 секунд назад
// Оттенки белого из карточки Google Home («Тёплый белый», «Пламя свечи»...) приходят цветовой температурой.
// Лампа делает их эффектом «Цвет»: оранжевый оттенок (масштаб 11 - оттенок 28 в радуге FastLED), а насыщенность
// (у этого эффекта это «Скорость») тем меньше, чем холоднее свет; при 6500 K - чисто белый.
const WHITE_MIN_K = 2000;
const WHITE_MAX_K = 6500;
const WHITE_SCALE = 11;
const whiteSaturation = (k) => Math.round(200 * (1 - (Math.min(WHITE_MAX_K, Math.max(WHITE_MIN_K, k)) - WHITE_MIN_K) / (WHITE_MAX_K - WHITE_MIN_K)));
// Оттенок в Google - обычный круг HSV (градусы), а в лампе - радуга FastLED (масштаб * 2.55): у неё красному,
// оранжевому и жёлтому отведено больше места. Опорные точки: обычный оттенок и оттенок FastLED.
const STD_HUE = [0, 30, 60, 120, 150, 240, 270, 330, 360];
const FL_HUE = [0, 32, 64, 96, 128, 160, 192, 224, 256];
function mapHue(v, from, to) {
  for (let i = 1; i < from.length; i++) {
    if (v <= from[i]) return to[i - 1] + ((v - from[i - 1]) / (from[i] - from[i - 1])) * (to[i] - to[i - 1]);
  }
  return to[to.length - 1];
}
export const scaleForHue = (hue) => Math.min(100, Math.max(1, Math.round(mapHue(((hue % 360) + 360) % 360, STD_HUE, FL_HUE) / 2.55)));
export const hueForScale = (scale) => Math.round(mapHue((scale * 2.55) % 256, FL_HUE, STD_HUE)) % 360;
const SEEN_SAVE_MS = 60_000; // время связи пишется в хранилище не чаще раза в минуту (в памяти - каждый опрос)
const ACCESS_TTL = 3600; // секунд
const CODE_TTL_MS = 10 * 60_000;

// Эффекты для Google Home: все из списка в приложении (номера как в прошивке firmware/gunner47_v2.87in1/Constants.h,
// названия - app/lib/core/effect_catalog.dart, произносимые: без цифр, латиницы и скобок). Английское название нужно
// каждому: режимы без названия на основном языке интеграции Google молча отбрасывает (похоже, так Google и потерял 76 эффектов без английских названий).
const EFFECTS = [
  [0, ['белый свет', 'белый'], ['white light', 'white']],
  [1, ['цвет'], ['color']],
  [2, ['смена цвета', 'переливы'], ['color change']],
  [3, ['безумие'], ['madness']],
  [4, ['облака'], ['clouds']],
  [5, ['лава'], ['lava']],
  [6, ['плазма'], ['plasma']],
  [7, ['радуга три д', 'объёмная радуга'], ['rainbow 3d', 'volume rainbow']],
  [8, ['павлин'], ['peacock']],
  [9, ['зебра'], ['zebra']],
  [10, ['лес'], ['forest']],
  [11, ['океан'], ['ocean']],
  [12, ['мячики'], ['balls']],
  [13, ['мячики без границ'], ['bouncing balls']],
  [14, ['попкорн'], ['popcorn']],
  [15, ['спирали'], ['spirals']],
  [16, ['призмата'], ['prismata']],
  [17, ['дымовые шашки'], ['smoke bombs']],
  [18, ['пламя'], ['flame']],
  [19, ['огонь четыре'], ['fire four']],
  [20, ['тихий океан'], ['pacific']],
  [21, ['тени'], ['shadows']],
  [22, ['днк'], ['dna']],
  [23, ['стая'], ['flock']],
  [24, ['стая и хищник'], ['flock and predator']],
  [25, ['мотыльки'], ['moths']],
  [26, ['лампа с мотыльками'], ['lamp with moths']],
  [27, ['змейки'], ['snakes']],
  [28, ['нексус'], ['nexus']],
  [29, ['шары'], ['spheres']],
  [30, ['синусоид'], ['sinusoid']],
  [31, ['метаболз'], ['metaballs']],
  [32, ['северное сияние', 'сияние'], ['aurora']],
  [33, ['плазменная лампа'], ['plasma lamp']],
  [34, ['лавовая лампа'], ['lava lamp']],
  [35, ['жидкая лампа'], ['liquid lamp']],
  [36, ['жидкая лампа авто'], ['liquid lamp auto']],
  [37, ['капли на стекле'], ['raindrops on glass']],
  [38, ['матрица'], ['matrix']],
  [39, ['огонь один'], ['fire one']],
  [40, ['огонь два'], ['fire two']],
  [41, ['огонь три'], ['fire three']],
  [42, ['огонь', 'камин'], ['fire']],
  [43, ['вихри пламени'], ['fire whirls']],
  [44, ['разноцветные вихри'], ['color whirls']],
  [45, ['магма'], ['magma']],
  [46, ['кипение'], ['boiling']],
  [47, ['водопад'], ['waterfall']],
  [48, ['водопад четыре в одном'], ['waterfall four in one']],
  [49, ['бассейн'], ['pool']],
  [50, ['пульс'], ['pulse']],
  [51, ['радужный пульс'], ['rainbow pulse']],
  [52, ['белый пульс'], ['white pulse']],
  [53, ['осциллятор'], ['oscillator']],
  [54, ['источник'], ['fountain']],
  [55, ['фея'], ['fairy']],
  [56, ['комета'], ['comet']],
  [57, ['одноцветная комета'], ['single color comet']],
  [58, ['две кометы'], ['two comets']],
  [59, ['три кометы'], ['three comets']],
  [60, ['притяжение'], ['attraction']],
  [61, ['парящий огонь'], ['floating fire']],
  [62, ['верховой огонь'], ['crown fire']],
  [63, ['радужный змей'], ['rainbow snake']],
  [64, ['конфетти'], ['confetti']],
  [65, ['мерцание'], ['twinkle']],
  [66, ['дым'], ['smoke']],
  [67, ['разноцветный дым'], ['color smoke']],
  [68, ['пикассо'], ['picasso']],
  [69, ['волны'], ['waves']],
  [70, ['цветные драже'], ['color dragees']],
  [71, ['кодовый замок'], ['code lock']],
  [72, ['кубик рубика'], ['rubik cube']],
  [73, ['тучка в банке'], ['cloud in a jar']],
  [74, ['гроза в банке'], ['storm in a jar']],
  [75, ['осадки'], ['precipitation']],
  [76, ['разноцветный дождь'], ['color rain']],
  [77, ['снегопад', 'снег'], ['snow']],
  [78, ['звездопад', 'метель'], ['starfall', 'blizzard']],
  [79, ['прыгуны'], ['jumpers']],
  [80, ['светлячки'], ['fireflies']],
  [81, ['светлячки со шлейфом'], ['fireflies with trails']],
  [82, ['люменьер'], ['lumenier']],
  [83, ['пейнтбол'], ['paintball']],
  [84, ['радуга'], ['rainbow']],
  [85, ['дыхание'], ['breathing']],
  [86, ['свеча'], ['candle']],
  [87, ['закат', 'рассвет'], ['sunset']],
  [88, ['мягкий салют', 'салют', 'фейерверк'], ['fireworks']],
  [89, ['галактика', 'космос'], ['galaxy']],
  [90, ['медузы'], ['jellyfish']],
];

export default {
  async fetch(request, env) {
    const hub = env.HUB.get(env.HUB.idFromName('main'));
    return hub.fetch(request);
  },
};

export class LampHub {
  constructor(ctx, env) {
    this.ctx = ctx;
    this.env = env;
    this.storage = ctx.storage;
    // Лампа опрашивает облако раз в 3 с. Чтобы не тратить бесплатный лимит записей хранилища,
    // состояние пишется только при изменении, а время связи держится в памяти.
    this.lastSeen = 0;
    this.seenSaved = 0;
    this.savedState = null; // состояние, которое сейчас лежит в хранилище (JSON); null - неизвестно
  }

  async fetch(request) {
    const url = new URL(request.url);
    try {
      if (url.pathname === '/lamp/poll' && request.method === 'POST') return await this.lampPoll(request);
      if (url.pathname === '/oauth/authorize') return await this.authorize(request, url);
      if (url.pathname === '/oauth/token' && request.method === 'POST') return await this.token(request);
      if (url.pathname === '/fulfillment' && request.method === 'POST') return await this.fulfillment(request);
      if (url.pathname === '/') return new Response('Lamp cloud is running', { headers: { 'content-type': 'text/plain; charset=utf-8' } });
      return new Response('Not found', { status: 404 });
    } catch (e) {
      return new Response('Error: ' + e.message, { status: 500 });
    }
  }

  // ------------------------------------------------------------------ лампа

  async lampPoll(request) {
    if (!(await bearerIs(request, this.env.LAMP_TOKEN))) return new Response('Unauthorized', { status: 401 });
    const body = (await request.text()).trim();
    const state = parseCurr(body);
    const queue = (await this.storage.get('queue')) || [];
    // лампа присылает состояние до выполнения команд из ответа: при непустой очереди оно устарело
    // и затёрло бы состояние после команды (Google Home показывал «Выключено» сразу после включения)
    if (state && !queue.length) {
      const json = JSON.stringify(state);
      if (json !== this.savedState) {
        await this.storage.put('state', state);
        this.savedState = json;
      }
    }
    const now = Date.now();
    this.lastSeen = now;
    if (now - this.seenSaved >= SEEN_SAVE_MS) {
      await this.storage.put('lastSeen', now);
      this.seenSaved = now;
    }
    if (queue.length) await this.storage.put('queue', []);
    return new Response(queue.join('\n'), { headers: { 'content-type': 'text/plain' } });
  }

  async enqueue(commands) {
    const queue = (await this.storage.get('queue')) || [];
    queue.push(...commands);
    await this.storage.put('queue', queue.slice(-20));
  }

  async online() {
    const seen = Math.max(this.lastSeen, (await this.storage.get('lastSeen')) || 0);
    return Date.now() - seen < ONLINE_MS;
  }

  // ------------------------------------------------------------------ привязка аккаунта (OAuth 2.0)

  async authorize(request, url) {
    const p = request.method === 'POST' ? Object.fromEntries(await request.formData()) : Object.fromEntries(url.searchParams);
    if (p.client_id !== this.env.GOOGLE_CLIENT_ID) return new Response('Неизвестный client_id', { status: 400 });
    if (!/^https:\/\/oauth-redirect(-sandbox)?\.googleusercontent\.com\//.test(p.redirect_uri || '')) {
      return new Response('Недопустимый redirect_uri', { status: 400 });
    }
    if (request.method === 'POST') {
      if (!(await safeEqual(p.password || '', this.env.LINK_PASSWORD))) return html(loginPage(p, 'Неверный пароль'), 401);
      const code = randomToken();
      await this.storage.put('code:' + code, { exp: Date.now() + CODE_TTL_MS, redirect: p.redirect_uri });
      const to = new URL(p.redirect_uri);
      to.searchParams.set('code', code);
      to.searchParams.set('state', p.state || '');
      return Response.redirect(to.toString(), 302);
    }
    return html(loginPage(p));
  }

  async token(request) {
    const p = Object.fromEntries(await request.formData());
    if (p.client_id !== this.env.GOOGLE_CLIENT_ID || !(await safeEqual(p.client_secret || '', this.env.GOOGLE_CLIENT_SECRET))) {
      return json({ error: 'invalid_client' }, 401);
    }
    if (p.grant_type === 'authorization_code') {
      const entry = await this.storage.get('code:' + p.code);
      await this.storage.delete('code:' + p.code);
      if (!entry || entry.exp < Date.now() || entry.redirect !== p.redirect_uri) return json({ error: 'invalid_grant' }, 400);
      const refresh = randomToken();
      await this.storage.put('refresh:' + refresh, true);
      return json({ token_type: 'Bearer', access_token: await this.issueAccess(), refresh_token: refresh, expires_in: ACCESS_TTL });
    }
    if (p.grant_type === 'refresh_token') {
      if (!(await this.storage.get('refresh:' + p.refresh_token))) return json({ error: 'invalid_grant' }, 400);
      return json({ token_type: 'Bearer', access_token: await this.issueAccess(), expires_in: ACCESS_TTL });
    }
    return json({ error: 'unsupported_grant_type' }, 400);
  }

  async issueAccess() {
    const t = randomToken();
    await this.storage.put('access:' + t, Date.now() + ACCESS_TTL * 1000);
    return t;
  }

  async checkAccess(request) {
    const m = /^Bearer (.+)$/.exec(request.headers.get('authorization') || '');
    if (!m) return false;
    const exp = await this.storage.get('access:' + m[1]);
    return typeof exp === 'number' && exp > Date.now();
  }

  // ------------------------------------------------------------------ Google Smart Home

  async fulfillment(request) {
    if (!(await this.checkAccess(request))) return json({ error: 'invalid_token' }, 401);
    const body = await request.json();
    const input = body.inputs?.[0] || {};
    const requestId = body.requestId;
    // для журнала облака (workflow «Журнал облака»): что прислал Google, без токенов
    console.log('google', input.intent, JSON.stringify(input.payload || {}));
    switch (input.intent) {
      case 'action.devices.SYNC': {
        const sync = { requestId, payload: { agentUserId: 'lamp-owner', devices: [syncDevice()] } };
        console.log('sync', 'эффектов:', sync.payload.devices[0].attributes.availableModes[0].settings.length, 'байт:', JSON.stringify(sync).length);
        return json(sync);
      }
      case 'action.devices.QUERY':
        return json({ requestId, payload: { devices: { [DEVICE_ID]: await this.queryState() } } });
      case 'action.devices.EXECUTE':
        return json({ requestId, payload: { commands: await this.execute(input.payload?.commands || []) } });
      case 'action.devices.DISCONNECT': {
        const keys = await this.storage.list();
        for (const k of keys.keys()) if (k.startsWith('access:') || k.startsWith('refresh:')) await this.storage.delete(k);
        return json({});
      }
      default:
        return json({ requestId, payload: { errorCode: 'notSupported' } });
    }
  }

  async queryState() {
    const s = (await this.storage.get('state')) || { on: false, brightness: 128, effect: 0, scale: 50 };
    const online = await this.online();
    return {
      online,
      status: online ? 'SUCCESS' : 'OFFLINE',
      on: s.on,
      brightness: Math.max(1, Math.round((s.brightness / 255) * 100)),
      currentModeSettings: { effect: 'e' + (EFFECTS.some(([id]) => id === s.effect) ? s.effect : 0) },
      color: await this.colorState(s),
    };
  }

  // какой цвет показать в Google Home: оттенок белого, если его выбрали там и лампа всё ещё на нём
  // undefined (поле не передаётся), если на лампе эффект, а не «Цвет»: масштаб эффекта - не оттенок,
  // и Google показывал случайный цвет (например, зелёный ползунок)
  async colorState(s) {
    if (s.effect !== 1) return undefined;
    const k = await this.storage.get('whiteK');
    if (k && s.effect === 1 && s.scale === WHITE_SCALE) return { temperatureK: k };
    return { spectrumHsv: { hue: hueForScale(s.scale), saturation: 1, value: 1 } };
  }

  async execute(commands) {
    if (!(await this.online())) {
      return [{ ids: [DEVICE_ID], status: 'ERROR', errorCode: 'deviceOffline' }];
    }
    const out = [];
    const s = (await this.storage.get('state')) || { on: false, brightness: 128, effect: 0, scale: 50 };
    // «включить» шлётся, только если лампа была выключена: на горящей лампе P_ON заново разжигает её с нуля (мигание)
    const wasOn = s.on;
    for (const c of commands) {
      for (const e of c.execution || []) {
        const p = e.params || {};
        switch (e.command) {
          case 'action.devices.commands.OnOff':
            if (!p.on) out.push('P_OFF');
            s.on = !!p.on;
            break;
          case 'action.devices.commands.BrightnessAbsolute':
            s.brightness = Math.max(1, Math.round((p.brightness / 100) * 255));
            out.push('BRI' + s.brightness);
            s.on = true;
            break;
          case 'action.devices.commands.ColorAbsolute': {
            const k = p.color?.temperature ?? p.color?.temperatureK;
            s.effect = 1;
            if (k) {
              s.scale = WHITE_SCALE;
              s.speed = whiteSaturation(k);
              out.push('EFF1', 'SCA' + s.scale, 'SPD' + s.speed, 'BRI' + s.brightness);
              await this.storage.put('whiteK', k);
            } else {
              const hue = p.color?.spectrumHSV?.hue ?? p.color?.spectrumHsv?.hue ?? 0;
              s.scale = scaleForHue(hue);
              s.speed = 255; // насыщенный цвет
              out.push('EFF1', 'SCA' + s.scale, 'SPD255', 'BRI' + s.brightness); // у каждого эффекта своя яркость - оставляем текущую
              await this.storage.delete('whiteK');
            }
            s.on = true;
            break;
          }
          case 'action.devices.commands.SetModes': {
            const v = p.updateModeSettings?.effect;
            const id = v ? parseInt(String(v).slice(1), 10) : NaN;
            if (EFFECTS.some(([e]) => e === id)) {
              s.effect = id;
              out.push('EFF' + id, 'BRI' + s.brightness);
              s.on = true;
            }
            break;
          }
        }
      }
    }
    if (s.on && !wasOn) out.push('P_ON');
    await this.enqueue(out);
    await this.storage.put('state', s);
    this.savedState = null; // в хранилище ожидаемое состояние - следующий опрос запишет настоящее
    return [
      {
        ids: [DEVICE_ID],
        status: 'SUCCESS',
        states: {
          online: true,
          on: s.on,
          brightness: Math.max(1, Math.round((s.brightness / 255) * 100)),
          currentModeSettings: { effect: 'e' + s.effect },
          color: await this.colorState(s),
        },
      },
    ];
  }
}

// ------------------------------------------------------------------ вспомогательное

function syncDevice() {
  return {
    id: DEVICE_ID,
    type: 'action.devices.types.LIGHT',
    traits: ['action.devices.traits.OnOff', 'action.devices.traits.Brightness', 'action.devices.traits.ColorSetting', 'action.devices.traits.Modes'],
    name: { name: 'Лампа', defaultNames: ['Лампа'], nicknames: ['Лампа', 'Ночник'] },
    willReportState: false,
    attributes: {
      colorModel: 'hsv',
      colorTemperatureRange: { temperatureMinK: WHITE_MIN_K, temperatureMaxK: WHITE_MAX_K },
      commandOnlyColorSetting: false,
      availableModes: [
        {
          name: 'effect',
          name_values: [
            { name_synonym: ['эффект', 'режим'], lang: 'ru' },
            { name_synonym: ['effect', 'mode'], lang: 'en' },
          ],
          settings: EFFECTS.map(([id, ru, en]) => ({
            setting_name: 'e' + id,
            setting_values: [{ setting_synonym: ru, lang: 'ru' }, ...(en.length ? [{ setting_synonym: en, lang: 'en' }] : [])],
          })),
          ordered: false,
        },
      ],
    },
    deviceInfo: { manufacturer: 'DIY', model: 'GyverLamp gunner47', swVersion: '2.87in1' },
  };
}

// "CURR <эффект> <яркость> <скорость> <масштаб> <вкл> ..." - формат sendCurrent() в прошивке
export function parseCurr(text) {
  const p = text.split(/\s+/);
  if (p[0] !== 'CURR' || p.length < 6) return null;
  const n = p.slice(1, 6).map((x) => parseInt(x, 10));
  if (n.some(Number.isNaN)) return null;
  return { effect: n[0], brightness: n[1], speed: n[2], scale: n[3], on: n[4] !== 0 };
}

async function bearerIs(request, secret) {
  const m = /^Bearer (.+)$/.exec(request.headers.get('authorization') || '');
  return !!m && !!secret && (await safeEqual(m[1], secret));
}

async function safeEqual(a, b) {
  if (!b) return false;
  const enc = new TextEncoder();
  const [ha, hb] = await Promise.all([crypto.subtle.digest('SHA-256', enc.encode(a)), crypto.subtle.digest('SHA-256', enc.encode(b))]);
  const x = new Uint8Array(ha), y = new Uint8Array(hb);
  let d = 0;
  for (let i = 0; i < x.length; i++) d |= x[i] ^ y[i];
  return d === 0;
}

function randomToken() {
  const b = new Uint8Array(24);
  crypto.getRandomValues(b);
  return [...b].map((v) => v.toString(16).padStart(2, '0')).join('');
}

function json(obj, status = 200) {
  return new Response(JSON.stringify(obj), { status, headers: { 'content-type': 'application/json' } });
}

function html(body, status = 200) {
  return new Response(body, { status, headers: { 'content-type': 'text/html; charset=utf-8' } });
}

function esc(s) {
  return String(s ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
}

function loginPage(p, error) {
  const hidden = ['client_id', 'redirect_uri', 'state', 'response_type']
    .map((k) => `<input type="hidden" name="${k}" value="${esc(p[k])}">`)
    .join('');
  return `<!doctype html><html lang="ru"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">
<title>Привязка лампы</title>
<style>body{margin:0;min-height:100vh;display:grid;place-items:center;background:#15110f;color:#f6ece6;font:16px/1.5 system-ui,sans-serif;padding:16px}
form{background:#221b18;padding:28px;border-radius:28px;display:grid;gap:14px;width:min(360px,100%)}h1{margin:0;font-size:1.5rem}
input[type=password]{font:inherit;padding:14px 16px;border-radius:16px;border:1px solid #3a2f2a;background:#15110f;color:inherit}
button{font:700 1rem system-ui;padding:16px;border:0;border-radius:999px;background:#ff9a5c;color:#2b1306;cursor:pointer}.e{color:#ff8a80}</style>
<form method="post" action="/oauth/authorize">${hidden}<h1>Привязать лампу к Google Home</h1>
<label for="password">Пароль привязки (LINK_PASSWORD)</label><input id="password" type="password" name="password" autofocus required>
${error ? `<div class="e">${esc(error)}</div>` : ''}<button type="submit">Привязать</button></form></html>`;
}
