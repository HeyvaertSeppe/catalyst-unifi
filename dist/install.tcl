# Project UniFied on a Catalyst switch. On the switch itself, in enable mode:
#     tclsh usbflash0:install.tcl          (or flash:install.tcl)
# It finds out which switch this is - a Catalyst 2960 or 3650, whichever model - and puts the version for that switch on
# it: from the USB stick, else from flash:, else from the project on GitHub. Run it again to repair or update. installer/build.py makes this file.
# IOS has Tcl 8.3.4: no eq, ne, dict or {*}. On a real switch flush fails once ios_config has been used ("bad file number"); so it
# may, and nothing is asked after that.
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
.front.small{aspect-ratio:540/88;min-width:425px;max-width:760px}
.front>svg{position:absolute;inset:0;width:100%;height:100%;display:block}
.front button{position:absolute;min-height:0;padding:0;border-radius:3px;background:none;color:#4a4e55;font-size:10px;font-weight:700;line-height:1;font-variant-numeric:tabular-nums}
.front button svg{position:absolute;inset:0;width:100%;height:100%;overflow:visible}
.front button:hover,.front button:focus-visible{background:none;box-shadow:0 0 0 2px #9fc6ff;z-index:1}
.front button[aria-pressed=true]{box-shadow:0 0 0 2px #fff,0 0 0 4px var(--blue);z-index:1}
.front span{position:relative;color:#eef0f3;text-shadow:0 0 2px #000,0 0 2px #000;opacity:0}
.front button:hover span,.front [aria-pressed=true] span,#portpage .front span{opacity:1}
.front b{position:absolute;right:0;top:-1px;font-size:9px;line-height:1;color:#ffd83d;text-shadow:0 0 2px #000,0 0 2px #000}
.front .s100{color:#f0a32c}.front .s1000{color:#3ccb74}.front .s2500{color:#2ec4c9}.front .s10000{color:#4a97ff}.front .bad{color:#ff5a5f}
.front .up{outline:2px dotted #fff;outline-offset:-1px}
.legend .s100{background:#f0a32c}.legend .s1000{background:#3ccb74}.legend .s2500{background:#2ec4c9}.legend .s10000{background:#4a97ff}.legend .bad{background:#ff5a5f}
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
<defs><linearGradient id="grey" x2="0" y2="1"><stop offset="0" stop-color="#888b92"/><stop offset=".1" stop-color="#74777e"/><stop offset="1" stop-color="#63666d"/></linearGradient><linearGradient id="dark" x2="0" y2="1"><stop offset="0" stop-color="#55565c"/><stop offset=".1" stop-color="#3d3e44"/><stop offset="1" stop-color="#313237"/></linearGradient><linearGradient id="shield" x2="0" y2="1"><stop offset="0" stop-color="#b7b9bd"/><stop offset=".5" stop-color="#f1f2f3"/><stop offset="1" stop-color="#b7b9bd"/></linearGradient><linearGradient id="blue" x2="0" y2="1"><stop offset="0" stop-color="#4a7f9c"/><stop offset=".09" stop-color="#33667f"/><stop offset="1" stop-color="#285268"/></linearGradient><linearGradient id="teal" x2="0" y2="1"><stop offset="0" stop-color="#4b7684"/><stop offset=".09" stop-color="#355e6d"/><stop offset="1" stop-color="#294a57"/></linearGradient><linearGradient id="silver" x2="0" y2="1"><stop offset="0" stop-color="#d2d4d7"/><stop offset=".08" stop-color="#bbbdc1"/><stop offset="1" stop-color="#aeb0b5"/></linearGradient><linearGradient id="pale" x2="0" y2="1"><stop offset="0" stop-color="#dcdddf"/><stop offset="1" stop-color="#cfd0d3"/></linearGradient><pattern id="dots" width="5" height="5" patternUnits="userSpaceOnUse"><circle cx="2" cy="2" r="1.1" fill="#35373c"/></pattern><pattern id="holes" width="6" height="6" patternUnits="userSpaceOnUse"><path fill="#26282c" d="M1 1h3.6v3.6H1z"/></pattern></defs>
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
<div class="face"></div><ul class="legend"><li class="ten"><i class="s10000"></i>10 Gbps<span class="wide" hidden> or more</span></li><li class="fast" hidden><i class="s2500"></i>2.5 or 5 Gbps</li><li><i class="s1000"></i>1 Gbps</li><li><i class="s100"></i>100 Mbps or less</li><li><i></i>No link</li><li><i class="bad"></i>Off or blocked</li><li class="power"><b>&#9889;</b> Gives power</li></ul>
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
let form = 0, slow = {}, slowAt = 0, state = {}, queue = Promise.resolve(), seen = null, asked = false, why = "", other = false, old = false; const bad = new Set();
const REPO = "https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/", FORMER = "https://raw.githubusercontent.com/HeyvaertSeppe/catalyst-unifi/main/";
const forms = [w => "/level/15/exec/-/" + w + "/CR", w => "/level/15/exec/-/" + w, w => "/exec/" + w + "/CR"];
const wait = ms => new Promise(r => setTimeout(r, ms));
function run(words) { const p = queue.then(() => ask(words)); queue = p.catch(() => {}); return p; }
const get = (path, ms) => fetch(path, { cache: "no-store", credentials: "same-origin", signal: AbortSignal.timeout(ms) });
async function own(name) {
let r;
for (let n = 0; n < 3; n++) {
if (n) await wait(700);
try { r = await get("/" + name, 15000); } catch (e) { why = name + ": no answer"; continue; }
if (!r.ok) { why = name + ": " + r.status; return ""; }
const t = new DOMParser().parseFromString(await r.text(), "text/html").body.textContent.replace(/\r/g, "");
if (/^end\s*$/m.test(t)) { why = ""; return t; }
why = name + ": not complete";
}
return "";
}
async function ask(words) {
const path = words.split(" ").map(w => encodeURIComponent(w).replace(/%3A/g, ":")).join("/");
for (let n = 0, was = form; ; n++) {
let r;
try { r = await get(forms[form](path), 60000); } catch (e) { throw Error("The switch does not answer. Trying again."); }
if (r.status === 401 || r.status === 403) throw Error("The switch does not let this user in. Sign in with a user that has privilege 15.");
const text = r.ok ? new DOMParser().parseFromString(await r.text(), "text/html").body.textContent.replace(/\r/g, "") : "";
if (r.ok && !/%\s?(Invalid input|Incomplete command|Unrecognized)/.test(text)) return text;
if (n === forms.length - 1 || bad.has(words)) { bad.add(words); form = was; if (r.ok) return ""; throw Error("The switch did not take: " + words); }
form = (form + 1) % forms.length;
}
}
async function file(name) {
const t = await run("more flash:unifi2960x." + name).catch(() => ""), rows = [...t.matchAll(/^\s*[0-9A-F]{8}: +((?:[0-9A-F]{2,8} ?){1,4})/gm)];
if (!rows.length || !/^\s*0{8}: /m.test(t)) return t;
return new TextDecoder().decode(new Uint8Array(rows.flatMap(r => (r[1].match(/[0-9A-F]{2}/g) || []).map(x => parseInt(x, 16))))).replace(/\r/g, "");
}
const mac = m => m.replace(/[^0-9a-f]/gi, "").toLowerCase().replace(/(..)(?=.)/g, "$1:");
const pairs = t => { const o = {}; for (const m of t.matchAll(/^[ \t]*([a-z]+)=(.*?)[ \t]*$/gm)) if (m[1] !== "key") o[m[1]] = m[2]; return o; };
const MODELS = { US48PRO: "USW-Pro-48-PoE", US48PRO2: "USW-Pro-48", US24PRO: "USW-Pro-24-PoE", US24PRO2: "USW-Pro-24", USPH24P: "USW-Pro-HD-24-PoE", USPH24: "USW-Pro-HD-24", USPM16P: "USW-Pro-Max-16-PoE", USPM16: "USW-Pro-Max-16", USLP8P: "USW-Pro-8-PoE" };
const front = p => p.fe ? p.name[0] === "F" : !p.te && p.no <= p.copper;
function shownAs(model, ports, was) {
const poe = /^WS-C?\d+[A-Z]*[-+](SM-)?[A-Z]?\d+[A-SU-Z]/.test(model), n = ports[0].copper, slots = ports.filter(p => !front(p)).length;
const k = n > 24 ? (poe ? "US48PRO" : "US48PRO2") : n > 16 ? (slots <= 2 ? (poe ? "US24PRO" : "US24PRO2") : (poe ? "USPH24P" : "USPH24")) : ports.length <= 10 ? "USLP8P" : poe ? "USPM16P" : "USPM16";
return MODELS[was === "old" ? (n === 48 ? "US48PRO" : "USPH24P") : was || k];
}
const host = u => (/^http:\/\/([^:/]+)/.exec(u || "") || [])[1] || "";
function version(t) {
const get = r => (r.exec(t) || [])[1] || "";
let up = 0; const line = get(/uptime is ([^\n]+)/);
for (const [u, s] of [["year", 31536000], ["week", 604800], ["day", 86400], ["hour", 3600], ["minute", 60]]) { const m = new RegExp("(\\d+) " + u).exec(line); if (m) up += m[1] * s; }
return { name: get(/^\s*(\S+) uptime is/m) || "Catalyst 2960", model: get(/Model number\s*:\s*(\S+)/i) || get(/(WS-C\S+)/), ios: get(/Version ([\w.()]+)/), mac: mac(get(/Base ethernet MAC Address\s*:\s*(\S+)/i)), serial: get(/System serial number\s*:\s*(\S+)/i), up };
}
function portList(t, model) {
const out = [];
for (const l of t.split("\n")) {
const m = /^\s*((?:Fa|Gi|Te)(?:(\d+)\/)?0\/(\d+))\s+(.*?)\s*\b(connected|notconnect|disabled|err-disabled|monitoring|inactive|suspended|sfpAbsent|noOperMem|faulty)\s+(\S+)\s+(\S+)\s+(\S+)\s*(.*?)\s*$/.exec(l);
if (!m) continue;
const v = /(\d+)(G?)/.exec(m[8]);
const up = m[5] === "connected" || m[5] === "monitoring";
out.push({ member: +(m[2] || 0), there: (up ? 2 : 0) + (m[9] && !/not present|no transceiver|unknown|no media/i.test(m[9]) ? 1 : 0), rj: /^10\/100\/1000BaseTX?$/.test(m[9]), slot: /SFP|Base-?([SLEZB]X|CWDM)/i.test(m[9]), te: m[1][0] === "T", no: +m[3], name: m[1], label: m[4], state: m[5], enable: m[5] !== "disabled", up,
vlan: m[6] === "trunk" ? "Trunk" : m[6], duplex: !/half/.test(m[7]), speed: v ? v[1] * (v[2] ? 1000 : 1) : 0, macs: [], clients: 0, poe: null });
}
const kind = p => "FGT".indexOf(p.name[0]), first = Math.min(...out.map(p => p.member)), all = out.filter(p => p.member === first).sort((a, b) => kind(a) - kind(b) || a.no - b.no);
let copper = +(/^WS-C?\d+[A-Z]*[-+](?:SM-)?[A-Z]?(\d+)/.exec(model) || [])[1];
if (!(copper >= 7 && copper <= 48)) copper = all.some(p => !p.te && p.no === 40) ? 48 : 24;
for (const p of all.filter(p => p.te)) {
const at = all.findIndex(q => q.name[0] === "G" && q.no === copper + p.no);
if (at >= 0) { all.splice(all.indexOf(p), 1); if (p.there >= all[at].there) all[at] = p; }
}
const list = all.slice(0, 52), fast = list.length > 0 && list[0].name[0] === "F";
list.forEach((p, i) => { p.idx = i + 1; p.copper = copper; p.fe = fast; p.cage = !front(p) && !(p.rj && (!/^WS-C2960X/.test(model) || /PSQ/.test(model))); });
return list;
}
function power(t, ports) {
const poe = { budget: 0, used: 0 }, by = Object.fromEntries(ports.map(p => [p.name, p]));
for (const l of t.split("\n")) {
let m = /^\s*(\d+)\s+([\d.]+)\s+([\d.]+)\s+([\d.]+)\s*$/.exec(l);
if (m) { poe.budget += +m[2]; poe.used += +m[3]; continue; }
m = /^Available:\s*([\d.]+)\s*\(w\)\s+Used:\s*([\d.]+)/.exec(l);
if (m) { poe.budget = +m[1]; poe.used = +m[2]; continue; }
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
const whole = t => /^\s*end\s*$/m.test(t) ? pairs(t) : null;
async function agent() {
const t = await own("unifi2960x.html");
if (t) {
old = false;
const part = w => pairs([...t.matchAll(new RegExp("^" + w + " (.*)$", "gm"))].map(m => m[1]).join("\n"));
slow.state = part("now"); slow.set = part("set"); slow.upd = part("upd");
return;
}
const failed = why, now = whole(await file("now"));
if (now) { why = ""; old = true; slow.state = now; slow.set = pairs(await file("set")); slow.upd = whole(await file("upd")); }
else { why = failed; slow.state = slow.state || {}; slow.set = slow.set || {}; }
}
function make() {
const v = slow.version || {}, set = slow.set || {}, st = slow.state || {}, ports = slow.ports || [], log = slow.log || [], said = [...log].reverse();
const talk = said.find(l => /: (connected|being adopted|waiting: press|no answer from|no UniFi controller|the controller |found the UniFi|answer not readable|problem: )/.test(l)) || "", contact = st.talk || talk.replace(/^.*?UNIFI: /, "").trim();
const adopted = st.adopted === "1", url = st.url || set.inform, applying = set.apply === "on" || (set.apply === "auto" && st.same === "1"), up = set.uplink || (slow.uplink || "");
ports.forEach(p => p.uplink = p.name === up);
return {
name: v.name || "Switch", model: v.model, version: v.ios && "IOS " + v.ios, shown_as: v.name && ports.length ? shownAs(v.model, ports, adopted && (st.shown || "old")) : "", ip: location.hostname, mac: v.mac, serial: v.serial, uptime: v.up, agent: st.ver,
controller: host(url), auto: !set.inform, adopted, contact: /^(connected|being adopted)$/.test(contact) ? "" : contact, ok: adopted && (!contact || contact === "connected" || contact === "being adopted"),
problems: [slow.hot && "A temperature sensor is in the red.", slow.fan && "A fan has failed.", slow.none && "This page has no word from the agent yet" + (why ? " (" + why + ")" : "") + ". After an installation or a restart that takes a minute or two. Does this stay here? Type on the switch: unifi status"].filter(Boolean),
update: slow.set && updates(st.ver, set.update || "offer"), poe: slow.poe || { budget: 0, used: 0 }, temp: slow.temp, applying, waiting: set.apply === "auto" && !applying, ports, plan: null,
cfg: { uplink: set.uplink, restart: set.restart === "on", calm: set.pace === "calm" }, log
};
}
const kron = () => !!slow.set && slow.set.start === "kron";
const put = (words, file) => run(file ? "show clock | redirect flash:unifi-ask_" + words.join("_") : "event manager run unifi-web " + words.join(" "));
async function request(what, a, b) {
const id = String(Date.now() % 1e9), word = x => String(x === undefined || x === "" ? "x" : x).replace(/\//g, "-");
const words = [id, what, word(a), word(b)], began = Date.now();
let sent = false, twice = other || kron();
put(words, twice).catch(() => {}).then(() => { sent = true; });
while (Date.now() - began < 280000) {
await wait(Date.now() - began < 15000 ? 1500 : 3000);
const t = await own("unifi2960x-out.html") || (old ? await file("out") : ""), at = t.search(new RegExp("^\\s*id=" + id + "\\s*$", "m"));
if (at >= 0) { const m = /id=\d+[^\n]*\n([\s\S]*?)\n\s*end\s*(\n|$)/.exec(t.slice(at)); if (m && m[1].trim() !== "busy") { const said = m[1].trim(); slowAt = 0; if (/^(Not done|No such|No backup|First set|Give the)/.test(said)) throw Error(said.replace(/^Not done: /, "")); return said; } }
else if (sent && !twice && Date.now() - began > 20000) { twice = other = true; put(words, true).catch(() => {}); }
}
throw Error("The agent did not answer. See the page Log.");
}
return {
every: 9000, more: false, finds: "Found automatically",
async status(part) {
if (!slow.version) { slow.version = version(await run("show version")); }
const ports = portList(await run("show interfaces status"), slow.version.model);
if (!ports.length) throw Error("The switch does not show its ports to this page.");
const poe = power(await run("show power inline"), ports);
if (slow.macs) clients(slow.macs, ports);
slow.ports = ports; slow.poe = poe;
if (Date.now() - slowAt > 45000) {
if (!slow.set) part(make());
await agent();
if (!asked && slow.set.update !== "off") { asked = true; look().then(() => part(make())); }
slow.log = (await run("show logging")).split("\n").filter(l => /UNIFI: /.test(l)).map(l => l.replace(/%SYS-\d-USERLOG_\w+: Message from tty\d+\(user id:[^)]*\): /, "").trim());
slow.none = !slow.state.ver;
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
const was = slow.state.ver, said = await request("update", "install");
for (let i = 0; i < 60 && / is in place/.test(said); i++) {
await wait(8000);
await agent().catch(() => {});
const t = slow.state.try || "";
if (/ok/.test(t) && slow.state.ver !== was) { location.reload(); break; }
if (/^bad /.test(t)) throw Error("The new version did not work on this switch, so the one before is back.");
}
return said;
}
if (what === "reload") { put([Date.now() % 1e9, "reload", "x", "x"], other || kron()).catch(() => {}); await wait(4000); return "The switch restarts. This page comes back by itself in about 5 minutes"; }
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
const JACK = "M3 22V9.5H7V6H10.5V3H17.5V6H21V9.5H25V22Z", TEETH = "M7.5 18.6v3M9.4 18.6v3M11.3 18.6v3M13.2 18.6v3M15.1 18.6v3M17 18.6v3M18.9 18.6v3M20.8 18.6v3", ARROW = "M-4 2.8H4L0-3.2Z";
const UP = 0, RIGHT = 90, DOWN = 180, LEFT = 270;
const box = (x, y, w, h, fill, r, line) => '<rect x="' + x + '" y="' + y + '" width="' + w + '" height="' + h + '" rx="' + (r || 0) + '" fill="' + fill + '"' + (line ? ' stroke="' + line + '"' : "") + "/>";
const jack = flip => '<g' + (flip ? ' transform="matrix(1 0 0 -1 0 26)"' : "") + '><path d="' + JACK + '" fill="#0d0e10"/><path d="' + TEETH + '" stroke="#a88a3c" stroke-width=".8"/>';
const socket = (x, y, flip) => '<g transform="translate(' + x + " " + y + ')">' + jack(flip) + "</g></g>", metal = (x, y, w, h) => box(x, y, w, h, "url(#shield)", 1.5);
const cage = (w, h, inside) => box(.5, .5, w - 1, h - 1, "#c3c5c9", 1) + box(2.5, 2.5, w - 5, h - 5, inside || "#0d0e10"), latch = (w, h) => box(w / 2 - 5, h - 5.5, 10, 2.5, "#8b8e94");
const slotAt = (x, y, w, h) => '<g transform="translate(' + x + " " + y + ')">' + cage(w, h) + latch(w, h) + "</g>";
const usb = (x, y) => box(x, y, 25, 11, "#b9bcc1", 1) + box(x + 1.5, y + 1.5, 22, 8, "#0c0d0f") + box(x + 3, y + 5.5, 19, 3, "#e6e8ea"), usbUp = (x, y) => box(x, y, 11, 26, "#b9bcc1", 1) + box(x + 1.5, y + 1.5, 8, 23, "#0c0d0f") + box(x + 5.5, y + 3, 3, 20, "#e6e8ea");
const mini = (x, y) => box(x, y, 14, 9, "#b9bcc1", 2) + box(x + 2, y + 2, 10, 5, "#0c0d0f", 1);
const text = (x, y, what, fill, size, how) => '<text x="' + x + '" y="' + y + '" fill="' + fill + '" font-size="' + size + '" font-weight="600"' + (how ? ' text-anchor="' + how + '"' : "") + ">" + what + "</text>";
const arrow = (x, y, to, fill) => '<path transform="translate(' + x + " " + y + ") rotate(" + to + ')" d="' + ARROW + '" fill="' + fill + '" stroke="#1b1c1f" stroke-width=".7"/>';
const numbered = p => +/\d+$/.exec(p.name);
function seats(s) {
const m = String(s.model || ""), small = /^WS-C?2960/.test(m) && !/2960XR?-\d/.test(m), poe = /WS-C\d/.test(m) ? /^WS-C?\d+[A-Z]*[-+](SM-)?[A-Z]?(\d+X)?\d+[A-SU-Z]/.test(m) : s.poe.budget;
let front = +(/^WS-C?\d+[A-Z]*[-+](?:SM-)?[A-Z]?(?:\d+X)?(\d+)/.exec(m) || [])[1];
if (!(front > 6 && front < 49)) front = s.ports.some(p => !p.cage && numbered(p) > 24) ? 48 : 24;
const f = (small ? older : newer)(s, m, front, poe, m.replace(/[^\w+-]/g, "").replace(/^WS-/, ""));
s.ports.filter(p => !f.at.has(p)).forEach((p, i) => { const x = f.w < 890 ? 396 : 480, y = 46 - i % 2 * 27; f.svg += metal(x - .5, y, 29, 26); f.at.set(p, [x, y, 28, p.cage ? 23 : 26, 1, x + 14, 79.5 - i % 2 * 70, DOWN]); });
f.svg = '<svg viewBox="0 0 ' + f.w + ' 88" aria-hidden="true">' + f.svg + "</svg>";
return f;
}
function newer(s, m, front, poe, name) {      // 2960-X, 2960-XR and 3650
const dark = /3650/.test(m), cages = s.ports.filter(p => p.cage), big = front > 24, at = new Map();
const left = dark ? 22 : 60, step = dark ? 180 : 184, wide = dark ? 27.7 : 28.6, tens = /-(24|48)[FL]?[PT]D/.test(m) || !m && cages.every(p => /^T/.test(p.name)), eight = /X48UR/.test(m), mixed = /PSQ/.test(m);
const slot = (k, n) => !dark ? (tens ? [800 + k * 40, 50, 31, 21] : mixed ? [848, 22 + k % 2 * 26, 30, 23] : n === 2 ? [848, 22 + k * 26, 30, 23] : [806 + (k >> 1) * 42, 22 + k % 2 * 26, 30, 23])
: /X48UZ/.test(m) ? [760 + k * 54, 50, 46, 23] : eight ? [756 + (k >> 1) * 28, 29 + k % 2 * 24, 28, 20] : [756 + k * 28, 52, 28, 21];
for (const p of s.ports) {
const n = numbered(p), c = (n - 1 >> 1) + (big ? 0 : 12);
const [x, y, w, h] = p.cage ? slot(eight ? n - 1 : cages.indexOf(p), cages.length) : mixed && n > front ? [812, 21 + (n - 1) % 2 * 26, wide, 26] : [left + Math.floor(c / 6) * step + c % 6 * wide, 21 + (n - 1) % 2 * 26, wide, 26];
const low = y > 40;
at.set(p, [x, y, w, h, low, x + w / 2 + (p.cage ? (dark && !eight || w > 30 ? 0 : low ? 6 : -6) : low ? 7 : -7), 79.5, low && !(p.cage && dark && !eight) ? DOWN : UP]);
}
const vent = (x, y, w, h) => box(x, y, w, h, "#0c0d0f", 4), lamp = (x, y, on) => box(x, y, 13, 6, on ? "#5fe08f" : "#a9acb2", 3);
let t = box(0, 0, 890, 88, dark ? "url(#dark)" : "url(#grey)", 3);
if (!dark) t += box(0, 0, 890, 18, "#50535a", 3) + metal(16, 21, 31, 52) + socket(17.5, 21) + socket(17.5, 47, 1) + box(14, 75, 17.5, 9, "#e3c43c", 1.5) + box(31.5, 75, 17.5, 9, "#9ccbe0", 1.5);
for (let g = big ? 0 : 2; g < 4; g++) {
const x = left + g * step, w = wide * 6;
t += box(x - 3, 19, w + 6, 56, dark ? "#1d1e21" : "#54575e", 3) + metal(x - .5, 21, w + 1, 52);
if (!dark) t += box(x - 1, 75, w + 2, 9, poe && !mixed ? "#e3c43c" : "#8f9299", 1.5) + (mixed && g === 2 ? box(x - 1, 75, wide * 4 + 1, 9, "#e3c43c", 1.5) : "");
}
if (mixed) t += box(809, 19, wide + 6, 56, "#54575e", 3) + metal(811.5, 21, wide + 1, 52);
if (eight) for (let k = 0; k < 8; k++) { const [x, y, w, h] = slot(k); t += '<g transform="translate(' + x + " " + y + ')">' + cage(w, h) + "</g>"; }
if (dark) {
t += '<circle cx="31" cy="10" r="4.4" fill="#17181a" stroke="#6b6d74"/>';
for (let i = 0; i < 5; i++) t += lamp(42 + i * 17.5, 3, i === 0) + (i < 2 ? lamp(42 + i * 17.5, 11, i === 0) : "");
t += mini(133, 5) + usb(159, 5) + vent(202, 4, 166, 10) + vent(382, 4, 166, 10) + vent(562, 4, 166, 10) + vent(751, 4, 124, 10) + (eight ? "" : vent(756, 18, 112, 12) + box(757, 35, 110, 11, "#b4b6bb", 5.5) + text(812, 43.4, name, "#26272b", 8, "middle"));
if (!big) t += box(10, 19, 364, 64, "#37383d", 2);
} else {
t += box(37, 5, 8, 8, "#1b1c1f", 1.5);
for (let i = 0; i < 6; i++) t += lamp(56 + i * 15.5, 6, i < 2);
t += mini(151, 5) + usb(174, 4) + usb(212, 4) + text(882, 12.4, name, "#d9dbdf", 8, "end");
if (!big) t += box(58, 21, left + 2 * step - 66, 52, "url(#holes)");
}
return { w: 890, svg: t, at, off: dark ? "#85888f" : "#5b5e65" };
}
function older(s, m, front, poe, name) {      // every other 2960
const kind = (/2960(PD|G|S|CPD|CG|CX|C|L)/.exec(m) || [])[1] || "", lite = /-S$/.test(m), at = new Map(), YELLOW = "#ddd45a", some = /24L[CT]/.test(m), rack = front > 16;
const ups = s.ports.filter(p => p.idx > front), kth = p => (numbered(p) - 1) % front, w = rack ? 890 : 540;
let t = "", off = "#26272b";
const ribs = (x, y, wide) => '<path d="M' + x + " " + y + "h" + wide + '" stroke="' + YELLOW + '" stroke-width="3" stroke-dasharray="1.7 1.1"/>';
const put = (p, x, y, wide, h, flip, lx, ly, to) => p && at.set(p, [x, y, wide, h, flip, lx, ly, to]);
const both = (p, sx, sy, cx, cy, wide, light) => {
const slot = p && (p.cage || p.slot), a = light(sy + 13, 0), b = light(cy + 11, 1);
t += metal(sx - .5, sy, 29, 26) + socket(sx, sy, 1) + slotAt(cx, cy, wide, 22) + arrow(...(slot ? a : b), off);
if (slot) put(p, cx, cy, wide, 22, 0, ...b); else put(p, sx, sy, 28, 26, 1, ...a);
};
const lamps = (list, x, y, step, on, color, size) => list.map((l, i) => !l ? "" : box(x, y + i * step, 7, 3.6, on.includes(l) ? "#5fe08f" : "#8d9096", 1.8) + text(x + 9.5, y + 3.6 + i * step, l, color, size || 4.6)).join("");
if (kind === "L") {
const strip = poe ? "#e0cc45" : "#a3a5aa", first = rack ? 106 : 175, wide = rack ? 28.8 : 29, blocks = rack ? (front > 24 ? [106, 281.5, 457, 632.5] : [457, 632.5]) : front > 8 ? [175, 325] : [175], n = rack ? 6 : 4, a = rack ? 38 : 60, b = rack ? 66 : 98;
t += box(.5, .5, w - 1, 87, "url(#silver)", 2, "#8e9197") + box(rack ? 21 : 30, 60, 6, 8, "#e4e5e7", 1, "#6d7076");
t += box(a - 3, 57, b - a + 35, 30.5, "#9fd6e8") + box(b - 4, 17, 36, 40, "#3b3c40") + usb(b + 1.5, 28) + metal(b - .5, 47, 29, 26) + socket(b, 47, 1) + mini(a, 63) + box(a + 5, 57.5, 3, 3, "#2f9e5b", 1.5);
["M0 3l2 2 4-5", "M0 1h5v4H0z", "M0 5a3 3 0 0 1 6 0", "M3 0v6M0 3h6"].slice(0, poe ? 4 : 3).forEach((d, i) => t += '<path transform="translate(' + (a + 4) + " " + (17 + i * 9) + ')" d="' + d + '" fill="none" stroke="' + (i < 2 ? "#1f9a50" : "#5d6066") + '" stroke-width="1.3"/>');
t += box(blocks[0] - 3, 73, blocks[blocks.length - 1] + wide * n - blocks[0] + 6, 14.5, strip);
for (const x of blocks) t += box(x - 3, 16, wide * n + 6, 58, strip) + metal(x - .5, 19, wide * n + 1, 53);
for (const p of s.ports) {
const i = kth(p), low = i % 2;
if (p.idx <= front) { const c = i >> 1, x = blocks[Math.floor(c / n)] + c % n * wide; put(p, x, 19.5 + low * 26, wide, 26, low, x + wide / 2 + (low ? 6 : -6), 80.5, low ? DOWN : UP); }
else { const x = rack ? 811 + (i >> 1) * 34 : 487; put(p, x, 21 + low * 26, 32, 24, 0, x + 16 + (low ? 6 : -6), 80.5, low ? DOWN : UP); }
}
t += text(w - 9, 12.5, name, "#3a3c41", 7.5, "end");
} else if (kind === "CX") {
t += box(.5, .5, 539, 87, "url(#silver)", 11, "#8e9197") + '<path d="M46 1H11.5Q1 1 1 11.5V76.5Q1 87 11.5 87H46Z" fill="#8f9298" opacity=".5"/>' + '<circle cx="21" cy="64" r="8" fill="#b9bbbf" stroke="#5a5d63"/>' + text(21, 52, "MODE", "#3a3c41", 5, "middle");
t += usbUp(51, 45) + metal(74.5, 48, 29, 26) + socket(75, 48, 1) + box(113, 15, 20, 50, "#d3d5d8", 1.5, "#94979d") + mini(116, 66) + box(121.5, 58.5, 3.4, 3.4, "#2f9e5b", 1.7) + box(70, 78, 64, 6.5, "#a6d5e6") + text(74, 83.2, "CONSOLE", "#3a3c41", 5);
["SYST", "STAT", "SPEED"].concat(poe ? "PoE" : []).forEach((l, i) => t += text(123, 23.5 + i * 9, l, i < 2 ? "#1f9a50" : "#6d7076", 5.4, "middle"));
t += [142, 214].map(x => metal(x - .5, 22, 59, 52.5)).join("") + box(138, 78, 138, 6.5, YELLOW) + (poe ? text(142, 83.2, "POWER over ETHERNET", "#3a3c41", 5) : "") + box(352, 78, 84, 6.5, YELLOW) + box(438, 78, 84, 6.5, YELLOW) + text(480, 83.2, "SFP", "#3a3c41", 5, "middle") + metal(355.5, 48, 29, 26) + metal(402.5, 48, 29, 26);
for (const p of s.ports) {
const i = kth(p), low = i % 2;
if (p.idx <= front) { const c = i >> 1, x = 142 + (c >> 1) * 72 + c % 2 * 29; put(p, x, 22 + low * 26.5, 29, 26, low, x + 14.5 + (low ? 6 : -6), 16, low ? DOWN : UP); }
else if (i < 2) { const x = 356 + i * 47; put(p, x, 48, 28, 26, 1, 393.5, 56 + i * 9, i ? RIGHT : LEFT); t += text(x + 14, 44, p.idx, "#3a3c41", 5.5, "middle"); }
else { const x = 442 + (i - 2) * 46; put(p, x, 51, 31, 23, 0, 480.5, 58 + (i - 2) * 9, i > 2 ? RIGHT : LEFT); t += text(x + 15, 47, p.idx, "#3a3c41", 5.5, "middle"); }
}
t += text(526, 15, name, "#3a3c41", 7.5, "end");
} else if (/^C/.test(kind)) {
const row = kind !== "C", usbToo = kind === "CG";
t += box(.5, .5, 539, 87, "#efeeea", 12, "#aaa89f") + box(5, 5, 530, 78, "url(#pale)", 9) + '<circle cx="24" cy="64" r="8" fill="#f3f3f3" stroke="#6b6e74"/>' + text(24, 52, "MODE", "#55585e", 5, "middle");
t += (usbToo ? usbUp(59, 42) : "") + mini(79, 61) + box(84.5, 55, 3.4, 3.4, "#2f9e5b", 1.7) + metal(100.5, 45, 29, 26) + socket(101, 45, 1) + box(113.5, 38, 3.4, 3.4, "#2f9e5b", 1.7) + box(77, 73, 54, 6.5, "#a6d5e6") + text(104, 78.2, "CONSOLE", "#3a3c41", 5, "middle");
["SYST", "STAT", "DPLX", "SPD"].concat(poe ? "PoE" : [], /CPD-8P/.test(m) ? "PD" : []).forEach((l, i) => t += text(141, 24 + i * 9, l, i < 2 ? "#1f9a50" : "#7a7d83", 5.4));
if (poe) { const x = row ? 176 : front > 8 ? 171 : 251, wide = row ? 224 : front > 8 ? 232 : 152; t += box(x, row ? 74 : 77, wide, 5.5, "#e8d640") + text(x + 4, row ? 78.7 : 81.7, "POWER over ETHERNET", "#3a3c41", 4.8); }
for (const p of s.ports) {
const i = kth(p), low = i % 2;
if (p.idx > front) continue;
if (row) { const x = 176 + i * 28 + (usbToo && i > 3 ? 16 : 0); t += metal(x - .5, 46, 29, 26) + text(x + 14, 39, p.idx, "#55585e", 5.5, "middle"); put(p, x, 46, 28, 26, 1, x + 14, 29, DOWN); }
else { const x = (front > 8 ? 175 : 255) + (i >> 1) * 40; t += metal(x - .5, 22 + low * 26.5, 29, 26) + text(x - 2, 33 + low * 34, p.idx, "#55585e", 5.5, "end"); put(p, x, 22 + low * 26.5, 28, 26, low, x + 14 + (low ? 6 : -6), 16, low ? DOWN : UP); }
}
for (const p of ups) {
const k = kth(p), x = 436 + k * 46, arrows = (y, up) => [472, y + (k ? 5 : -5), k ? RIGHT : LEFT];
if (kind === "CPD") { t += box(x - .5, 42, 29, 7, "#e8d640") + metal(x - .5, 50, 29, 26); put(p, x, 50, 28, 26, 1, ...arrows(63)); t += text(x + 14, 47.7, k + 1, "#3a3c41", 5.5, "middle"); }
else { t += box(x - 2, 40, 32, 9, "#e8d640"); both(p, x, 50, x - 1.5, 17.5, 31, arrows); t += text(x + 14, 46.7, kind === "CG" ? p.idx : k + 1, "#3a3c41", 5.5, "middle"); }
}
t += text(526, 14, name, "#3a3c41", 7, "end");
} else {
const S = kind === "S", G = kind === "G", gone = G ? 680 : 768;
t += box(0, 0, w, 88, S ? "url(#teal)" : "url(#blue)", 3);
off = "#83868c";
if (rack) {
t += '<path d="M44 7.5H' + gone + "Q" + (gone + 8) + " 7.5 " + (gone + 12) + " 13T" + (gone + 24) + ' 18.5H884V84H44Z" fill="' + (S ? "#474b52" : "#505257") + '"/>' + box(5, 7.5, 34, 76.5, "#34363b", 2);
const list = S ? ["SYST"].concat(/S-F/.test(m) ? [] : "RPS", lite ? [] : "MSTR", "STAT", "DPLX", "SPED", lite ? [] : "STCK", poe ? "PoE" : []) : ["SYST"].concat(lite ? "" : "RPS", "STAT", "DUPLX", "SPEED", poe ? "PoE" : []);
t += lamps(list, 9, 17, S ? 6.8 : 8.2, ["SYST", "STAT", "MSTR"], "#c9ccd1") + text(9, 79.5, "MODE", "#c9ccd1", 4.6) + box(26, 75, 9, 6, S ? "#8fb6c6" : "#3f8aa6", 2);
const wide = S ? 27 : G ? (front > 24 ? 27 : 31) : 28.2, blocks = G ? (front > 24 ? [[52, 8], [283, 8], [511, 6]] : [[315, 5], [518, 5]]) : (S ? [59, 240, 421, 601] : [53, 234, 415, 596]).slice(front > 24 ? 0 : 2).map(x => [x, 6]), dual = G ? 4 : 0;
if (front < 25) t += lite && !S ? box(50, 14, blocks[0][0] - 58, 66, "url(#dots)") + (ups.length ? "" : box(776, 26, 102, 54, "url(#dots)")) : "";
let c = 0;
for (const [x, n] of blocks) {
const end = wide * n;
if (S && poe) t += box(x - 5, 25, end + 10, 58, YELLOW, 2);
t += box(x, 9.5, end, 7.5, YELLOW, 1) + (S && poe ? "" : ribs(x, 81.5, end)) + (!S && poe ? box(x - 3, 25.5, end + 6, 55, "#c9cbcf", 2) : "") + metal(x - 1.5, 26.5, end + 3, 53);
for (let i = 0; i < n * 2; i++) {
const no = c * 2 + i + 1, low = i % 2, px = x + (i >> 1) * wide, lx = px + wide / 2 + (low ? 6.5 : -6.5);
t += text(lx, 15.3, no, "#26272b", 5.6, "middle");
put(s.ports[no - 1], px, 27 + low * 26, wide, 26, low, lx, 21.5, low ? DOWN : UP);
}
c += n;
}
if (some) t += '<rect x="' + (blocks[0][0] - 3.5) + '" y="25" width="' + (wide * 4 + 4) + '" height="56" rx="2" fill="none" stroke="#fff" stroke-width="1.6"/>';
if (poe) t += box(blocks[0][0] - 1, 79, 52, 5, "#eceded", .8) + text(blocks[0][0] + 1, 83, "POWER over ETHERNET", "#26272b", 4.2);
const arrows = k => y => [G ? [730, 730, 825, 825][k] : 827, y + (k % 2 ? 4.5 : -4.5), k % 2 ? RIGHT : LEFT];
const frame = (x, y, h) => box(x, y, 38, h, "#2b2d31", 2, YELLOW);
if (S) {
t += usbUp(771, 22) + box(784, 21, 57, 31, "none", 1.5, "#86c5de") + text(787, 27.5, "CONSOLE", "#86c5de", 4.6) + box(786, 31, 20, 17, "#1c7c9c", 1) + mini(789, 35) + metal(810.5, 23, 29, 26) + socket(811, 23) + box(844, 21, 33, 31, "none", 1.5, YELLOW) + metal(846.5, 23, 29, 26) + socket(847, 23);
const four = ups.length > 2;
for (const p of ups) { const k = kth(p), x = four ? 772 + k * 26.6 : 778 + k * 52; t += four ? "" : box(x - 2, 58, 36, 25, "none", 1.5, YELLOW); put(p, x, four ? 60 : 59, four ? 26.5 : 32, four ? 21 : 23, 0, x + (four ? 13 : 16), 55.5, DOWN); }
if (four) t += box(770.5, 58.5, 109, 24, "none", 1.5, YELLOW);
} else if (G) {
[686, 739, 781, 834].forEach((x, k) => { t += frame(x, 25, 56); both(s.ports[front - dual + k], x + 5, 53, x + 3, 28, 32, arrows(k)); t += text(x + 19, 23.5, front - dual + k + 1, YELLOW, 5.2, "middle"); });
} else for (const p of ups) {
const k = kth(p), x = 784 + k % 2 * 48;
if (/T[CS]-|[PL]C-/.test(m)) { t += frame(x, 25, 56); both(p, x + 5, 53, x + 3, 28, 32, arrows(k)); }
else if (k < 2) { t += frame(x, 51, 30) + metal(x + 4.5, 53, 29, 26); put(p, x + 5, 53, 28, 26, 1, ...arrows(k)(66)); }
else { t += frame(x, 23, 26); put(p, x + 3, 25, 32, 22, 0, ...arrows(k)(36)); }
}
t += text(881, 14.5, name, "#e6ebee", 7.5, "end");
} else {
const line = /-S$|PD/.test(m), wide = line ? 29.2 : 34, n = G ? 7 : 8, edge = G || kind === "PD" ? YELLOW : "#86c5de";
t += '<path d="M66 8H394Q403 8 407 14T421 21H534V84H66Z" fill="#505257"/>' + box(5, 8, 55, 76, "#34363b", 2) + lamps(["SYST", "STAT", "DUPLX", "SPEED"], 10, 36, 8, ["SYST", "STAT"], "#c9ccd1") + '<circle cx="47" cy="61" r="5" fill="#3f8aa6" stroke="#22333b"/>' + text(47, 73, "MODE", "#c9ccd1", 4.6, "middle");
t += text(91, 35, "CONSOLE", "#86c5de", 6, "middle") + box(72.5, 40, 37, 38, "#2b2d31", 2, edge) + metal(76.5, 46, 29, 26) + socket(77, 46, 1) + (line ? metal(118.5, 44.5, wide * n + 3, 30) + ribs(120, 77, wide * n) : "");
for (let i = 0; i < n; i++) {
const x = 120 + i * wide;
t += (line ? "" : metal(x + 1, 44.5, 32, 30)) + box(x + wide / 2 - 6, 24, 12, 7, YELLOW, 1) + text(x + wide / 2, 29.5, i + 1, "#26272b", 5.6, "middle");
put(s.ports[i], x + (wide - 28) / 2, 46, 28, 26, 1, x + wide / 2, 36.5, DOWN);
}
const last = s.ports[front - (G ? 1 : 0)];
if (kind === "PD") { t += box(432, 40, 37, 38, "#2b2d31", 2, YELLOW) + metal(436, 46, 29, 26) + text(450.5, 37, 1, YELLOW, 6, "middle"); put(last, 436.5, 46, 28, 26, 1, 477, 59, LEFT); }
else { t += box(432, 40, 91, 38, line ? "#2b2d31" : "#e2d73f", 2, YELLOW); both(last, 437, 46, 487, 49, 32, (y, slot) => [476, slot ? 68 : 51, slot ? RIGHT : LEFT]); t += text(476, 62, G ? 8 : 1, line ? "#e6ebee" : "#26272b", 6, "middle"); }
t += text(531, 15.5, name, "#e6ebee", 8, "end");
}
}
return { w, svg: t, at, off };
}
const drawn = ([x, y, w, h, flip, lx, ly, to], light, up, bad) => (h < 26 ?
cage(w, h, bad ? "#6a1d21" : "") + (up ? box(4, 4, w - 8, h - 8, "#d5d7da", 1) + box(6, 5.5, w - 12, 4, "currentColor", 1) + box(7, h - 10, 6, 5, "#26282c", 1) + box(w - 13, h - 10, 6, 5, "#26282c", 1) : latch(w, h)) :
jack(flip) + (bad ? '<path d="' + JACK + '" fill="#a3262c" opacity=".55"/>' : "") + (up ? box(5, 8.5, 18, 13, "#c4c7cc", 1.5) + box(7.5, 9.5, 13, 11, "currentColor", 3) + '<circle cx="14" cy="15" r="3.4" opacity=".28"/>' : "") + "</g>") + arrow(lx - x, ly - y, to, light);
function face(s) {
const f = seats(s), pct = (v, of) => v / of * 100 + "%";
for (const [what, is] of [["fast", p => p.fast], ["wide", p => /^Fo/.test(p.name)], ["ten", p => /^T|^Fo/.test(p.name) || p.speed >= 10000], ["power", p => p.poe]]) all(".legend ." + what).forEach(e => e.hidden = !s.ports.some(is));
for (const place of all(".face")) {
const at = place.contains(document.activeElement) ? document.activeElement.dataset.idx : null, front = el("div", null, "front" + (f.w < 890 ? " small" : "")), scroll = place.scrollLeft;
front.innerHTML = f.svg;
for (const p of s.ports) {
const [x, y, w, h] = f.at.get(p), b = el("button"), bad = blocked(p), lit = bad || p.up;
b.innerHTML = '<svg viewBox="0 0 ' + w + " " + h + '" aria-hidden="true">' + drawn(f.at.get(p), lit ? "currentColor" : f.off, p.up, bad) + "</svg>";
b.append(el("span", p.idx));
b.style.left = pct(x, f.w); b.style.top = pct(y, 88); b.style.width = pct(w, f.w); b.style.height = pct(h, 88);
b.dataset.idx = p.idx; b.type = "button";
if (bad) b.classList.add("bad"); else if (p.up) b.classList.add(p.speed >= 10000 ? "s10000" : p.speed >= 2500 ? "s2500" : p.speed >= 1000 ? "s1000" : "s100");
if (p.uplink) b.classList.add("up");
if (p.poe && p.poe.on) b.append(el("b", "\u26A1"));
b.setAttribute("aria-pressed", picked === p.idx);
b.setAttribute("aria-label", "Port " + p.idx + ", " + word(p) + (p.poe && p.poe.on ? ", " + power(p) : ""));
b.title = "Port " + p.idx + (p.label ? " \u00B7 " + p.label : "") + " \u00B7 " + word(p) + (p.uplink ? " \u00B7 uplink" : "");
b.onclick = () => pick(p.idx);
front.append(b);
}
place.replaceChildren(front); place.scrollLeft = scroll;
if (!place.dataset.seen && place.scrollWidth > place.clientWidth) { place.dataset.seen = 1; const x = Math.min(...s.ports.map(p => f.at.get(p)[0])) / f.w; if (x > .3) place.scrollLeft = place.scrollWidth * x - 12; }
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
set ROOTS {crypto pki trustpoint unifi-isrg-root-x1
 enrollment terminal
 revocation-check none
crypto pki certificate chain unifi-isrg-root-x1
 certificate ca 8210CFB0D240E3594463E0BB63828B00
  3082056B 30820353 A0030201 02021100 8210CFB0 D240E359 4463E0BB 63828B00 300D0609
  2A864886 F70D0101 0B050030 4F310B30 09060355 04061302 55533129 30270603 55040A13
  20496E74 65726E65 74205365 63757269 74792052 65736561 72636820 47726F75 70311530
  13060355 0403130C 49535247 20526F6F 74205831 301E170D 31353036 30343131 30343338
  5A170D33 35303630 34313130 3433385A 304F310B 30090603 55040613 02555331 29302706
  0355040A 1320496E 7465726E 65742053 65637572 69747920 52657365 61726368 2047726F
  75703115 30130603 55040313 0C495352 4720526F 6F742058 31308202 22300D06 092A8648
  86F70D01 01010500 0382020F 00308202 0A028202 0100ADE8 2473F414 37F39B9E 2B57281C
  87BEDCB7 DF38908C 6E3CE657 A078F775 C2A2FEF5 6A6EF600 4F28DBDE 68866C44 93B6B163
  FD14126B BF1FD2EA 319B217E D1333CBA 48F5DD79 DFB3B8FF 12F1219A 4BC18A86 71694A66
  666C8F7E 3C70BFAD 292206F3 E4C0E680 AEE24B8F B7997E94 039FD347 977C9948 2353E838
  AE4F0A6F 832ED149 578C8074 B6DA2FD0 388D7B03 70211B75 F2303CFA 8FAEDDDA 63ABEB16
  4FC28E11 4B7ECF0B E8FFB577 2EF4B27B 4AE04C12 250C708D 0329A0E1 5324EC13 D9EE19BF
  10B34A8C 3F89A361 51DEAC87 0794F463 71EC2EE2 6F5B9881 E1895C34 796C76EF 3B906279
  E6DBA49A 2F26C5D0 10E10EDE D9108E16 FBB7F7A8 F7C7E502 07988F36 0895E7E2 37960D36
  759EFB0E 72B11D9B BC03F949 05D881DD 05B42AD6 41E9AC01 76950A0F D8DFD5BD 121F352F
  28176CD2 98C1A809 64776E47 37BACEAC 595E689D 7F72D689 C5064129 3E593EDD 26F524C9
  11A75AA3 4C401F46 A199B5A7 3A516E86 3B9E7D72 A7120578 59ED3E51 78150B03 8F8DD02F
  05B23E7B 4A1C4B73 0512FCC6 EAE05013 7C439374 B3CA74E7 8E1F0108 D030D45B 7136B407
  BAC13030 5C48B782 3B98A67D 608AA2A3 2982CCBA BD83041B A2830341 A1D605F1 1BC2B6F0
  A87C863B 46A8482A 88DC769A 76BF1F6A A53D198F EB38F364 DEC82B0D 0A28FFF7 DBE21542
  D422D027 5DE179FE 18E77088 AD4EE6D9 8B3AC6DD 27516EFF BC64F533 434F0203 010001A3
  42304030 0E060355 1D0F0101 FF040403 02010630 0F060355 1D130101 FF040530 030101FF
  301D0603 551D0E04 16041479 B459E67B B6E5E401 73800888 C81A58F6 E99B6E30 0D06092A
  864886F7 0D01010B 05000382 02010055 1F58A9BC B2A850D0 0CB1D81A 69202729 08AC6175
  5C8A6EF8 82E5692F D5F6564B B9B87310 59D32197 7EE74C71 FBB2D260 AD39A80B EA172156
  85F1500E 59EBCEE0 59E9BAC9 15EF869D 8F8480F6 E4E99190 DC179B62 1B45F066 95D27C6F
  C2EA3BEF 1FCFCBD6 AE27F1A9 B0C8AEFD 7D7E9AFA 2204EBFF D97FEA91 2B22B117 0E8FF28A
  345B58D8 FC01C954 B9B826CC 8A883389 4C2D843C 82DFEE96 5705BA2C BBF7C4B7 C74E3B82
  BE31C822 737392D1 C280A439 39103323 824C3C9F 86B25598 1DBE2986 8C229B9E E26B3B57
  3A82704D DC09C789 CB0A074D 6CE85D8E C9EFCEAB C7BBB52B 4E45D64A D026CCE5 72CA086A
  A595E315 A1F7A4ED C92C5FA5 FBFFAC28 022EBED7 7BBBE371 7B9016D3 075E4653 7C370742
  8CD3C496 9CD599B5 2AE0951A 8048AE4C 3907CECC 47A45295 2BBAB8FB ADD23353 7DE51D4D
  6DD5A1B1 C7426FE6 4027355C A328B707 8DE78D33 90E7239F FB509C79 6C46D5B4 15B3966E
  7E9B0C96 3AB8522D 3FD65BE1 FB08C284 FE24A8A3 89DAAC6A E1182AB1 A843615B D31FDC3B
  8D76F22D E88D75DF 17336C3D 53FB7BCB 415FFFDC A2D06138 E196B8AC 5D8B37D7 75D533C0
  9911AE9D 41C17275 84BE0241 425F6724 4894D19B 27BE073F B9B84F81 7451E17A B7ED9D23
  E2BEE0D5 2804133C 31039EDD 7A6C8FC6 0718C67F DE478E3F 289E0406 CFA55434 77BDEC89
  9BE91743 DF5BDB5F FE8E1E57 A2CD409D 7E6222DA DE1827
  quit
crypto pki trustpoint unifi-digicert-global-root-g2
 enrollment terminal
 revocation-check none
crypto pki certificate chain unifi-digicert-global-root-g2
 certificate ca 033AF1E6A711A9A0BB2864B11D09FAE5
  3082038E 30820276 A0030201 02021003 3AF1E6A7 11A9A0BB 2864B11D 09FAE530 0D06092A
  864886F7 0D01010B 05003061 310B3009 06035504 06130255 53311530 13060355 040A130C
  44696769 43657274 20496E63 31193017 06035504 0B131077 77772E64 69676963 6572742E
  636F6D31 20301E06 03550403 13174469 67694365 72742047 6C6F6261 6C20526F 6F742047
  32301E17 0D313330 38303131 32303030 305A170D 33383031 31353132 30303030 5A306131
  0B300906 03550406 13025553 31153013 06035504 0A130C44 69676943 65727420 496E6331
  19301706 0355040B 13107777 772E6469 67696365 72742E63 6F6D3120 301E0603 55040313
  17446967 69436572 7420476C 6F62616C 20526F6F 74204732 30820122 300D0609 2A864886
  F70D0101 01050003 82010F00 3082010A 02820101 00BB37CD 34DC7B6B C9B26890 AD4A75FF
  46BA210A 088DF519 54C9FB88 DBF3AEF2 3A89913C 7AE6AB06 1A6BCFAC 2DE85E09 2444BA62
  9A7ED6A3 A87EE054 752005AC 50B79C63 1A6C30DC DA1F19B1 D71EDEFD D7E0CB94 8337AEEC
  1F434EDD 7B2CD2BD 2EA52FE4 A9B8AD3A D499A4B6 25E99B6B 00609260 FF4F2149 18F76790
  AB61069C 8FF2BAE9 B4E99232 6BB5F357 E85D1BCD 8C1DAB95 049549F3 352D96E3 496DDD77
  E3FB494B B4AC5507 A98F95B3 B423BB4C 6D45F0F6 A9B29530 B4FD4C55 8C274A57 147C829D
  CD7392D3 164A060C 8C50D18F 1E09BE17 A1E621CA FD83E510 BC83A50A C46728F6 7314143D
  4676C387 14892134 4DAF0F45 0CA649A1 BABB9CC5 B1338329 85020301 0001A342 3040300F
  0603551D 130101FF 04053003 0101FF30 0E060355 1D0F0101 FF040403 02018630 1D060355
  1D0E0416 04144E22 54201895 E6E36EE6 0FFAFAB9 12ED0617 8F39300D 06092A86 4886F70D
  01010B05 00038201 01006067 28946F0E 4863EB31 DDEA6718 D5897D3C C58B4A7F E9BEDB2B
  17DFB05F 73772A32 13398167 428423F2 456735EC 88BFF88F B0610C34 A4AE204C 84C6DBF8
  35E176D9 DFA642BB C7440886 7F367424 5ADA6C0D 145935BD F249DDB6 1FC9B30D 472A3D99
  2FBB5CBB B5D420E1 995F5346 15DB689B F0F330D5 3E31E28D 849EE38A DADA963E 3513A55F
  F0F97050 70474111 57194EC0 8FAE06C4 9513172F 1B259F75 F2B18E99 A16F13B1 4171FE88
  2AC84F10 2055D7F3 1445E5E0 44F4EA87 9532930E FE5346FA 2C9DFF8B 22B94BD9 0945A4DE
  A4B89A58 DD1B7D52 9F8E5943 8881A49E 26D56FAD DD0DC637 7DED0392 1BE5775F 76EE3C8D
  C45D565B A2D9666E B33537E5 32B6
  quit
crypto pki trustpoint unifi-usertrust-rsa-certificat
 enrollment terminal
 revocation-check none
crypto pki certificate chain unifi-usertrust-rsa-certificat
 certificate ca 01FD6D30FCA3CA51A81BBC640E35032D
  308205DE 308203C6 A0030201 02021001 FD6D30FC A3CA51A8 1BBC640E 35032D30 0D06092A
  864886F7 0D01010C 05003081 88310B30 09060355 04061302 55533113 30110603 55040813
  0A4E6577 204A6572 73657931 14301206 03550407 130B4A65 72736579 20436974 79311E30
  1C060355 040A1315 54686520 55534552 54525553 54204E65 74776F72 6B312E30 2C060355
  04031325 55534552 54727573 74205253 41204365 72746966 69636174 696F6E20 41757468
  6F726974 79301E17 0D313030 32303130 30303030 305A170D 33383031 31383233 35393539
  5A308188 310B3009 06035504 06130255 53311330 11060355 0408130A 4E657720 4A657273
  65793114 30120603 55040713 0B4A6572 73657920 43697479 311E301C 06035504 0A131554
  68652055 53455254 52555354 204E6574 776F726B 312E302C 06035504 03132555 53455254
  72757374 20525341 20436572 74696669 63617469 6F6E2041 7574686F 72697479 30820222
  300D0609 2A864886 F70D0101 01050003 82020F00 3082020A 02820201 00801265 17360EC3
  DB08B3D0 AC570D76 EDCD27D3 4CAD5083 61E2AA20 4D092D64 09DCCE89 9FCC3DA9 ECF6CFC1
  DCF1D3B1 D67B3728 112B47DA 39C6BC3A 19B45FA6 BD7D9DA3 6342B676 F2A93B2B 91F8E26F
  D0EC1620 90093EE2 E874C918 B491D462 64DB7FA3 06F18818 6A90223C BCFE13F0 87147BF6
  E41F8ED4 E451C611 67460851 CB861454 3FBC33FE 7E6C9CFF 169D18BD 518E35A6 A766C872
  67DB2166 B1D49B78 03C0503A E8CCF0DC BC9E4CFE AF059635 1F575AB7 FFCEF93D B72CB6F6
  54DDC8E7 123A4DAE 4C8AB75C 9AB4B720 3DCA7F22 34AE7E3B 68660144 E7014E46 539B3360
  F794BE53 37907343 F332C353 EFDBAAFE 744E69C7 6B8C6093 DEC4C70C DFE132AE CC933B51
  7895678B EE3D56FE 0CD0690F 1B0FF325 266B336D F76E47FA 7343E57E 0EA566B1 297C3284
  635589C4 0DC19354 301913AC D37D37A7 EB5D3A6C 355CDB41 D712DAA9 490BDFD8 808A0993
  628EB566 CF2588CD 84B8B13F A4390FD9 029EEB12 4C957CF3 6B05A95E 1683CCB8 67E2E813
  9DCC5B82 D34CB3ED 5BFFDEE5 73AC233B 2D00BF35 55740949 D849581A 7F9236E6 51920EF3
  267D1C4D 17BCC9EC 4326D0BF 415F40A9 4444F499 E757879E 501F5754 A83EFD74 632FB150
  6509E658 422E431A 4CB4F025 4759FA04 1E93D426 464A5081 B2DEBE78 B7FC6715 E1C95784
  1E0F63D6 E962BAD6 5F552EEA 5CC62808 042539B8 0E2BA9F2 4C971C07 3F0D52F5 EDEF2F82
  0F020301 0001A342 3040301D 0603551D 0E041604 145379BF 5AAA2B4A CF5480E1 D89BC09D
  F2B20366 CB300E06 03551D0F 0101FF04 04030201 06300F06 03551D13 0101FF04 05300301
  01FF300D 06092A86 4886F70D 01010C05 00038202 01005CD4 7C0DCFF7 017D4199 650C73C5
  529FCBF8 CF99067F 1BDA4315 9F9E0255 579614F1 523C2787 9428ED1F 3A0137A2 76FC5350
  C0849BC6 6B4EBA8C 214FA28E 556291F3 6915D8BC 88E3C4AA 0BFDEFA8 E94B552A 06206D55
  782919EE 5F305C4B 241155FF 249A6E5E 2A2BEE0B 4D9F7FF7 01389414 95430709 FB60A9EE
  1CAB128C A09A5EA7 986A596D 8B3F08FB C8D145AF 18156490 120F7328 2EC5E224 4EFC58EC
  F0F445FE 22B3EB2F 8ED2D945 6105C197 6FA87672 8F8B8C36 AFBF0D05 CE718DE6 A66F1F6C
  A67162C5 D8D08372 0CF16711 890C9C13 4C7234DF BCD571DF AA71DDE1 B96C8C3C 125D65DA
  BD5712B6 436BFFE5 DE4D6611 51CF99AE EC17B6E8 71918CDE 49FEDD35 71A21527 941CCF61
  E326BB6F A3672521 5DE6DD1D 0B2E681B 3B82AFEC 836785D4 985174B1 B9998089 FF7F7819
  5C794A60 2E9240AE 4C372A2C C9C762C8 0E5DF736 5BCAE025 2501B4DD 1A079C77 003FD0DC
  D5EC3DD4 FABB3FCC 85D66F7F A92DDFB9 02F7F597 9AB535DA C367B087 4AA9289E 238EFF5C
  276BE1B0 4FF307EE 002ED459 87CB5241 95EAF447 D7EE6441 557C8D59 0295DD62 9DC2B9EE
  5A287484 A59BB790 C70C07DF F5893674 32D628C1 B0B00BE0 9C4CC31C D6FCE369 B5474681
  2FA282AB D3634470 C48DFF2D 33BAAD8F 7BB57088 AE3E19CF 4028D8FC C890BB5D 9922F552
  E658C51F 883143EE 881DD7C6 8E3C436A 1DA718DE 7D3D16F1 62F9CA90 A8FD
  quit
end
}
set REPO https://raw.githubusercontent.com/HeyvaertSeppe/project-unified/main/
set FORMER https://raw.githubusercontent.com/HeyvaertSeppe/catalyst-unifi/main/

proc ask {q} { puts -nonewline $q; catch {flush stdout}; return [string trim [gets stdin]] }
proc stop {why} { puts "\n!! $why"; error "installation stopped" }
# IOS answers with an error of Tcl when a command is not there: then that is the answer
proc run {cmd} { if {[catch {exec $cmd} out]} { return "FAILED: $out" }; return $out }

# {model, version for it}. In a stack the first model counts: that is the switch this runs on.
proc which {v} {
    set model ""
    foreach rx {{Model number\s*:\s*(WS-C[A-Z0-9+-]+)} {cisco (WS-C[A-Z0-9+-]+)} {(WS-C[A-Z0-9+-]+)} {Model number\s*:\s*(\S+)} {cisco ([A-Z0-9][A-Z0-9-]+) \(}} { if {[regexp -nocase $rx $v x model]} break }
    set model [string toupper $model]
    if {[regexp {^WS-C2960[A-Z]*[-+]} $model]} { return [list $model 2960x] }
    if {[regexp {^WS-C3650-} $model]} { return [list $model 3650] }
    return [list $model ""]
}
# what the name of a model says
proc about {model} {
    if {![regexp {^WS-C[0-9]+[A-Z]*[-+](?:SM-)?[A-Z]?(?:([0-9]+)X)?([0-9]+)([A-Z]*)} $model x fast n kind]} { return "" }
    set t "$n ports, [expr {[string match T* $kind] || [string equal $kind ""] ? "no PoE" : [lsearch {PSQ LC LT} $kind] >= 0 ? "8 of them with PoE" : "with PoE"}]"
    if {[string length $fast]} { append t ", $fast of them up to 10 Gbps" }
    return ": $t"
}

# --- the file for this switch -------------------------------------------------------------------------------------------
proc good {file} {
    if {![file exists $file]} { return 0 }
    if {[string match *.tar $file]} {      # README.md is the last thing in it
        set t [run "archive tar /table $file"]
        return [expr {![regexp -nocase {error|premature|checksum} $t] && ([string first agent/agent.py $t] < 0 || [string first README.md $t] >= 0)}]
    }
    set f [open $file r]; set t [read $f]; close $f
    return [expr {[string first "proc gcm_open" $t] >= 0 && [string first "proc console" $t] >= 0}]
}
# {the first whole one, a damaged one}
proc find {name} {
    set bad ""
    foreach d {usbflash0: usbflash1: flash:} { if {[file exists $d$name]} { if {[good $d$name]} { return [list $d$name $bad] }; set bad $d$name } }
    return [list "" $bad]
}
proc remove {name} { if {[file exists flash:$name]} { catch {exec "delete /force flash:$name"} } }

# One file from GitHub to the flash: "" when it is there, else what IOS says. With the new name of the project first, then the old one.
proc copy_from {path to} {
    global REPO FORMER
    foreach from [list $REPO $FORMER] {
        set out [run "copy $from$path flash:$to"]
        if {[regexp {[0-9]+ bytes copied} $out]} { return "" }
        if {![regexp -nocase {no such file|not found|404} $out]} break
    }
    set why ""
    foreach l [split $out "\n"] { if {[regexp {%\s?(\S.*)$} $l x l]} { set why [string trim $l] } }
    return [expr {[string length $why] ? $why : [string range [string trim $out] 0 150]}]
}
# Gets the newest version for this kind of switch, and gives the name of the file. What was set for it is taken back; only the
# certificates that GitHub is signed with stay (crypto pki trustpoint unifi-...).
proc get_file {kind name} {
    puts "   $name is not on a USB stick or in flash:, so the switch gets it from the project on GitHub..."
    set by "Or put $name next to install.tcl on the USB stick, and run this again. It is on https://github.com/HeyvaertSeppe/project-unified in the folder dist[expr {[string equal $kind 2960x] ? "/2960x" : ""}]"
    if {[clock seconds] < 1735689600} { stop "The clock of the switch is wrong, and without the right time no certificate can be checked. Set it:  ntp server pool.ntp.org\n   $by" }
    set host raw.githubusercontent.com; set ips "185.199.108.133 185.199.109.133 185.199.110.133 185.199.111.133"
    set have [run "show running-config"]
    set asks alert; regexp -line {^file prompt (\S+)} $have x asks
    set mine {}; set back [list "file prompt $asks"]
    if {[string first "ip host $host " $have] < 0 && [regexp {Name servers are 255\.255\.255\.255|static mappings} [run "show hosts"]]} { lappend mine "ip host $host $ips"; lappend back "no ip host $host" }
    ios_config "file prompt quiet"
    foreach l $mine { ios_config $l }
    if {[string first "crypto pki trustpoint unifi-" $have] < 0} {
        set f [open flash:unifi-get.ca w]; puts -nonewline $f $::ROOTS; close $f
        run "copy flash:unifi-get.ca running-config"
        remove unifi-get.ca
    }
    set why [copy_from dist/versions.txt unifi-get.lst]
    if {[string length $why] && [regexp {interface GigabitEthernet0/0\s*\n} $have]} {
        # a 3650 whose way to the internet is the management port, which has a routing table of its own
        set was ""; regexp -line {^ip http client source-interface \S+} $have was
        ios_config "ip http client source-interface GigabitEthernet0/0"
        lappend back [expr {[string length $was] ? $was : "no ip http client source-interface"}]
        if {[string first "ip host vrf Mgmt-vrf $host " $have] < 0} { ios_config "ip host vrf Mgmt-vrf $host $ips"; lappend back "no ip host vrf Mgmt-vrf $host" }
        set why [copy_from dist/versions.txt unifi-get.lst]
    }
    set to unifi-get[file extension $name]; set v ""
    if {![string length $why]} {
        set f [open flash:unifi-get.lst r]; set list [read $f]; close $f
        if {![regexp -line "^catalyst-$kind (\\S+) \\S+ (\[0-9\]+) \\S+ (\[0-9a-f\]+) (dist/\\S+) " $list x v size md5 path]} { set why "the list of versions is not complete" } else {
            set why [copy_from $path $to]
            if {![string length $why] && [string first $md5 [string tolower [run "verify /md5 flash:$to"]]] < 0} { set why "the file did not arrive whole" }
        }
    }
    remove unifi-get.lst
    foreach l $back { catch {ios_config $l} }
    if {[string length $why]} { remove $to; stop "The switch could not get it. IOS says: $why\n   $by" }
    puts "   Version $v, and its checksum is right"
    return flash:$to
}
# the file for this switch, wherever it is
proc agent_file {kind name} {
    foreach {me bad} [find $name] break
    if {[string length $bad]} { puts "   $bad is damaged, so that one is not used" }
    if {[string equal $me ""]} { set me [get_file $kind $name] } else { puts "   $me" }
    return $me
}

# --- every Catalyst 2960: the agent is a Tcl script. EEM starts it on a 2960-X, and kron on the others, which have no EEM ---
# waits for the agent's answer to a question of the page
proc answered {id times} {
    for {set i 0} {$i < $times} {incr i} { after 2000; set got ""; catch {set f [open flash:unifi2960x.out r]; set got [read $f]; close $f}; if {[regexp "id=$id\n" $got]} { return 1 } }
    return 0
}
proc start_eem {} {
    ios_config "event manager applet unifi2960x" "event timer watchdog time 300 maxrun 900" \
        "action 1.0 cli command \"enable\"" "action 2.0 cli command \"terminal length 0\"" "action 3.0 cli command \"tclsh flash:unifi2960x-run.tcl\""
    uplevel #0 boot_applet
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
        if {[answered $id 20]} { return 1 }
    }
    return 0
}
proc start_kron {} {
    puts "   This IOS has no EEM. So its scheduler, kron, starts the agent: every two minutes, when it does not run already."
    ios_config "kron policy-list unifi2960x" "cli tclsh flash:unifi2960x-run.tcl"
    ios_config "kron occurrence unifi2960x in 2 recurring" "policy-list unifi2960x"
    catch {ios_config "scripting tcl low-memory 4194304"}        ;# when memory runs out, the switch comes before the agent
    if {[string first "kron occurrence unifi2960x" [exec "show running-config"]] < 0} { stop "IOS did not take that either. Look at: show kron schedule" }
    if {[clock seconds] < 1735689600} { puts "   !! The clock of the switch is wrong, and kron needs it:  ntp server <address of a time server>" }
    puts "   Waiting for it to start (up to 5 minutes)..."
    # a question like those of the page shows that kron has started it, and that the buttons will work
    set id [expr {[clock seconds] % 1000000}]; catch {exec "show clock | redirect flash:unifi-ask_${id}_test_x_x"}
    if {[answered $id 150]} { return 1 }
    puts "   !! It has not started yet. Look at:  show kron schedule   and   show logging | include UNIFI"
    return 0
}
proc install_2960x {model v} {
    foreach c {socket binary fconfigure clock ios_config} { if {![llength [info commands $c]]} { stop "the Tcl of this IOS has no '$c'. Use IOS 15.2(7)E or later; the agent cannot run without it." } }

    puts "\n1. The page of the switch: who may sign in"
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

    puts "\n2. The address of the switch"
    # A switch can have an address in more than one VLAN. The one to show is the one that you are signed in on.
    set ip ""; set all {}; set on ""
    foreach l [split [exec {show ip interface brief}] "\n"] {
        if {[regexp {^\s*(\S+)\s+([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)\s.*up\s+up} $l x n a]} { lappend all $a; set where($a) $n } }
    catch { foreach l [split [exec "show tcp brief"] "\n"] {
        if {[regexp {\s([0-9]+\.[0-9]+\.[0-9]+\.[0-9]+)\.(22|23)\s.*ESTAB} $l x a] && [lsearch -exact $all $a] >= 0 && [lsearch -exact $on $a] < 0} { lappend on $a } } }
    if {[llength $on] == 1} { set ip [lindex $on 0] } elseif {[llength $all]} { set ip [lindex $all 0] }
    if {[string equal $ip ""]} {
        puts "It has none. Asking your router for one, on VLAN 1..."
        ios_config "interface Vlan1" "ip address dhcp" "no shutdown"
        for {set i 0} {$i < 12 && [string equal $ip ""]} {incr i} { after 5000; regexp {Vlan1\s+([0-9]+\.[0-9.]+)\s} [exec "show ip interface brief"] x ip }
        if {[string equal $ip ""]} { stop "no address received. Connect the switch to your network, or set an address, and run this again." }
    }
    puts "   $ip[expr {[llength $on] == 1 ? "   (you are signed in on this one)" : ""}]"
    set others {}
    foreach a $all { if {![string equal $a $ip]} { lappend others $a; puts "   $a   (another one, on $where($a))" } }
    if {[llength $others]} { puts "   They come from the settings that the switch had already: one for each VLAN interface with an address. Nothing changes there." }

    puts "\n3. The version for this switch goes to its flash"
    set me [agent_file 2960x unifi2960x.tcl]
    if {![string equal $me flash:unifi2960x.tcl]} {
        set f [open $me r]; set text [read $f]; close $f
        set f [open flash:unifi2960x.tcl w]; puts -nonewline $f $text; close $f
        remove unifi-get.tcl
    }
    # an applet that does nothing tells whether this IOS really has EEM: older ones know the word only
    catch {ios_config "event manager applet unifi-try" "event none" "action 1.0 syslog msg \"unifi\""}
    set eem [expr {[string first "event manager applet unifi-try" [exec "show running-config"]] >= 0}]
    catch {ios_config "no event manager applet unifi-try"}
    # a file of its own, because not every IOS hands words after the file name to a script. It also puts the version before an
    # update back, when the new one was started three times and never got through a round.
    # Without EEM, kron starts it every two minutes, also while it runs. Who runs says so in unifi2960x.on, and then there is nothing
    # to do, unless that was before the switch restarted
    set f [open flash:unifi2960x-run.tcl w]
    puts $f {proc slurp {n} { set t ""; catch {set f [open flash:$n r]; set t [read $f]; close $f}; return $t }
proc spit {n t} { set f [open flash:$n w]; puts -nonewline $f $t; close $f }
set AGAIN 1
if {[string length [set on [slurp unifi2960x.on]]]} {
    set now [clock seconds]; set KRON $now-[expr {abs([clock clicks]) % 100000}]
    if {[regexp {^\S+ ([0-9]+)} $on x t] && $now >= $t && $now - $t < 600} {
        set v [exec "show version"]; set up 0
        foreach {u s} {year 31536000 week 604800 day 86400 hour 3600 minute 60} { if {[regexp "uptime is\[^\n\]*?(\[0-9\]+) $u" $v x n]} { incr up [expr {$n * $s}] } }
        set AGAIN [expr {$now - $up > $t}]
    }
    if {$AGAIN} { spit unifi2960x.on "$KRON $now\n" }
}
for {set i 0} {$AGAIN && ($i < 2 || [info exists KRON])} {incr i} {
    set AGAIN 0; set BEGAN [clock seconds]; set bad 0
    if {[regexp {^([0-9]+) ([0-9.]+)} [slurp unifi2960x.try] x n v]} {
        if {$n < 3} { spit unifi2960x.try "[expr {$n + 1}] $v" } elseif {[string length [set t [slurp unifi2960x.old]]] > 9999} { spit unifi2960x.tcl $t; spit unifi2960x.try "bad $v" }
    }
    set argv run
    if {[catch {source flash:unifi2960x.tcl} e]} { set bad 1; catch {exec "send log 5 UNIFI: the agent does not start: $e"} }
    if {[info exists KRON] && [string match "$KRON *" [slurp unifi2960x.on]]} {
        if {$bad} { set AGAIN 0; spit unifi2960x.on "-\n" } else { set AGAIN 1; if {[clock seconds] - $BEGAN < 20} { after 15000 } }
    } elseif {[info exists KRON]} { set AGAIN 0 }
}}
    close $f
    set f [open flash:unifi2960x.try w]; puts $f ok; close $f
    if {$eem} { remove unifi2960x.on } elseif {![file exists flash:unifi2960x.on]} { set f [open flash:unifi2960x.on w]; puts $f -; close $f }

    puts "\n4. How fast this switch does UniFi's encryption (this takes some seconds)"
    set ::argv test; set ::words {}
    if {[catch {uplevel #0 {source flash:unifi2960x.tcl}} e]} { stop "the agent does not run on this IOS: $e" }

    puts "\n5. A backup of the present configuration"
    set ::NORUN 1
    if {[catch {uplevel #0 {source flash:unifi2960x.tcl}; backup} b]} { stop "no backup: $b" }
    puts "   flash:$b"

    puts "\n6. The UniFi controller"
    uplevel #0 { load_set; load_state }
    if {![catch {uplevel #0 { read_version; lindex [model] 1 }} m]} { puts "   In UniFi this switch is a $m" }
    # what was typed earlier stays; else the agent looks for it, now and later
    set text ""; set old ""
    if {[file exists flash:unifi2960x.set]} { set f [open flash:unifi2960x.set r]; set text [read $f]; close $f; regexp {inform=http://([0-9.]+):} $text x old }
    if {![string length $text]} { set f [open flash:unifi2960x.set w]; puts $f "apply=auto\ninform=\nuplink=\nreset=0\nrestart=off\nupdate=offer"; close $f }
    set known $::ST(adopted)
    if {[string length $old]} { puts "   $old, as it was. To have it found by itself: unifi controller auto" } else {
        uplevel #0 { load_set; load_state }
        if {$known} { puts "   This switch is adopted already, through $::ST(url)" } else {
            puts "   Looking for it in the network of this switch. This takes up to three minutes..."
            if {[catch {uplevel #0 {read_version; read_macs; find_uplink; seek "" 170}} found]} { puts "   $found"; set found "" }
            if {[llength $found]} { puts "   Found: [join $found {, }]"; uplevel #0 [list take_found $found]
            } else { puts "   Not found yet. The agent goes on looking. Is it in another network? Then type: unifi controller <its IP address>" }
        }
    }

    puts "\n7. Starting it, now and after every restart of the switch"
    uplevel #0 { load_set }; set ::SET(start) [expr {$eem ? "eem" : "kron"}]; save_set; tell_page
    set buttons [expr {$eem ? [start_eem] : [start_kron]}]
    ios_config "alias exec unifi tclsh flash:unifi2960x.tcl"
    if {$eem && [string first "event manager applet unifi2960x" [exec "show running-config"]] < 0} { stop "IOS did not take the applet. Look at: show event manager version" }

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
    # before 15.2, IOS has only the encryption that browsers stopped accepting
    set weak [regexp {Version (12|15\.[01])[.(]} $v]
    if {$https && !$weak} { ios_config "no ip http server"; set url https://$ip } elseif {$https} { ios_config "ip http server"; set url http://$ip
        puts "   The encryption of this IOS is too old for today's browsers, so the page is on port 80 too. Your password goes over the network readable: let only your own computer in."
    } else { ios_config "ip http server"; set url http://$ip
        puts "   This IOS does not start HTTPS (see: show ip http server secure status), so the page is on port 80, without encryption." }
    if {!$buttons} { puts "   The page can show everything, but its buttons do not work on this IOS: use the commands of `unifi` instead." }
    puts "   Cisco's page is gone. The new one:  $url   (your browser warns once about the certificate of the switch)"
    if {$https && !$weak} { puts "   Type https:// in front of the address too. Without it the browser says that the connection was refused, because port 80 is closed." }
    if {[llength $others]} { puts "   It is on the other address of the switch too: [join $others {, }]" }

    if {$known} { puts "\nDone. The switch stays adopted: there is nothing to press in UniFi. If UniFi took over its settings before, that stays too."
        puts "If not, do it now:" } else { puts "\nDone. Within [expr {$eem ? "a minute or two" : "five minutes"}] this switch appears in UniFi: press Adopt there. Then:" }
    puts "Let UniFi take over the settings of this switch: paste unifi-import.js in the browser (see the guide)."
    puts "Until UniFi has exactly the same settings, nothing changes on the switch. To see how far it is: unifi plan"
    puts "When all is well, keep it for after a restart: write memory"
    # its own applet for the start of the switch hears this and starts the agent now, unless one runs already
    if {$eem} { catch { if {[string first unifi2960x [exec "show event manager policy active"]] < 0} { exec "send log 5 UNIFI: starting now, as after SYS-5-RESTART" } } }
}

# --- Catalyst 3650: the agent is a Python program in Guest Shell, kept going by an EEM applet -------------------------------
proc install_3650 {model v} {
    if {[regexp {Version (0?3\.[0-9.]+[A-Z]*)} $v x old]} { stop "This switch runs IOS-XE $old, which has no Guest Shell. Put IOS-XE 16.12 on it first." }

    puts "\n== Backup of the running configuration: flash:before-unifi.cfg"
    if {![file exists "flash:before-unifi.cfg"]} { run "show running-config | redirect flash:before-unifi.cfg" }

    set port [run "show running-config interface GigabitEthernet0/0"]
    if {![regexp {ip address (\d|dhcp)} $port]} {
        puts "\n== The management port Gi0/0 has no address: asking for one by DHCP"
        ios_config "interface GigabitEthernet0/0" "ip address dhcp" "no shutdown"
    }
    ios_config "lldp run"

    puts "\n== The version for this switch"
    foreach {tar bad} [find unifi3650.tar] break
    if {[string equal $tar ""]} { for {set i 0} {$i < 6 && ![regexp {GigabitEthernet0/0 +[0-9]+\.} [run "show ip interface brief"]]} {incr i} { after 5000 } }
    set tar [agent_file 3650 unifi3650.tar]

    if {![regexp {IOx service[^\n]*: *Running} [run "show iox-service"]]} {
        puts "\n== Starting IOx, this takes a few minutes"
        ios_config "iox"
        for {set i 0} {$i < 40} {incr i} {
            after 10000
            if {[regexp {IOx service[^\n]*: *Running} [run "show iox-service"]]} break
        }
        if {$i == 40} { stop "IOx did not start. See: show iox-service" }
    }
    if {![regexp {ready} [run "guestshell run echo ready"]]} {
        puts "\n== Turning on Guest Shell, this takes a few minutes"
        puts [run "guestshell enable"]
        for {set i 0} {$i < 30} {incr i} {
            if {[regexp {ready} [run "guestshell run echo ready"]]} break
            after 10000
        }
        if {$i == 30} { stop "Guest Shell did not start. See: show app-hosting list" }
    }

    puts "\n== Copying the agent"
    set ctl "guestshell run python /flash/unifi3650/agent/ctl.py"
    set fresh [expr {![file exists "flash:unifi3650/state/config.json"]}]
    if {!$fresh} {
        ios_config "no event manager applet unifi-agent"
        run "$ctl stop"
        run "delete /recursive /force flash:unifi3650/agent"
    }
    run "archive tar /xtract $tar flash:unifi3650"
    remove unifi-get.tar

    puts "\n== Checking what this switch can do"
    set check [run "$ctl check"]
    puts $check
    if {![regexp {IOS access: ok} $check]} { stop "The agent cannot read this switch. Nothing was started; please report the lines above" }
    if {$fresh} { puts [run "$ctl password"] }

    puts "\n== Starting the agent, now and after every reload"
    ios_config "event manager applet unifi-agent authorization bypass" "event timer watchdog time 120 maxrun 100" \
        "action 1.0 cli command \"enable\"" "action 2.0 cli command \"guestshell run python /flash/unifi3650/agent/boot.py\""
    puts [run "guestshell run python /flash/unifi3650/agent/boot.py"]

    puts "\n== Its page takes the place of Cisco's, on port 443"
    set was {}
    foreach l [split [run "show running-config | include ^ip http"] "\n"] { set l [string trim $l]; if {[regexp {^ip http (secure-)?server$} $l]} { lappend was $l } }
    ios_config "no ip http secure-server" "no ip http server"
    set page ""
    for {set i 0} {$i < 6} {incr i} {
        after 5000
        set page [run "$ctl web"]
        if {[regexp {443: ok} $page]} break
    }
    if {[regexp {443: ok} $page] && ![regexp {IOS access: ok} [run "$ctl check"]]} { set page "the agent needs Cisco's web server to be on" }
    set https [regexp {443: ok} $page]
    if {!$https} {
        puts "The page cannot use port 443: $page"
        run "$ctl unweb"
        foreach l $was { ios_config $l }
    }

    set address "the address of Gi0/0"
    regexp {GigabitEthernet0/0 +(\d+\.\d+\.\d+\.\d+)} [run "show ip interface brief"] all address
    if {$https} {
        puts "\nDone. Cisco's page is gone. The new one:  https://$address"
        puts "(the browser warns once about its certificate; if it cannot be opened, use http://$address:8880)"
    } else { puts "\nDone. The page of the switch:  http://$address:8880" }
    puts "The agent looks for your UniFi controller by itself. In UniFi, press Adopt."
    puts "To keep this after a reload, type:  write memory"
}

proc install {} {
    puts "\nProject UniFied: this switch in UniFi"
    set v [exec "show version"]
    foreach {model kind} [which $v] break
    if {[string equal $kind ""]} {
        set kind [expr {[regexp -nocase {IOS[- ]XE} $v] ? "3650" : "2960x"}]
        puts "\nThis is [expr {[string length $model] ? "a $model" : "a switch that does not say which model it is"}]. Project UniFied is made for the Catalyst 2960 and 3650."
        puts "The version for the Catalyst [expr {[string equal $kind 3650] ? "3650" : "2960"}] comes closest, but nobody has tried that."
        if {![string match -nocase y* [ask "Go on anyway? (y/n) "]]} { stop "nothing was changed" }
        if {[string equal $model ""]} { set model "this switch" }
    } else {
        puts "\nThis is a $model[about $model].\nSo it gets the version for the Catalyst [expr {[string equal $kind 3650] ? "3650" : "2960"}]."
        if {![string match WS-C2960X-* $model]} { puts "It was not tried on a real switch of this kind yet: have a console cable at hand, and a moment when the network may be down." }
    }
    if {[regexp {\(([0-9]+) bytes free\)} [run "dir flash:"] x free] && [string length $free] < 7} { stop "flash: is full: [expr {$free / 1024}] KB free, and this needs 1 MB. Remove an old image first (dir flash:)" }
    install_$kind $model $v
}
if {[catch {install} problem]} { if {![string equal $problem "installation stopped"]} { puts "\n!! $problem" } }
