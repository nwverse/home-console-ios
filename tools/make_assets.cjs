// 生成 App 图标和应用图标（PNG）。用法：node tools/make_assets.cjs <svg 目录>
const { chromium } = require('playwright');
const fs=require('fs'),path=require('path');
const A=path.join(__dirname,'..','Assets.xcassets'),SVG=process.argv[2];
const MAP={adguard:'adguard-home',bazarr:'bazarr',dozzle:'dozzle',jellyfin:'jellyfin',kavita:'kavita',kopia:'kopia',router:'openwrt',prowlarr:'prowlarr',qbittorrent:'qbittorrent',scrutiny:'scrutiny',sonarr:'sonarr',syncthing:'syncthing',unraid:'unraid',uptimekuma:'uptime-kuma',vaultwarden:'vaultwarden'};
const w=(p,o)=>{fs.mkdirSync(path.dirname(p),{recursive:true});fs.writeFileSync(p,typeof o==='string'||Buffer.isBuffer(o)?o:JSON.stringify(o,null,1))};
const info={author:'xcode',version:1};
const color=(n,l,d)=>{const c=h=>({'color-space':'srgb',components:{red:'0x'+h.slice(0,2),green:'0x'+h.slice(2,4),blue:'0x'+h.slice(4,6),alpha:'1.000'}});
 w(path.join(A,n+'.colorset','Contents.json'),{colors:[{idiom:'universal',color:c(l)},{idiom:'universal',appearances:[{appearance:'luminosity',value:'dark'}],color:c(d)}],info})};
// 自己画的图标：屋顶 + 三个连在一起的节点
const ICON=`<svg xmlns="http://www.w3.org/2000/svg" width="1024" height="1024" viewBox="0 0 1024 1024">
<defs><linearGradient id="b" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#16243a"/><stop offset="1" stop-color="#080d17"/></linearGradient>
<linearGradient id="m" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#a4f3d6"/><stop offset="1" stop-color="#55d3aa"/></linearGradient></defs>
<rect width="1024" height="1024" fill="url(#b)"/>
<path d="M226 486 512 246 798 486V716a62 62 0 0 1-62 62H288a62 62 0 0 1-62-62Z" fill="none" stroke="url(#m)" stroke-width="56" stroke-linejoin="round" stroke-linecap="round"/>
<path d="M512 482V566M512 566 398 652M512 566 626 652" stroke="#5d7391" stroke-width="26" stroke-linecap="round"/>
<circle cx="512" cy="470" r="44" fill="#eafff7"/><circle cx="392" cy="656" r="40" fill="#7fe8c4"/><circle cx="632" cy="656" r="40" fill="#7fe8c4"/></svg>`;
(async()=>{const b=await chromium.launch({channel:'chrome'});const pg=await b.newPage();
 const shot=async(svg,s,transparent)=>{await pg.setViewportSize({width:s,height:s});await pg.setContent(`<style>*{margin:0}body{width:${s}px;height:${s}px;overflow:hidden}img{width:${s}px;height:${s}px;object-fit:contain;display:block}</style><img src="data:image/svg+xml;base64,${Buffer.from(svg).toString('base64')}">`);await pg.waitForTimeout(150);return pg.screenshot({omitBackground:transparent})};
 w(path.join(A,'Contents.json'),{info});
 w(path.join(A,'AppIcon.appiconset','icon-1024.png'),await shot(ICON,1024,false));
 w(path.join(A,'AppIcon.appiconset','Contents.json'),{images:[{filename:'icon-1024.png',idiom:'universal',platform:'ios',size:'1024x1024'}],info});
 for(const [k,f] of Object.entries(MAP)){const s=fs.readFileSync(path.join(SVG,f+'.svg'),'utf8'),d=path.join(A,'app-'+k+'.imageset');
  w(path.join(d,k+'.png'),await shot(s,144,true));w(path.join(d,'Contents.json'),{images:[{filename:k+'.png',idiom:'universal',scale:'3x'}],info})}
 color('AccentColor','0F8A66','7FE8C4');color('LaunchBackground','F2F5F8','0A0F1A');
 await b.close()})();
