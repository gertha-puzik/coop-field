/** World-location regression: isolated disk maps/geometry/rooms and trusted
 * passage travel over real authenticated WebSockets. Only mkdtemp data is used.
 */
import assert from 'node:assert/strict';
import { spawn, spawnSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import net from 'node:net';
import { once } from 'node:events';
import { WebSocket } from 'ws';
import ts from 'typescript';
const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'coop-locations-'));
const getPort = () => new Promise(resolve => { const s = net.createServer(); s.listen(0, '127.0.0.1', () => { const p = s.address().port; s.close(() => resolve(p)); }); });
const port = await getPort(), origin = `http://127.0.0.1:${port}`, sleep = ms => new Promise(r => setTimeout(r, ms));
const fixture = { v: 2, cols: 12, rows: 11, margin: .5, seed: 'valley-fixture', place: { id: 1, name: 'Долина', zoneId: 1, zoneName: 'Средиземье' }, zones: [{ id: 'grass', kind: 'green', name: 'Трава', c0: 0, r0: 0, c1: 11, r1: 10 }, { id: 'battle', kind: 'cells', name: 'Бой', c0: 0, r0: 0, c1: 1, r1: 1 }], objects: [{kind:'waterfall', x:9, y:8.5, c:9, r:8, dir:'right', s:.8}], spawns: [{ c: 2, r: 5 }], elev: { '8,8': 2 }, water: { '6,5': 1, '7,5': 2 }, passages: [{ id: 'forest', x: 2, y: 4, w: 3, h: 3, targetId: 2, link: 'trail', direction: 'right' }] };
fs.writeFileSync(path.join(dir, 'test-map.json'), JSON.stringify(fixture));
const admin = spawnSync(process.execPath, ['scripts/make-admin.mjs', 'worldadmin', 'local-test-pass'], { env: { ...process.env, DATA_DIR: dir }, encoding: 'utf8' });
assert.equal(admin.status, 0, admin.stderr);
let server;
const clients = [];
let logs = '';
async function start() {
    server = spawn(process.execPath, ['server.js'], { env: { ...process.env, DATA_DIR: dir, PORT: String(port), HOST: '127.0.0.1' }, stdio: ['ignore', 'pipe', 'pipe'] });
    server.stdout.on('data', x => logs += x);
    server.stderr.on('data', x => logs += x);
    for (let i = 0; i < 100; i++) {
        try {
            if ((await fetch(origin + '/health')).ok)
                return;
        }
        catch { }
        await sleep(50);
    }
    throw Error(logs);
}
async function login() { const r = await fetch(origin + '/auth/login', { method: 'POST', headers: { Origin: origin, 'Content-Type': 'application/json' }, body: JSON.stringify({ login: 'worldadmin', pass: 'local-test-pass' }) }); assert.equal(r.status, 200); return r.headers.getSetCookie().map(s => s.split(';')[0]).join('; '); }
async function client(cookie = '', extraHeaders = {}) {
    const ws = new WebSocket(`ws://127.0.0.1:${port}`, { headers: { Origin: origin, ...(cookie ? { Cookie: cookie } : {}), ...extraHeaders } }), frames = [];
    clients.push(ws);
    ws.on('message', raw => frames.push(JSON.parse(String(raw))));
    await once(ws, 'open');
    const wait = async (predicate, from = 0) => { for (let n = 0; n < 160; n++) {
        const f = frames.slice(from).find(predicate);
        if (f)
            return f[1];
        await sleep(25);
    } throw Error('Missing frame: ' + frames.slice(-8).map(f => f[0] + ':' + (typeof f[1] === 'string' ? f[1] : JSON.stringify(f[1]).slice(0, 140))).join('\n') + '\n' + logs.slice(-1800)); };
    return { ws, frames, send: (event, body) => ws.send(JSON.stringify([event, body])), wait };
}
try {
    await start();
    const cookie = await login();
    const appearance = await fetch(origin + '/profiles/me', { method: 'PATCH', headers: { Origin: origin, Cookie: cookie, 'Content-Type': 'application/json' }, body: JSON.stringify({ scale: 67 }) });
    assert.equal(appearance.status, 200);
    const sanctuary = 'test-loc-9000', nativeHeaders = { 'X-Wanderpaws-Client': 'godot' };
    const browser = await client(cookie, { 'Sec-Fetch-Mode': 'websocket' });
    browser.send('join', { room: sanctuary });
    await browser.wait(f => f[0] === 'noplace' && f[1].reason === 'native_only');
    const unmarked = await client(cookie);
    unmarked.send('join', { room: sanctuary });
    await unmarked.wait(f => f[0] === 'noplace' && f[1].reason === 'native_only');
    const anonymousNative = await client('', nativeHeaders);
    anonymousNative.send('join', { room: sanctuary });
    await anonymousNative.wait(f => f[0] === 'noplace' && f[1].reason === 'auth_required');
    const native = await client(cookie, nativeHeaders);
    native.send('join', { room: sanctuary });
    const shrine = await native.wait(f => f[0] === 'field');
    assert.equal(shrine.room, sanctuary);
    assert.equal(shrine.map.seed, 'sanctuary-a3b1acf1375101ab');
    assert.deepEqual([shrine.width, shrine.height], [26, 26]);
    assert.equal(shrine.locations.some(row => row.id === 9000), false);
    const webResume = await client(cookie);
    webResume.send('join', { room: 'test', resume: true });
    assert.equal((await webResume.wait(f => f[0] === 'field')).room, 'test');
    const adminSpawn = await (await fetch(origin + '/cfg/console/resource-spawn', { headers: { Cookie: cookie } })).json();
    assert(adminSpawn.locations.some(row => row.id === 9000));
    for (const peer of [browser, unmarked, anonymousNative, native, webResume]) peer.ws.close();
    const a = await client(cookie), b = await client(cookie), guest = await client();
    a.send('join', { room: 'test', login: 'World A' });
    const first = await a.wait(f => f[0] === 'field');
    assert.equal(first.width, 12);
    assert.equal(first.cats[0].size, 67, 'saved profile size survives joins without an override');
    assert.equal(first.map.place.id, 1);
    assert.equal(first.locations.length, 2);
    b.send('join', { room: 'test-loc-2', login: 'World B' });
    const second = await b.wait(f => f[0] === 'field');
    assert.equal(second.width, 10);
    assert.equal(second.height, 10);
    assert.equal(second.map.place.name, 'Редколесье');
    assert(second.map.paint);
    guest.send('join', { room: 'test-loc-2' });
    await guest.wait(f => f[0] === 'noplace' && f[1].reason === 'auth_required');
    assert.deepEqual(JSON.parse(fs.readFileSync(path.join(dir, 'test-map.json'), 'utf8')).elev, { '8,8': 2 }, 'opening another world never overwrites Valley');
    const roomConfig = origin + '/cfg/rooms/test';
    const roomSettings = await (await fetch(roomConfig, { headers:{Cookie:cookie} })).json();
    assert.deepEqual(roomSettings.room.supportedKeys, ['atmo.allowPlayerAtmosphereControl']);
    const localTempo = await fetch(roomConfig, {
        method:'PUT', headers:{Origin:origin,Cookie:cookie,'Content-Type':'application/json'},
        body:JSON.stringify({values:{'atmo.phaseMin':12}}),
    });
    assert.equal((await localTempo.json()).reason, 'unsupported_combo', 'locations cannot specify a separate clock');
    const worldAnchor = ({ cs, pl, wl, w, ws }) => ({ cs, pl, wl, w, ws });
    assert.deepEqual(worldAnchor(second.atmo), worldAnchor(first.atmo), 'new locations share the world anchor');
    const grotto = await client();
    grotto.send('join', { room: 'grot-1' });
    const grottoField = await grotto.wait(f => f[0] === 'field');
    const [aAtmoStart, bAtmoStart, grottoAtmoStart] = [a.frames.length, b.frames.length, grotto.frames.length];
    a.send('atmo', { dp: 'night', w: 'rain' });
    const [valleyRain, forestRain] = await Promise.all([
        a.wait(f => f[0] === 'atmo' && f[1].w === 'rain', aAtmoStart),
        b.wait(f => f[0] === 'atmo' && f[1].w === 'rain', bAtmoStart),
    ]);
    assert.deepEqual(forestRain, valleyRain, 'both locations receive the same server broadcast');
    assert.equal(forestRain.dp, 'night');
    const [aTempoStart, bTempoStart] = [a.frames.length, b.frames.length];
    b.send('atmoset', { pl: 9 });
    const [valleyTempo, forestTempo] = await Promise.all([
        a.wait(f => f[0] === 'atmo' && f[1].pl === 540000, aTempoStart),
        b.wait(f => f[0] === 'atmo' && f[1].pl === 540000, bTempoStart),
    ]);
    assert.deepEqual(valleyTempo, forestTempo, 'live clock rate changes apply across locations');
    assert.equal(grottoField.atmo.w, 'sun');
    assert(!grotto.frames.slice(grottoAtmoStart).some(([event, body]) =>
        event === 'atmo' && body.cs === forestTempo.cs), 'world updates stay in Elysiae');
    grotto.ws.close();
    // Client/server schema mirror, including malicious coordinates and identities.
    const js = ts.transpileModule(fs.readFileSync('src/lib/sim/location-map.ts', 'utf8'), { compilerOptions: { module: ts.ModuleKind.CommonJS, target: ts.ScriptTarget.ES2022 } }).outputText;
    const clientModel = {};
    new Function('exports', 'require', js)(clientModel, () => ({}));
    const env = { ...process.env, DATA_DIR: dir };
    const schemaCode = `import {sanitizeLocationFields} from './server/location-world.js';console.log(JSON.stringify(JSON.parse(process.env.LOCATION_CASES).map(x=>sanitizeLocationFields(x,12,11))));`;
    const cases = [fixture, { place: fixture.place, passages: [{ ...fixture.passages[0], w: -1 }] }, { place: fixture.place, passages: [fixture.passages[0], fixture.passages[0]] }, { place: { ...fixture.place, id: 1.5 } }, { place: fixture.place, passages: [{ ...fixture.passages[0], link: '../escape' }] }, { place: fixture.place, passages: [{ ...fixture.passages[0], targetId: 1 }] }];
    const mirror = spawnSync(process.execPath, ['--input-type=module', '-e', schemaCode], { env: { ...env, LOCATION_CASES: JSON.stringify(cases) }, encoding: 'utf8' });
    assert.equal(mirror.status, 0, mirror.stderr);
    assert.deepEqual(JSON.parse(mirror.stdout.trim()), cases.map(x => clientModel.sanitizeLocationFields(x, 12, 11)));
    // A failed/forged request must leave the source room and cat intact.
    let n = a.frames.length;
    a.send('join', { passageId: 'missing', targetId: 2, x: 1, y: 1 });
    await a.wait(f => f[0] === 'info' && String(f[1]).startsWith('Переход:'), n);
    await sleep(1100);
    a.send('freemove', { x: 7, y: 7, foot: { dx: .45, dy: .95 }, stop: true });
    await sleep(60);
    n = a.frames.length;
    a.send('join', { passageId: 'forest' });
    await a.wait(f => f[0] === 'info' && String(f[1]).includes('область'), n);
    await sleep(1100);
    a.send('cellsync', { x: 1, y: 1 });
    await sleep(80);
    n = a.frames.length;
    a.send('join', { passageId: 'forest' });
    await a.wait(f => f[0] === 'info' && String(f[1]).includes('мирном'), n);
    a.send('freemove', { x: 2, y: 5, foot: { dx: .45, dy: .95 }, stop: true });
    await sleep(1100);
    n = a.frames.length;
    a.send('join', { passageId: 'forest' });
    const arrived = await a.wait(f => f[0] === 'field' && f[1].room === 'test-loc-2', n);
    const me = arrived.cats.find(c => c.id === a.frames.slice(n).find(f => f[0] === 'you')[1].id);
    assert.deepEqual(worldAnchor(arrived.atmo), worldAnchor(forestTempo), 'travel preserves world clock and weather');
    assert.equal(me.fm, 1);
    assert.equal(me.size, 67, 'passage retains saved height');
    // Лента «Последние действия»: успешный проход пишет ровно одно moved (провалы — нет).
    const meRow = await (await fetch(origin + '/profiles/me', { headers: { Origin: origin, Cookie: cookie } })).json();
    const statsUrl = '/cfg/inventory/stats?characterId=' + encodeURIComponent(meRow.activeCharacterId ?? meRow.characters?.[0]?.id);
    const getStats = async () => (await (await fetch(origin + statsUrl, {headers:{Cookie:cookie}})).json()).stats;
    assert.equal((await getStats()).energy, 90, 'only a successful passage costs 10 energy');
    const setStat = (stat, value, catId = me.id) => fetch(origin + '/cfg/console/player-stat', {
        method:'POST', headers:{Origin:origin,Cookie:cookie,'Content-Type':'application/json'},
        body:JSON.stringify({accountId:meRow.accountId,catId,stat,value}),
    });
    assert.equal((await setStat('energy', 73.5)).status, 200);
    assert.equal((await setStat('comfort', 62.5)).status, 200);
    assert.equal((await setStat('energy', 101)).status, 400);
    assert.equal((await setStat('comfort', -1)).status, 400);
    assert.equal((await setStat('energy', 10, -1)).status, 404);
    assert.equal((await getStats()).energy, 73.5);
    assert.equal((await getStats()).comfort, 62.5);
    assert.equal((await setStat('energy', 0)).status, 200);
    assert.equal((await getStats()).energy, 0);
    assert.equal((await setStat('energy', 100)).status, 200);
    assert.equal((await getStats()).energy, 100);
    const feed = await (await fetch(origin + '/activity/' + meRow.accountId)).json();
    const moves = feed.items.filter(it => it.type === 'moved');
    assert.equal(moves.length, 1, 'one successful passage → one moved activity');
    assert.equal(moves[0].data.locationId, 2);
    assert.match(moves[0].data.label, /Редколесье/);
    assert(me.fx + .45 >= 0 && me.fx + .45 < 10 && me.fy + .95 >= 0 && me.fy + .95 < 10, 'fallback arrival is on destination map');
    // Rename and passage edits affect only the destination file/room.
    const observer=await client(cookie);observer.send('join',{room:'test'});await observer.wait(f=>f[0]==='field');
    const changed = { ...second.map, place: { ...second.map.place, name: 'Редколесье тест' }, elev: { '6,6': 3 }, passages: [{ id: 'back', x: 1, y: 3, w: 2, h: 2, targetId: 1, link: 'trail', direction: 'left' }] };
    n = b.frames.length;
    b.send('setmap', { map: changed });
    await b.wait(f => f[0] === 'info' && f[1] === 'Редактор: сохранено.', n);
    const catalogue=await observer.wait(f=>f[0]==='locations');assert.equal(catalogue.find(p=>p.id===2).name,'Редколесье тест','rename updates catalogue in other rooms without replacing their map');
    assert.equal(JSON.parse(fs.readFileSync(path.join(dir, 'location-2.json'), 'utf8')).place.name, 'Редколесье тест');
    assert.deepEqual(JSON.parse(fs.readFileSync(path.join(dir, 'test-map.json'), 'utf8')), fixture, 'destination edit cannot mutate source disk map');
    // Go back through the real reverse passage, then arrive outside it on return.
    a.send('freemove', { x: 1.2, y: 3.2, foot: { dx: .45, dy: .95 }, stop: true });
    await sleep(2100);
    n = a.frames.length;
    a.send('join', { passageId: 'back' });
    await a.wait(f => f[0] === 'field' && f[1].room === 'test', n);
    a.send('freemove', { x: 2, y: 5, foot: { dx: .45, dy: .95 }, stop: true });
    await sleep(2100);
    assert.equal((await getStats()).energy, 90);
    const configUrl = origin + '/cfg/console/characteristics';
    const settingsHeaders = {Origin:origin,Cookie:cookie,'Content-Type':'application/json'};
    const {rules} = await (await fetch(configUrl,{headers:settingsHeaders})).json();
    const changeRules = async body => assert.equal((await fetch(configUrl, {
        method:'POST',headers:settingsHeaders,body:JSON.stringify(body),
    })).status, 200);
    await changeRules({...rules,travelCost:100});
    n = a.frames.length;
    a.send('join', { passageId: 'forest' });
    await a.wait(f => f[0] === 'info' && String(f[1]).includes('не хватает энергии'), n);
    assert.equal((await getStats()).energy, 90, 'refused passage leaves energy untouched');
    assert(!a.frames.slice(n).some(f => f[0] === 'field'));
    await changeRules(rules);
    await sleep(1100);
    n = a.frames.length;
    a.send('join', { passageId: 'forest' });
    const back = await a.wait(f => f[0] === 'field' && f[1].room === 'test-loc-2', n);
    const ownId = a.frames.slice(n).find(f => f[0] === 'you')[1].id;
    const own = back.cats.find(c => c.id === ownId);
    assert(!clientModel.passageContains(changed.passages[0], own.fx + .45, own.fy + .95, .1), 'arrival is near, not inside, reverse trigger');
    assert(Math.hypot(own.fx + .45 - 2, own.fy + .95 - 4) < 4, 'arrival stays near reverse exit');
    // Ghost occupancy: без боевых клеток freemove раньше оставлял cat.x/y на
    // клетке прибытия — второй путник получал «нет свободной площадки», хотя
    // первый уже отошёл. Уходим далеко и пускаем второго.
    a.send('freemove', { x: 8.2, y: 8.2, foot: { dx: .45, dy: .95 }, stop: true });
    await sleep(3400); // книга точек: троттлинг 3 с — reconnect должен поднять 8.2
    const reg2 = await fetch(origin + '/auth/register', {
      method: 'POST',
      headers: { Origin: origin, 'Content-Type': 'application/json' },
      body: JSON.stringify({ login: 'traveler2', pass: 'local-test-pass', name: 'Traveler2' }),
    });
    assert.equal(reg2.status, 200, await reg2.text());
    const login2 = await fetch(origin + '/auth/login', {
      method: 'POST', headers: { Origin: origin, 'Content-Type': 'application/json' },
      body: JSON.stringify({ login: 'traveler2', pass: 'local-test-pass' }),
    });
    assert.equal(login2.status, 200);
    const cookieTraveler = login2.headers.getSetCookie().map(s => s.split(';')[0]).join('; ');
    const c2 = await client(cookieTraveler);
    c2.send('join', { room: 'test', login: 'Traveler2' });
    await c2.wait(f => f[0] === 'field' && f[1].room === 'test');
    c2.send('freemove', { x: 2, y: 5, foot: { dx: .45, dy: .95 }, stop: true });
    await sleep(1100);
    n = c2.frames.length;
    c2.send('join', { passageId: 'forest' });
    const secondArrival = await c2.wait(f => f[0] === 'field' && f[1].room === 'test-loc-2', n);
    assert.equal(secondArrival.room, 'test-loc-2', 'second traveler arrives while first freemoved away from pad');
    assert(!String(c2.frames.slice(n).map(f => f[1]).join(' ')).includes('свободной площадки'), 'no pad-full refusal after freemove-away');
    // Позиция для reconnect — после freemove-away (книга точек пишет её).
    const position = { fx: 8.2, fy: 8.2 };
    a.ws.close();
    await sleep(100);
    const reconnect = await client(cookie);
    reconnect.send('join', { room: 'test-loc-2' });
    const restored = await reconnect.wait(f => f[0] === 'you');
    assert.equal(restored.size, 67, 'reconnect retains saved height');
    assert(Math.abs(restored.fx - position.fx) < .02 && Math.abs(restored.fy - position.fy) < .02, 'reconnect restores this location position');
    const resume=await client(cookie);resume.send('join',{room:'test',resume:true});const resumed=await resume.wait(f=>f[0]==='field');assert.equal(resumed.room,'test-loc-2','fresh world entry resumes the latest location');
    const explicit=await client(cookie, {'X-Wanderpaws-Client':'godot'});explicit.send('join',{room:'test'});assert.equal((await explicit.wait(f=>f[0]==='field')).room,'test','explicit Valley room still opens Valley');
    const waterObserver = await client(cookieTraveler);
    waterObserver.send('join', {room:'test'});
    await waterObserver.wait(f=>f[0]==='field');
    const moveInValley = (x, jp) => {
        const from = waterObserver.frames.length;
        explicit.send('freemove', {x, y:5, foot:{dx:.25,dy:.5}, stop:true, jp});
        return waterObserver.wait(f=>f[0]==='freemove' && f[1].x===x, from);
    };
    const valleyCat = explicit.frames.find(f=>f[0]==='you')[1].id;
    await moveInValley(6,0);
    assert.equal((await setStat('energy',30,valleyCat)).status,200);
    const beforeFreeJump = (await getStats()).energy;
    assert.equal((await moveInValley(6.3,1)).jp,1,'depth one permits takeoff');
    assert.equal((await moveInValley(7,1)).jp,1,'a jump already in flight can cross deeper water');
    await moveInValley(7.1,0);
    assert.equal((await getStats()).energy,beforeFreeJump-1,'a free jump costs 1 once across all flight packets and landing');
    const blockedJump = waterObserver.frames.length;
    explicit.send('space',{on:true});
    explicit.send('freemove',{x:7.3,y:5,foot:{dx:.25,dy:.5},stop:true,jp:1});
    await moveInValley(7.5,0);
    assert(!waterObserver.frames.slice(blockedJump).some(([event,data])=>
        (event==='freemove' && data.x===7.3) || (event==='space' && data.on)),
        'depth two prevents a new jump and crouch');
    assert.equal((await getStats()).energy,beforeFreeJump-1,'a blocked underwater jump is free');
    await moveInValley(6,0);
    assert.equal((await setStat('energy',1,valleyCat)).status,200);
    let reply = explicit.frames.length;
    explicit.send('freemove',{x:6,y:5,foot:{dx:.25,dy:.5},jp:1,jumpRequest:1});
    await explicit.wait(f=>f[0]==='wanderpaws-view'&&f[1].jumpApproved===1,reply);
    assert.equal((await getStats()).energy,0,'native takeoff approval spends the final unit');
    await moveInValley(6.1,1);
    await moveInValley(6,0);
    assert.equal((await getStats()).energy,0,'native flight did not spend again');
    reply = explicit.frames.length;
    explicit.send('freemove',{x:6.3,y:5,foot:{dx:.25,dy:.5},jp:1,jumpRequest:2});
    await explicit.wait(f=>f[0]==='refuse'&&f[1].code==='jump_energy',reply);
    assert(!explicit.frames.slice(reply).some(([event,data])=>event==='wanderpaws-view'&&data.jumpApproved===2));
    assert.equal((await getStats()).energy,0);
    reply = explicit.frames.length;
    explicit.send('cellsync',{x:1,y:1});
    await explicit.wait(f=>f[0]==='update cat'&&f[1].id===valleyCat&&f[1].x===1&&f[1].y===1,reply);
    explicit.send('jump',{x:2,y:1});
    await explicit.wait(f=>f[0]==='refuse'&&f[1].code==='jump_energy',reply);
    assert.equal((await getStats()).energy,0);
    assert.equal((await setStat('energy',1,valleyCat)).status,200);
    reply = explicit.frames.length;
    explicit.send('jump',{x:2,y:1});
    await explicit.wait(f=>f[0]==='update cat'&&f[1].id===valleyCat&&f[1].x===2&&f[1].y===1,reply);
    assert.equal((await getStats()).energy,0,'a confirmed battle jump costs exactly 1');
    assert.equal((await setStat('energy',100,valleyCat)).status,200);
    waterObserver.ws.close();
    await once(waterObserver.ws,'close');
    // Cached world scopes must restore after nesting and after exceptions.
    // Elev objects of two locations must not alias: in-place mutate of Valley
    // must not leak into Редколесье (regression: cliff strips after reconnect).
    const scopeCode = `import {withTestLocation,testMap,TEST_WIDTH} from './server/testmap.js';import{testElev}from'./server/world.js';import{roomOf}from'./server/room.js';if(roomOf('test-loc-02')!==roomOf('test-loc-2'))throw Error('aliases split the world');const a=TEST_WIDTH;if(a!==12)throw Error('base');withTestLocation(2,()=>{if(TEST_WIDTH!==10||testElev(7,7)!==3)throw Error('forest geometry');const forestElev=testMap.elev;withTestLocation(1,()=>{if(TEST_WIDTH!==12||testElev(9,9)!==2)throw Error('nested valley');if(testMap.elev===forestElev)throw Error('elev aliased across locations');testMap.elev['99,99']=7;});if(TEST_WIDTH!==10)throw Error('nested restore');if(testMap.elev?.['99,99'])throw Error('valley elev leaked into forest');if(testElev(7,7)!==3)throw Error('forest elev after nest');});try{withTestLocation(2,()=>{throw Error('expected')});}catch{}if(TEST_WIDTH!==12)throw Error('exception restore');if(testMap.elev?.['99,99']!==7)throw Error('valley elev lost after forest scope');console.log('scopes OK');`;
    const scoped = spawnSync(process.execPath, ['--input-type=module', '-e', scopeCode], { env, encoding: 'utf8' });
    assert.equal(scoped.status, 0, scoped.stderr);
    // Expand Редколесье without elev while Valley has relief; disk must stay clean.
    // Paint dropped (size tied to cols×rows); green zone keeps spawn valid.
    await sleep(10500); // setmap throttle 10 s/socket
    const grow = {
      ...JSON.parse(fs.readFileSync(path.join(dir, 'location-2.json'), 'utf8')),
      cols: 16, rows: 14,
      zones: [{ id: 'grass', kind: 'green', name: 'Трава', c0: 0, r0: 0, c1: 15, r1: 13 }],
    };
    delete grow.elev;
    delete grow.paint;
    n = b.frames.length;
    b.send('setmap', { map: grow });
    await b.wait(f => f[0] === 'info' && f[1] === 'Редактор: сохранено.', n);
    assert.equal(JSON.parse(fs.readFileSync(path.join(dir, 'location-2.json'), 'utf8')).elev, undefined, 'expand forest must not absorb valley elev');
    assert.deepEqual(JSON.parse(fs.readFileSync(path.join(dir, 'test-map.json'), 'utf8')).elev, fixture.elev, 'valley elev stays on disk');
    const bad=fs.mkdtempSync(path.join(os.tmpdir(),'coop-location-corrupt-'));
    try{
      fs.writeFileSync(path.join(bad,'test-map.json'),JSON.stringify(fixture));fs.writeFileSync(path.join(bad,'location-2.json'),'{broken');
      assert.equal(spawnSync(process.execPath,['scripts/make-admin.mjs','brokenactor','local-test-pass'],{env:{...process.env,DATA_DIR:bad},encoding:'utf8'}).status,0);
      const corruptCode=`import fs from 'node:fs';import {withTestLocation,TEST_WIDTH} from './server/testmap.js';import {locationCatalogue} from './server/location-world.js';import{join}from'./server/room.js';import{findByLogin,activeCharacter}from'./server/accounts.js';import{rememberCat}from'./server/persist.js';const list=locationCatalogue();if(list[0].name!=='Долина'||TEST_WIDTH!==12)throw Error('corrupt neighbor blocked Valley');for(let i=0;i<2;i++){let failed=false;try{withTestLocation(2,()=>{})}catch{failed=true}if(!failed||TEST_WIDTH!==12)throw Error('failed scope poisoned cache');}const account=findByLogin('brokenactor');rememberCat({login:activeCharacter(account).name,locationId:2,fm:1,fx:2,fy:5,x:3,y:6});const replies=[],ws={account,readyState:1,send:text=>replies.push(JSON.parse(text))};join(ws,{room:'test',resume:true});if(!replies.some(f=>f[0]==='field'&&f[1].room==='test'))throw Error('resume must recover in Valley');if(fs.readFileSync(process.env.DATA_DIR+'/location-2.json','utf8')!=='{broken')throw Error('corrupt map overwritten');`;
      const corrupt=spawnSync(process.execPath,['--input-type=module','-e',corruptCode],{env:{...process.env,DATA_DIR:bad},encoding:'utf8'});assert.equal(corrupt.status,0,corrupt.stderr);
    }finally{fs.rmSync(bad,{recursive:true,force:true});}
    // Admin create: next free ID, blank 10×10, catalogue broadcast, join works.
    const createDenied = await fetch(origin + '/cfg/locations', { method: 'POST', headers: { Origin: origin, 'Content-Type': 'application/json' }, body: '{}' });
    assert.equal(createDenied.status, 401);
    assert.equal((await fetch(origin + '/admin/locations', { method: 'POST', headers: { Origin: origin, 'Content-Type': 'application/json' }, body: '{}' })).status, 401);
    const created = await fetch(origin + '/cfg/locations', { method: 'POST', headers: { Origin: origin, Cookie: cookie, 'Content-Type': 'application/json' }, body: JSON.stringify({ name: 'Новый луг' }) });
    const createdText = await created.text();
    assert.equal(created.status, 200, createdText);
    const createdBody = JSON.parse(createdText);
    assert.equal(createdBody.place.id, 3);
    assert.equal(createdBody.place.name, 'Новый луг');
    assert.equal(createdBody.room, 'test-loc-3');
    assert.equal(createdBody.locations.length, 3);
    const disk3 = JSON.parse(fs.readFileSync(path.join(dir, 'location-3.json'), 'utf8'));
    assert.equal(disk3.cols, 10);
    assert.equal(disk3.rows, 10);
    assert.equal(disk3.place.id, 3);
    assert(disk3.paint && disk3.paint.startsWith('iVBORw0KGgo'), 'new location has grass paint');
    const index = JSON.parse(fs.readFileSync(path.join(dir, 'locations-index.json'), 'utf8'));
    assert.deepEqual(index.ids, [1, 2, 3]);
    const catalogueHttp = await fetch(origin + '/cfg/locations');
    assert.equal(catalogueHttp.status, 200);
    assert.equal((await fetch(origin + '/locations')).status, 200);
    const catalogueBody = await catalogueHttp.json();
    assert.equal(catalogueBody.locations.length, 3);
    assert.deepEqual(catalogueBody.rooms, ['test', 'test-loc-2', 'test-loc-3']);
    const c = await client(cookie);
    c.send('join', { room: 'test-loc-3', login: 'World C' });
    const third = await c.wait(f => f[0] === 'field');
    assert.equal(third.width, 10);
    assert.equal(third.height, 10);
    assert.equal(third.map.place.name, 'Новый луг');
    assert.equal(third.locations.length, 3);
    const atlas = origin+'/cfg/locations?atlas=1';
    assert.equal((await fetch(atlas)).status,401);
    const atlasMap = await (await fetch(atlas,{headers:{Cookie:cookie}})).json();
    assert.deepEqual([atlasMap.cols,atlasMap.rows],[12,11]);
    assert.deepEqual(atlasMap.elev,{'8,8':2});
    assert.deepEqual(atlasMap.water,fixture.water);
    assert.equal(atlasMap.seed,fixture.seed);
    assert.deepEqual(atlasMap.objects,fixture.objects);
    assert(!('passages' in atlasMap) && !('spawns' in atlasMap));
    const list = await (await fetch(origin+'/cfg/locations')).json();
    assert.deepEqual(list.regions,['Средиземье','Южный лес','Северный лес','Ферма','Шахты','Город']);
    const configured = {name:'Тестовые шахты', id:42, zoneId:5};
    const preflight = await fetch(origin+'/cfg/locations',{method:'OPTIONS',headers:{
        Origin:origin,'Access-Control-Request-Method':'POST','Access-Control-Request-Headers':'content-type',
    }});
    assert.equal(preflight.status,204);
    assert.equal(preflight.headers.get('access-control-allow-headers'),'content-type');
    const createWithDetails=()=>fetch(origin+'/cfg/locations',{method:'POST',headers:{
      Origin:origin,Cookie:cookie,'Content-Type':'application/json',
    },body:JSON.stringify(configured)});
    const configuredResult=await createWithDetails();
    const configuredBody=await configuredResult.json();
    assert.equal(configuredResult.status,200,JSON.stringify(configuredBody));
    assert.deepEqual(configuredBody.place,{id:42,name:'Тестовые шахты',zoneId:5,zoneName:'Шахты'});
    assert.equal((await createWithDetails()).status,400,'requested ID cannot overwrite a location');
    assert.equal((await fetch(origin+'/cfg/locations?preview=42')).status,401);
    const preview=await fetch(origin+'/cfg/locations?preview=42',{headers:{Cookie:cookie}});
    assert.equal(preview.status,200);
    const atlasPaint = await fetch(origin+'/cfg/locations?atlas=42&layer=paint',{headers:{Cookie:cookie}});
    assert.equal(atlasPaint.headers.get('content-type'),'image/png');
    assert.equal(Buffer.from(await atlasPaint.arrayBuffer()).subarray(0,8).toString('hex'),'89504e470d0a1a0a');
    assert.equal(preview.headers.get('content-type'),'image/png');
    assert.equal(Buffer.from(await preview.arrayBuffer()).subarray(0,8).toString('hex'),'89504e470d0a1a0a');
    console.log('PASS: location schema parity; distinct 12×11/10×10 maps, rooms, files and geometry; guest/forged/outside/battle denial; real passage travel, reverse arrival, reconnect/resume, nested scope restoration, corrupt-neighbor isolation and admin create ID 3');
}
finally {
    for (const ws of clients)
        ws.terminate();
    if (server) {
        server.kill('SIGTERM');
        await once(server, 'exit').catch(() => { });
    }
    fs.rmSync(dir, { recursive: true, force: true });
}
