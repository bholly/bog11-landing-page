const fs=require("fs"),assert=require("node:assert");
const dummy=()=>{},gc=new Proxy({},{get:(_,k)=>k==='createLinearGradient'||k==='createRadialGradient'?()=>({addColorStop:dummy}):dummy});
function el(id){return {id,style:{},children:[],classList:{add:dummy,remove:dummy},setAttribute:dummy,getContext:()=>gc,...(id?{firstChild:el()}:{} )}}
const elements={},document={getElementById:id=>elements[id]??=el(id),createElement:()=>el(),addEventListener:dummy},addEventListener=dummy,matchMedia=()=>({matches:true}),requestAnimationFrame=dummy,innerWidth=393,innerHeight=852;
let js=fs.readFileSync('public/santa/index.html','utf8').split('<script>')[1].split('</script>')[0];
eval(js+`
function advance(n){for(let i=0;i<n;i++){clock+=1/120;update(1/120)}}
function trial(i,pre){begin(i);down('right');let jumps=0;
 for(let f=0;f<4500&&mode==='play';f++){
 if(p.on){
 let b=platforms.find(b=>p.x+6>b.x&&p.x-6<b.x+b.w&&p.y===b.y);
 if(b&&b.x+b.w-p.x<pre&&b!==platforms.at(-1)){down('jump');jumps++}
 }
 advance(1);
 }
 draw();return [mode,hearts,score,gifts.length,jumps,Math.round(p.x),goal]
}
for(let i=0;i<3;i++){let ok=0,best=0;for(let pre=8;pre<=38;pre+=2){let result=trial(i,pre);if(result[0]=== (i===2?'won':'clear')){ok++;best=Math.max(best,result[2])} if(pre===20)console.log('Level',i+1, result)}
 assert(ok===16);console.log('Finished',ok,'out of 16 routes. Best',best,'out of',gifts.length);}
begin(0);down('right');advance(90);assert.equal(score,1);change('paused');let before=p.x;advance(120);assert.equal(p.x,before);change('play');for(let i=0;i<3;i++){down('right');advance(325);up('right')}console.log('fall',mode,hearts);assert.equal(mode,'lost');activate();assert.equal(hearts,3);assert.equal(score,0);
`)
