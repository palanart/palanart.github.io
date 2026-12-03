"use strict";
const assert=require('node:assert/strict');
const vm=require('node:vm');
const fs=require('node:fs');
const path=require('node:path');
const source=fs.readFileSync(path.join(__dirname,'../supabase/functions/_shared/social-auth.js'),'utf8');
const functions=source.split('\n').filter(line=>line.startsWith('function site()')||line.startsWith('function origins()')).join('\n');
function config(values){const c={URL,Set,env:(name,fallback)=>values[name]||fallback};vm.createContext(c);vm.runInContext(functions+'; result={site:site(),origins:origins()};',c);return c.result;}
let c=config({PUBLIC_SITE_URL:'https://palanart.github.io/',ALLOWED_RETURN_ORIGINS:'https://palanart.github.io, https://existing.example'});
assert.equal(c.site,'https://palanart.ru/');
assert.ok(c.origins.includes('https://palanart.ru'));
assert.ok(c.origins.includes('https://palanart.github.io'));
assert.ok(c.origins.includes('https://existing.example'));
c=config({});assert.equal(c.site,'https://palanart.ru/');assert.ok(c.origins.includes('https://palanart.github.io'));
c=config({PUBLIC_SITE_URL:'https://custom.example/',ALLOWED_RETURN_ORIGINS:'https://custom.example'});
assert.equal(c.site,'https://custom.example/');assert.ok(c.origins.includes('https://custom.example'));
assert.ok(!c.origins.includes('https://untrusted.example'));
console.log('SOCIAL ORIGINS: legacy/default/custom preserved; canonical added; unrelated origin denied');
