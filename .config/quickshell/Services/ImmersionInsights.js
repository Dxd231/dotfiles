.pragma library

// Pure JS insights engine for the adaptive Anime & Manga immersion companion.
// Zero QML dependencies so it can be unit-tested directly with node or qml.

function _pad(n) {
    return n < 10 ? "0" + n : String(n);
}

function fmtMinutes(minutes) {
    var m = Math.max(0, Math.round(minutes || 0));
    if (m < 60)
        return m + "m";
    return Math.floor(m / 60) + "h " + _pad(m % 60) + "m";
}

function parseKey(key) {
    if (!key || typeof key !== "string")
        return null;
    var parts = key.split("-");
    if (parts.length !== 3)
        return null;
    var y = Number(parts[0]), m = Number(parts[1]), d = Number(parts[2]);
    if (!y || !m || !d)
        return null;
    return new Date(y, m - 1, d, 12, 0, 0);
}

function dateKey(dt) {
    return dt.getFullYear() + "-" + _pad(dt.getMonth() + 1) + "-" + _pad(dt.getDate());
}

function shiftKey(key, deltaDays) {
    var dt = parseKey(key);
    if (!dt)
        return key;
    dt.setDate(dt.getDate() + deltaDays);
    return dateKey(dt);
}

function isWeekendKey(key) {
    var dt = parseKey(key);
    if (!dt)
        return false;
    var wd = dt.getDay();
    return wd === 0 || wd === 6;
}

function _median(arr) {
    if (!arr || arr.length === 0)
        return 0;
    var s = arr.slice().sort(function(a, b) { return a - b; });
    var mid = Math.floor(s.length / 2);
    return s.length % 2 === 1 ? s[mid] : (s[mid - 1] + s[mid]) / 2;
}

function _round5(n) {
    return Math.round(n / 5) * 5;
}

function _dayMinutes(days, key, todayKey, todayMinutes) {
    if (key === todayKey)
        return Math.max(0, Number(todayMinutes) || 0);
    var d = days && days[key];
    return d ? Math.max(0, Number(d.minutes) || 0) : 0;
}

function computeRhythm(days, todayKey, todayMinutes, mode, fixedGoal, dayMarks) {
    var dMap = days || {};
    var marks = dayMarks || {};
    var mToday = Math.max(0, Number(todayMinutes) || 0);
    var rMode = (mode === "gentle" || mode === "fixed") ? mode : "adaptive";
    var weekend = isWeekendKey(todayKey);

    // 1. Learn personal weekday vs. weekend active-day median from last 28 days (excluding today)
    var bucket = [];
    var allActive = [];
    for (var i = 1; i <= 28; i++) {
        var k = shiftKey(todayKey, -i);
        var mins = _dayMinutes(dMap, k, todayKey, mToday);
        if (mins >= 10) {
            allActive.push(mins);
            if (isWeekendKey(k) === weekend)
                bucket.push(mins);
        }
    }

    var learnedRaw = bucket.length >= 2 ? _median(bucket)
                   : (allActive.length >= 2 ? _median(allActive) : 25);
    var learned = Math.max(20, Math.min(120, _round5(learnedRaw)));

    var baseTarget = rMode === "gentle" ? 25
                   : (rMode === "fixed" ? Math.max(10, Math.round(Number(fixedGoal) || 60)) : learned);
    var isBusy = marks[todayKey] === "busy";
    var target = isBusy ? Math.max(15, _round5(baseTarget * 0.5)) : baseTarget;

    // 2. Today's tier (encouraging, never punitive)
    var tier = "resting";
    if (mToday >= target * 1.4)
        tier = "overdrive";
    else if (mToday >= target)
        tier = "rhythm";
    else if (mToday >= 10)
        tier = "started";

    // 3. Weekly & monthly pulse
    var weekMinutes = 0;
    var weekActiveDays = 0;
    for (var w = 0; w < 7; w++) {
        var wk = shiftKey(todayKey, -w);
        var wm = _dayMinutes(dMap, wk, todayKey, mToday);
        weekMinutes += wm;
        if (wm >= 10)
            weekActiveDays++;
    }

    var monthActiveDays = 0;
    for (var mo = 0; mo < 30; mo++) {
        var mk = shiftKey(todayKey, -mo);
        if (_dayMinutes(dMap, mk, todayKey, mToday) >= 10)
            monthActiveDays++;
    }

    // 4. Forgiving Weekly Flow: consecutive 7-day windows with >= 3 active days.
    //    An in-progress current week with < 3 days never breaks prior flow.
    var priorFlow = 0;
    for (var blk = 1; blk < 52; blk++) {
        var active = 0;
        for (var j = 0; j < 7; j++) {
            var bk = shiftKey(todayKey, -(blk * 7 + j));
            if (_dayMinutes(dMap, bk, todayKey, mToday) >= 10)
                active++;
        }
        if (active >= 3)
            priorFlow++;
        else
            break;
    }
    var flowWeeks = priorFlow + (weekActiveDays >= 3 ? 1 : 0);

    // 5. Recent context: yesterday & days since last active day before today
    var yesterdayKey = shiftKey(todayKey, -1);
    var yesterdayMinutes = _dayMinutes(dMap, yesterdayKey, todayKey, mToday);
    var daysSinceLast = -1;
    for (var s = 1; s <= 60; s++) {
        if (_dayMinutes(dMap, shiftKey(todayKey, -s), todayKey, mToday) >= 10) {
            daysSinceLast = s - 1;
            break;
        }
    }

    return {
        mode: rMode,
        isWeekend: weekend,
        isBusy: isBusy,
        learned: learned,
        target: target,
        tier: tier,
        progress: Math.min(1, mToday / Math.max(1, target)),
        weekMinutes: weekMinutes,
        weekActiveDays: weekActiveDays,
        monthActiveDays: monthActiveDays,
        flowWeeks: flowWeeks,
        yesterdayMinutes: yesterdayMinutes,
        daysSinceLast: daysSinceLast
    };
}

