# On the switch, in enable mode:   tclsh usbflash0:install.tcl      (or flash:install.tcl)
# Puts the agent and its page on the flash, looks for the UniFi controller and makes IOS start it. Run it again to update.
# 2960x/build.sh puts the page of the switch in here.
# IOS has Tcl 8.3.4: no eq, ne, dict or {*}.
# on a real switch, flush fails once ios_config has been used ("bad file number"); so it may, and nothing is asked after that
set PAGE {<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<meta name="color-scheme" content="light dark">
<title>Project UniFied</title>
<!-- unifi-web -->
<link rel="icon" href="data:image/svg+xml,%3Csvg xmlns='http://www.w3.org/2000/svg' viewBox='0 0 32 32'%3E%3Cpath d='M3 3h5.5v12.5h3V19h3v3h3v-3h3v-3.5h3V3H29v14a13 13 0 0 1-26 0z' fill='%235aa5ff'/%3E%3Cpath d='M8.73 27.77L14.5 22h3v-3h3v-3l.5-.5h2.5V13L29 7.5V17A13 13 0 0 1 8.73 27.77z' fill='%23006fff'/%3E%3C/svg%3E">
<style>
:root{--bg:#f4f5f6;--card:#fff;--line:#e4e6e9;--text:#212327;--soft:#6a717a;--blue:#006fff;--blue2:#005ed9;--join:#5aa5ff;--on:#fff;--tint:#e8f1ff;--field:#f1f2f4;--ok:#2f9e5a;--warn:#c47a00;--bad:#d9363e;--badtint:#fdecec;--hole:#24262a;--shadow:0 1px 2px rgba(20,25,35,.05)}
@media (prefers-color-scheme:dark){:root{--bg:#131416;--card:#1c1e21;--line:#2c2f34;--text:#e8eaed;--soft:#9aa1ab;--blue:#4797ff;--blue2:#6aabff;--join:#9cc8ff;--on:#08131f;--tint:#172a45;--field:#26292e;--ok:#4cc27c;--warn:#e5a33a;--bad:#f0686e;--badtint:#3a1f22;--hole:#4a4e55;--shadow:none}}
*{box-sizing:border-box}
html,body{margin:0;height:100%}
body{background:var(--bg);color:var(--text);font:14px/1.5 "UI Sans","Lato",system-ui,-apple-system,"Segoe UI",Roboto,sans-serif;-webkit-font-smoothing:antialiased}
[hidden]{display:none!important}
.defs{position:absolute}
h1,h2,p{margin:0}
h1{font-size:20px;font-weight:700;letter-spacing:-.01em}
h2{font-size:15px;font-weight:700}
.soft{color:var(--soft)}
code{font:12.5px ui-monospace,Consolas,Menlo,monospace;color:var(--text)}
button{font:inherit;font-weight:600;border:0;border-radius:6px;padding:8px 16px;min-height:36px;background:var(--blue);color:var(--on);cursor:pointer}
button:hover{background:var(--blue2)}
button:disabled{opacity:.45;cursor:default}
button.quiet{background:none;color:var(--blue);border:1px solid var(--line)}
button.quiet:hover{background:var(--tint)}
button.danger{background:none;color:var(--bad);border:1px solid var(--line)}
button.danger:hover{background:var(--badtint)}
:focus-visible{outline:2px solid var(--blue);outline-offset:2px}
label.f{display:block;font-weight:600;font-size:13px;margin-top:14px}
input[type=text],input[type=password],select{display:block;width:100%;margin-top:5px;font:inherit;font-size:15px;font-weight:400;color:var(--text);background:var(--field);border:1px solid transparent;border-radius:6px;padding:9px 11px}
input[type=text]:focus,input[type=password]:focus,select:focus{outline:0;border-color:var(--blue);background:var(--card)}
input:disabled{opacity:.6}
.err{color:var(--bad);margin-top:10px}
.err:empty{margin-top:0}
.logo{aspect-ratio:213/32;height:26px;width:auto;flex:none;display:block}
.gate{min-height:100%;display:grid;place-items:center;padding:24px 16px}
.gate form{width:100%;max-width:360px;background:var(--card);border:1px solid var(--line);border-radius:12px;padding:32px 28px 26px;box-shadow:var(--shadow);text-align:center}
.gate .logo{height:34px;margin:0 auto 22px}
.gate label{text-align:left}
.gate button{width:100%;margin-top:18px}
header{height:52px;display:flex;align-items:center;gap:10px;padding:0 20px;background:var(--card);border-bottom:1px solid var(--line);position:sticky;top:0;z-index:2}
header .at{color:var(--soft);border-left:1px solid var(--line);padding-left:14px;margin-left:4px;min-width:0;overflow:hidden;text-overflow:ellipsis;white-space:nowrap}
header .r{margin-left:auto}
header .r button{background:none;color:var(--soft);padding:6px 8px;min-height:0}
header .r button:hover{color:var(--text)}
.app{display:flex;max-width:1220px}
nav{width:190px;flex:none;padding:18px 10px;display:flex;flex-direction:column;gap:2px;position:sticky;top:52px;align-self:flex-start}
nav button{display:flex;align-items:center;gap:10px;background:none;color:var(--soft);text-align:left;padding:8px 12px}
nav button svg{width:18px;height:18px;flex:none}
nav button:hover{background:var(--field);color:var(--text)}
nav button[aria-current=page]{background:var(--tint);color:var(--blue)}
main{flex:1;min-width:0;padding:22px 20px 60px}
main>section>h1{margin-bottom:16px}
.card{background:var(--card);border:1px solid var(--line);border-radius:10px;box-shadow:var(--shadow);padding:20px;margin-bottom:16px}
.card>p{margin-top:4px;max-width:66ch}
.state{display:flex;align-items:center;gap:8px;font-weight:600;margin-bottom:6px}
.dot{width:8px;height:8px;border-radius:50%;background:var(--soft);flex:none}
.dot.ok{background:var(--ok)}.dot.warn{background:var(--warn)}.dot.bad{background:var(--bad)}
.dot.seek{background:var(--blue);animation:p 1.4s ease-in-out infinite}
@keyframes p{50%{opacity:.25}}
@media (prefers-reduced-motion:reduce){.dot.seek{animation:none}}
.two{display:grid;grid-template-columns:1fr 1fr;gap:16px;margin-bottom:16px}
.two .card{margin-bottom:0}
dl{margin:10px 0 0;display:grid;grid-template-columns:auto 1fr;gap:7px 20px}
dt{color:var(--soft)}
dd{margin:0;text-align:right;overflow-wrap:anywhere;font-variant-numeric:tabular-nums}
#pfacts{max-width:460px}
#phint{margin-top:12px}
.bar{height:6px;border-radius:3px;background:var(--field);overflow:hidden;margin-top:14px}
.bar i{display:block;height:100%;width:0;background:var(--blue)}
.face{overflow-x:auto;padding:3px;margin:0 -3px}
.state~.face{margin-top:15px}
.front{position:relative;aspect-ratio:890/88;min-width:700px}
.front>svg{position:absolute;inset:0;width:100%;height:100%;display:block}
.front button{position:absolute;min-height:0;padding:0;border-radius:3px;background:none;color:#4a4e55;font-size:10px;font-weight:700;line-height:1;font-variant-numeric:tabular-nums}
.front button svg{position:absolute;inset:0;width:100%;height:100%;overflow:visible}
.front button:hover,.front button:focus-visible{background:none;box-shadow:0 0 0 2px #9fc6ff;z-index:1}
.front button[aria-pressed=true]{box-shadow:0 0 0 2px #fff,0 0 0 4px var(--blue);z-index:1}
.front span{position:relative;color:#eef0f3;text-shadow:0 0 2px #000,0 0 2px #000;opacity:0}
.front button:hover span,.front [aria-pressed=true] span,#portpage .front span{opacity:1}
.front b{position:absolute;right:0;top:-1px;font-size:9px;line-height:1;color:#ffd83d;text-shadow:0 0 2px #000,0 0 2px #000}
.front .s100{color:#f0a32c}.front .s1000{color:#3ccb74}.front .s10000{color:#4a97ff}.front .bad{color:#ff5a5f}
.front .up{outline:2px dotted #fff;outline-offset:-1px}
.legend .s100{background:#f0a32c}.legend .s1000{background:#3ccb74}.legend .s10000{background:#4a97ff}.legend .bad{background:#ff5a5f}
.legend{list-style:none;margin:12px 0 0;padding:0;display:flex;flex-wrap:wrap;gap:4px 18px;color:var(--soft);font-size:12.5px}
.legend i{display:inline-block;width:10px;height:10px;border-radius:3px;background:var(--hole);margin-right:6px;vertical-align:-1px}
.scroll{overflow-x:auto}
table{border-collapse:collapse;width:100%}
th{font-size:12px;font-weight:600;color:var(--soft);text-align:left;padding:0 14px 8px 0;white-space:nowrap}
td{padding:7px 14px 7px 0;border-top:1px solid var(--line);white-space:nowrap;font-variant-numeric:tabular-nums}
td.n,th.n{text-align:right;padding-right:0}
td button{background:none;color:var(--blue);padding:0;min-height:0}
td button:hover{background:none;text-decoration:underline}
td:nth-child(2){max-width:240px;overflow:hidden;text-overflow:ellipsis}
tr.sel td{background:var(--tint)}
.row{display:flex;gap:10px;flex-wrap:wrap;margin-top:16px;align-items:center}
.row:empty{display:none}
.check{display:flex;gap:9px;align-items:flex-start;margin-top:14px;cursor:pointer}
.check input{accent-color:var(--blue);width:16px;height:16px;margin:3px 0 0}
.note{border-radius:8px;padding:11px 14px;margin:0 0 16px;background:var(--tint)}
.note.bad{background:var(--badtint);color:var(--bad)}
.line{display:flex;gap:16px;align-items:center;justify-content:space-between;padding:14px 0;border-top:1px solid var(--line)}
.line:first-of-type{margin-top:8px}
.line:last-child{padding-bottom:0}
.line.top{margin-top:20px}
.line button{flex:none}
#notes{margin:12px 0 0;padding-left:20px}
#notes:empty{display:none}
#plan{margin-top:14px}
#plan pre,details pre{background:var(--field);border-radius:6px;padding:10px 12px;margin:8px 0}
summary{cursor:pointer;padding:6px 0;font-weight:600}
summary span{font-weight:400;color:var(--soft)}
pre{margin:0;font:12px/1.6 ui-monospace,Consolas,Menlo,monospace;white-space:pre-wrap;overflow-wrap:anywhere;max-height:65vh;overflow:auto}
.narrow{max-width:360px}
#toast{position:fixed;left:50%;bottom:24px;transform:translateX(-50%);max-width:90vw;background:var(--text);color:var(--bg);border-radius:8px;padding:10px 16px;z-index:5}
#toast:empty{display:none}
@media (max-width:760px){
.app{display:block}
nav{width:auto;flex-direction:row;overflow-x:auto;padding:8px 10px;background:var(--bg);z-index:1}
nav button{padding:8px 11px;flex:none}
nav button svg{display:none}
main{padding:12px 12px 48px}
.two{grid-template-columns:1fr}
header .at{display:none}
}
.offer{display:flex;gap:16px;align-items:center;justify-content:space-between;border-color:var(--blue)}
.offer button{flex:none}
#umode{margin-top:18px;border-top:1px solid var(--line);padding-top:4px}
#unews{margin-top:8px}
#uhand{margin-top:16px}
#uhand p{margin-top:8px;max-width:64ch}
a{color:var(--blue)}
</style>
</head>
<body>
<svg class="defs" width="0" height="0" aria-hidden="true">
<defs><linearGradient id="grey" x2="0" y2="1"><stop offset="0" stop-color="#888b92"/><stop offset=".1" stop-color="#74777e"/><stop offset="1" stop-color="#63666d"/></linearGradient><linearGradient id="dark" x2="0" y2="1"><stop offset="0" stop-color="#55565c"/><stop offset=".1" stop-color="#3d3e44"/><stop offset="1" stop-color="#313237"/></linearGradient><linearGradient id="shield" x2="0" y2="1"><stop offset="0" stop-color="#b7b9bd"/><stop offset=".5" stop-color="#f1f2f3"/><stop offset="1" stop-color="#b7b9bd"/></linearGradient><pattern id="holes" width="6" height="6" patternUnits="userSpaceOnUse"><path fill="#26282c" d="M1 1h3.6v3.6H1z"/></pattern></defs>
<symbol id="logo" viewBox="0 0 213 32"><path d="M3 3h5.5v12.5h3V19h3v3h3v-3h3v-3.5h3V3H29v14a13 13 0 0 1-26 0z" fill="var(--join)"/><path d="M8.73 27.77L14.5 22h3v-3h3v-3l.5-.5h2.5V13L29 7.5V17A13 13 0 0 1 8.73 27.77z" fill="var(--blue)"/><path fill="currentColor" d="M41.75 7.5V24.1H45.76V7.5ZM44.27 10.8H47.52Q48.73 10.8 49.41 11.34Q50.1 11.89 50.1 12.93Q50.1 13.95 49.41 14.5Q48.73 15.04 47.52 15.04H44.27V18.34H47.52Q49.63 18.34 51.06 17.69Q52.5 17.03 53.23 15.81Q53.97 14.59 53.97 12.93Q53.97 11.22 53.23 10.01Q52.5 8.8 51.06 8.15Q49.63 7.5 47.52 7.5H44.27ZM59.81 13.19H56.27V24.1H59.81ZM62.96 16.89 64.5 13.83Q64.22 13.4 63.67 13.17Q63.13 12.93 62.53 12.93Q61.63 12.93 60.8 13.52Q59.97 14.12 59.46 15.14Q58.95 16.16 58.95 17.46L59.81 18.72Q59.81 17.93 60.02 17.39Q60.23 16.84 60.64 16.56Q61.04 16.27 61.56 16.27Q62.04 16.27 62.36 16.44Q62.68 16.61 62.96 16.89ZM65.48 18.65Q65.48 20.35 66.29 21.63Q67.09 22.91 68.51 23.63Q69.94 24.34 71.72 24.34Q73.49 24.34 74.91 23.63Q76.32 22.91 77.14 21.63Q77.95 20.35 77.95 18.65Q77.95 16.91 77.14 15.63Q76.32 14.35 74.91 13.64Q73.49 12.93 71.72 12.93Q69.94 12.93 68.51 13.64Q67.09 14.35 66.29 15.63Q65.48 16.91 65.48 18.65ZM69.16 18.65Q69.16 17.79 69.51 17.18Q69.87 16.56 70.44 16.23Q71 15.89 71.72 15.89Q72.4 15.89 72.99 16.23Q73.57 16.56 73.91 17.18Q74.25 17.79 74.25 18.65Q74.25 19.5 73.91 20.1Q73.57 20.71 72.99 21.04Q72.4 21.37 71.72 21.37Q71 21.37 70.44 21.04Q69.87 20.71 69.51 20.1Q69.16 19.5 69.16 18.65ZM79.88 9.09Q79.88 9.94 80.48 10.49Q81.09 11.03 81.97 11.03Q82.82 11.03 83.42 10.49Q84.03 9.94 84.03 9.09Q84.03 8.24 83.42 7.7Q82.82 7.17 81.97 7.17Q81.09 7.17 80.48 7.7Q79.88 8.24 79.88 9.09ZM78.03 25.93 76.58 28.56Q76.87 28.82 77.26 29.1Q77.65 29.39 78.23 29.58Q78.81 29.77 79.59 29.77Q80.97 29.77 81.88 29.27Q82.8 28.77 83.26 27.88Q83.72 26.99 83.72 25.81V13.19H80.26V24.91Q80.26 25.48 80.14 25.83Q80.02 26.19 79.76 26.36Q79.5 26.54 79.12 26.54Q78.79 26.54 78.52 26.38Q78.24 26.21 78.03 25.93ZM92.31 24.34Q94.4 24.34 95.86 23.53Q97.31 22.72 98.17 21.11L94.97 20.33Q94.56 21.04 93.89 21.4Q93.21 21.75 92.26 21.75Q91.43 21.75 90.86 21.38Q90.29 21.02 90.01 20.31Q89.73 19.59 89.73 18.6Q89.75 17.51 90.02 16.78Q90.29 16.06 90.84 15.71Q91.39 15.35 92.19 15.35Q92.83 15.35 93.31 15.63Q93.78 15.92 94.04 16.44Q94.3 16.96 94.3 17.67Q94.3 17.84 94.22 18.09Q94.14 18.34 94.02 18.5L94.87 17.41H88.14V19.4H98.1Q98.14 19.24 98.14 18.99Q98.14 18.74 98.14 18.48Q98.14 16.72 97.46 15.49Q96.77 14.26 95.46 13.61Q94.16 12.95 92.26 12.95Q90.37 12.95 88.98 13.64Q87.59 14.33 86.86 15.61Q86.12 16.89 86.12 18.65Q86.12 20.38 86.88 21.66Q87.64 22.94 89.03 23.64Q90.41 24.34 92.31 24.34ZM103.46 18.65Q103.46 17.84 103.84 17.2Q104.22 16.56 104.9 16.18Q105.57 15.8 106.35 15.8Q106.95 15.8 107.56 15.99Q108.18 16.18 108.71 16.54Q109.25 16.89 109.58 17.41V13.9Q109.01 13.5 108.16 13.23Q107.3 12.95 106.07 12.95Q104.27 12.95 102.83 13.67Q101.4 14.38 100.58 15.65Q99.76 16.91 99.76 18.65Q99.76 20.35 100.58 21.63Q101.4 22.91 102.83 23.63Q104.27 24.34 106.07 24.34Q107.3 24.34 108.16 24.06Q109.01 23.79 109.58 23.34V19.86Q109.25 20.38 108.74 20.73Q108.23 21.09 107.62 21.29Q107.02 21.49 106.35 21.49Q105.57 21.49 104.9 21.14Q104.22 20.78 103.84 20.15Q103.46 19.52 103.46 18.65ZM110.98 13.19V16.16H118.29V13.19ZM112.9 9.4V24.1H116.34V9.4ZM126.68 7.5h3.54V16.3a4.27 4.27 0 0 0 8.53 0V7.5h3.54V16.3a7.8 7.8 0 0 1 -15.6 0zM152.47 17.46V24.1H156.19V17.08Q156.19 15.11 155.27 14.02Q154.34 12.93 152.3 12.93Q151.09 12.93 150.27 13.43Q149.46 13.93 148.98 14.83V13.19H145.38V24.1H148.98V17.46Q148.98 16.82 149.22 16.37Q149.46 15.92 149.88 15.68Q150.31 15.44 150.88 15.44Q151.73 15.44 152.1 15.97Q152.47 16.49 152.47 17.46ZM158.9 9.09Q158.9 9.94 159.52 10.49Q160.13 11.03 160.99 11.03Q161.86 11.03 162.47 10.49Q163.07 9.94 163.07 9.09Q163.07 8.24 162.47 7.7Q161.86 7.17 160.99 7.17Q160.13 7.17 159.52 7.7Q158.9 8.24 158.9 9.09ZM159.26 13.19V24.1H162.72V13.19ZM168.77 10.94H176.19V7.5H168.77ZM168.77 17.44H175.96V14.21H168.77ZM166.11 7.5V24.1H169.96V7.5ZM178.76 9.09Q178.76 9.94 179.38 10.49Q179.99 11.03 180.85 11.03Q181.72 11.03 182.33 10.49Q182.93 9.94 182.93 9.09Q182.93 8.24 182.33 7.7Q181.72 7.17 180.85 7.17Q179.99 7.17 179.38 7.7Q178.76 8.24 178.76 9.09ZM179.11 13.19V24.1H182.58V13.19ZM191.17 24.34Q193.25 24.34 194.71 23.53Q196.17 22.72 197.02 21.11L193.82 20.33Q193.42 21.04 192.74 21.4Q192.07 21.75 191.12 21.75Q190.29 21.75 189.72 21.38Q189.15 21.02 188.87 20.31Q188.58 19.59 188.58 18.6Q188.61 17.51 188.88 16.78Q189.15 16.06 189.7 15.71Q190.24 15.35 191.05 15.35Q191.69 15.35 192.16 15.63Q192.64 15.92 192.9 16.44Q193.16 16.96 193.16 17.67Q193.16 17.84 193.08 18.09Q192.99 18.34 192.87 18.5L193.73 17.41H186.99V19.4H196.95Q197 19.24 197 18.99Q197 18.74 197 18.48Q197 16.72 196.31 15.49Q195.62 14.26 194.32 13.61Q193.02 12.95 191.12 12.95Q189.22 12.95 187.83 13.64Q186.45 14.33 185.71 15.61Q184.98 16.89 184.98 18.65Q184.98 20.38 185.74 21.66Q186.49 22.94 187.88 23.64Q189.27 24.34 191.17 24.34ZM207.58 5.6V24.1H211.16V5.6ZM198.67 18.65Q198.67 20.47 199.41 21.74Q200.16 23.01 201.34 23.67Q202.53 24.34 203.86 24.34Q205.23 24.34 206.29 23.65Q207.34 22.96 207.96 21.68Q208.58 20.4 208.58 18.65Q208.58 16.87 207.96 15.6Q207.34 14.33 206.29 13.64Q205.23 12.95 203.86 12.95Q202.53 12.95 201.34 13.62Q200.16 14.28 199.41 15.54Q198.67 16.8 198.67 18.65ZM202.44 18.65Q202.44 17.79 202.79 17.16Q203.15 16.54 203.74 16.19Q204.33 15.85 205.04 15.85Q205.66 15.85 206.24 16.18Q206.82 16.51 207.2 17.14Q207.58 17.77 207.58 18.65Q207.58 19.52 207.2 20.15Q206.82 20.78 206.24 21.11Q205.66 21.44 205.04 21.44Q204.33 21.44 203.74 21.1Q203.15 20.76 202.79 20.13Q202.44 19.5 202.44 18.65Z"/></symbol>
</svg>

<div id="gate" class="gate" hidden>
<form id="login">
<svg class="logo" role="img" aria-label="Project UniFied"><use href="#logo"/></svg>
<h1 class="product">Switch</h1>
<p class="soft">Sign in to this switch</p>
<label class="f">Password<input type="password" id="pw" autocomplete="current-password" required></label>
<p class="err" id="login-msg" role="alert"></p>
<button>Sign In</button>
</form>
</div>

<div id="app" hidden>
<header><svg class="logo" role="img" aria-label="Project UniFied"><use href="#logo"/></svg><span class="product at">Switch</span><span class="r"><button id="out" hidden>Sign Out</button></span></header>
<div class="app">
<nav aria-label="Pages">
<button data-p="overview"><svg viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round"><rect x="2.5" y="6" width="15" height="8" rx="2"/><path d="M6 9v2M9 9v2M12 9v2"/></svg>Overview</button>
<button data-p="portpage"><svg viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linejoin="round"><path d="M4 4h12v9h-3v3H7v-3H4z"/></svg>Ports</button>
<button data-p="unifi"><svg viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round"><circle cx="10" cy="14.5" r="1.6"/><path d="M6.4 11a5.2 5.2 0 0 1 7.2 0M3.6 8a9.2 9.2 0 0 1 12.8 0"/></svg>UniFi</button>
<button data-p="settings"><svg viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round"><path d="M3 6h7M14.5 6H17M3 14h2.5M10 14h7"/><circle cx="12.2" cy="6" r="2.2"/><circle cx="7.8" cy="14" r="2.2"/></svg>Settings</button>
<button data-p="logpage"><svg viewBox="0 0 20 20" fill="none" stroke="currentColor" stroke-width="1.7" stroke-linecap="round"><path d="M4 5h12M4 10h12M4 15h7"/></svg>Log</button>
</nav>
<main>
<p class="note bad" id="alert" role="alert" hidden></p>

<section id="overview" hidden>
<div class="card offer" id="offer" hidden><div><b></b><p class="soft"></p></div><button id="oshow">Show update</button></div>
<div class="card">
<div class="state"><span class="dot" id="dot"></span><span id="state">Reading the switch</span></div><h1 class="product">Switch</h1><p class="soft" id="about"></p>
<div class="face"></div><ul class="legend"><li><i class="s10000"></i>10 Gbps</li><li><i class="s1000"></i>1 Gbps</li><li><i class="s100"></i>100 Mbps or less</li><li><i></i>No link</li><li><i class="bad"></i>Off or blocked</li><li><b>&#9889;</b> Gives power</li></ul>
</div>
<div class="two">
<div class="card"><h2>Details</h2><dl id="details"></dl></div>
<div class="card"><h2>Now</h2><dl id="now"></dl><div id="poebar"><div class="bar"><i></i></div></div></div>
</div>
</section>

<section id="portpage" hidden>
<h1>Ports</h1>
<div class="card"><div class="face"></div></div>
<div class="card" id="port" hidden><h2 id="pname"></h2><dl id="pfacts"></dl><p class="soft" id="phint"></p><div class="row" id="pdo"></div></div>
<div class="card scroll"><table><thead><tr><th>Port<th>Name<th>Link<th>VLAN<th>Power<th class="n">Clients</tr></thead><tbody id="plist"></tbody></table></div>
</section>

<section id="unifi" hidden>
<h1>UniFi</h1>
<div class="card">
<h2>Controller</h2>
<p class="soft" id="cnow"></p>
<form id="cform" class="narrow">
<label class="check"><input type="radio" name="c" value="auto"><span>Find it automatically</span></label>
<label class="check"><input type="radio" name="c" value="ip"><span>Use this address</span></label>
<input type="text" id="caddr" inputmode="decimal" placeholder="192.168.1.10" aria-label="Address of the controller" autocomplete="off">
<p class="err" role="alert"></p>
<div class="row"><button>Save</button></div>
</form>
<div class="line top"><div><b>Forget the controller</b><br><span class="soft">Then it can be adopted again. Remove the switch in UniFi too. The settings on the switch stay.</span></div><button class="danger" id="forget">Forget</button></div>
</div>
<div class="card">
<h2>Who configures the switch</h2>
<p class="soft" id="anow"></p>
<div class="row"><button id="apply"></button><button class="quiet" id="compare">Show what UniFi would change</button></div>
<ul id="notes"></ul>
<div id="plan"></div>
</div>
<div class="card">
<h2>Way to your network</h2>
<p class="soft">The port towards your router. UniFi's port settings are never put on it, and it is never turned off.</p>
<form id="uform" class="narrow">
<label class="f">Uplink port<select id="uplink"></select></label>
<div id="guard" hidden><label class="f">Protected ports<input type="text" id="protected" placeholder="Gi1/0/48" autocomplete="off"></label><p class="soft">UniFi can never change these either. Put the port with the management cable here.</p></div>
<p class="err" role="alert"></p>
<div class="row"><button>Save</button></div>
</form>
</div>
</section>

<section id="settings" hidden>
<h1>Settings</h1>
<div class="card">
<h2>Switch</h2>
<div class="line"><div><b>Save the configuration</b><br><span class="soft">Else changes are gone after a restart.</span></div><button class="quiet" id="save">Save</button></div>
<div class="line" id="backupl"><div><b>Backup</b><br><span class="soft">A copy of the configuration on the switch's own memory.</span></div><button class="quiet" id="backup">Make Backup</button></div>
<div class="line"><div><b>Restart</b><br><span class="soft">The network behind it is gone for about 5 minutes. What is not saved is lost.</span></div><button class="danger" id="reload">Restart</button></div>
</div>
<div class="card" id="updates">
<h2 id="uname">Updates</h2>
<p class="soft" id="uabout"></p>
<p id="unews" hidden></p>
<p class="note bad" id="uerr" role="alert" hidden></p>
<div class="row"><button id="uinstall" hidden>Update</button><button class="quiet" id="ulook">Check now</button><span class="soft" id="udoing" role="status"></span></div>
<form id="umode">
<label class="check"><input type="radio" name="m" value="offer"><span>Tell me here and in UniFi<br><span class="soft">UniFi then shows its Update button for this switch. It is installed when that is pressed, here or in UniFi.</span></span></label>
<label class="check"><input type="radio" name="m" value="auto"><span>Install new versions by itself<br><span class="soft">Between 3 and 5 at night. The network goes on working meanwhile.</span></span></label>
<label class="check"><input type="radio" name="m" value="off"><span>No updates<br><span class="soft">Nothing is looked for or installed, also not when UniFi asks for it.</span></span></label>
</form>
<details id="uhand" hidden><summary>Update by hand</summary><p class="soft"></p></details>
</div>
<div class="card">
<h2>Options</h2>
<label class="check" id="savel"><input type="checkbox" id="autosave"><span>Save the configuration after each change by UniFi</span></label>
<label class="check"><input type="checkbox" id="mayrestart"><span>UniFi may restart the switch</span></label>
<label class="check" id="calml"><input type="checkbox" id="calm"><span>Report less often, which asks less of the switch</span></label>
<form id="oform" class="narrow" hidden>
<label class="f">Address shown in UniFi<input type="text" id="report_ip" placeholder="Chosen automatically" autocomplete="off"></label>
<label class="f">MAC address in UniFi<input type="text" id="mac" autocomplete="off"></label>
<label class="f">Ports to show<input type="text" id="shown" placeholder="All ports of the first switch" autocomplete="off"></label>
<p class="err" role="alert"></p>
<div class="row"><button>Save</button></div>
</form>
</div>
<div class="card" id="pass">
<h2>Password</h2>
<form id="pform" class="narrow" hidden>
<label class="f">Present password<input type="password" id="p0" autocomplete="current-password" required></label>
<label class="f">New password<input type="password" id="p1" autocomplete="new-password" minlength="10" maxlength="128" required></label>
<label class="f">Repeat it<input type="password" id="p2" autocomplete="new-password" required></label>
<p class="err" role="alert"></p>
<div class="row"><button>Change Password</button></div>
</form>
<p class="soft" id="ownpass" hidden>This page takes the users of the switch itself, the same as for SSH. To change a password, type on the switch: <code>configure terminal</code> and <code>username &lt;name&gt; privilege 15 secret &lt;new password&gt;</code>. To sign out, close the browser.</p>
</div>
<p class="soft">Project UniFied is free software under the GPL, without any warranty. Not made or supported by Ubiquiti or Cisco. <a href="https://github.com/HeyvaertSeppe/project-unified" target="_blank" rel="noreferrer noopener">Source, licences and help</a></p>
</section>

<section id="logpage" hidden><h1>Log</h1><div class="card"><pre id="log" tabindex="0"></pre></div></section>
</main>
</div>
</div>
<p id="toast" role="status"></p>
<script>
"use strict";
const backend = (() => {
let form = 0, slow = {}, slowAt = 0, state = {}, queue = Promise.resolve(), seen = null, asked = false;
const REPO = "https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/", FORMER = "https://raw.githubusercontent.com/HeyvaertSeppe/catalyst-unifi/main/";
const forms = [w => "/level/15/exec/-/" + w + "/CR", w => "/level/15/exec/-/" + w, w => "/exec/" + w + "/CR"];
const wait = ms => new Promise(r => setTimeout(r, ms));
function run(words) { const p = queue.then(() => ask(words)); queue = p.catch(() => {}); return p; }
async function ask(words) {
const path = words.split(" ").map(w => encodeURIComponent(w).replace(/%3A/g, ":")).join("/");
for (let n = 0; ; n++) {
let r;
try { r = await fetch(forms[form](path), { cache: "no-store", credentials: "same-origin" }); } catch (e) { throw Error("The switch does not answer. Trying again."); }
if (r.status === 401 || r.status === 403) throw Error("The switch does not let this user in. Sign in with a user that has privilege 15.");
const text = r.ok ? new DOMParser().parseFromString(await r.text(), "text/html").body.textContent.replace(/\r/g, "") : "";
if (r.ok && !/%\s?(Invalid input|Incomplete command|Unrecognized)/.test(text)) return text;
if (words !== "show version" || n === forms.length - 1) { if (r.ok) return ""; throw Error("The switch did not take: " + words); }
form = (form + 1) % forms.length;
}
}
const mac = m => m.replace(/[^0-9a-f]/gi, "").toLowerCase().replace(/(..)(?=.)/g, "$1:");
const pairs = t => { const o = {}; for (const m of t.matchAll(/^[ \t]*([a-z]+)=(.*?)[ \t]*$/gm)) if (m[1] !== "key") o[m[1]] = m[2]; return o; };
const host = u => (/^http:\/\/([^:/]+)/.exec(u || "") || [])[1] || "";
function version(t) {
const get = r => (r.exec(t) || [])[1] || "";
let up = 0; const line = get(/uptime is ([^\n]+)/);
for (const [u, s] of [["year", 31536000], ["week", 604800], ["day", 86400], ["hour", 3600], ["minute", 60]]) { const m = new RegExp("(\\d+) " + u).exec(line); if (m) up += m[1] * s; }
return { name: get(/^\s*(\S+) uptime is/m) || "Catalyst 2960-X", model: get(/Model number\s*:\s*(\S+)/i) || get(/(WS-C\S+)/), ios: get(/Version ([\w.()]+)/), mac: mac(get(/Base ethernet MAC Address\s*:\s*(\S+)/i)), serial: get(/System serial number\s*:\s*(\S+)/i), up };
}
function portList(t) {
const out = [];
for (const l of t.split("\n")) {
const m = /^\s*((?:Gi|Te)(\d+)\/0\/(\d+))\s+(.*?)\s*\b(connected|notconnect|disabled|err-disabled|monitoring|inactive|suspended|sfpAbsent|noOperMem|faulty)\s+(\S+)\s+(\S+)\s+(\S+)/.exec(l);
if (!m) continue;
const v = /(\d+)(G?)/.exec(m[8]);
out.push({ member: +m[2], te: m[1][0] === "T", no: +m[3], name: m[1], label: m[4], state: m[5], enable: m[5] !== "disabled", up: m[5] === "connected" || m[5] === "monitoring",
vlan: m[6] === "trunk" ? "Trunk" : m[6], duplex: !/half/.test(m[7]), speed: v ? v[1] * (v[2] ? 1000 : 1) : 0, macs: [], clients: 0, poe: null });
}
const first = Math.min(...out.map(p => p.member)), list = out.filter(p => p.member === first).sort((a, b) => a.te - b.te || a.no - b.no).slice(0, 52);
const copper = list.some(p => !p.te && p.no === 40) ? 48 : 24;
list.forEach((p, i) => { p.idx = i + 1; p.cage = p.te || p.no > copper; });
return list;
}
function power(t, ports) {
const poe = { budget: 0, used: 0 }, by = Object.fromEntries(ports.map(p => [p.name, p]));
for (const l of t.split("\n")) {
let m = /^\s*(\d+)\s+([\d.]+)\s+([\d.]+)\s+([\d.]+)\s*$/.exec(l);
if (m) { poe.budget += +m[2]; poe.used += +m[3]; continue; }
m = /^\s*(\S+)\s+(auto|static|off|never)\s+(\S+)\s+([\d.]+)\s+(.*\S)\s+(\S+)\s+[\d.]+\s*$/.exec(l);
if (m && by[m[1]]) by[m[1]].poe = { admin: m[2], on: m[3] === "on", watts: +m[4], device: m[5], class: m[6] };
}
return poe;
}
function clients(t, ports) {
const by = Object.fromEntries(ports.map(p => [p.name, p]));
for (const m of t.matchAll(/^\s*\d+\s+([0-9a-f]{4}\.[0-9a-f]{4}\.[0-9a-f]{4})\s+DYNAMIC\s+(\S+)/gim)) { const p = by[m[2]]; if (p) { p.macs.push(mac(m[1])); p.clients++; } }
}
const numbers = v => (String(v || "").match(/\d+/g) || []).concat(0, 0, 0, 0).slice(0, 4).map(Number);
const newer = (a, b) => { const x = numbers(a), y = numbers(b), i = x.findIndex((n, j) => n !== y[j]); return i >= 0 && x[i] > y[i]; };
async function look() {
try {
const own = (slow.set || {}).source, list = base => fetch(base + "dist/versions.txt", { cache: "no-store", credentials: "omit" });
let r = await list(own || REPO);
if (!own && r.status === 404) r = await list(FORMER);
const t = r.ok ? await r.text() : "";
const m = /^catalyst-2960x ([\d.]+) [^|\n]*\|(.*)$/m.exec(t);
if (m && /(^|\n)end\s*$/.test(t)) seen = { version: m[1], news: m[2].trim() };
} catch (e) { /* no way to the internet here */ }
}
function updates(own, mode) {
const u = slow.upd || {}, best = seen && newer(seen.version, u.version) ? seen : { version: u.version, news: u.news }, some = mode !== "off" && own && newer(best.version, own) ? best : null;
return { mode, checked: +u.checked || 0, error: some || mode !== "off" ? u.error : "", new: some, hand: some && u.error ? "The switch has to reach GitHub for this. If it cannot: take install.tcl and unifi2960x.tcl from the folder dist/2960x of github.com/HeyvaertSeppe/project-unified, put them on a USB stick in the switch, and type: tclsh usbflash0:install.tcl" : "" };
}
const files = t => { const s = pairs(t); return /^\s*end\s*$/m.test(t) && s.nr ? s : null; };
function make() {
const v = slow.version || {}, set = slow.set || {}, st = slow.state || {}, ports = slow.ports || [], log = slow.log || [], said = [...log].reverse();
const talk = said.find(l => /: (connected|being adopted|waiting: press|no answer from|no UniFi controller|the controller |found the UniFi|answer not readable|problem: )/.test(l)) || "", contact = talk.replace(/^.*?UNIFI: /, "").trim();
const adopted = st.adopted === "1", url = st.url || set.inform, applying = set.apply === "on" || (set.apply === "auto" && st.same === "1"), up = set.uplink || (slow.uplink || "");
ports.forEach(p => p.uplink = p.name === up);
return {
name: v.name || "Switch", model: v.model, version: v.ios && "IOS " + v.ios, shown_as: v.name ? (ports.some(p => p.idx === 48) ? "USW-Pro-48-PoE" : "USW-Pro-HD-24-PoE") : "", ip: location.hostname, mac: v.mac, serial: v.serial, uptime: v.up, agent: st.ver,
controller: host(url), auto: !set.inform, adopted, contact: /^(connected|being adopted)$/.test(contact) ? "" : contact, ok: adopted && (!contact || contact === "connected" || contact === "being adopted"),
problems: [slow.hot && "A temperature sensor is in the red.", slow.fan && "A fan has failed.", slow.none && "The agent has not started yet. It does so within five minutes after the installation."].filter(Boolean),
update: slow.set && updates(st.ver, set.update || "offer"), poe: slow.poe || { budget: 0, used: 0 }, temp: slow.temp, applying, waiting: set.apply === "auto" && !applying, ports, plan: null,
cfg: { uplink: set.uplink, restart: set.restart === "on", calm: set.pace === "calm" }, log
};
}
async function request(what, a, b) {
const id = String(Date.now() % 1e9), word = x => String(x === undefined || x === "" ? "x" : x).replace(/\//g, "-");
await run("event manager run unifi-web " + [id, what, word(a), word(b)].join(" "));
for (let i = 0; i < 90; i++) {
await wait(i < 10 ? 1500 : 3000);
const t = await run("more flash:unifi2960x.out").catch(() => ""), at = t.search(new RegExp("^\\s*id=" + id + "\\s*$", "m"));
if (at >= 0) { const m = /id=\d+[^\n]*\n([\s\S]*?)\n\s*end\s*(\n|$)/.exec(t.slice(at)); if (m) { const said = m[1].trim(); slowAt = 0; if (/^(Not done|No such|No backup|First set|Give the)/.test(said)) throw Error(said.replace(/^Not done: /, "")); return said; } }
}
throw Error("The agent did not answer. See the page Log.");
}
return {
every: 9000, more: false, finds: "Found automatically",
async status(part) {
if (!slow.version) { slow.version = version(await run("show version")); }
const ports = portList(await run("show interfaces status"));
if (!ports.length) throw Error("The switch does not show its ports to this page.");
const poe = power(await run("show power inline"), ports);
if (slow.macs) clients(slow.macs, ports);
slow.ports = ports; slow.poe = poe;
if (Date.now() - slowAt > 45000) {
if (!slow.set) part(make());
slow.set = pairs(await run("more flash:unifi2960x.set"));
const a = files(await run("more flash:unifi2960x.a")), b = files(await run("more flash:unifi2960x.b"));
const upd = await run("more flash:unifi2960x.upd"); slow.upd = /^\s*end\s*$/m.test(upd) ? pairs(upd) : null;
if (!asked && slow.set.update !== "off") { asked = true; look().then(() => part(make())); }
slow.state = a && b ? (+a.nr > +b.nr ? a : b) : a || b || {}; slow.none = !a && !b;
slow.log = (await run("show logging")).split("\n").filter(l => /UNIFI: /.test(l)).map(l => l.replace(/%SYS-\d-USERLOG_\w+: Message from tty\d+\(user id:[^)]*\): /, "").trim());
if (!slow.macs) part(make());
slow.macs = await run("show mac address-table dynamic"); ports.forEach(p => { p.macs = []; p.clients = 0; }); clients(slow.macs, ports);
const route = await run("show ip route"), gw = (/Gateway of last resort is ([\d.]+)/.exec(route) || /Default gateway is ([\d.]+)/i.exec(route) || [])[1], arp = await run("show ip arp"), hop = [gw, host(slow.state.url || slow.set.inform)].map(ip => ip && new RegExp("Internet\\s+" + ip.replace(/\./g, "\\.") + "\\s+\\S+\\s+([0-9a-f.]+)").exec(arp)).find(Boolean);
slow.uplink = hop ? (ports.find(p => p.macs.includes(mac(hop[1]))) || {}).name : slow.uplink;
const env = await run("show env all"); slow.temp = +(/System Temperature Value:\s*(\d+)/i.exec(env) || [])[1] || 0; slow.hot = /Temperature State:\s*RED/i.test(env); slow.fan = /FAN[^\n]*(FAULTY|NOT OK|FAILED)/i.test(env);
slowAt = Date.now();
}
return make();
},
async plan() {
const t = await request("plan"), plan = []; let at = null; const notes = [], text = [];
for (const l of t.split("\n")) {
const m = /^(\S[^:]*): (.*)$/.exec(l);
if (/^ {4}\S/.test(l) && at) at.lines.push(l.trim());
else if (/^(note|waiting): /.test(l)) { notes.push(l); at = null; }
else if (m && !/^No plan/.test(l)) plan.push(at = { where: m[1] === "switch" ? "Whole switch" : m[1] === "uplink" ? "Uplink" : m[1], what: m[2], lines: [] });
else if (l.trim()) { at = null; text.push(l.trim()); }
}
return { plan: plan.filter(p => p.lines.length), notes, plan_text: text[0] };
},
async act(what, d) {
if (what === "save") { await run("write memory"); return "Saved"; }
if (what === "port") return request("port", d.name, d.do);
if (what === "controller") return request("controller", d.address || "auto");
if (what === "uplink") return request("uplink", d.port || "auto");
if (what === "option") return d.name === "calm" ? request("pace", d.on ? "calm" : "fast") : request("restart", d.on ? "on" : "off");
if (what === "apply") return request("apply", d.on ? "on" : "off");
if (what === "update") {
if (d.do === "mode") return request("update", d.mode);
if (d.do === "look") { await look(); return request("update", "look"); }
const said = await request("update", "install");
for (let i = 0; i < 60 && / is in place/.test(said); i++) {
await wait(8000);
const t = await run("more flash:unifi2960x.try").catch(() => "");
if (/^\s*ok\s*$/m.test(t)) { location.reload(); break; }
if (/^\s*bad /m.test(t)) throw Error("The new version did not work on this switch, so the one before is back.");
}
return said;
}
if (what === "reload") { run("event manager run unifi-web " + Date.now() % 1e9 + " reload x x").catch(() => {}); await wait(4000); return "The switch restarts. This page comes back by itself in about 5 minutes"; }
return request(what);
}
};
})();
const $ = s => document.querySelector(s), all = s => document.querySelectorAll(s);
function el(tag, text, cls) { const e = document.createElement(tag); if (text !== undefined && text !== null) e.textContent = text; if (cls) e.className = cls; return e; }
let last = null, page = "overview", picked = null, timer = 0, toastTimer = 0, dirty = new Set(), busy = 0;
function toast(text, stay) { $("#toast").textContent = text; clearTimeout(toastTimer); if (!stay) toastTimer = setTimeout(() => $("#toast").textContent = "", 6000); }
const rate = b => b * 8 >= 1e9 ? (b * 8 / 1e9).toFixed(2) + " Gbps" : b * 8 >= 1e6 ? (b * 8 / 1e6).toFixed(1) + " Mbps" : Math.round(b * 8 / 1e3) + " kbps";
const speed = s => s >= 1000 ? s / 1000 + " Gbps" : s + " Mbps";
const span = s => { const d = Math.floor(s / 86400), h = Math.floor(s % 86400 / 3600), m = Math.floor(s % 3600 / 60); return d ? d + " d " + h + " h" : h ? h + " h " + m + " min" : m + " min"; };
function rows(dl, list) { dl.replaceChildren(...list.filter(r => r[1] !== null && r[1] !== undefined && r[1] !== "").flatMap(([k, v]) => [el("dt", k), el("dd", v)])); }
function fill(sel, value) { const e = $(sel); if (dirty.has(sel)) return; if (e.type === "checkbox") e.checked = value; else if (e !== document.activeElement) e.value = value === undefined || value === null ? "" : value; }
async function act(what, data, wait) {
busy++; toast(wait || "Working\u2026", true); if (last) ports(last);
try { toast(await backend.act(what, data || {}) || "Done"); return true; }
catch (e) { toast(e.message); return false; }
finally { busy--; setTimeout(refresh, 700); }
}
const blocked = p => !p.enable || p.state === "err-disabled" || (p.up && p.stp === "discarding");
function word(p) {
if (!p.enable) return "Turned off";
if (p.state === "err-disabled") return "Shut by the switch (err-disabled)";
if (!p.up) return "No link";
return speed(p.speed) + (p.duplex ? "" : ", half duplex") + (p.stp === "discarding" ? ", blocked by spanning tree" : "");
}
function power(p) {
if (!p.poe) return "";
if (p.poe.on) return p.poe.watts.toFixed(1) + " W";
return /off|never/.test(p.poe.admin) ? "Off" : "";
}
function seats(s) {
const dark = /3650/.test(s.model), nr = p => +/\d+$/.exec(p.name), cages = s.ports.filter(p => p.cage), te = cages.every(p => /^T/.test(p.name)), big = /-48/.test(s.model) || s.ports.some(p => !p.cage && nr(p) > 24);
const left = dark ? 22 : 60, step = dark ? 180 : 184, wide = dark ? 27.7 : 28.6, at = new Map();
for (const p of s.ports) {
if (p.cage) {
const k = cages.indexOf(p), n = cages.length;
at.set(p, dark ? n > 4 ? [756 + (k >> 1) * 28, 29 + k % 2 * 24, 28, 20] : [756 + k * 28, 52, 28, 21] : n === 2 && te ? [800 + k * 40, 50, 31, 21] : n === 2 ? [848, 22 + k * 26, 30, 23] : [806 + (k >> 1) * 42, 22 + k % 2 * 26, 30, 23]);
} else {
const c = (nr(p) - 1 >> 1) + (big ? 0 : 12);
at.set(p, [left + Math.floor(c / 6) * step + c % 6 * wide, 21 + (nr(p) - 1) % 2 * 26, wide, 26]);
}
}
return { dark, big, left, step, wide, at };
}
const JACK = "M3 22V9.5H7V6H10.5V3H17.5V6H21V9.5H25V22Z", TEETH = "M7.5 18.6v3M9.4 18.6v3M11.3 18.6v3M13.2 18.6v3M15.1 18.6v3M17 18.6v3M18.9 18.6v3M20.8 18.6v3";
const box = (x, y, w, h, fill, r) => '<rect x="' + x + '" y="' + y + '" width="' + w + '" height="' + h + '" rx="' + (r || 0) + '" fill="' + fill + '"/>';
const jack = flip => '<g' + (flip ? ' transform="matrix(1 0 0 -1 0 26)"' : "") + '><path d="' + JACK + '" fill="#0d0e10"/><path d="' + TEETH + '" stroke="#a88a3c" stroke-width=".8"/>';
function body(s, f) {
const vent = (x, y, w, h) => box(x, y, w, h, "#0c0d0f", 4), poe = s.poe.budget || /-(24|48)[FL]?P/.test(s.model), name = String(s.model || "").replace(/[^\w-]/g, "").replace(/^WS-/, "");
const text = (x, y, fill, how) => '<text x="' + x + '" y="' + y + '" fill="' + fill + '" font-size="8" font-weight="600" text-anchor="' + how + '">' + name + "</text>";
const usb = (x, y) => box(x, y, 25, 11, "#b9bcc1", 1) + box(x + 1.5, y + 1.5, 22, 8, "#0c0d0f") + box(x + 3, y + 5.5, 19, 3, "#e6e8ea"), mini = (x, y) => box(x, y, 14, 9, "#b9bcc1", 2) + box(x + 2, y + 2, 10, 5, "#0c0d0f", 1);
const lamp = (x, y, on) => box(x, y, 13, 6, on ? "#5fe08f" : "#a9acb2", 3);
let t = '<svg viewBox="0 0 890 88" aria-hidden="true">' + box(0, 0, 890, 88, f.dark ? "url(#dark)" : "url(#grey)", 3);
if (!f.dark) t += box(0, 0, 890, 18, "#50535a", 3) + box(16, 21, 31, 52, "url(#shield)", 1.5) + '<g transform="translate(17.5 21)">' + jack() + '</g></g><g transform="translate(17.5 47)">' + jack(1) + "</g></g>" + box(14, 75, 17.5, 9, "#e3c43c", 1.5) + box(31.5, 75, 17.5, 9, "#9ccbe0", 1.5);
for (let g = f.big ? 0 : 2; g < 4; g++) {
const x = f.left + g * f.step;
t += box(x - 3, 19, f.wide * 6 + 6, 56, f.dark ? "#1d1e21" : "#54575e", 3) + box(x - .5, 21, f.wide * 6 + 1, 52, "url(#shield)", 1.5);
if (!f.dark) t += box(x - 1, 75, f.wide * 6 + 2, 9, poe ? "#e3c43c" : "#8f9299", 1.5);
}
if (f.dark) {
t += '<circle cx="31" cy="10" r="4.4" fill="#17181a" stroke="#6b6d74"/>';
for (let i = 0; i < 5; i++) t += lamp(42 + i * 17.5, 3, i === 0) + (i < 2 ? lamp(42 + i * 17.5, 11, i === 0) : "");
t += mini(133, 5) + usb(159, 5) + vent(202, 4, 166, 10) + vent(382, 4, 166, 10) + vent(562, 4, 166, 10) + vent(751, 4, 124, 10) + (s.ports.filter(p => p.cage).length > 4 ? "" : vent(756, 18, 112, 12) + box(757, 35, 110, 11, "#b4b6bb", 5.5) + text(812, 43.4, "#26272b", "middle"));
if (!f.big) t += box(10, 19, 364, 64, "#37383d", 2);
} else {
t += box(37, 5, 8, 8, "#1b1c1f", 1.5);
for (let i = 0; i < 6; i++) t += lamp(56 + i * 15.5, 6, i < 2);
t += mini(151, 5) + usb(174, 4) + usb(212, 4) + text(882, 12.4, "#d9dbdf", "end");
if (!f.big) t += box(58, 21, 362, 52, "url(#holes)");
}
return t + "</svg>";
}
function face(s) {
const f = seats(s), pct = (v, of) => v / of * 100 + "%";
for (const place of all(".face")) {
const at = place.contains(document.activeElement) ? document.activeElement.dataset.idx : null, front = el("div", null, "front"), scroll = place.scrollLeft;
front.innerHTML = body(s, f);
for (const p of s.ports) {
const [x, y, w, h] = f.at.get(p), b = el("button"), low = y > 40, bad = blocked(p), lit = bad || p.up;
const lx = p.cage ? w / 2 + (f.dark || w > 30 ? 0 : low ? 6 : -6) : w / 2 + (low ? 7 : -7), ly = 79.5 - y;
b.innerHTML = '<svg viewBox="0 0 ' + w + " " + h + '" aria-hidden="true">' + (p.cage ?
box(.5, .5, w - 1, h - 1, "#c3c5c9", 1) + box(2.5, 2.5, w - 5, h - 5, bad ? "#6a1d21" : "#0d0e10") + (p.up ? box(4, 4, w - 8, h - 8, "#d5d7da", 1) + box(6, 5.5, w - 12, 4, "currentColor", 1) + box(7, h - 10, 6, 5, "#26282c", 1) + box(w - 13, h - 10, 6, 5, "#26282c", 1) : box(w / 2 - 5, h - 5.5, 10, 2.5, "#8b8e94")) :
jack(low) + (bad ? '<path d="' + JACK + '" fill="#a3262c" opacity=".55"/>' : "") + (p.up ? box(5, 8.5, 18, 13, "#c4c7cc", 1.5) + box(7.5, 9.5, 13, 11, "currentColor", 3) + '<circle cx="14" cy="15" r="3.4" opacity=".28"/>' : "") + "</g>") +
'<path transform="translate(' + lx + " " + ly + ')" d="' + (low && !p.cage || p.cage && low && !f.dark ? "M-4-2.8H4L0 3.2Z" : "M-4 2.8H4L0-3.2Z") + '" fill="' + (lit ? "currentColor" : f.dark ? "#85888f" : "#5b5e65") + '" stroke="#1b1c1f" stroke-width=".7"/></svg>';
b.append(el("span", p.idx));
b.style.left = pct(x, 890); b.style.top = pct(y, 88); b.style.width = pct(w, 890); b.style.height = pct(h, 88);
b.dataset.idx = p.idx; b.type = "button";
if (bad) b.classList.add("bad"); else if (p.up) b.classList.add(p.speed >= 10000 ? "s10000" : p.speed >= 1000 ? "s1000" : "s100");
if (p.uplink) b.classList.add("up");
if (p.poe && p.poe.on) b.append(el("b", "\u26A1"));
b.setAttribute("aria-pressed", picked === p.idx);
b.setAttribute("aria-label", "Port " + p.idx + ", " + word(p) + (p.poe && p.poe.on ? ", " + power(p) : ""));
b.title = "Port " + p.idx + (p.label ? " \u00B7 " + p.label : "") + " \u00B7 " + word(p) + (p.uplink ? " \u00B7 uplink" : "");
b.onclick = () => pick(p.idx);
front.append(b);
}
place.replaceChildren(front); place.scrollLeft = scroll;
if (at) { const b = place.querySelector("[data-idx='" + at + "']"); if (b) b.focus({ preventScroll: true }); }
}
}
function pick(idx) { picked = page === "portpage" && picked === idx ? null : idx; if (page === "portpage") { face(last); ports(last); } else show("portpage"); }
function ports(s) {
const p = s.ports.find(x => x.idx === picked), poe = p && p.poe;
$("#port").hidden = !p;
if (p) {
$("#pname").textContent = "Port " + p.idx + (p.label && p.label !== "Port " + p.idx ? ": " + p.label : "");
rows($("#pfacts"), [["On the switch", p.name], ["Link", word(p)], ["VLAN", p.vlan], ["Power", !poe ? "This port gives none" : poe.on ? power(p) + (poe.measured === false ? " set aside" : "") : power(p) || "Nothing to power"],
["Device", poe && poe.on && poe.device && !/^(n\/a|Ieee PD)$/i.test(poe.device) ? poe.device : ""], ["Receiving", p.up && p.rx !== undefined ? rate(p.rx) : ""], ["Sending", p.up && p.tx !== undefined ? rate(p.tx) : ""],
["Neighbour", p.neighbour], ["Errors", p.errors || ""], ["Dropped", p.dropped || ""], ["Aggregation", p.lag && "Port-channel " + p.lag],
["Role", [p.uplink && "Uplink", p.protected && "Protected"].filter(Boolean).join(", ")], ["Clients", p.up ? p.clients : ""], ["MAC addresses", p.macs.slice(0, 24).join(", ") + (p.macs.length > 24 ? " \u2026" : "")]]);
const off = /off|never/.test(poe ? poe.admin : ""), kids = [], fixed = p.uplink || p.protected;
const button = (text, what, ask, cls) => { const b = el("button", text, cls || "quiet"); b.disabled = busy > 0; b.onclick = () => (!ask || confirm(ask)) && act("port", { idx: p.idx, name: p.name, do: what }, text + ", port " + p.idx + "\u2026"); kids.push(b); };
if (poe && !off && !fixed) button("Power Cycle", "cycle", poe.on ? "Cut the power on port " + p.idx + " for five seconds?" : "");
if (!s.applying && !fixed) {
if (poe) button(off ? "Turn Power On" : "Turn Power Off", off ? "poeon" : "poeoff", off || !poe.on ? "" : "Turn the power on port " + p.idx + " off?");
if (p.enable) button("Turn Port Off", "off", "Turn port " + p.idx + " off?", "danger"); else button("Turn Port On", "on");
}
$("#pdo").replaceChildren(...kids);
$("#phint").textContent = fixed ? "This port is the way to your network, so it cannot be turned off here." : s.applying ? "UniFi manages the ports of this switch. Change the name, VLAN and power in UniFi." : "UniFi only looks for now, so you can switch this port here.";
}
$("#plist").replaceChildren(...s.ports.map(p => {
const t = el("tr", null, p.idx === picked ? "sel" : ""), a = el("td"), b = el("button", p.idx);
b.setAttribute("aria-label", "Port " + p.idx); b.onclick = () => { pick(p.idx); if (picked) $("#port").scrollIntoView({ block: "nearest" }); }; a.append(b);
t.append(a, el("td", p.label || ""), el("td", word(p)), el("td", p.vlan || ""), el("td", power(p)), el("td", p.up && p.clients ? p.clients : "", "n"));
return t;
}));
}
function render(s) {
last = s;
document.title = s.name + " \u00B7 Project UniFied"; all(".product").forEach(e => e.textContent = s.name);
const [dot, text, about] = !s.controller ? ["seek", "Looking for your UniFi controller", "It searches the network of " + (s.ip || "the switch") + ". This can take some minutes."] :
!s.adopted ? ["warn", "Ready to adopt", "Open UniFi on " + s.controller + ", go to UniFi Devices and click Adopt."] :
s.ok ? ["ok", "Connected to UniFi", "Adopted by UniFi on " + s.controller + (s.applying ? ", which configures this switch." : ". It only looks for now: see the page UniFi.")] :
["bad", s.contact ? s.contact.charAt(0).toUpperCase() + s.contact.slice(1) : "UniFi does not answer", "The switch keeps working. Controller: " + s.controller + "."];
$("#dot").className = "dot " + dot; $("#state").textContent = text; $("#about").textContent = about;
$("#alert").hidden = !s.problems.length; $("#alert").textContent = s.problems.join(" ");
face(s); ports(s);
rows($("#details"), [["Model", s.model], ["Software", s.version], ["Shown in UniFi as", s.shown_as], ["IP address", s.ip], ["MAC address", s.mac], ["Serial number", s.serial], ["Running for", s.uptime ? span(s.uptime) : ""], ["Agent", s.agent]]);
rows($("#now"), [["Ports in use", s.ports.filter(p => p.up).length + " of " + s.ports.length], ["Clients", s.ports.reduce((n, p) => n + (p.uplink ? 0 : p.clients), 0)],
["Temperature", s.temp ? s.temp + " \u00B0C" : ""], ["CPU", s.cpu === null || s.cpu === undefined ? "" : s.cpu + "%"], ["Memory", s.mem ? s.mem + "%" : ""], ["Power over Ethernet", s.poe.budget ? s.poe.used.toFixed(1) + " of " + s.poe.budget + " W" : ""]]);
$("#poebar").hidden = !s.poe.budget; if (s.poe.budget) $("#poebar i").style.width = Math.min(100, 100 * s.poe.used / s.poe.budget) + "%";
$("#cnow").textContent = !s.controller ? "None found yet, it goes on looking. In another network? Then give its address." : s.adopted ? "Adopted by the controller on " + s.controller + "." : "On " + s.controller + ", not adopted yet.";
if (!dirty.has("c")) { $("#cform").c.value = s.auto ? "auto" : "ip"; if (!s.auto) $("#caddr").value = s.controller || ""; }
$("#anow").textContent = s.applying ? "UniFi does. What you change on the switch itself is put back within some minutes." : s.waiting ? "UniFi will, as soon as it has taken over the present settings of this switch. Until then nothing changes." : "You do. UniFi shows the switch and changes nothing on it.";
$("#apply").textContent = s.applying || s.waiting ? "Stop UniFi" : "Let UniFi Configure It"; $("#apply").className = s.applying || s.waiting ? "danger" : ""; $("#apply").disabled = busy > 0 || !s.adopted && !s.applying && !s.waiting;
$("#compare").disabled = busy > 0 || !s.adopted; $("#forget").disabled = busy > 0 || !s.adopted;
if (s.plan) showPlan(s);
if (!dirty.has("#uplink")) {
$("#uplink").replaceChildren(new Option(backend.finds + (!s.cfg.uplink && s.ports.some(p => p.uplink) ? ": port " + s.ports.find(p => p.uplink).idx : ""), ""), ...s.ports.map(p => new Option("Port " + p.idx + " (" + p.name + ")", p.name)));
$("#uplink").value = s.cfg.uplink || "";
}
updates(s);
fill("#mayrestart", s.cfg.restart); fill("#autosave", s.cfg.save); fill("#calm", s.cfg.calm);
fill("#protected", s.cfg.protected); fill("#report_ip", s.cfg.report_ip); fill("#mac", s.cfg.mac); fill("#shown", s.cfg.ports); $("#mac").disabled = s.adopted;
const log = $("#log"), end = log.scrollTop + log.clientHeight >= log.scrollHeight - 20;
log.textContent = s.log.join("\n") || "Nothing yet."; if (end) log.scrollTop = log.scrollHeight;
}
function updates(s) {
const u = s.update, now = "This switch runs version " + (s.agent || "?") + " of Project UniFied.";
$("#updates").hidden = !u; $("#offer").hidden = !u || !u.new;
if (!u) return;
const ago = u.checked ? Math.max(0, (u.now || Date.now() / 1000) - u.checked) : 0;
$("#uname").textContent = u.new ? "Version " + u.new.version + " is available" : u.mode === "off" ? "Updates are off" : "Updates";
$("#uabout").textContent = now + (u.new ? "" : u.mode === "off" ? " It stays on that version until you turn updates on here, or install another one by hand." : u.checked ? " That is the newest. Checked " + (ago < 90 ? "just now." : span(ago) + " ago.") : " It has not looked for a newer one yet.");
$("#unews").hidden = !(u.new && u.new.news); $("#unews").textContent = u.new ? u.new.news : "";
$("#uerr").hidden = !u.error; $("#uerr").textContent = u.error ? "The last attempt failed: " + u.error : "";
$("#uinstall").hidden = !u.new; $("#ulook").hidden = u.mode === "off"; $("#uinstall").disabled = $("#ulook").disabled = busy > 0 || !!u.doing; $("#udoing").textContent = u.doing ? u.doing + "\u2026" : "";
$("#uhand").hidden = !u.hand; $("#uhand p").textContent = u.hand || "";
if (!dirty.has("u")) $("#umode").m.value = u.mode;
if (u.new) { $("#offer b").textContent = "Version " + u.new.version + " is available"; $("#offer p").textContent = u.new.news; }
}
function showPlan(s) {
$("#notes").replaceChildren(...(s.notes || []).map(t => el("li", t)));
const open = new Set([...$("#plan").querySelectorAll("details[open]")].map(d => d.dataset.key));
$("#plan").replaceChildren(...(s.plan.length ? s.plan.map(t => {
const d = el("details"), sum = el("summary", t.where + " ");
d.dataset.key = t.where + t.what; d.open = open.has(d.dataset.key);
sum.append(el("span", t.what)); d.append(sum, el("pre", t.lines.join("\n"))); return d;
}) : [el("p", s.plan_text || "The switch already has all of UniFi's settings.", "soft")]));
}
let running = null;
function refresh() { clearTimeout(timer); return running || (running = load().finally(() => { running = null; clearTimeout(timer); timer = setTimeout(() => document.hidden || busy ? refreshLater() : refresh(), backend.every); })); }
function refreshLater() { timer = setTimeout(() => document.hidden || busy ? refreshLater() : refresh(), 1500); }
async function load() {
try {
const s = await backend.status(part => { if (!last) gate(false); render(part); }, page);
if (!s) return gate(true);
gate(false); render(s);
} catch (e) { gate(false); $("#alert").hidden = false; $("#alert").textContent = e.message; if (!last) $("#state").textContent = "No answer yet"; }
}
function gate(on) { if ($("#gate").hidden === !on && $("#app").hidden === on) return; $("#gate").hidden = !on; $("#app").hidden = on; if (on) { last = null; $("#pw").focus(); } else show(page); }
function show(p) {
page = p;
all("main>section").forEach(s => s.hidden = s.id !== p);
all("nav button").forEach(b => b.dataset.p === p ? b.setAttribute("aria-current", "page") : b.removeAttribute("aria-current"));
if (last) { face(last); ports(last); }
if (p === "logpage") { $("#log").scrollTop = $("#log").scrollHeight; refresh(); }
}
all("nav button").forEach(b => b.onclick = () => show(b.dataset.p));
function form(id, f) {
$(id).addEventListener("submit", async e => {
e.preventDefault(); const err = $(id + " .err"), b = $(id + " button"); err.textContent = ""; b.disabled = true;
try { await f(); } catch (x) { err.textContent = x.message; }
b.disabled = false;
});
}
const clean = (...x) => setTimeout(() => x.forEach(i => dirty.delete(i)), 1500);
for (const id of ["#uplink", "#protected", "#report_ip", "#mac", "#shown"]) $(id).addEventListener("input", () => dirty.add(id));
$("#cform").addEventListener("input", e => { dirty.add("c"); if (e.target.id === "caddr") $("#cform").c.value = "ip"; });
form("#cform", async () => {
const auto = $("#cform").c.value === "auto", a = $("#caddr").value.trim();
if (!auto && !/^\d+\.\d+\.\d+\.\d+$/.test(a)) throw Error("Give an address like 192.168.1.10.");
if (last && (auto ? last.auto : !last.auto && last.controller === a)) { dirty.delete("c"); return toast("That is how it is now"); }
if (last && last.adopted && !confirm("The switch then has to be adopted again. Go on?")) return;
if (await act("controller", { address: auto ? "" : a })) clean("c");
});
form("#uform", async () => { if (await act("uplink", { port: $("#uplink").value, protected: $("#protected").value })) clean("#uplink", "#protected"); });
form("#oform", async () => { if (await act("options", { report_ip: $("#report_ip").value, mac: $("#mac").value, ports: $("#shown").value })) clean("#report_ip", "#mac", "#shown"); });
$("#forget").onclick = () => confirm("Forget the controller? Remove the switch in UniFi as well.") && act("forget");
$("#compare").onclick = async () => { busy++; toast("Comparing\u2026", true); try { showPlan(await backend.plan(last)); toast(""); } catch (e) { toast(e.message); } busy--; render(last); };
$("#apply").onclick = async () => {
if (last.applying || last.waiting) return confirm("Stop UniFi from configuring this switch? The settings stay as they are now.") && act("apply", { on: false });
busy++; toast("Comparing\u2026", true); let p = null;
try { p = await backend.plan(last); showPlan(p); toast(""); } catch (e) { toast(e.message); }
busy--;
if (p && confirm((p.plan.length ? "UniFi will now change " + p.plan.length + (p.plan.length === 1 ? " thing" : " things") + " on the switch. They are listed under \u201CWho configures the switch\u201D." : "Nothing has to change at this moment.") + " From here on UniFi's settings are put on the switch. Go ahead?")) act("apply", { on: true });
};
const option = (id, name) => $(id).onchange = async e => { dirty.add(id); const on = e.target.checked; if (!await act("option", { name, on })) e.target.checked = !on; clean(id); };
option("#mayrestart", "restart"); option("#autosave", "save"); option("#calm", "calm");
$("#oshow").onclick = () => { show("settings"); $("#updates").scrollIntoView(); };
$("#ulook").onclick = () => act("update", { do: "look" }, "Looking for the newest version\u2026");
$("#uinstall").onclick = () => confirm("Install version " + last.update.new.version + "? The network goes on working. The switch is out of sight in UniFi for some minutes.") && act("update", { do: "install" }, "Updating. This takes some minutes\u2026");
$("#umode").onchange = async e => { dirty.add("u"); await act("update", { do: "mode", mode: e.target.value }); clean("u"); };
$("#save").onclick = () => act("save", {}, "Saving\u2026");
$("#backup").onclick = () => act("backup", {}, "Making a backup\u2026");
$("#reload").onclick = () => confirm("Restart the switch? Everything connected to it is without network for about 5 minutes. What is not saved is lost.") && act("reload", {}, "Restarting. This page comes back by itself\u2026");
form("#login", async () => { await backend.login($("#pw").value); $("#pw").value = ""; await refresh(); });
form("#pform", async () => {
if ($("#p1").value !== $("#p2").value) throw Error("The two passwords are not the same.");
await backend.password($("#p0").value, $("#p1").value); for (const i of ["#p0", "#p1", "#p2"]) $(i).value = "";
toast("Changed. Sign in again."); refresh();
});
$("#out").onclick = async () => { await backend.logout(); page = "overview"; refresh(); };
$("#out").hidden = $("#pform").hidden = !backend.login; $("#ownpass").hidden = !!backend.login;
$("#guard").hidden = $("#oform").hidden = $("#savel").hidden = !backend.more; $("#calml").hidden = backend.more;
refresh();
</script>
</body>
</html>
}
proc ask {q} { puts -nonewline $q; catch {flush stdout}; return [string trim [gets stdin]] }
proc stop {why} { puts "\n!! $why"; error "installation stopped" }
proc find {name} { foreach d {usbflash0: usbflash1: flash:} { if {[file exists $d$name]} { return $d$name } }; return "" }
proc install {} {
    puts "\nProject UniFied for the Catalyst 2960-X"
    set me [find unifi2960x.tcl]
    foreach d {usbflash0: usbflash1:} { if {[file exists ${d}unifi2960x.tcl]} { set me ${d}unifi2960x.tcl; break } }
    if {[string equal $me ""]} { stop "unifi2960x.tcl is not on the USB stick and not in flash:" }
    set v [exec "show version"]
    if {![regexp {WS-C2960X[A-Z0-9-]*} $v model]} {
        puts "This does not look like a 2960-X. The agent was made for that model."
        if {![string match -nocase y* [ask "Go on anyway? (y/n) "]]} { stop "nothing was changed" }
        set model "this switch"
    }
    foreach c {socket binary fconfigure clock ios_config} { if {![llength [info commands $c]]} { stop "the Tcl of this IOS has no '$c'. Use IOS 15.2(7)E or later; the agent cannot run without it." } }

    puts "\n1. The agent goes to the flash of $model"
    if {![string equal $me flash:unifi2960x.tcl]} {
        set f [open $me r]; set text [read $f]; close $f
        if {[string first "proc gcm_open" $text] < 0 || [string first "proc console" $text] < 0} { stop "$me is damaged; copy it again" }
        set f [open flash:unifi2960x.tcl w]; puts -nonewline $f $text; close $f
    }
    # a file of its own, because not every IOS hands words after the file name to a script. It also puts the version before an
    # update back, when the new one was started three times and never got through a round
    set f [open flash:unifi2960x-run.tcl w]
    puts $f {proc slurp {n} { set t ""; catch {set f [open flash:$n r]; set t [read $f]; close $f}; return $t }
proc spit {n t} { set f [open flash:$n w]; puts -nonewline $f $t; close $f }
set AGAIN 1
for {set i 0} {$AGAIN && $i < 2} {incr i} {
    set AGAIN 0
    if {[regexp {^([0-9]+) ([0-9.]+)} [slurp unifi2960x.try] x n v]} {
        if {$n < 3} { spit unifi2960x.try "[expr {$n + 1}] $v" } elseif {[string length [set t [slurp unifi2960x.old]]] > 9999} { spit unifi2960x.tcl $t; spit unifi2960x.try "bad $v" }
    }
    set argv run
    if {[catch {source flash:unifi2960x.tcl} e]} { catch {exec "send log 5 UNIFI: the agent does not start: $e"} }
}}
    close $f
    set f [open flash:unifi2960x.try w]; puts $f ok; close $f

    puts "\n2. The address of the switch"
    set ip ""
    regexp {\n\S+\s+([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)\s[^\n]*up\s+up} "\n[exec {show ip interface brief}]" x ip
    if {[string equal $ip ""]} {
        puts "It has none. Asking your router for one, on VLAN 1..."
        ios_config "interface Vlan1" "ip address dhcp" "no shutdown"
        for {set i 0} {$i < 12 && [string equal $ip ""]} {incr i} { after 5000; regexp {Vlan1\s+([0-9]+\.[0-9.]+)\s} [exec "show ip interface brief"] x ip }
        if {[string equal $ip ""]} { stop "no address received. Connect the switch to your network, or set an address, and run this again." }
    }
    puts "   $ip"

    puts "\n3. The page of the switch: who may sign in"
    set run [exec "show running-config"]
    set login ""; set auth ""
    regexp -line {^ip http authentication (.*)$} $run x auth
    regexp -line {^username (\S+) privilege 15 } $run x login
    set new {}
    if {[string match aaa* $auth]} { puts "   Whoever your AAA settings give privilege 15."
    } elseif {![string equal $login ""] && ![string equal $auth enable]} { puts "   The users of the switch with privilege 15, like $login. The password is the one for SSH."
        if {[string equal $auth ""]} { lappend new "ip http authentication local" }
    } elseif {![string equal $auth local] && [regexp -line {^enable (secret|password) } $run]} { puts "   Leave the user name empty; the password is the enable password."
    } else {
        puts "   This switch has no user yet, and its page needs one."
        while 1 { set login [ask "   A name for it (admin): "]; if {[string equal $login ""]} { set login admin }; if {[regexp {^[A-Za-z][A-Za-z0-9_.-]*$} $login]} break; puts "   Letters and digits only, please." }
        while 1 { set word [ask "   A password for it: "]; if {[regexp {^[!->@-~]+$} $word] && [string length $word] >= 8} break; puts "   At least 8 characters, without spaces and question marks." }
        set new [list "username $login privilege 15 secret $word" "ip http authentication local"]
    }

    puts "\n4. How fast this switch does UniFi's encryption (this takes some seconds)"
    set ::argv test; set ::words {}
    if {[catch {uplevel #0 {source flash:unifi2960x.tcl}} e]} { stop "the agent does not run on this IOS: $e" }

    puts "\n5. A backup of the present configuration"
    set ::NORUN 1
    if {[catch {uplevel #0 {source flash:unifi2960x.tcl}; backup} b]} { stop "no backup: $b" }
    puts "   flash:$b"

    puts "\n6. The UniFi controller"
    # what was typed earlier stays; else the agent looks for it, now and later
    set text ""; set old ""
    if {[file exists flash:unifi2960x.set]} { set f [open flash:unifi2960x.set r]; set text [read $f]; close $f; regexp {inform=http://([0-9.]+):} $text x old }
    if {![string length $text]} { set f [open flash:unifi2960x.set w]; puts $f "apply=auto\ninform=\nuplink=\nreset=0\nrestart=off\nupdate=offer"; close $f }
    set known 0
    if {[string length $old]} { puts "   $old, as it was. To have it found by itself: unifi controller auto" } else {
        uplevel #0 { load_set; load_state }
        if {$::ST(adopted)} { set known 1; puts "   This switch is adopted already, through $::ST(url)" } else {
            puts "   Looking for it in the network of this switch. This takes up to three minutes..."
            if {[catch {uplevel #0 {read_version; read_macs; find_uplink; seek "" 170}} found]} { puts "   $found"; set found "" }
            if {[llength $found]} { puts "   Found: [join $found {, }]"; uplevel #0 [list take_found $found]
            } else { puts "   Not found yet. The agent goes on looking. Is it in another network? Then type: unifi controller <its IP address>" }
        }
    }

    puts "\n7. Starting it, now and after every restart of the switch"
    ios_config "event manager applet unifi2960x" "event timer watchdog time 300 maxrun 900" \
        "action 1.0 cli command \"enable\"" "action 2.0 cli command \"terminal length 0\"" "action 3.0 cli command \"tclsh flash:unifi2960x-run.tcl\""
    # what the page asks for. Not every IOS hands words to a script, so it is tried, and there is a second way
    set began {"event none maxrun 280" "action 1.0 cli command \"enable\""}
    foreach way {
        {"action 2.0 cli command \"tclsh flash:unifi2960x.tcl web $_none_arg1 $_none_arg2 $_none_arg3 $_none_arg4\""}
        {"action 2.0 cli command \"tclsh\"" "action 3.0 cli command \"set argv {web $_none_arg1 $_none_arg2 $_none_arg3 $_none_arg4}\"" "action 4.0 cli command \"source flash:unifi2960x.tcl\"" "action 5.0 cli command \"tclquit\""}
    } {
        catch {ios_config "no event manager applet unifi-web"}
        set cmd [list ios_config "event manager applet unifi-web"]
        foreach x [concat $began $way] { lappend cmd $x }
        eval $cmd
        set id [expr {[clock seconds] % 1000000}]; catch {exec "event manager run unifi-web $id test x x"}
        for {set i 0; set buttons 0} {$i < 20 && !$buttons} {incr i} { after 2000; catch {set f [open flash:unifi2960x.out r]; set got [read $f]; close $f; set buttons [regexp "id=$id\n" $got] } }
        if {$buttons} break
    }
    ios_config "alias exec unifi tclsh flash:unifi2960x.tcl"
    if {[string first "event manager applet unifi2960x" [exec "show running-config"]] < 0} { stop "IOS did not take the applet. Look at: show event manager version" }

    puts "\n8. Its page, on port 443, in the place of Cisco's"
    foreach n {home.html home.shtml index.html} {
        if {[file exists flash:$n]} { set f [open flash:$n r]; set was [read $f]; close $f
            if {[string first unifi-web $was] < 0} { set f [open flash:$n.old w]; puts -nonewline $f $was; close $f; puts "   Your own flash:$n is now flash:$n.old" } }
        set f [open flash:$n w]
        if {[string equal $n home.html]} { puts -nonewline $f $::PAGE } else { puts $f "<!doctype html><meta http-equiv=\"refresh\" content=\"0;url=/home.html\"><!-- unifi-web -->" }
        close $f
    }
    # its own files instead of Cisco's; the certificate is made by IOS when there is none yet
    foreach l [concat $new [list "ip http path flash:" "ip http secure-server"]] { ios_config $l }
    catch {ios_config "ip http timeout-policy idle 60 life 1800 requests 500"}
    for {set i 0; set https 0} {$i < 20 && !$https} {incr i} { if {$i} { after 3000 }; set https [regexp -nocase {secure server status:\s*Enabled} [exec "show ip http server secure status"]] }
    if {$https} { ios_config "no ip http server"; set url https://$ip } else { ios_config "ip http server"; set url http://$ip
        puts "   This IOS does not start HTTPS (see: show ip http server secure status), so the page is on port 80, without encryption." }
    if {!$buttons} { puts "   The page can show everything, but its buttons do not work on this IOS: use the commands of `unifi` instead." }
    puts "   Cisco's page is gone. The new one:  $url   (your browser warns once about the certificate of the switch)"

    if {$known} { puts "\nDone. The switch stays adopted." } else { puts "\nDone. Within five minutes this switch appears in UniFi: press Adopt there." }
    puts "Then let UniFi take over the settings of this switch: paste unifi-import.js in the browser (see the guide)."
    puts "Until UniFi has exactly the same settings, nothing changes on the switch. To see how far it is: unifi plan"
    puts "When all is well, keep it for after a restart: write memory"
}
if {[catch {install} problem]} { if {![string equal $problem "installation stopped"]} { puts "\n!! $problem" } }
