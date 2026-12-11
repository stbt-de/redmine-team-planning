// Browser-Durchlauf für Team Planning gegen eine laufende Redmine-Instanz.
// ÄNDERT DATEN (Tickets, Zeiten, Planung): nur über dev/check-ui.sh starten,
// das die Datenbank vorher sichert und danach zurücksetzt.
//
// Regressionen (Browser-Test 23.11.2026):
//  - Stunden planen schickte PATCH an /issues/0 (urlFor ersetzte nur "/issues/0/")
//  - Pool ließ sich nicht ziehen: [hidden] wirkte nicht gegen .tp-cards { display: flex }
//  - Ziehen am Titel (Link) startete nicht
//  - Abhaken-Menü: Einträge überlappten (Theme-Knöpfe mit fester Höhe 32px)
//  - Buchen im Block: leeres Datum führte zu "Datum muss ausgefüllt werden"
//
// Aufruf: dev/check-ui.sh            (Container redmine-klar-theme, http://localhost:3080)
import { chromium } from 'playwright';
const S = process.argv[2] || '/tmp', base = process.argv[3] || 'http://localhost:3080';
const failures = [];
const expect = (ok, text) => { if (!ok) failures.push(text); };
const log = (...a) => console.log(...a);
(async () => {
  const b = await chromium.launch(); const p = await b.newPage({ viewport: { width: 1600, height: 1000 } });
  const errs = []; p.on('pageerror', e => errs.push('JS ' + e.message)); p.on('console', m => m.type() === 'error' && errs.push('console ' + m.text()));
  const clearT = () => p.evaluate(() => { const t = document.getElementById('tp-toast'); if (t) t.innerHTML = ''; }); const toast = async () => { await p.waitForSelector('#tp-toast .tp-toast', { timeout: 5000 }); return (await p.locator('#tp-toast .tp-toast span').innerText()); };
  const idle = () => p.waitForTimeout(400);
  async function drag(src, dst) { await clearT();
    const s = await p.locator(src).first().boundingBox(), t = await p.locator(dst).first().boundingBox();
    await p.mouse.move(s.x + 40, s.y + 12); await p.mouse.down(); await p.mouse.move(s.x + 60, s.y + 30, { steps: 4 });
    await p.mouse.move(t.x + 40, t.y + 10, { steps: 14 }); await p.mouse.up(); await idle();
  }
  await p.goto(base + '/login'); await p.fill('#username', 'admin'); await p.fill('#password', 'admin'); await p.click('#login-submit');
  await p.goto(base + '/team_planning/board');
  const cur = await p.locator('.tp-board').getAttribute('data-current');
  const curList = `.tp-cards[data-location="${cur}"]`;
  const first = await p.locator('.tp-cards[data-location=backlog] .tp-card').first().getAttribute('data-issue-id');
  await drag(`.tp-card[data-issue-id="${first}"]`, curList);
  log('1 drag:', await toast(), '| in current:', await p.locator(`${curList} .tp-card[data-issue-id="${first}"]`).count());
  await p.click('#tp-toast button'); await idle(); await p.waitForTimeout(500);
  log('2 undo -> backlog:', await p.locator(`.tp-cards[data-location=backlog] .tp-card[data-issue-id="${first}"]`).count());

  // Langer Backlog: scrollt in sich, Ziehen vom Ende der Liste und Weiterscrollen am Rand
  const bl = p.locator('.tp-cards[data-location=backlog]');
  const scrollable = await bl.evaluate(l => l.scrollHeight > l.clientHeight + 10);
  expect(scrollable, 'Backlog scrollt nicht in sich (Liste nicht begrenzt)');
  const pageHeight = await p.evaluate(() => document.documentElement.scrollHeight);
  expect(pageHeight < 1600, 'Seite wird durch den Backlog zu lang: ' + pageHeight);
  await bl.evaluate(l => { l.scrollTop = l.scrollHeight; });
  const lastId = await bl.locator('.tp-card').last().getAttribute('data-issue-id');
  if (process.env.DEBUG) {
    p.on('request', r => r.url().includes('/team_planning/issues') && log('REQ', r.method(), r.url(), r.postData()));
    log('DEBUG last', lastId, await bl.locator('.tp-card').last().boundingBox(), await bl.boundingBox(), await p.locator(curList).boundingBox());
  }
  await drag(`.tp-cards[data-location=backlog] .tp-card[data-issue-id="${lastId}"]`, curList);
  log('2b drag from end of backlog:', await toast(), '| in current:', await p.locator(`${curList} .tp-card[data-issue-id="${lastId}"]`).count());
  expect(await p.locator(`${curList} .tp-card[data-issue-id="${lastId}"]`).count() === 1, 'Ziehen vom Ende des Backlogs');
  await clearT(); await p.click('#tp-toast button').catch(() => {}); await idle(); await p.waitForTimeout(500);
  await bl.evaluate(l => { l.scrollTop = 0; });
  const bb = await bl.boundingBox(), fc = await bl.locator('.tp-card').first().boundingBox();
  await p.mouse.move(fc.x + 40, fc.y + 12); await p.mouse.down(); await p.mouse.move(fc.x + 50, fc.y + 30, { steps: 4 });
  await p.mouse.move(bb.x + 60, bb.y + bb.height - 8, { steps: 10 }); await p.waitForTimeout(900);
  const scrolled = await bl.evaluate(l => l.scrollTop);
  await p.mouse.move(fc.x + 40, fc.y + 12, { steps: 4 }); await p.mouse.up(); await idle(); await p.waitForTimeout(400);
  log('2c auto-scroll while dragging:', scrolled);
  expect(scrolled > 50, 'Beim Ziehen an den unteren Rand scrollt der Backlog nicht: ' + scrolled);
  await p.locator('.tp-cards[data-location=backlog]').evaluate(l => { l.scrollTop = 0; });
  await drag(`.tp-card[data-issue-id="${first}"]`, curList); await toast();
  const card = `${curList} .tp-card[data-issue-id="${first}"]`;
  await p.hover(card); await p.click(`${card} [data-tp-hours]`); await clearT(); await p.click('.tp-pop .tp-chip >> text="2 h"'); await toast(); await idle();
  const hoursText = await p.locator(`${card} [data-tp-hours]`).innerText(); log('3 hours:', hoursText); expect(hoursText === '0 / 2 h', 'Stunden planen: ' + hoursText);
  await p.click(`${card} [data-tp-menu]`); await clearT(); await p.click('.tp-pop-item >> text=Als Dauerthema markieren'); await toast(); await idle();
  log('4 standing:', await p.locator(`.tp-col.is-current .tp-standing-cards .tp-card[data-issue-id="${first}"]`).count());
  await p.click(`.tp-col.is-current .tp-standing-cards .tp-card[data-issue-id="${first}"] [data-tp-menu]`); await clearT(); await p.click('.tp-pop-item >> text=Wieder normale Aufgabe'); await toast(); await idle();
  log('5 back normal:', await p.locator(card).count());
  const next = JSON.parse(await p.locator('.tp-board').getAttribute('data-futures'))[0][0];
  const nextCol = p.locator('.tp-col').filter({ has: p.locator(`.tp-cards[data-location="${next}"]`) });
  await nextCol.hover(); await nextCol.locator('[data-tp-absence]').click(); await clearT(); await p.click('.tp-pop .tp-chip >> text="2 Tage"'); await toast(); await idle();
  log('6 absence:', (await nextCol.locator('.tp-col-count').innerText()), '|', await nextCol.locator('[data-tp-absence]').innerText());
  await nextCol.locator('[data-tp-add]').click(); await p.fill('.tp-add-title', 'E2E Aufgabe'); await p.keyboard.press('Enter'); await toast(); await idle();
  log('7 add:', await nextCol.locator('.tp-card', { hasText: 'E2E Aufgabe' }).count(), '| form open:', await nextCol.locator('.tp-add-form').count(), '| focus:', await p.evaluate(() => document.activeElement.className));
  // Regression: mit langem Projektnamen wuchs das Formular-Grid auf die Breite
  // der Auswahl, Eingabefeld und Auswahl ragten über die Spalte hinaus
  const addOverflow = await nextCol.locator('.tp-add-form').evaluate((form) => {
    const select = form.querySelector('.tp-add-project');
    if (select) select.add(new Option('Ein sehr langer Projektname – Unterprojekt mit noch längerem Namen für den Test', '0'));
    const right = form.getBoundingClientRect().right;
    return [...form.querySelectorAll('input, select, button')].map((e) => Math.round(e.getBoundingClientRect().right - right)).filter((d) => d > 0);
  });
  log('7b add form overflow:', JSON.stringify(addOverflow));
  expect(addOverflow.length === 0, 'Formular „Aufgabe hinzufügen“ ragt über die Spalte: ' + addOverflow);
  await p.keyboard.press('Escape');
  await p.click('[data-tp-backlog=pool]'); await idle();
  const poolCard = await p.locator('.tp-cards[data-location=pool] .tp-card').first().getAttribute('data-issue-id');
  await drag(`.tp-card[data-issue-id="${poolCard}"]`, `.tp-cards[data-location="${next}"]`);
  const poolToast = await toast(); log('8 pool:', poolToast); expect(/zugewiesen/.test(poolToast), 'Pool ziehen: ' + poolToast);
  await p.screenshot({ path: S + '/e2e-board.png' });
  await p.click(`${card} [data-tp-check]`); await p.waitForSelector('.tp-pop .tp-done-option');
  log('9 done options:', (await p.locator('.tp-pop').innerText()).replace(/\n/g, ' | '));
  await p.screenshot({ path: S + '/e2e-done.png' });
  const boxes = await p.locator('.tp-pop .tp-pop-item').evaluateAll(els => els.map(e => { const r = e.getBoundingClientRect(); return [r.top, r.bottom]; }));
  expect(boxes.every((b, i) => i === 0 || b[0] >= boxes[i - 1][1] - 1), 'Abhaken-Menü: Einträge überlappen');
  await clearT(); await p.keyboard.press('Enter'); log('9 done:', await toast()); await idle();
  log('9 card done:', await p.locator(`${card}.is-done`).count());
  // Abschluss
  // Stichpunkte auf dem Board: tippen, Tab legt an und springt ins nächste freie Feld
  await p.goto(base + '/team_planning/board');
  const pointField = p.locator('.tp-col.is-current .tp-point.is-new .tp-point-text').first();
  await pointField.click(); await p.keyboard.type('E2E Stichpunkt eins'); await p.keyboard.press('Tab');
  const nextIsFree = await p.evaluate(() => { const a = document.activeElement; return a.classList.contains('tp-point-text') && a.value === '' && !!a.closest('.tp-point.is-new'); });
  await p.keyboard.type('E2E Stichpunkt zwei'); await p.keyboard.press('Tab'); await p.waitForTimeout(700);
  const savedPoints = await p.locator('.tp-col.is-current .tp-point[data-point-id]').count();
  log('9a points:', savedPoints, '| next field free:', nextIsFree);
  expect(nextIsFree, 'Stichpunkt: Tab springt nicht ins nächste freie Feld');
  expect(savedPoints === 2, 'Stichpunkte nicht gespeichert: ' + savedPoints);
  // Ticket daraus: Seitenleiste, mir zugewiesen → ersetzt den Stichpunkt im Zeitraum
  const pointRow = p.locator('.tp-col.is-current .tp-point[data-point-id]').first();
  await pointRow.hover(); await pointRow.locator('[data-tp-point-ticket]').click(); await p.waitForSelector('.tp-drawer');
  await p.fill('#tp-ticket-subject', 'E2E Ticket aus Stichpunkt'); await clearT(); await p.click('.tp-drawer button[type=submit]');
  const ticketToast = await toast(); await idle();
  log('9b point to ticket:', ticketToast, '| card:', await p.locator(`${curList} .tp-card`, { hasText: 'E2E Ticket aus Stichpunkt' }).count(), '| points left:', await p.locator('.tp-col.is-current .tp-point[data-point-id]').count());
  expect(await p.locator(`${curList} .tp-card`, { hasText: 'E2E Ticket aus Stichpunkt' }).count() === 1, 'Ticket aus Stichpunkt steht nicht im Zeitraum: ' + ticketToast);
  expect(await p.locator('.tp-col.is-current .tp-point[data-point-id]').count() === 1, 'Stichpunkt bleibt nach der Umwandlung stehen');

  // Meine Woche: Wichtig-Liste speichert sich selbst; Projekt und Ticket hinzufügen
  await p.goto(base + '/team_planning');
  expect(await p.locator('.tp-week .tp-group').count() >= 1, 'Meine Woche zeigt keine Projekte');
  await p.locator('[data-tp-week] [data-tp-rows] .tp-row input').last().click(); await p.keyboard.type('E2E wichtig'); await p.keyboard.press('Tab'); await p.waitForTimeout(1500);
  const weekStatus = await p.locator('[data-tp-week-status]').innerText();
  await p.reload();
  const weekKept = await p.locator('[data-tp-rows] .tp-row input').evaluateAll(els => els.map(e => e.value));
  log('9c week important:', weekStatus, '|', JSON.stringify(weekKept));
  expect(weekKept.includes('E2E wichtig'), 'Meine Woche: wichtiger Punkt nicht gespeichert: ' + weekStatus);
  // Projekt hinzufügen: leere Karte, der Stichpunkt darin bleibt nach dem Neuladen
  if (await p.locator('[data-tp-project-pick]').count()) {
    await p.click('[data-tp-project-add]');
    const added = await p.locator('[data-tp-project-pick]').first().getAttribute('data-tp-project-pick');
    await p.locator('[data-tp-project-pick]').first().click(); await p.waitForSelector(`.tp-group[data-group-project="${added}"] .tp-group-blank`);
    await p.waitForTimeout(300); await p.keyboard.type('E2E Stichpunkt neues Projekt'); await p.keyboard.press('Tab'); await p.waitForTimeout(700);
    await p.reload();
    const addedPoints = await p.locator(`.tp-group[data-group-project="${added}"] .tp-point[data-point-id]`).count();
    log('9d project added:', added, '| points:', addedPoints);
    expect(addedPoints === 1, 'Meine Woche: Stichpunkt im hinzugefügten Projekt fehlt');
  } else { log('9d project added: kein weiteres Projekt zur Auswahl'); }
  // Ticket hinzufügen: Thema eintippen und neu anlegen
  await p.locator('.tp-week .tp-group [data-tp-ticket-add]').first().click(); await p.waitForSelector('.tp-ticket-add');
  await p.fill('.tp-ticket-q', 'E2E Ticket aus der Woche'); await p.waitForSelector('.tp-ticket-new:not([hidden]) button[type=submit]');
  await clearT(); await p.click('.tp-ticket-new button[type=submit]');
  const weekTicket = await toast(); await idle();
  log('9e week ticket:', weekTicket, '| card:', await p.locator('.tp-week .tp-card', { hasText: 'E2E Ticket aus der Woche' }).count(), '| panel still open:', await p.locator('.tp-ticket-add').count());
  expect(await p.locator('.tp-week .tp-card', { hasText: 'E2E Ticket aus der Woche' }).count() === 1, 'Meine Woche: neues Ticket steht nicht in der Woche: ' + weekTicket);
  // bestehendes Ticket: Suche findet etwas und plant es ein
  await p.fill('.tp-ticket-q', 'e'); await p.waitForTimeout(700);
  const found = await p.locator('.tp-ticket-add .tp-pick-list li').count();
  if (found) {
    const before = await p.locator('.tp-week .tp-card').count();
    await clearT(); await p.locator('.tp-ticket-add .tp-pick-list li button').first().click(); await toast(); await idle();
    log('9f plan existing:', before, '->', await p.locator('.tp-week .tp-card').count());
    expect(await p.locator('.tp-week .tp-card').count() === before + 1, 'Meine Woche: bestehendes Ticket nicht eingeplant');
  } else { log('9f plan existing: nichts gefunden'); }

  // Wochenwechsel: eine Seite, fünf Abschnitte; alles Offene geht mit
  await p.goto(base + '/team_planning/close');
  // ohne gespeicherten Zwischenstand steht alles auf „geht mit“; in jedem Fall ist je Eintrag genau eines gewählt
  const preset = await p.locator('#tp-s-open .tp-seg').evaluateAll(groups => groups.every(g => g.querySelectorAll('input:checked').length === 1));
  log('10 sections:', await p.locator('.tp-flow-section').count(), '| every open item has a decision:', preset);
  expect(await p.locator('.tp-flow-section').count() === 5, 'Wochenwechsel hat nicht fünf Abschnitte');
  expect(preset, 'Offenes hat keine voreingestellte Entscheidung');
  await p.fill('#review_good', 'E2E gut');
  // Wichtig: tippen, Tab springt ins nächste freie Feld
  await p.locator('[data-tp-rows] .tp-row input').last().click(); await p.keyboard.type('E2E Fokus'); await p.keyboard.press('Tab'); await p.keyboard.type('E2E zweiter Punkt');
  const importantRows = await p.locator('[data-tp-rows] .tp-row input').evaluateAll(els => els.map(e => e.value));
  log('10a important:', JSON.stringify(importantRows));
  expect(importantRows.slice(-3).join('|') === 'E2E Fokus|E2E zweiter Punkt|', '„Wichtig“: Tab legt keinen nächsten Punkt an: ' + importantRows);
  // Abschnitt als erledigt markieren, Zwischenstand wird von selbst gespeichert
  await p.click('label.tp-done-toggle:has(#tp-done-review)'); await p.waitForTimeout(1600);
  const draftText = await p.locator('[data-tp-draft-status]').innerText();
  await p.reload();
  const kept = [await p.locator('#review_good').inputValue(), await p.locator('#tp-done-review').isChecked(), await p.locator('.tp-flow-link.is-done').count()];
  log('10b draft:', draftText, '| after reload:', JSON.stringify(kept));
  expect(kept[0] === 'E2E gut' && kept[1] === true && kept[2] >= 1, 'Zwischenstand nach dem Neuladen nicht da: ' + kept);
  // Leiste bleibt beim Scrollen stehen
  await p.evaluate(() => window.scrollTo(0, 1200)); await p.waitForTimeout(300);
  const navTop = await p.locator('.tp-flow-nav').evaluate(el => Math.round(el.getBoundingClientRect().top));
  log('10c nav top while scrolled:', navTop); expect(navTop === 0, 'Leiste der Abschnitte bleibt nicht stehen: ' + navTop);
  // Rückblick: schlichte Felder (kurze Stichpunkte), Editor nur bei Notizen
  const closeToolbars = await p.locator('.tp-review-fields .jstElements').count();
  log('10d close toolbars:', closeToolbars);
  expect(closeToolbars === 0, 'Rückblick beim Abschließen soll ohne Werkzeugleiste sein: ' + closeToolbars);
  await p.screenshot({ path: S + '/e2e-close.png', fullPage: true });
  await p.click('.tp-flow-actions .tp-btn-primary'); await p.waitForLoadState();
  log('10 closed:', await p.locator('.flash.notice, #flash_notice').innerText(), '| url', p.url());
  // nach dem Abschluss: Meine Woche zeigt den neuen laufenden Zeitraum, die Vorwoche ist verlinkt
  expect(await p.locator('.tp-week').count() === 1 && await p.locator('.tp-seg a[href*="/team_planning/periods/"]').count() === 1, 'Nach dem Abschluss steht nicht Meine Woche mit Link auf die Vorwoche');
  await p.goto(base + '/team_planning/board');
  // Regression: in der eingeklappten Vorwoche (64 px) ragte "abgeschlossen" über den Rand
  const foldOverflow = await p.locator('.tp-col.is-past.is-folded').evaluate((col) => {
    const box = col.getBoundingClientRect();
    return [...col.querySelectorAll('.tp-past-fold > *')].flatMap((e) => {
      const r = e.getBoundingClientRect();
      return [r.right - box.right, box.left - r.left, r.bottom - box.bottom];
    }).filter((d) => d > 0.5);
  });
  log('10b folded past overflow:', JSON.stringify(foldOverflow));
  expect(foldOverflow.length === 0, 'Text ragt aus der eingeklappten Vorwoche: ' + foldOverflow);
  await p.click('[data-tp-past]'); log('11 past rows:', await p.locator('.tp-past-row').count());
  // Blättern zu einem älteren Zeitraum und Detailseite
  const newest = await p.locator('.tp-col.is-past').getAttribute('data-past-on');
  await p.click('[data-tp-past-nav]'); await p.waitForTimeout(800);
  const older = await p.locator('.tp-col.is-past').getAttribute('data-past-on');
  const stillOpen = !(await p.locator('.tp-col.is-past').getAttribute('class')).includes('is-folded');
  log('11b past nav:', newest, '->', older, '| open', stillOpen);
  expect(older && older !== newest && stillOpen, 'Blättern zu älterem Zeitraum: ' + newest + ' -> ' + older);
  await p.click('.tp-col.is-past .tp-past-note a'); await p.waitForLoadState();
  const detail = await p.locator('#content h2').innerText();
  log('11c detail page:', detail, '|', await p.locator('.tp-review-cols').innerText().then((t) => t.slice(0, 60).replace(/\n/g, ' ')));
  expect(/KW \d+/.test(detail) && (await p.locator('.tp-review-cols').count()) === 1, 'Detailseite: ' + detail);
  // der angelegte alte Zeitraum (KW 2) – unabhängig davon, wie viele Zeiträume die Instanz sonst schon abgeschlossen hat
  await p.goto(base + '/team_planning/periods/2025-01-06');
  expect((await p.locator('.tp-review-cols', { hasText: 'check-ui Rückblick alt' }).count()) === 1, 'Detailseite KW 2 zeigt den Rückblick nicht');
  await p.screenshot({ path: S + '/e2e-period.png', fullPage: true });
  // Teamrunde
  await p.goto(base + '/team_planning/team'); await p.fill('#tp-round-notes', 'E2E Notiz'); await p.waitForTimeout(1200);
  log('12 notes:', await p.locator('[data-tp-notes-state]').innerText(), '| persons', await p.locator('.tp-person').count());
  // Werkzeugleiste in den Notizen: ändert den Text ohne input-Ereignis, muss trotzdem speichern
  await p.locator('#tp-round-notes').evaluate((t) => { t.focus(); t.setSelectionRange(0, 3); });
  await p.click('.tp-round-grid .jstElements .jstb_strong'); await p.waitForTimeout(1500);
  await p.reload(); const notesAfter = await p.locator('#tp-round-notes').inputValue();
  log('12b toolbar bold saved:', JSON.stringify(notesAfter));
  expect(notesAfter.startsWith('**E2E**'), 'Fett über die Werkzeugleiste wurde nicht gespeichert: ' + notesAfter);
  await p.screenshot({ path: S + '/e2e-team.png', fullPage: true });
  // Regression: unter „Zu besprechen“ stand „nichts Auffälliges“ als <p> mit Theme-Abstand –
  // der Inhalt begann tiefer als in den anderen Spalten der Karte
  const contentTops = await p.locator('.tp-person').first().evaluate((card) => [...card.children].slice(1)
    .map((col) => col.querySelector('.tp-k + *')?.getBoundingClientRect().top).filter((top) => top !== undefined));
  log('12c person columns content top:', contentTops.map(Math.round));
  expect(Math.max(...contentTops) - Math.min(...contentTops) <= 2, 'Spalten der Teamkarte beginnen unterschiedlich hoch: ' + contentTops);
  await p.goto(base + '/team_planning/team?mode=project'); log('12 projects:', await p.locator('.tp-panel h3').count());
  // Meine Seite
  await p.goto(base + '/my/page');
  if (!(await p.locator('#block-team_plan').count())) await p.selectOption('#block-select', 'team_plan');
  await p.waitForSelector('#block-team_plan .tp-widget', { timeout: 8000 });
  await p.goto(base + '/my/page');
  log('13 future period, booking hint:', await p.locator('#block-team_plan .tp-hint').allInnerTexts());
  await p.click('#block-team_plan .tp-wnav a'); await p.waitForLoadState();
  log('13 past period:', await p.locator('#block-team_plan .tp-wnav').innerText());
  // Regression: Redmines defaultFocus setzt beim Laden den Fokus ins erste Stundenfeld,
  // dadurch war die Zusatzzeile der ersten Zeile immer aufgeklappt
  const openOnLoad = await p.locator('#block-team_plan .tp-wmore:visible').count();
  log('13 more open on load:', openOnLoad);
  expect(openOnLoad === 0, 'Zusatzzeile beim Laden aufgeklappt: ' + openOnLoad);
  const row = p.locator('#block-team_plan .tp-wrow').first();
  await row.locator('[data-hours="1"]').click(); await p.waitForLoadState(); await p.waitForTimeout(800);
  log('13 widget toast:', await toast());
  const r2 = p.locator('#block-team_plan .tp-wrow').first();
  await r2.locator('input[name=hours]').click(); const moreVisible = await r2.locator('.tp-wmore').isVisible(); log('13 more visible:', moreVisible); expect(moreVisible, 'Zusatzzeile klappt beim Klick nicht auf');
  await r2.locator('input[name=hours]').fill('1,5'); await r2.locator('input[name=comments]').fill('E2E Kommentar'); await r2.locator('input[name=hours]').press('Enter');
  await p.waitForLoadState(); await p.waitForTimeout(800); const typed = await toast(); log('13 typed toast:', typed); expect(/gebucht/.test(typed), 'Buchen: ' + typed);
  await p.screenshot({ path: S + '/e2e-widget.png', fullPage: true });
  // Nur lesen
  const c2 = await b.newContext({ viewport: { width: 1600, height: 1000 } }); const q = await c2.newPage();
  q.on('pageerror', e => errs.push('JS(member) ' + e.message));
  await q.goto(base + '/login'); await q.fill('#username', process.env.MEMBER_LOGIN); await q.fill('#password', 'tp-check-1234'); await q.click('#login-submit');
  await q.goto(base + '/team_planning?user_id=1');
  const readonly = await q.locator('.tp-board.is-readonly').count(), menus = await q.locator('.tp-menu-btn:visible').count(), closeBtn = await q.locator('a.tp-btn-primary').count();
  log('14 readonly:', readonly, '| menu visible:', menus, '| close btn:', closeBtn);
  expect(readonly === 1 && menus === 0 && closeBtn === 0, 'Fremde Planung ist für Mitarbeitende nicht nur lesbar');
  log('errors', errs); expect(errs.length === 0, 'Fehler im Browser: ' + errs.join('; '));
  await b.close();
  if (failures.length) { console.error('FEHLER:\n- ' + failures.join('\n- ')); process.exit(1); }
  console.log('Team Planning: Browser-Durchlauf ohne Fehler');
})().catch(e => { console.error('ABBRUCH', e.message); process.exit(1); });