function pickUnfinishedRotation(seriesList, alEntryFn, nowSec) {
    if (!seriesList || seriesList.length === 0)
        return [];
    var now = Number(nowSec) || Math.floor(Date.now() / 1000);
    var candidates = [];

    for (var i = 0; i < seriesList.length; i++) {
        var s = seriesList[i];
        if (!s || s.kind === "book" || s.counted === false)
            continue;
        if (!(s.last > 0))
            continue;

        var isManga = s.kind === "manga";
        var pausedDays = Math.floor(Math.max(0, now - s.last) / 86400);

        if (isManga) {
            var cur = s.face || s;
            var prog = cur.progress !== undefined && cur.progress !== null
                ? Number(cur.progress)
                : (s.progress !== undefined && s.progress !== null ? Number(s.progress) : -1);
            if (prog >= 0.99)
                continue;
            var vol = cur.mangaVol !== undefined && cur.mangaVol !== null ? cur.mangaVol : s.mangaVol;
            var url = cur.url || s.url || "";
            if ((vol === undefined || vol === null) && !url)
                continue;

            var mBadge = s.partName || (cur.name && cur.name !== s.name ? cur.name : "Manga");
            var mSub = pausedDays >= 3
                ? ("Paused " + pausedDays + "d")
                : (prog >= 0 ? (Math.round(prog * 100) + "% read") : "Reading");
            var mFrac = prog >= 0 ? Math.min(1, Math.max(0.06, prog)) : 0.25;
            var mRecency = Math.max(0, 30 - pausedDays);

            candidates.push({
                key: s.key,
                title: s.name || cur.title || "",
                cover: cur.cover || s.cover || "",
                isManga: true,
                path: "",
                mangaVol: vol,
                url: url,
                badge: mBadge,
                sublabel: mSub,
                fraction: mFrac,
                nearFinish: prog >= 0.80,
                remaining: 0,
                pausedDays: pausedDays,
                last: s.last,
                score: mRecency + (prog >= 0.80 ? 12 : 0)
            });
        } else {
            var p = s.face || (s.parts && s.parts.length > 0 ? s.parts[0] : s);
            var pKey = p.key || s.key;
            var pSeason = p.season || s.season || 1;
            var al = alEntryFn ? alEntryFn(pKey, pSeason) : null;
            var total = (al && al.episodes) || p.episodes || s.episodes || 0;
            var watched = p.watchedEp || s.watchedEp || 0;
            var currentEp = p.currentEp || watched || 0;
            if (total > 0 && watched >= total)
                continue;
            var path = p.path || s.path || "";
            if (!path)
                continue;

            var remaining = total > 0 ? Math.max(0, total - watched) : 0;
            var nearFinish = remaining > 0 && remaining <= 3;
            var badge = nearFinish
                ? (remaining + " left")
                : (currentEp > 0 ? ("Ep " + currentEp) : (watched > 0 ? ("Ep " + watched) : "Anime"));
            var sublabel = pausedDays >= 3
                ? ("Paused " + pausedDays + "d")
                : (total > 0 ? ("Ep " + watched + "/" + total) : (currentEp > 0 ? ("Ep " + currentEp) : "Watching"));
            var fraction = total > 0 ? Math.min(1, Math.max(0.06, watched / total)) : 0.35;
            var recency = Math.max(0, 30 - pausedDays);

            candidates.push({
                key: s.key,
                title: (al && (al.native || al.title)) || s.name || "",
                cover: (al && al.cover) || s.cover || "",
                isManga: false,
                path: path,
                mangaVol: null,
                url: "",
                badge: badge,
                sublabel: sublabel,
                fraction: fraction,
                nearFinish: nearFinish,
                remaining: remaining,
                pausedDays: pausedDays,
                last: s.last,
                score: recency + (nearFinish ? 18 : 0)
            });
        }
    }

    candidates.sort(function(a, b) {
        if (b.score !== a.score)
            return b.score - a.score;
        return b.last - a.last;
    });
    return candidates.slice(0, 3);
}

