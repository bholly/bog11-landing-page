const fs = require('node:fs');
const assert = require('node:assert/strict');

// Run the actual game script with a silent canvas and a manually stepped clock.
const noop = () => {};
const graphics = new Proxy({}, {
  get: (_, key) => key === 'createLinearGradient' || key === 'createRadialGradient'
    ? () => ({addColorStop: noop}) : noop
});
function element(id) {
  return {
    id, style: {}, children: [], classList: {add: noop, remove: noop, toggle(name,value) { this[name]=value; }},
    getContext: () => graphics, attrs: {},
    setAttribute(name,value) { this.attrs[name]=value; },
    getAttribute(name) { return this.attrs[name] ?? id; },
    firstChild: id ? element() : null
  };
}
const elements = {};
const document = {
  getElementById: id => elements[id] ??= element(id),
  createElement: () => element(),
  addEventListener: noop
};
const events = {};
const addEventListener = (name,fn) => events[name]=fn, requestAnimationFrame = noop;
const prefs = new Map();
const localStorage = {getItem: key=>prefs.get(key), setItem: (key,value)=>prefs.set(key,value)};
const matchMedia = () => ({matches: true});
let innerWidth = 393, innerHeight = 852;
const js = fs.readFileSync('public/santa/index.html', 'utf8').split('<script>')[1].split('</script>')[0];
const artwork = fs.readFileSync('public/santa/winter.webp');
assert.equal(artwork.toString('ascii',0,4),'RIFF');
assert.equal(artwork.toString('ascii',8,12),'WEBP');
assert.equal(artwork.readUInt32LE(4)+8,artwork.length);

