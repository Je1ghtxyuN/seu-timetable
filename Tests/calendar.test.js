const test = require('node:test');
const assert = require('node:assert/strict');
const {convertSchedule, currentSchedule} = require('../Sources/calendar');
const {read, setup} = require('../windows');
const {chromium} = require('playwright-core');
const lesson = {course_name:'课程,一;\\\n'+ '测试📚'.repeat(30),teacher:'示例',location:'教学楼',
  start_section:1,end_section:2,weekday:2,weeks:[1,3]};
const data = {term:'2026-2027-autumn',courses:[lesson,lesson]};

test('北京时间、调课、去重、转义与 75 字节折行', () => {
  const {ics,events} = convertSchedule(data);
  assert.equal(events.length,2);
  assert.match(ics,/DTSTART:20260920T000000Z\r\nDTEND:20260920T013500Z/);
  assert.match(ics,/DTSTART:20260922T000000Z/);
  assert.ok(ics.includes('SUMMARY:课程\\,一\\;\\\\\\n'));
  assert.ok(ics.split('\r\n').every(line=>Buffer.byteLength(line)<=75));
  assert.equal(convertSchedule(data).events[0].uid,events[0].uid);
});
test('停课、未知校历、节次冲突及暑期越界', () => {
  assert.throws(()=>convertSchedule({...data,courses:[{...lesson,weekday:5,weeks:[1]}]}),/没有/);
  assert.throws(()=>convertSchedule({...data,term:'2027-2028-spring'}),/校历/);
  assert.throws(()=>convertSchedule({...data,page_time_slots:{1:['08:00','08:45']}}),/节次/);
  assert.throws(()=>convertSchedule({...data,term:'2026-2027-summer',courses:[{...lesson,weeks:[5]}]}),/范围/);
});
test('模拟浏览器读取 DOM、接口、切换学期和外域隔离', async t=>{
  const browser = await chromium.launch({channel:process.env.CHANNEL || 'chrome'});
  t.after(()=>browser.close());
  const context = await browser.newContext();
  await setup(context);
  await context.route('**/*', route => route.request().url().includes('cxxszhxqkb.do') ?
    route.fulfill({json:{datas:{cxxszhxqkb:{extParams:{code:1},rows:[
      {KCM:'示例课',SKJS:'教师',ZCMC:'1-4周(双)',SKXQ:1,KSJC:2,JSJC:3}
    ]}}}}) :
    route.fulfill({contentType:'text/html; charset=utf-8',body:`
      <div id="dqxnxq2">2026-2027学年第一学期</div>
      <div id="kcb_container"><table class="wut_table"><tr><td>
      <div class="mtt_item_kcmc">示例课程<span>老师</span><br><span class="mtt_item_room">1-4周(单),星期一,2-3节,教室</span></div>
      </td></tr></table></div>`}));
  const page = await context.newPage();
  await page.goto('https://example.org/');
  await assert.rejects(read(context, Date.parse('2026-12-21')),/尚未/);
  await page.goto('https://test.seu.edu.cn/');
  assert.equal((await read(context, Date.parse('2026-12-21'))).events.length,1);
  await page.evaluate(()=>fetch('/jwapp/sys/wdkb/modules/xskcb/cxxszhxqkb.do?XNXQDM=2026-2027-1').then(r=>r.json()));
  await page.waitForFunction(()=>window.__mplanScheduleApiState?.status==='ready');
  assert.equal((await read(context, Date.parse('2026-12-21'))).events.length,2);
  await page.evaluate(()=>document.querySelector('#dqxnxq2').textContent='2026-2027学年暑期学校');
  await assert.rejects(read(context, Date.parse('2026-12-21')),/尚未/);
});

test('按北京时间判断当前学期，包含开学前补课日并阻止错学期', () => {
  const at = instant => currentSchedule(data,Date.parse(instant));
  assert.throws(()=>at('2026-09-19T15:59:59Z'),/暑期学校/);
  assert.match(at('2026-09-19T16:00:00Z').label,/秋季/);
  assert.equal(at('2026-12-21').events.length,2);
  assert.throws(()=>at('2027-01-25'),/教学学期/);
  assert.throws(()=>at('2027-02-22'),/春季/);
  const spring = currentSchedule({...data,term:'2026-2027-spring'},Date.parse('2027-02-22'));
  assert.match(spring.ics,/DTSTART:20270223T000000Z/);
  assert.match(spring.warning,/调休/);
});