function pickEncouragement(ctx) {
    if (!ctx)
        return "One chill episode is always a win";
    var todayMinutes = Number(ctx.todayMinutes) || 0;
    var target = Number(ctx.target) || 25;
    var tier = ctx.tier || "resting";
    var isWeekend = !!ctx.isWeekend;
    var isBusy = !!ctx.isBusy;
    var yesterdayMinutes = Number(ctx.yesterdayMinutes) || 0;
    var daysSinceLast = ctx.daysSinceLast !== undefined ? ctx.daysSinceLast : -1;
    var weekActiveDays = Number(ctx.weekActiveDays) || 0;
    var liveTitle = ctx.liveTitle || "";
    var nearFinish = ctx.nearFinish || null;

    if (liveTitle)
        return "Enjoying " + liveTitle + " — nice and steady";

    if (tier === "overdrive")
        return "In the zone — " + fmtMinutes(todayMinutes) + " today, awesome flow";

    if (tier === "rhythm") {
        if (isBusy)
            return "Hit your light busy-day groove — nice work";
        if (isWeekend)
            return "Sweet weekend rhythm — already hit your ~" + target + "m groove";
        return "Right in your ~" + target + "m groove today";
    }

    if (tier === "started") {
        if (nearFinish && nearFinish.title && nearFinish.remaining > 0) {
            var epWord = nearFinish.remaining === 1 ? "ep" : "eps";
            return "Nice start — " + nearFinish.remaining + " " + epWord + " left in " + nearFinish.title;
        }
        return "You showed up — " + fmtMinutes(todayMinutes) + " in, every ep counts";
    }

    // Resting (< 10m today)
    if (isBusy)
        return "Busy day — zero pressure, even 15m counts";
    if (yesterdayMinutes >= 90)
        return "Big " + fmtMinutes(yesterdayMinutes) + " session yesterday — take it easy or chill with 1 ep";
    if (daysSinceLast >= 2)
        return "Welcome back — even one short episode feels great";
    if (nearFinish && nearFinish.title && nearFinish.remaining > 0) {
        var epW = nearFinish.remaining === 1 ? "ep" : "eps";
        return nearFinish.remaining + " " + epW + " left in " + nearFinish.title + " whenever you're ready";
    }
    if (weekActiveDays >= 4)
        return "Strong week (" + weekActiveDays + "/7 days) — zero pressure today";
    if (isWeekend)
        return "Chill weekend pace (~" + target + "m) — curl up with an ep";
    return "Easy weekday groove (~" + target + "m) — 1 episode is a win";
}

