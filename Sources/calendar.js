// Shared by JavaScriptCore (macOS) and Node (Windows). SEU uses UTC+8.
const slots = [
  '08:00', '08:50', '09:50', '10:40', '11:30', '14:00', '14:50',
  '15:50', '16:40', '17:30', '19:00', '19:50', '20:40',
].map(time => Number(time.slice(0, 2)) * 60 + Number(time.slice(3)));
const terms = {
  '2026-2027-autumn': {
    monday: '2026-09-21', start: '2026-09-20', end: '2027-01-24',
    makeup: {'2026-10-06': '2026-09-20', '2026-10-07': '2026-10-10'},
    closed: [['2026-09-25','2026-09-27'], ['2026-10-01','2026-10-07'], ['2026-11-05','2026-11-07']],
  },
  '2026-2027-spring': {monday: '2027-02-22', end: '2027-06-27', provisional: true},
  '2026-2027-summer': {monday: '2026-08-24', end: '2026-09-19'},
};

function escapeText(s) {
  return s.replace(/\\/g, '\\\\').replace(/\r\n?|\n/g, '\\n').replace(/[,;]/g, '\\$&');
}

function fold(line) {
  let result = '', bytes = 0;
  for (const char of line) {
    const cp = char.codePointAt(0);
    const length = cp < 128 ? 1 : cp < 2048 ? 2 : cp < 65536 ? 3 : 4;
    if (bytes + length > 75) {
      result += '\r\n ';
      bytes = 1;
    }
    result += char;
    bytes += length;
  }
  return result;
}

function stamp(ms) {
  return new Date(ms).toISOString().replace(/[-:]/g, '').slice(0, 15) + 'Z';
}

function serialize(events) {
  const lines = ['BEGIN:VCALENDAR','VERSION:2.0','PRODID:-//SEU Calendar//Course Export//ZH','CALSCALE:GREGORIAN'];
  const now = stamp(Date.now());
  for (const e of events) {
    lines.push('BEGIN:VEVENT', 'UID:' + e.uid, 'DTSTAMP:' + now,
      'DTSTART:' + stamp(e.start), 'DTEND:' + stamp(e.end),
      'SUMMARY:' + escapeText(e.title), 'LOCATION:' + escapeText(e.location),
      'DESCRIPTION:' + escapeText(e.notes), 'END:VEVENT');
  }
  return [...lines, 'END:VCALENDAR'].map(fold).join('\r\n') + '\r\n';
}

// Calendar dates: https://jwc.seu.edu.cn/xl/main.psp
function currentSchedule(data, now = Date.now()) {
  const today = new Date(now + 8 * 3600000).toISOString().slice(0,10);
  const term = Object.keys(terms).find(id => {
    const rules = terms[id];
    return (rules.start || rules.monday) <= today && today <= rules.end;
  });
  if (!term) throw Error('当前日期不在已配置的教学学期内，请核对学校校历或更新程序。');
  const season = {summer:'暑期学校', autumn:'秋季学期', spring:'春季学期'}[term.split('-')[2]];
  const label = term.slice(0,9) + ' 学年' + season;
  if (data.term !== term) throw Error('请在个人课表中切换到当前学期（' + label + '），等加载完成后重新读取。');
  const result = convertSchedule(data);
  result.label = label;
  result.warning = terms[term].provisional ? '仅按教学周排课，未计入节假日调休，请核对后添加。' : '';
  return result;
}

function convertSchedule({term, courses, page_time_slots = {}}) {
  const rules = Object.hasOwn(terms, term) && terms[term];
  if (!rules) throw Error('尚未配置该学期的校历和调休，已停止导入。');
  if (Object.keys(page_time_slots).length) {
    const clock = m => new Date(m * 60000).toISOString().slice(11,16);
    if (Object.keys(page_time_slots).length !== slots.length ||
        slots.some((m,i) => String(page_time_slots[i+1]) !== [clock(m),clock(m+45)].join(',')))
      throw Error('页面节次时间不完整或与内置作息不一致。');
  }
  const result = new Map();
  const valid = (n, max) => Number.isInteger(n) && n >= 1 && n <= max;
  for (const c of courses) {
    const {weekday, start_section:a, end_section:b, course_name:title, location, teacher, course_code:code} = c;
    if (!valid(weekday,7) || !valid(a,b) || !valid(b,13) || !title || !c.weeks.length)
      throw Error('课程字段不完整，请刷新重试。');
    for (const week of c.weeks) {
      if (!valid(week,53)) throw Error('课表周次异常。');
      const offset = 7 * (week - 1) + weekday - 1;
      const date = new Date(Date.parse(rules.monday) + offset * 86400000).toISOString().slice(0,10);
      if (rules.end && date > rules.end) throw Error('课程超出学期日期范围。');
      const makeup = rules.makeup?.[date];
      if (!makeup && rules.closed?.some(([from,to]) => from <= date && date <= to)) continue;
      const midnight = Date.parse((makeup || date) + 'T00:00:00+08:00');
      const start = midnight + slots[a-1] * 60000;
      const end = midnight + (slots[b-1]+45) * 60000;
      const notes = [teacher && '教师：'+teacher, '第'+week+'周 · 第'+(a===b?a:a+'–'+b)+'节',
        code && '课程编号：'+code].filter(Boolean).join('\n');
      const key = JSON.stringify([title,code,teacher,location]);
      // Stable, non-secret label for an occurrence across repeated exports.
      let hash = 2166136261;
      for (let i=0; i<key.length; i++) hash = Math.imul(hash ^ key.charCodeAt(i), 16777619);
      const uid = [term,week,weekday,a,b,hash>>>0].join('-')+'@seu-calendar.local';
      result.set(uid, {uid,start,end,title,location,notes});
    }
  }
  const events = [...result.values()].sort((a,b) => a.start-b.start);
  if (!events.length) throw Error('没有可导出的课程，请检查学期。');
  return {term, events, ics:serialize(events)};
}

if (typeof module !== 'undefined') module.exports = {convertSchedule, currentSchedule};
