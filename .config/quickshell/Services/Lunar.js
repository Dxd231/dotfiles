.pragma library

// Vietnamese lunar calendar (âm lịch) and Vietnam's public days off, all computed here so any year the
// calendar shows is ready at once. The conversion is Hồ Ngọc Đức's algorithm (astronomical new moons and
// solar terms at UTC+7, https://www.informatik.uni-leipzig.de/~duc/amlich/); the days off follow Labour Code
// 2019 art. 112 plus Vietnam Culture Day (24 Nov, from 2026). The bridge and swapped days the government
// announces each year can't be derived; Calendar keeps those as hand-added extras.

const TZ = 7;

function INT(d) { return Math.floor(d); }

function jdFromDate(dd, mm, yy) {
    const a = INT((14 - mm) / 12), y = yy + 4800 - a, m = mm + 12 * a - 3;
    let jd = dd + INT((153 * m + 2) / 5) + 365 * y + INT(y / 4) - INT(y / 100) + INT(y / 400) - 32045;
    if (jd < 2299161)
        jd = dd + INT((153 * m + 2) / 5) + 365 * y + INT(y / 4) - 32083;
    return jd;
}

function jdToDate(jd) {
    let b, c;
    if (jd > 2299160) {
        const a = jd + 32044;
        b = INT((4 * a + 3) / 146097);
        c = a - INT((b * 146097) / 4);
    } else {
        b = 0;
        c = jd + 32082;
    }
    const d = INT((4 * c + 3) / 1461), e = c - INT((1461 * d) / 4), m = INT((5 * e + 2) / 153);
    return [e - INT((153 * m + 2) / 5) + 1, m + 3 - 12 * INT(m / 10), b * 100 + d - 4800 + INT(m / 10)];
}

function newMoon(k) {
    const T = k / 1236.85, T2 = T * T, T3 = T2 * T, dr = Math.PI / 180;
    let jd1 = 2415020.75933 + 29.53058868 * k + 0.0001178 * T2 - 0.000000155 * T3;
    jd1 += 0.00033 * Math.sin((166.56 + 132.87 * T - 0.009173 * T2) * dr);
    const M = 359.2242 + 29.10535608 * k - 0.0000333 * T2 - 0.00000347 * T3;
    const Mpr = 306.0253 + 385.81691806 * k + 0.0107306 * T2 + 0.00001236 * T3;
    const F = 21.2964 + 390.67050646 * k - 0.0016528 * T2 - 0.00000239 * T3;
    let C1 = (0.1734 - 0.000393 * T) * Math.sin(M * dr) + 0.0021 * Math.sin(2 * dr * M);
    C1 = C1 - 0.4068 * Math.sin(Mpr * dr) + 0.0161 * Math.sin(dr * 2 * Mpr);
    C1 = C1 - 0.0004 * Math.sin(dr * 3 * Mpr);
    C1 = C1 + 0.0104 * Math.sin(dr * 2 * F) - 0.0051 * Math.sin(dr * (M + Mpr));
    C1 = C1 - 0.0074 * Math.sin(dr * (M - Mpr)) + 0.0004 * Math.sin(dr * (2 * F + M));
    C1 = C1 - 0.0004 * Math.sin(dr * (2 * F - M)) - 0.0006 * Math.sin(dr * (2 * F + Mpr));
    C1 = C1 + 0.0010 * Math.sin(dr * (2 * F - Mpr)) + 0.0005 * Math.sin(dr * (2 * Mpr + M));
    const deltat = T < -11 ? 0.001 + 0.000839 * T + 0.0002261 * T2 - 0.00000845 * T3 - 0.000000081 * T * T3
                           : -0.000278 + 0.000265 * T + 0.000262 * T2;
    return jd1 + C1 - deltat;
}

function sunLongitude(jdn) {
    const T = (jdn - 2451545.0) / 36525, T2 = T * T, dr = Math.PI / 180;
    const M = 357.52910 + 35999.05030 * T - 0.0001559 * T2 - 0.00000048 * T * T2;
    const L0 = 280.46645 + 36000.76983 * T + 0.0003032 * T2;
    let DL = (1.914600 - 0.004817 * T - 0.000014 * T2) * Math.sin(dr * M);
    DL = DL + (0.019993 - 0.000101 * T) * Math.sin(dr * 2 * M) + 0.000290 * Math.sin(dr * 3 * M);
    let L = (L0 + DL) * dr;
    L = L - Math.PI * 2 * INT(L / (Math.PI * 2));
    return L;
}

function sunTerm(dayNumber) { return INT(sunLongitude(dayNumber - 0.5 - TZ / 24) / Math.PI * 6); }
function newMoonDay(k) { return INT(newMoon(k) + 0.5 + TZ / 24); }