function buildTasteProfile(seriesList, detailsMap, alEntryFn, nowSec) {
    var details = detailsMap || {};
    var now = Number(nowSec) || Math.floor(Date.now() / 1000);
    var genreWeights = {};
    var studioWeights = {};

    if (seriesList && seriesList.length > 0) {
        for (var i = 0; i < seriesList.length; i++) {
            var s = seriesList[i];
            if (!s || s.kind !== undefined || s.counted === false)
                continue;
            var mins = Number(s.minutes) || 0;
            if (mins <= 0)
                continue;
            var p = s.face || (s.parts && s.parts.length > 0 ? s.parts[0] : s);
            var al = alEntryFn ? alEntryFn(p.key || s.key, p.season || s.season || 1) : null;
            if (!al || !al.id)
                continue;
            var det = details[String(al.id)];
            if (!det)
                continue;

            var recencyBoost = (s.last > 0 && (now - s.last) <= 30 * 86400) ? 2.0 : 1.0;
            var w = mins * recencyBoost;

            var gs = det.genres || [];
            for (var g = 0; g < gs.length; g++) {
                var gn = gs[g];
                genreWeights[gn] = (genreWeights[gn] || 0) + w;
            }
            if (det.studio)
                studioWeights[det.studio] = (studioWeights[det.studio] || 0) + w;
        }
    }

    var topGenres = Object.keys(genreWeights).sort(function(a, b) {
        return genreWeights[b] - genreWeights[a];
    }).slice(0, 3);

    var studios = Object.keys(studioWeights).sort(function(a, b) {
        return studioWeights[b] - studioWeights[a];
    });

    return {
        topGenres: topGenres,
        topStudio: studios.length > 0 ? studios[0] : "",
        genreWeights: genreWeights,
        studioWeights: studioWeights
    };
}

function rankRecommendations(recs, tasteProfile, dismissedIds) {
    if (!recs || recs.length === 0)
        return [];
    var dismissed = {};
    if (dismissedIds && dismissedIds.length > 0) {
        for (var d = 0; d < dismissedIds.length; d++)
            dismissed[String(dismissedIds[d])] = true;
    }

    var gw = (tasteProfile && tasteProfile.genreWeights) || {};
    var maxW = 0;
    var gKeys = Object.keys(gw);
    for (var k = 0; k < gKeys.length; k++) {
        if (gw[gKeys[k]] > maxW)
            maxW = gw[gKeys[k]];
    }

    var out = [];
    for (var i = 0; i < recs.length; i++) {
        var r = recs[i];
        if (!r || !r.id || dismissed[String(r.id)])
            continue;

        var rGenres = r.genres || [];
        var affinity = 0;
        var bestGenre = "";
        var bestGenreW = 0;
        for (var j = 0; j < rGenres.length; j++) {
            var gn = rGenres[j];
            var w = gw[gn] || 0;
            if (w > 0 && maxW > 0) {
                affinity += (w / maxW) * 25;
                if (w > bestGenreW) {
                    bestGenreW = w;
                    bestGenre = gn;
                }
            }
        }
        var quality = (Number(r.score) || 70) * 0.35;
        var totalScore = affinity + quality;

        var reason = "";
        if (r.becauseOf && bestGenre)
            reason = "Because of " + r.becauseOf + " · " + bestGenre;
        else if (r.becauseOf)
            reason = "Because of " + r.becauseOf;
        else if (bestGenre)
            reason = "Matches your " + bestGenre + " vibe";
        else if (rGenres.length > 0)
            reason = rGenres.slice(0, 2).join(" · ");

        var copy = {};
        var keys = Object.keys(r);
        for (var c = 0; c < keys.length; c++)
            copy[keys[c]] = r[keys[c]];
        copy.reason = reason;
        copy.matchScore = Math.round(totalScore);
        copy.siteUrl = r.siteUrl || ("https://anilist.co/anime/" + r.id);
        out.push(copy);
    }

    out.sort(function(a, b) {
        if (b.matchScore !== a.matchScore)
            return b.matchScore - a.matchScore;
        return (Number(b.score) || 0) - (Number(a.score) || 0);
    });
    return out;
}