eval(js + `
function advance(n) {
  for (let i=0; i<n; i++) {
    if (mode==='play') clock+=1/120;
    update(1/120);
  }
}

function runCourse(pre, hold=12) {
  down('right');
  let releaseAt=-1;
  for (let frame=0; frame<4500 && mode==='play'; frame++) {
    if (p.on) {
      const b=platforms.find(b=>p.x+6>b.x && p.x-6<b.x+b.w && p.y===b.y);
      if (b && b!==platforms.at(-1) && b.x+b.w-p.x<pre) {
        down('jump');
        releaseAt=frame+hold;
      }
    }
    if (frame===releaseAt) up('jump');
    advance(1);
  }
  draw();
  assert.equal(mode, level===levels.length-1 ? 'won' : 'clear',
    'Level '+(level+1)+' at '+Math.round(p.x)+' with lead '+pre+' / hold '+hold);
}

assert.equal(hero.id,'santa');
assert.equal($('credit').hidden,false);
assert.equal($('family').hidden,true);
assert.equal($('family').src,undefined);
assert.equal($('heroes').hidden,false);
$('elfChoice').onclick();
assert.equal(hero.id,'elf');
assert.equal($('elfChoice').attrs['aria-pressed'],'true');
assert.equal($('santaChoice').attrs['aria-pressed'],'false');
assert.equal(savedHero(),hero);
draw();
events.keydown({code:'ArrowRight',preventDefault:noop});
assert.equal(hero.id,'deer');
assert.equal(mode,'home');
activate();
assert.equal($('credit').hidden,true);
assert.equal($('heroes').hidden,true);
events.keydown({code:'ArrowLeft',preventDefault:noop});
advance(30);draw();assert(p.vx<0);
down('jump');advance(15);draw();assert(!p.on);
assert.equal(hero.id,'deer');
pause();
const frozenPlayer={...p};
assert.equal($('heroes').hidden,false);
$('elfChoice').onclick();
draw();pause();draw();
assert.deepEqual(p,frozenPlayer);
assert.equal(hero.id,'elf');
assert.equal($('heroes').hidden,true);
change('home');
prefs.set(heroKey,'invalid');assert.equal(savedHero().id,'santa');
const storage={...localStorage};
localStorage.setItem=localStorage.getItem=()=>{throw Error('disabled')};
$('deerChoice').onclick();assert.equal(hero.id,'deer');
assert.equal(savedHero().id,'santa');
Object.assign(localStorage,storage);
console.log('Selection, keyboard, storage and mid-jump pause passed.');

// The extra gesture margin is exclusive to tablet fullscreen in either orientation.
for (const [w,h,full,raised] of [
  [393,852,true,false],[844,390,true,false],[960,600,false,false],
  [960,600,true,true],[800,1280,true,true],[1280,800,false,false]
]) {
  innerWidth=w;innerHeight=h;document.fullscreenElement=full?{}:null;layout();
  assert.equal($('pad').classList.raised,raised);
  if (raised) assert(base/H < .73);
}
innerWidth=393;innerHeight=852;layout();
console.log('Fullscreen tablet controls and unchanged phone layout passed.');

assert.equal(levels.length,5);
const giftCounts = [16,18,27,31,35];
for (let i=0; i<levels.length; i++) {
  for (let pre=8; pre<=38; pre+=2) {
    change('home');
    const choice=heroes[(pre/2)%heroes.length];
    $(choice.id+'Choice').onclick();
    begin(i);
    assert.equal(gifts.length,giftCounts[i]);
    runCourse(pre);
    assert.equal(hero,choice);
  }
  console.log('Level',i+1,': 16 routes completed');
}

// Brief touchscreen presses can collect every present in both new stages.
innerWidth=844; innerHeight=390; layout();
for (const i of [3,4]) {
  begin(i);
  const blocks=platforms.filter(b=>b.w===BLOCK);
  assert.equal(blocks.length,i===3 ? 5 : 9);
  assert(blocks.every(b=>b.h===BLOCK));
  assert.equal(flags.length,2);
  assert.equal(kobolds.length,3);
  runCourse(12,0);
  assert.equal(score,gifts.length);
}

// Wind-up, jump, pause, stomp, side contact, checkpoint and retry.
begin(3);
const enemy=kobolds[0];
advance(110);
assert(enemy.crouch);
advance(30);
assert(enemy.y<enemy.floor);
pause();
const frozen=enemy.y;
advance(120);
assert.equal(enemy.y,frozen);
pause();
p.x=enemy.x; p.y=enemy.y-20; p.vy=160; p.on=false;
advance(3);
assert(enemy.dead && p.vy<0);
assert.equal(hearts,3);
begin(4);
p.x=kobolds[0].x; p.y=kobolds[0].floor;
advance(2);
assert.equal(hearts,2);
assert.equal(kobolds[0].dead,false);
p.x=flags[0].x; p.y=flags[0].y; p.vx=p.vy=0;
advance(1);
assert.equal(checkpoint,flags[0].x);
assert.equal(hearts,3);
p.y=150;
advance(60);
assert.equal(p.x,checkpoint);
assert.equal(hearts,2);

begin(0); down('right'); advance(90);
assert.equal(score,1);
pause();
const before=p.x;
advance(120);
assert.equal(p.x,before);
pause();
for (let i=0;i<3;i++) {
  down('right'); advance(325); up('right');
}
assert.equal(mode,'lost');
const beforeRetry=hero;
activate();
assert.equal(hero,beforeRetry);
assert.equal(hearts,3);
assert.equal(score,0);

// Campaign progression must include levels four and five exactly once.
change('home'); $('deerChoice').onclick(); activate();
let earned=0;
for (let i=0;i<levels.length;i++) {
  assert.equal(level,i);
  assert.equal(hero.id,'deer');
  runCourse(12);
  assert.equal($('family').hidden,i!==4);
  assert.equal($('menu').classList.finale,i===4);
  earned+=score;
  if (mode==='clear') activate();
}
assert.equal(mode,'won');
assert.equal($('family').src,'winter.webp');
assert.equal($('credit').hidden,true);
innerWidth=393;innerHeight=852;layout();
assert.equal($('family').hidden,false);
assert.equal(bank+score,earned);
assert.equal(bankTotal+gifts.length,127);
activate();
assert.equal($('family').hidden,true);
assert.equal($('menu').classList.finale,false);
assert.equal(level,0);
assert.equal(bank+bankTotal,0);
console.log('Touch, enemy, checkpoint, pause, retry and campaign tests passed.');
`);
