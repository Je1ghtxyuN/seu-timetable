const {chromium} = require('playwright-core');
const fs = require('node:fs');
const path = require('node:path');
const readline = require('node:readline/promises');
const {currentSchedule} = require('./Sources/calendar');
const source = name => fs.readFileSync(path.join(__dirname, 'Sources', name+'.js'), 'utf8');
const trusted = "location.protocol === 'https:' && (location.hostname === 'seu.edu.cn' || location.hostname.endsWith('.seu.edu.cn'))";

async function setup(context) {
  await context.addInitScript({content: 'if (window === top && '+trusted+') {\n'+source('capture')+'\n}'});
}

async function read(context, now) {
  const matches = [];
  for (const page of context.pages()) {
    const response = await page.evaluate('('+trusted+') ? '+source('seu_urp_parser')+' : null').catch(() => null);
    if (response?.ok) matches.push(response.result);
  }
  if (matches.length !== 1) throw Error(matches.length ?
    '请只保留一个个人课表标签页。' : '尚未识别课表，请等待加载完成或刷新后重试。');
  return currentSchedule(matches[0], now);
}

async function launch() {
  for (const channel of ['msedge','chrome']) {
    try { return await chromium.launch({channel, headless:false, chromiumSandbox:true}); } catch {}
  }
  throw Error('无法启动浏览器，请确认已安装 Edge 或 Chrome。');
}

async function main() {
  const browser = await launch();
  const rl = readline.createInterface({input:process.stdin, output:process.stdout});
  browser.on('disconnected', () => rl.close());
  try {
    const context = await browser.newContext({viewport:null});
    await setup(context);
    const page = await context.newPage();
    await page.goto('https://i.seu.edu.cn/login', {waitUntil:'commit'});
    while (browser.isConnected()) {
      const answer = await rl.question('请登录并打开 本研课表 → 个人课表，切换到当前学期后回到这里按回车读取。输入 q 退出。\n');
      if (answer.trim().toLowerCase() === 'q') break;
      let schedule;
      try { schedule = await read(context); } catch (error) { console.log(error.message); continue; }
      const {term,events,ics} = schedule;
      console.log(schedule.label, '共', events.length, '次课');
      if (schedule.warning) console.log(schedule.warning);
      for (const e of events.slice(0,3)) console.log(new Date(e.start).toLocaleString('zh-CN',{timeZone:'Asia/Shanghai'}), e.title);
      if ((await rl.question('输入 y 保存 .ics，其他键返回课表：')).trim().toLowerCase() !== 'y') continue;
      const file = path.join(require('node:os').homedir(), 'Downloads', 'SEU-'+term+'-'+Date.now()+'.ics');
      fs.mkdirSync(path.dirname(file), {recursive:true});
      fs.writeFileSync(file, ics, {flag:'wx',mode:0o600});
      console.log('已保存', file, '\n可将文件发送到手机，在日历中打开并确认添加。');
      if (process.platform === 'win32') require('node:child_process').spawn('explorer.exe', ['/select,',file], {stdio:'ignore'}).unref();
      return;
    }
  } finally { rl.close(); await browser.close(); }
}
if (require.main === module) main().catch(() => {
  console.error('无法完成导出，请检查网络、浏览器窗口和下载目录权限。');
  process.exitCode = 1;
});
module.exports = {read,setup};