function lunarMonth11(yy) {
    const off = jdFromDate(31, 12, yy) - 2415021;
    const k = INT(off / 29.530588853);
    let nm = newMoonDay(k);
    if (sunTerm(nm) >= 9)
        nm = newMoonDay(k - 1);
    return nm;
}

function leapMonthOffset(a11) {
    const k = INT((a11 - 2415021.076998695) / 29.530588853 + 0.5);
    let last = 0, i = 1, arc = sunTerm(newMoonDay(k + i));
    do {
        last = arc;
        i++;
        arc = sunTerm(newMoonDay(k + i));
    } while (arc !== last && i < 14);
    return i - 1;
}

const _memo = {};

// { day, month, year, leap } for a Date (its local calendar day)
function fromDate(date) {
    const dd = date.getDate(), mm = date.getMonth() + 1, yy = date.getFullYear();
    const key = yy * 10000 + mm * 100 + dd;
    if (_memo[key])
        return _memo[key];
    const dayNumber = jdFromDate(dd, mm, yy);
    const k = INT((dayNumber - 2415021.076998695) / 29.530588853);
    let monthStart = newMoonDay(k + 1);
    if (monthStart > dayNumber)
        monthStart = newMoonDay(k);
    let a11 = lunarMonth11(yy), b11 = a11, lunarYear;
    if (a11 >= monthStart) {
        lunarYear = yy;
        a11 = lunarMonth11(yy - 1);
    } else {
        lunarYear = yy + 1;
        b11 = lunarMonth11(yy + 1);
    }
    const diff = INT((monthStart - a11) / 29);
    let month = diff + 11, leap = false;
    if (b11 - a11 > 365) {
        const leapDiff = leapMonthOffset(a11);
        if (diff >= leapDiff) {
            month = diff + 10;
            leap = diff === leapDiff;
        }
    }
    if (month > 12)
        month -= 12;
    if (month >= 11 && diff < 4)
        lunarYear -= 1;
    return (_memo[key] = { day: dayNumber - monthStart + 1, month: month, year: lunarYear, leap: leap });
}

// the solar Date of a lunar day (not in a leap month)
function toDate(day, month, year) {
    let a11, b11;
    if (month < 11) {
        a11 = lunarMonth11(year - 1);
        b11 = lunarMonth11(year);
    } else {
        a11 = lunarMonth11(year);
        b11 = lunarMonth11(year + 1);
    }
    const k = INT(0.5 + (a11 - 2415021.076998695) / 29.530588853);
    let off = month - 11;
    if (off < 0)
        off += 12;
    if (b11 - a11 > 365 && off >= leapMonthOffset(a11))
        off += 1;
    const d = jdToDate(newMoonDay(k + off) + day - 1);
    return new Date(d[2], d[1] - 1, d[0]);
}

function _key(d) {
    return d.getFullYear() + "-" + String(d.getMonth() + 1).padStart(2, "0") + "-" + String(d.getDate()).padStart(2, "0");
}

const _years = {};

// "yyyy-MM-dd" -> { name (Vietnamese), en } for one year's statutory days off
function holidaysOf(year) {
    if (_years[year])
        return _years[year];
    const out = {};
    const put = (d, name, en) => { out[_key(d)] = { name: name, en: en }; };
    put(new Date(year, 0, 1), "Tết Dương lịch", "New Year's Day");
    // Tết: the last day of the old lunar year, then the first four days of the new one
    const tet = toDate(1, 1, year);
    const tetNames = ["Giao thừa", "Mùng 1 Tết", "Mùng 2 Tết", "Mùng 3 Tết", "Mùng 4 Tết"];
    for (let i = 0; i < 5; i++)
        put(new Date(tet.getFullYear(), tet.getMonth(), tet.getDate() - 1 + i), tetNames[i], "Lunar New Year");
    put(toDate(10, 3, year), "Giỗ Tổ Hùng Vương", "Hùng Kings' Day");
    put(new Date(year, 3, 30), "Ngày Giải phóng miền Nam", "Reunification Day");
    put(new Date(year, 4, 1), "Quốc tế Lao động", "Labour Day");
    put(new Date(year, 8, 1), "Nghỉ lễ Quốc khánh", "National Day holiday");
    put(new Date(year, 8, 2), "Quốc khánh", "National Day");
    if (year >= 2026)
        put(new Date(year, 10, 24), "Ngày Văn hóa Việt Nam", "Vietnam Culture Day");
    return (_years[year] = out);
}

function holidayOn(key) {
    return holidaysOf(Number(String(key).slice(0, 4)))[key] || null;
}
