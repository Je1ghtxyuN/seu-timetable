(() => {
  "use strict";

  const text = (element) =>
    (element?.textContent || "").replace(/\u00a0/g, " ").replace(/\s+/g, " ").trim();

  const legacyTermElement = document.querySelector(
    '#xnxq01id, select[name="xnxq01id"], input[name="xnxq01id"], [data-seu-term]'
  );
  const wiseduTermElement = document.querySelector('#dqxnxq2');
  const rawTerm = legacyTermElement
    ? ("value" in legacyTermElement
      ? legacyTermElement.value
      : legacyTermElement.dataset?.seuTerm || text(legacyTermElement))
    : text(wiseduTermElement);
  const yearMatch = rawTerm.match(/(20\d{2})\s*[-－—]\s*(20\d{2})/);
  const semesterMatch = rawTerm.match(
    /(?:20\d{2})\s*[-－—]\s*(?:20\d{2})(?:\s*学年)?\s*(?:[-－—]\s*)?(?:第)?\s*([一二12])\s*(?:学期)?/
  );
  const seasonMatch = rawTerm.match(/(秋季|春季)\s*学期/);
  const isSummer = rawTerm.includes("暑期学校");
  if (!yearMatch || (!semesterMatch && !seasonMatch && !isSummer)) {
    return {
      ok: false,
      error: { code: "unsupported_schedule_page", message: "Missing URP term" },
    };
  }
  const termKind = isSummer
    ? "summer"
    : seasonMatch
      ? (seasonMatch[1] === "秋季" ? "autumn" : "spring")
      : (semesterMatch[1] === "1" || semesterMatch[1] === "一" ? "autumn" : "spring");
  const term = `${yearMatch[1]}-${yearMatch[2]}-${termKind}`;

  const expandWeeks = (raw) => {
    const parity = raw.includes("单") ? 1 : raw.includes("双") ? 0 : null;
    const weeks = new Set();
    raw
      .replace(/[周单双()（）]/g, "")
      .split(/[,，、;；]/)
      .map((part) => part.trim())
      .filter(Boolean)
      .forEach((part) => {
        const range = part.match(/^(\d+)\s*[-－–—~～至]\s*(\d+)$/);
        if (range) {
          const start = Number(range[1]);
          const end = Number(range[2]);
          if (start < 1 || end > 53 || end < start) throw Error("课表周次异常");
          for (let week = start; week <= end; week += 1) weeks.add(week);
          return;
        }
        if (/^\d+$/.test(part)) weeks.add(Number(part));
      });
    return Array.from(weeks)
      .filter((week) => parity === null || week % 2 === parity)
      .sort((left, right) => left - right);
  };

  const courses = [];
  const apiState = window.__mplanScheduleApiState;
  const apiRows = apiState?.status === 'ready' && apiState.termID === term
    ? apiState.rows
    : null;
  if (Array.isArray(apiRows)) apiRows.forEach((row) => {
    if (!row || typeof row !== 'object') return;
    const courseName = String(row.KCM || '').trim();
    const teacher = String(row.SKJS || '').trim();
    const campus = String(row.XQMC || '').trim();
    const classroom = String(row.JASMC || '').trim();
    const location = campus
      ? `${campus} · ${classroom || '地点待定'}`
      : (classroom || '地点待定');
    const weekday = Number(row.SKXQ);
    const startSection = Number(row.KSJC);
    const endSection = Number(row.JSJC);
    const weeks = expandWeeks(String(row.ZCMC || ''));
    if (!courseName || !Number.isInteger(weekday) || weekday < 1 || weekday > 7
        || !Number.isInteger(startSection) || !Number.isInteger(endSection)
        || startSection < 1 || endSection < startSection || endSection > 13
        || weeks.length === 0) return;
    courses.push({
      course_name: courseName,
      teacher,
      location,
      course_code: String(row.KCH || row.KCDM || '').trim() || null,
      weekday,
      start_section: startSection,
      end_section: endSection,
      weeks,
    });
  });

  if (!apiState && courses.length === 0) document.querySelectorAll("td[id]").forEach((cell) => {
    const cellMatch = cell.id.match(/^([1-7])_(\d+)$/);
    if (!cellMatch) return;
    Array.from(cell.children)
      .filter((child) => child.classList.contains("class_div"))
      .forEach((courseElement) => {
        const fields = Array.from(courseElement.children)
          .filter((child) => child.tagName === "P")
          .map(text)
          .filter(Boolean);
        const weeksIndex = fields.findIndex((field) => field.includes("周"));
        const sectionsIndex = fields.findIndex((field) => field.includes("节"));
        if (fields.length < 4 || weeksIndex < 0 || sectionsIndex < 0) return;
        const sectionMatch = fields[sectionsIndex].match(
          /(\d+)\s*(?:[-－–—~～至]\s*(\d+))?\s*节/
        );
        if (!sectionMatch) return;
        const courseName = fields[0];
        const teacher = weeksIndex > 1 ? fields[1] : "";
        const location = fields[sectionsIndex + 1] || "";
        const weeks = expandWeeks(fields[weeksIndex]);
        if (!courseName || !location || weeks.length === 0) return;
        courses.push({
          course_name: courseName,
          teacher,
          location,
          course_code: fields[sectionsIndex + 2] || null,
          weekday: Number(cellMatch[1]),
          start_section: Number(sectionMatch[1]),
          end_section: Number(sectionMatch[2] || sectionMatch[1]),
          weeks,
        });
      });
  });

  if (!apiState && courses.length === 0) {
    const weekdays = new Map([
      ["一", 1], ["二", 2], ["三", 3], ["四", 4],
      ["五", 5], ["六", 6], ["日", 7], ["天", 7],
    ]);
    document.querySelectorAll('.wut_table .mtt_item_kcmc').forEach((card) => {
      const detailsElement = card.querySelector('.mtt_item_room');
      const details = text(detailsElement);
      if (!details) return;
      const fields = details.split(/[,，]/).map((field) => field.trim());
      const weekdayIndex = fields.findIndex((field) => /^星期[一二三四五六日天1-7]$/.test(field));
      if (weekdayIndex < 1 || weekdayIndex + 1 >= fields.length) return;
      const weekdayToken = fields[weekdayIndex].replace(/^星期/, "");
      const weekday = /^\d$/.test(weekdayToken)
        ? Number(weekdayToken)
        : weekdays.get(weekdayToken);
      const sectionMatch = fields[weekdayIndex + 1].match(
        /(\d+)\s*(?:[-－–—~～至]\s*(\d+))?\s*节/
      );
      const weeks = expandWeeks(fields.slice(0, weekdayIndex).join(','));
      const rawCourseLabel = Array.from(card.childNodes)
        .filter((node) => node.nodeType === Node.TEXT_NODE)
        .map((node) => (node.textContent || '').trim())
        .filter(Boolean).join(' ');
      const labelMatch = rawCourseLabel.match(
        /^([A-Za-z][A-Za-z0-9-]{4,})\s+(.+?)(?:\s*\[\d+\])?$/
      );
      const courseName = labelMatch ? labelMatch[2].trim() : rawCourseLabel;
      const teacherElement = card.querySelector('.mtt_item_jxbmc')
        || Array.from(card.children).find((child) =>
        child !== detailsElement && child.tagName !== 'BR' && text(child)
      );
      const teacher = text(teacherElement);
      const locationParts = fields.slice(weekdayIndex + 2)
        .filter(Boolean)
        .filter((field) => !/^教学班(?:群号|班号)[:：]/.test(field));
      const knownCampuses = new Set(['九龙湖', '四牌楼', '丁家桥', '无锡', '苏州']);
      const location = knownCampuses.has(locationParts[0])
        ? `${locationParts[0]} · ${locationParts[1] || '地点待定'}`
        : (locationParts[0] || '地点待定');
      if (!courseName || !weekday || !sectionMatch || weeks.length === 0) return;
      courses.push({
        course_name: courseName,
        teacher,
        location,
        course_code: labelMatch ? labelMatch[1] : null,
        weekday,
        start_section: Number(sectionMatch[1]),
        end_section: Number(sectionMatch[2] || sectionMatch[1]),
        weeks,
      });
    });
  }

  const uniqueCourses = [];
  const courseFingerprints = new Set();
  courses.forEach((course) => {
    const fingerprint = JSON.stringify(course);
    if (courseFingerprints.has(fingerprint)) return;
    courseFingerprints.add(fingerprint);
    uniqueCourses.push(course);
  });

  if (uniqueCourses.length === 0) {
    return {
      ok: false,
      error: {
        code: "unsupported_schedule_page",
        message: "No compatible URP course cells",
      },
    };
  }

  const pageTimeSlots = {};
  document.querySelectorAll('th[id^="0_"]').forEach((header) => {
    const sectionMatch = header.id.match(/^0_(\d+)$/);
    const timeMatch = text(header).match(
      /([01]\d|2[0-3]):([0-5]\d)\s*[-－–—~～至]\s*([01]\d|2[0-3]):([0-5]\d)/
    );
    if (!sectionMatch || !timeMatch) return;
    pageTimeSlots[sectionMatch[1]] = [
      `${timeMatch[1]}:${timeMatch[2]}`,
      `${timeMatch[3]}:${timeMatch[4]}`,
    ];
  });

  return {
    ok: true,
    result: { term, courses: uniqueCourses, page_time_slots: pageTimeSlots },
  };
})()
