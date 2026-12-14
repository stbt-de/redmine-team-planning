// Team Planning: Meine Woche, Board (Ziehen, Menüs, Abhaken), Wochenwechsel, Team, Block auf Meine Seite.
// Ohne Bibliotheken; Änderungen gehen als JSON an team_planning_items, danach
// wird das Board neu geladen. Hinweise mit "Rückgängig" unten in der Mitte.
(function () {
  'use strict';

  var i18n = {};
  var popover = null;
  var popoverCleanup = null;

  function $(selector, root) { return (root || document).querySelector(selector); }
  function $$(selector, root) { return Array.prototype.slice.call((root || document).querySelectorAll(selector)); }

  function loadTexts() {
    var node = document.getElementById('tp-i18n');
    if (node) { try { i18n = JSON.parse(node.textContent); } catch (e) { i18n = {}; } }
  }

  function t(key) { return i18n[key] || key; }

  // Vorlage mit Ticket 0, z. B. /team_planning/issues/0/move oder /team_planning/issues/0?user_id=3
  function urlFor(template, issueId) {
    return template.replace(/\/issues\/0(?=[\/?]|$)/, '/issues/' + issueId);
  }

  // Dasselbe für Stichpunkte: /team_planning/points/0 und /team_planning/points/0/ticket
  function pointUrl(template, pointId) {
    return template.replace(/\/points\/0(?=[\/?]|$)/, '/points/' + pointId);
  }

  function csrfToken() {
    var meta = document.querySelector('meta[name="csrf-token"]');
    return meta ? meta.content : '';
  }

  function request(method, url, body) {
    var options = {
      method: method,
      credentials: 'same-origin',
      headers: { 'Accept': 'application/json', 'X-CSRF-Token': csrfToken(), 'X-Requested-With': 'XMLHttpRequest' }
    };
    if (body && method !== 'GET') {
      options.headers['Content-Type'] = 'application/json';
      options.body = JSON.stringify(body);
    }
    return fetch(url, options).then(function (response) {
      return response.json().catch(function () { return {}; }).then(function (data) {
        if (!response.ok || data.error) { throw new Error(data.error || t('error')); }
        return data;
      });
    });
  }

  // --- Hinweise ---------------------------------------------------------------

  var toastTimer = null;
  function toast(message, undo) {
    var box = $('#tp-toast');
    if (!box) {
      box = document.createElement('div');
      box.id = 'tp-toast';
      box.setAttribute('role', 'status');
      box.setAttribute('aria-live', 'polite');
      document.body.appendChild(box);
    }
    box.innerHTML = '';
    var inner = document.createElement('div');
    inner.className = 'tp-toast';
    var text = document.createElement('span');
    text.textContent = message;
    inner.appendChild(text);
    if (undo && undo.url) {
      var button = document.createElement('button');
      button.type = 'button';
      button.textContent = t('undo');
      button.addEventListener('click', function () {
        box.innerHTML = '';
        request(undo.method || 'POST', undo.url, undo.params || {}).then(function (data) { afterChange(data, true); }).catch(showError);
      });
      inner.appendChild(button);
    }
    box.appendChild(inner);
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () { box.innerHTML = ''; }, 7000);
  }

  function showError(error) { toast(error.message || t('error')); }

  // Nach einer Änderung: Board neu laden, sonst (Meine Seite) die Seite
  function afterChange(data, silent) {
    var board = document.getElementById('team-planning-board');
    if (board) {
      reloadBoard().then(function () { if (!silent && data.message) toast(data.message, data.undo); });
    } else {
      try { sessionStorage.setItem('tp-toast', JSON.stringify(silent ? {} : data)); } catch (e) { /* ohne Speicher */ }
      window.location.reload();
    }
  }

  function showStoredToast() {
    try {
      var stored = sessionStorage.getItem('tp-toast');
      sessionStorage.removeItem('tp-toast');
      if (stored) {
        var data = JSON.parse(stored);
        if (data.message) toast(data.message, data.undo);
      }
    } catch (e) { /* ohne Speicher */ }
  }

  // --- Board -------------------------------------------------------------------

  var boardState = { backlog: 'backlog', filterText: '', filterProject: '', pastOpen: false, pastOn: null, addOpen: null,
    // Meine Woche: offenes "+ Ticket hinzufügen" (Projekt) und leer hinzugefügte Projekte
    ticketFor: null, extraProjects: [], globalQuery: '' };

  function board() { return $('.tp-board'); }
  function editable() { var b = board(); return b && b.dataset.editable === 'true'; }

  // Board neu laden; seitliche und vertikale Scroll-Positionen der Listen bleiben
  function reloadBoard() {
    var container = document.getElementById('team-planning-board');
    var scroll = board() ? board().scrollLeft : 0;
    var lists = {};
    $$('.tp-cards', container).forEach(function (list) { lists[list.dataset.location] = list.scrollTop; });
    var columns = {};
    $$('.tp-col[data-period]', container).forEach(function (column) {
      var groups = $('.tp-groups', column);
      if (groups) columns[column.dataset.period] = groups.scrollTop;
    });
    var url = container.dataset.boardUrl;
    if (boardState.pastOn) url += (url.indexOf('?') < 0 ? '?' : '&') + 'past=' + encodeURIComponent(boardState.pastOn);
    boardState.extraProjects.forEach(function (id) { url += (url.indexOf('?') < 0 ? '?' : '&') + 'projects[]=' + encodeURIComponent(id); });
    return fetch(url, { credentials: 'same-origin', headers: { 'X-Requested-With': 'XMLHttpRequest' } })
      .then(function (response) { return response.text(); })
      .then(function (html) {
        container.innerHTML = html;
        if (board()) board().scrollLeft = scroll;
        applyBoardState();
        $$('.tp-cards', container).forEach(function (list) {
          if (lists[list.dataset.location]) list.scrollTop = lists[list.dataset.location];
        });
        $$('.tp-col[data-period]', container).forEach(function (column) {
          var groups = $('.tp-groups', column);
          if (groups && columns[column.dataset.period]) groups.scrollTop = columns[column.dataset.period];
        });
        document.dispatchEvent(new CustomEvent('tp:board'));
      });
  }

  // Spalten enden am unteren Fensterrand: Abstand des Boards vom Seitenanfang als Variable
  function fitBoard() {
    var b = board();
    if (!b) return;
    var top = b.getBoundingClientRect().top + window.scrollY;
    document.documentElement.style.setProperty('--tp-board-top', Math.round(top) + 'px');
  }

  function applyBoardState() {
    var b = board();
    if (!b) return;
    fitBoard();
    $$('[data-tp-backlog]', b).forEach(function (button) {
      button.setAttribute('aria-pressed', String(button.dataset.tpBacklog === boardState.backlog));
    });
    $$('.is-backlog .tp-cards', b).forEach(function (list) { list.hidden = list.dataset.location !== boardState.backlog; });
    var hint = $('.tp-pool-hint', b);
    if (hint) hint.hidden = boardState.backlog !== 'pool';
    var text = $('.tp-filter-text', b);
    var project = $('.tp-filter-project', b);
    if (text) text.value = boardState.filterText;
    if (project) project.value = boardState.filterProject;
    filterBacklog();
    var past = $('.tp-col.is-past', b);
    if (past) past.classList.toggle('is-folded', !boardState.pastOpen);
    var addButton = boardState.addOpen ? $('[data-tp-add="' + boardState.addOpen + '"]', b) : null;
    if (addButton) openAddForm(addButton);
    var ticketButton = boardState.ticketFor ? $('[data-tp-ticket-add="' + boardState.ticketFor + '"]', b) : null;
    if (ticketButton) openTicketAdd(ticketButton); else boardState.ticketFor = null;
    var global = $('.tp-global-q', b);
    if (global && boardState.globalQuery) { global.value = boardState.globalQuery; searchAllProjects(); }
  }

  function filterBacklog() {
    var q = boardState.filterText.toLowerCase();
    $$('.is-backlog .tp-card', board()).forEach(function (card) {
      var match = (!q || card.dataset.subject.indexOf(q) >= 0) &&
                  (!boardState.filterProject || card.dataset.projectId === boardState.filterProject);
      card.hidden = !match;
    });
  }

  function locations() {
    try { return JSON.parse(board().dataset.locations); } catch (e) { return []; }
  }

  function labelFor(location) {
    var found = locations().filter(function (entry) { return entry[0] === location; })[0];
    return found ? found[1] : location;
  }

  function move(issueId, to, position) {
    return request('POST', urlFor(board().dataset.moveUrl, issueId), { to: to, position: position })
      .then(function (data) { afterChange(data); }).catch(function (error) { showError(error); reloadBoard(); });
  }

  // Ziehen und Ablegen mit der Maus (Touch: über das Menü "Verschieben nach")
  var drag = null;
  var suppressClickUntil = 0;

  function onClickCapture(event) {
    if (Date.now() < suppressClickUntil && event.target.closest('.tp-board')) {
      event.preventDefault();
      event.stopPropagation();
    }
  }

  function onPointerDown(event) {
    var card = event.target.closest('.tp-board .tp-card');
    if (!card || event.button !== 0 || event.pointerType === 'touch' || !editable()) return;
    // Auch über Titel und Nummer ziehbar (Links); Knöpfe und Felder nicht
    if (event.target.closest('button, input, select, textarea')) return;
    drag = { card: card, x: event.clientX, y: event.clientY, active: false };
  }

  // Beim Ziehen am Rand weiterscrollen: Liste unter dem Zeiger, Board seitlich,
  // Fenster oben und unten. Läuft, solange gezogen wird, auch ohne Mausbewegung.
  var EDGE = 48;
  function autoScroll() {
    if (!drag || !drag.active) return;
    var x = drag.lastX, y = drag.lastY;
    var speed = function (distance) { return Math.ceil((EDGE - distance) / 4); };
    var target = document.elementFromPoint(x, y);
    var list = target && target.closest('.tp-board .tp-groups, .tp-board .tp-col > .tp-cards');
    if (list && list.scrollHeight > list.clientHeight) {
      var r = list.getBoundingClientRect();
      if (y < r.top + EDGE) list.scrollTop -= speed(y - r.top);
      else if (y > r.bottom - EDGE) list.scrollTop += speed(r.bottom - y);
    }
    var b = board();
    var bounds = b.getBoundingClientRect();
    if (x > bounds.right - EDGE) b.scrollLeft += speed(bounds.right - x);
    else if (x < bounds.left + EDGE) b.scrollLeft -= speed(x - bounds.left);
    if (y < EDGE) window.scrollBy(0, -speed(y));
    else if (y > window.innerHeight - EDGE) window.scrollBy(0, speed(window.innerHeight - y));
    placeCard(x, y);
    drag.frame = requestAnimationFrame(autoScroll);
  }

  // Stelle einer Karte in ihrer Spalte: gezählt über alle Listen desselben
  // Ortes (ein Zeitraum hat je Projekt eine Liste), so wie der Server zählt
  function cardIndex(card) {
    var list = card.closest('.tp-cards');
    var column = list.closest('.tp-col, .tp-week') || list;
    return $$('.tp-cards[data-location="' + list.dataset.location + '"] .tp-card', column).indexOf(card);
  }

  function onPointerMove(event) {
    if (!drag) return;
    if (!drag.active) {
      if (Math.abs(event.clientX - drag.x) + Math.abs(event.clientY - drag.y) < 6) return;
      var rect = drag.card.getBoundingClientRect();
      drag.active = true;
      drag.dx = event.clientX - rect.left;
      drag.dy = event.clientY - rect.top;
      drag.from = drag.card.closest('.tp-cards');
      drag.fromIndex = cardIndex(drag.card);
      drag.ghost = drag.card.cloneNode(true);
      drag.ghost.classList.add('tp-ghost');
      drag.ghost.style.width = rect.width + 'px';
      document.body.appendChild(drag.ghost);
      drag.card.classList.add('is-dragging');
      document.body.classList.add('tp-dragging');
      closePopover();
      drag.frame = requestAnimationFrame(autoScroll);
    }
    event.preventDefault();
    drag.lastX = event.clientX;
    drag.lastY = event.clientY;
    drag.ghost.style.left = (event.clientX - drag.dx) + 'px';
    drag.ghost.style.top = (event.clientY - drag.dy) + 'px';
    placeCard(event.clientX, event.clientY);
  }

  // Karte an die Stelle unter dem Zeiger legen (Vorschau; gespeichert wird beim Loslassen)
  function placeCard(x, y) {
    var target = document.elementFromPoint(x, y);
    var list = target && target.closest('.tp-board .tp-cards');
    if (!list) {
      var column = target && target.closest('.tp-board .tp-col:not(.is-past)');
      list = column && $$('.tp-cards', column).filter(function (l) { return !l.hidden && !l.classList.contains('tp-standing-cards'); })[0];
    }
    $$('.tp-drop').forEach(function (node) { if (node !== list) node.classList.remove('tp-drop'); });
    if (!list || list.hidden) return;
    list.classList.add('tp-drop');
    var others = $$('.tp-card', list).filter(function (c) { return c !== drag.card && !c.hidden; });
    var before = others.filter(function (c) { var r = c.getBoundingClientRect(); return y < r.top + r.height / 2; })[0];
    if (before) {
      if (drag.card.nextElementSibling !== before) list.insertBefore(drag.card, before);
    } else if (list.lastElementChild !== drag.card) {
      list.appendChild(drag.card);
    }
  }

  function onPointerUp() {
    if (!drag) return;
    var current = drag;
    drag = null;
    if (!current.active) return;
    cancelAnimationFrame(current.frame);
    // Der Klick direkt nach dem Loslassen öffnet keinen Link
    suppressClickUntil = Date.now() + 400;
    current.ghost.remove();
    document.body.classList.remove('tp-dragging');
    $$('.tp-drop').forEach(function (node) { node.classList.remove('tp-drop'); });
    var list = current.card.closest('.tp-cards');
    var to = list.dataset.location;
    var index = cardIndex(current.card);
    var from = current.from.dataset.location;
    if ((list === current.from || from === to) && (index === current.fromIndex || to === 'backlog' || to === 'pool')) {
      current.card.classList.remove('is-dragging');
      reloadBoard();
      return;
    }
    if (to === 'pool') { reloadBoard(); return; }
    move(current.card.dataset.issueId, to, (to === 'backlog') ? null : index);
    if (from === to) return;
  }

  // --- Popover -----------------------------------------------------------------

  function closePopover() {
    if (popover) { popover.remove(); popover = null; }
    if (popoverCleanup) { popoverCleanup(); popoverCleanup = null; }
  }

  function openPopover(anchor, build) {
    closePopover();
    popover = document.createElement('div');
    popover.className = 'tp-pop';
    popover.setAttribute('role', 'dialog');
    build(popover);
    document.body.appendChild(popover);
    var rect = anchor.getBoundingClientRect();
    var width = popover.offsetWidth;
    var height = popover.offsetHeight;
    var left = Math.max(12, Math.min(rect.left, window.innerWidth - width - 12));
    var top = rect.bottom + 6;
    if (top + height > window.innerHeight - 12) top = Math.max(12, rect.top - height - 6);
    popover.style.left = (left + window.scrollX) + 'px';
    popover.style.top = (top + window.scrollY) + 'px';
    var first = popover.querySelector('textarea, input, select, button:not([disabled])');
    if (first) first.focus();
    var onDocument = function (event) {
      if (popover && !popover.contains(event.target) && !anchor.contains(event.target)) closePopover();
    };
    var onKey = function (event) { if (event.key === 'Escape') { closePopover(); anchor.focus(); } };
    setTimeout(function () { document.addEventListener('click', onDocument); }, 0);
    document.addEventListener('keydown', onKey);
    popoverCleanup = function () {
      document.removeEventListener('click', onDocument);
      document.removeEventListener('keydown', onKey);
    };
  }

  function el(tag, className, text) {
    var node = document.createElement(tag);
    if (className) node.className = className;
    if (text != null) node.textContent = text;
    return node;
  }

  function item(label, onClick, options) {
    var button = el('button', 'tp-pop-item');
    button.type = 'button';
    if (options && options.html) button.appendChild(options.html); else button.textContent = label;
    if (options && options.disabled) button.disabled = true;
    button.addEventListener('click', function () { closePopover(); onClick(); });
    return button;
  }

  function chip(label, onClick, pressed) {
    var button = el('button', 'tp-chip', label);
    button.type = 'button';
    button.setAttribute('aria-pressed', String(!!pressed));
    button.addEventListener('click', function () { closePopover(); onClick(); });
    return button;
  }

  function updateItem(issueId, attributes) {
    return request('PATCH', urlFor(board().dataset.itemUrl, issueId), attributes)
      .then(function (data) { afterChange(data); }).catch(showError);
  }

  function hoursPopover(card) {
    openPopover(card.querySelector('[data-tp-hours]') || card, function (pop) {
      var pad = el('div', 'tp-pop-pad');
      pad.appendChild(el('strong', null, t('hoursTitle')));
      pad.appendChild(el('div', 'tp-hint', t('hoursHint')));
      var chips = el('div', 'tp-chips');
      var planned = parseFloat(card.dataset.planned || '0');
      [1, 2, 4, 8].forEach(function (h) {
        chips.appendChild(chip(h === 8 ? t('day') : h + ' h', function () { updateItem(card.dataset.issueId, { planned_hours: h }); }, planned === h));
      });
      pad.appendChild(chips);
      var form = el('form', 'tp-inline');
      var input = el('input');
      input.type = 'text';
      input.inputMode = 'decimal';
      input.placeholder = t('hoursOther');
      input.setAttribute('aria-label', t('hoursOther'));
      form.appendChild(input);
      var submit = el('button', 'tp-btn tp-btn-sm', t('set'));
      submit.type = 'submit';
      form.appendChild(submit);
      form.addEventListener('submit', function (event) {
        event.preventDefault();
        closePopover();
        updateItem(card.dataset.issueId, { planned_hours: input.value });
      });
      pad.appendChild(form);
      if (planned) pad.appendChild(item(t('hoursNone'), function () { updateItem(card.dataset.issueId, { planned_hours: '' }); }));
      pop.appendChild(pad);
    });
  }

  function longPopover(card, anchor) {
    openPopover(anchor, function (pop) {
      var pad = el('div', 'tp-pop-pad');
      pad.appendChild(el('strong', null, t('longTitle')));
      pad.appendChild(el('div', 'tp-hint', t('longHint')));
      var chips = el('div', 'tp-chips');
      var futures = [];
      try { futures = JSON.parse(board().dataset.futures); } catch (e) { futures = []; }
      futures.forEach(function (entry) {
        chips.appendChild(chip(t('until') + ' ' + entry[1].replace(/^\D+/, '').split('–').pop(), function () {
          updateItem(card.dataset.issueId, { kind: 'long', until_on: entry[0] });
        }, card.dataset.until === entry[0]));
      });
      chips.appendChild(chip(t('open'), function () { updateItem(card.dataset.issueId, { kind: 'long', until_on: '' }); }));
      pad.appendChild(chips);
      pop.appendChild(pad);
    });
  }

  function menuPopover(card, anchor) {
    var issueId = card.dataset.issueId;
    var location = card.dataset.location;
    var isPeriod = /^\d{4}-\d{2}-\d{2}$/.test(location);
    openPopover(anchor, function (pop) {
      var title = card.querySelector('.tp-card-title, .tp-slim-title');
      pop.appendChild(el('div', 'tp-pop-title', '#' + issueId + ' ' + (title ? title.textContent : '')));
      if (!editable()) {
        pop.appendChild(el('div', 'tp-hint tp-pop-pad', t('readonly')));
        return;
      }
      if (isPeriod) pop.appendChild(item(t('hoursTitle') + ' …', function () { hoursPopover(card); }));
      pop.appendChild(el('div', 'tp-pop-title', t('moveTo')));
      locations().forEach(function (entry) {
        if (entry[0] === location || entry[0] === 'standing') return;
        pop.appendChild(item(entry[1], function () { move(issueId, entry[0], null); }));
      });
      pop.appendChild(el('div', 'tp-pop-sep'));
      if (location === 'standing') {
        pop.appendChild(item(t('normalTask'), function () { move(issueId, board().dataset.current, null); }));
        pop.appendChild(item(t('endStanding'), function () {
          request('POST', urlFor(board().dataset.endStandingUrl, issueId), {}).then(function (data) { afterChange(data); }).catch(showError);
        }));
      } else {
        pop.appendChild(item(t('makeStanding'), function () { move(issueId, 'standing', null); }));
      }
      if (isPeriod) {
        if (card.dataset.kind === 'long') {
          pop.appendChild(item(i18n.noLong || t('normalTask'), function () { updateItem(issueId, { kind: 'normal' }); }));
        } else {
          pop.appendChild(item(t('makeLong'), function () { longPopover(card, anchor); }));
        }
      }
      if (card.dataset.assigned === 'true' && location !== 'pool') {
        pop.appendChild(item(t('toPool'), function () {
          request('POST', urlFor(board().dataset.unassignUrl, issueId), {}).then(function (data) { afterChange(data); }).catch(showError);
        }));
      }
    });
  }

  function carryPopover(card, anchor) {
    openPopover(anchor, function (pop) {
      var pad = el('div', 'tp-pop-pad');
      pad.appendChild(el('strong', null, t('carryTitle')));
      pad.appendChild(item(t('carryLong'), function () { longPopover(card, anchor); }));
      pad.appendChild(item(t('carryKeep'), function () { updateItem(card.dataset.issueId, { carry_ack: anchor.dataset.carries }); }));
      pop.appendChild(pad);
    });
  }

  function absencePopover(button) {
    var workdays = parseInt(button.dataset.workdays, 10) || 5;
    var current = parseInt(button.dataset.days, 10) || 0;
    var options = workdays <= 5 ? [0, 1, 2, 3, 4, 5] : [0, 1, 2, 3, 4, 5, workdays];
    openPopover(button, function (pop) {
      var pad = el('div', 'tp-pop-pad');
      pad.appendChild(el('strong', null, t('absenceTitle')));
      pad.appendChild(el('div', 'tp-hint', t('absenceHint')));
      var chips = el('div', 'tp-chips');
      options.forEach(function (n) {
        var label = n === 0 ? t('none') : (n === workdays ? t('whole') : n + ' ' + t('days'));
        chips.appendChild(chip(label, function () {
          request('PATCH', button.dataset.url, { days: n }).then(function (data) { afterChange(data); }).catch(showError);
        }, n === current));
      });
      pad.appendChild(chips);
      pop.appendChild(pad);
    });
  }

  function settingsPopover(button) {
    var container = document.getElementById('team-planning-board');
    openPopover(button, function (pop) {
      var form = el('form', 'tp-pop-pad');
      form.appendChild(el('strong', null, t('settingsTitle')));
      var lengthLabel = el('label', 'tp-lbl', t('periodLength'));
      var select = el('select');
      select.name = 'weeks';
      [1, 2, 3, 4].forEach(function (n) {
        var option = el('option', null, n === 1 ? t('weekOne') : t('weeksMany').replace(/\d+/, n));
        option.value = n;
        if (String(n) === container.dataset.weeks) option.selected = true;
        select.appendChild(option);
      });
      lengthLabel.appendChild(select);
      form.appendChild(lengthLabel);
      // Obergrenze nur, wenn das Plugin sie verwendet (Einstellung)
      var limit = null;
      if (container.dataset.limit !== undefined) {
        var limitLabel = el('label', 'tp-lbl', t('limitLabel'));
        limit = el('input');
        limit.type = 'number';
        limit.min = 1;
        limit.max = 99;
        limit.name = 'limit';
        limit.value = container.dataset.limit;
        limitLabel.appendChild(limit);
        form.appendChild(limitLabel);
        form.appendChild(el('div', 'tp-hint', t('limitHint')));
      }
      var save = el('button', 'tp-btn tp-btn-primary tp-btn-sm', t('save'));
      save.type = 'submit';
      form.appendChild(save);
      form.addEventListener('submit', function (event) {
        event.preventDefault();
        request('PATCH', container.dataset.settingsUrl, limit ? { weeks: select.value, limit: limit.value } : { weeks: select.value })
          .then(function (data) {
            try { sessionStorage.setItem('tp-toast', JSON.stringify(data)); } catch (e) { /* egal */ }
            window.location.reload();
          }).catch(showError);
      });
      pop.appendChild(form);
    });
  }

  // Abhaken: offene Abschluss-Aktionen abfragen; ohne Aktionen direkt
  function check(button, root) {
    var row = button.closest('[data-issue-id]');
    var issueId = row.dataset.issueId;
    var urls = root.dataset;
    if (button.getAttribute('aria-pressed') === 'true') {
      request('POST', urlFor(urls.reopenUrl, issueId), {}).then(function (data) { afterChange(data); }).catch(showError);
      return;
    }
    request('GET', urlFor(urls.doneOptionsUrl, issueId)).then(function (options) {
      var complete = function (actionId) {
        request('POST', urlFor(urls.completeUrl, issueId), { action_id: actionId || '' })
          .then(function (data) { afterChange(data); }).catch(showError);
      };
      if (!options.length) { complete(null); return; }
      openPopover(button, function (pop) {
        pop.appendChild(el('div', 'tp-pop-title', '#' + issueId + ' ' + t('doneTitle')));
        var firstEnabled = true;
        options.forEach(function (option) {
          var body = el('span');
          var name = el('strong', null, option.label);
          body.appendChild(name);
          if (!option.disabled && firstEnabled) { body.appendChild(el('span', 'tp-hint', ' ' + t('enter'))); }
          body.appendChild(el('br'));
          body.appendChild(el('span', 'tp-hint', t('status') + ' ' + option.status + ' · ' + option.assign + (option.comment ? ' · ' + t('withComment') : '')));
          if (option.disabled) { body.appendChild(el('br')); body.appendChild(el('span', 'tp-blocked', option.disabled)); }
          var entry = item(null, function () { complete(option.id); }, { html: body, disabled: !!option.disabled });
          entry.classList.add('tp-done-option');
          pop.appendChild(entry);
          if (!option.disabled) firstEnabled = false;
        });
        pop.appendChild(el('div', 'tp-pop-sep'));
        pop.appendChild(item(t('doneOnly'), function () { complete(null); }));
      });
    }).catch(showError);
  }

  // Neue Aufgabe in einer Spalte: Titel, Enter; bleibt offen
  function openAddForm(button) {
    var template = document.getElementById('tp-add-template');
    if (!template) return;
    var foot = button.closest('.tp-col-foot');
    var location = button.dataset.tpAdd;
    if (location === 'backlog' && boardState.backlog === 'pool') location = 'pool';
    boardState.addOpen = button.dataset.tpAdd;
    var form = template.content.firstElementChild.cloneNode(true);
    button.hidden = true;
    foot.appendChild(form);
    var title = $('.tp-add-title', form);
    var project = $('.tp-add-project', form);
    try { var last = localStorage.getItem('tp-last-project'); if (last) project.value = last; } catch (e) { /* egal */ }
    title.focus();
    var close = function () { boardState.addOpen = null; form.remove(); button.hidden = false; };
    $('[data-tp-add-close]', form).addEventListener('click', close);
    form.addEventListener('keydown', function (event) { if (event.key === 'Escape') close(); });
    form.addEventListener('submit', function (event) {
      event.preventDefault();
      if (!title.value.trim()) { title.focus(); return; }
      try { localStorage.setItem('tp-last-project', project.value); } catch (e) { /* egal */ }
      request('POST', board().dataset.createUrl, { subject: title.value, project_id: project.value, to: location })
        .then(function (data) { afterChange(data); }).catch(showError);
    });
  }

  // --- Stichpunkte -------------------------------------------------------------
  // Je Projekt eine Liste von Feldern; das letzte ist immer frei. Wer dort
  // tippt, bekommt darunter sofort das nächste freie Feld – so legt Tab von
  // selbst den nächsten Punkt an. Gespeichert wird beim Verlassen des Feldes.

  function blankPoint(container) {
    if (!container._blank) {
      var last = $('.tp-point.is-new:last-child', container) || $('.tp-point.is-new', container);
      container._blank = last.cloneNode(true);
      $('.tp-point-text', container._blank).value = '';
    }
    return container._blank.cloneNode(true);
  }

  function onPointInput(event) {
    var input = event.target;
    if (!input.matches || !input.matches('[data-tp-points] .tp-point-text')) return;
    var row = input.closest('.tp-point');
    var container = row.parentNode;
    blankPoint(container);
    if (row.classList.contains('is-new') && row === container.lastElementChild && input.value.trim()) {
      container.appendChild(blankPoint(container));
    }
  }

  function savePoint(input) {
    var row = input.closest('.tp-point');
    var container = row.parentNode;
    var b = board();
    var id = row.dataset.pointId;
    var text = input.value.trim();
    if (!id && !text) {
      if (row !== container.lastElementChild) row.remove();
      return;
    }
    if (!id) {
      if (row._saving) return;
      row._saving = true;
      request('POST', b.dataset.pointsUrl, { period: container.dataset.period, project_id: container.dataset.projectId, text: text })
        .then(function (data) {
          row._saving = false;
          row.dataset.pointId = data.id;
          row.classList.remove('is-new');
          var space = $('.tp-check-space', row);
          if (space) {
            var check = el('button', 'tp-check');
            check.type = 'button';
            check.tabIndex = -1;
            check.setAttribute('data-tp-point-check', '');
            check.setAttribute('aria-pressed', 'false');
            space.replaceWith(check);
          }
          var ticket = $('[data-tp-point-ticket]', row);
          if (ticket) ticket.hidden = false;
          // inzwischen weitergetippt: den neuen Text nachziehen
          if (input.value.trim() !== text) savePoint(input);
        }).catch(function (error) { row._saving = false; showError(error); });
      return;
    }
    var url = pointUrl(b.dataset.pointUrl, id);
    if (!text) {
      request('DELETE', url, {}).then(function () { row.remove(); }).catch(showError);
    } else {
      request('PATCH', url, { text: text }).catch(showError);
    }
  }

  function onPointChange(event) {
    if (event.target.matches && event.target.matches('[data-tp-points] .tp-point-text')) savePoint(event.target);
  }

  // Enter wirkt wie Tab: weiter ins nächste Feld
  function onPointKey(event) {
    if (event.key !== 'Enter' || !event.target.matches || !event.target.matches('[data-tp-points] .tp-point-text')) return;
    event.preventDefault();
    var inputs = $$('.tp-point-text', event.target.closest('[data-tp-points]'));
    var next = inputs[inputs.indexOf(event.target) + 1];
    if (next) next.focus(); else event.target.blur();
  }

  function togglePoint(button) {
    var row = button.closest('.tp-point');
    var done = button.getAttribute('aria-pressed') !== 'true';
    request('PATCH', pointUrl(board().dataset.pointUrl, row.dataset.pointId), { done: done }).then(function () {
      button.setAttribute('aria-pressed', String(done));
      button.textContent = done ? '✓' : '';
      row.classList.toggle('is-done', done);
    }).catch(showError);
  }

  // Stichpunkt für ein Hauptprojekt, das im Zeitraum noch nicht vorkommt
  function openPointForm(button) {
    var template = document.getElementById('tp-point-add-template');
    if (!template) return;
    var foot = button.closest('.tp-col-foot');
    var form = template.content.firstElementChild.cloneNode(true);
    var text = $('[name=text]', form);
    var project = $('[name=project_id]', form);
    button.hidden = true;
    foot.appendChild(form);
    text.focus();
    var close = function () { form.remove(); button.hidden = false; };
    $('[data-tp-add-close]', form).addEventListener('click', close);
    form.addEventListener('keydown', function (event) { if (event.key === 'Escape') close(); });
    form.addEventListener('submit', function (event) {
      event.preventDefault();
      if (!text.value.trim()) { text.focus(); return; }
      request('POST', board().dataset.pointsUrl, { period: button.dataset.tpAddPoint, project_id: project.value, text: text.value })
        .then(function (data) { afterChange(data); }).catch(showError);
    });
  }

  // Seitenleiste: aus einem Stichpunkt ein Ticket machen und zuweisen
  function openTicketDrawer(row) {
    var template = document.getElementById('tp-ticket-template');
    var id = row.dataset.pointId;
    if (!template || !id) return;
    var url = pointUrl(board().dataset.pointTicketUrl, id);
    request('GET', url).then(function (options) {
      var root = el('div', 'tp-drawer-root');
      root.appendChild(template.content.cloneNode(true));
      document.body.appendChild(root);
      var form = $('form', root);
      var subject = $('[name=subject]', form);
      var project = $('[name=project_id]', form);
      var assignee = $('[name=assigned_to_id]', form);
      var tracker = $('[name=tracker_id]', form);
      var hint = $('[data-tp-drawer-hint]', form);
      var opener = document.activeElement;
      subject.value = $('.tp-point-text', row).value.trim() || options.subject;
      $('[data-tp-drawer-sub]', form).textContent = t('ticketSub').replace('%{project}', options.project_name).replace('%{period}', options.period);
      options.projects.forEach(function (entry) {
        var option = el('option', null, entry.name);
        option.value = entry.id;
        project.appendChild(option);
      });
      var names = {};
      var fill = function () {
        var entry = options.projects.filter(function (candidate) { return String(candidate.id) === project.value; })[0];
        var chosen = assignee.value;
        assignee.innerHTML = '';
        tracker.innerHTML = '';
        if (!entry) return;
        var mine = entry.members.filter(function (member) { return member.id === options.me; })[0];
        if (mine) {
          var me = el('option', null, t('ticketMe').replace('%{name}', mine.name));
          me.value = mine.id;
          assignee.appendChild(me);
        }
        entry.members.forEach(function (member) {
          names[member.id] = member.name;
          if (member.id === options.me) return;
          var option = el('option', null, member.name);
          option.value = member.id;
          assignee.appendChild(option);
        });
        var nobody = el('option', null, t('ticketNobody'));
        nobody.value = '';
        assignee.appendChild(nobody);
        if (chosen !== undefined && $$('option', assignee).some(function (option) { return option.value === chosen; }) && form._touched) assignee.value = chosen;
        entry.trackers.forEach(function (candidate) {
          var option = el('option', null, candidate.name);
          option.value = candidate.id;
          if (candidate.default) option.selected = true;
          tracker.appendChild(option);
        });
        explain();
      };
      var explain = function () {
        if (assignee.value === '') hint.textContent = t('ticketHintNobody');
        else if (Number(assignee.value) === options.me) hint.textContent = t('ticketHintMe').replace('%{period}', options.period);
        else hint.textContent = t('ticketHintOther').replace('%{name}', names[assignee.value] || '');
      };
      var close = function () {
        document.removeEventListener('keydown', onKey);
        root.remove();
        if (opener && opener.focus) opener.focus();
      };
      var onKey = function (event) { if (event.key === 'Escape') close(); };
      document.addEventListener('keydown', onKey);
      $$('[data-tp-drawer-close]', root).forEach(function (node) { node.addEventListener('click', close); });
      project.addEventListener('change', fill);
      assignee.addEventListener('change', function () { form._touched = true; explain(); });
      form.addEventListener('submit', function (event) {
        event.preventDefault();
        if (!subject.value.trim()) { subject.focus(); return; }
        var body = {};
        $$('input, select, textarea', form).forEach(function (field) { if (field.name) body[field.name] = field.value; });
        request('POST', url, body).then(function (data) { close(); afterChange(data); }).catch(showError);
      });
      if (!options.projects.length) { close(); toast(t('error')); return; }
      fill();
      subject.focus();
      subject.select();
    }).catch(showError);
  }

  // --- Meine Woche: Ticket und Projekt hinzufügen ---------------------------------

  // "+ Ticket hinzufügen" an einem Projekt: ohne Suchtext das eigene Backlog
  // dort, mit Suchtext alle offenen Tickets; darunter neu anlegen
  function openTicketAdd(button) {
    var template = document.getElementById('tp-ticket-add-template');
    if (!template || button.getAttribute('aria-expanded') === 'true') return;
    var projectId = button.dataset.tpTicketAdd;
    var name = button.dataset.projectName;
    var panel = template.content.firstElementChild.cloneNode(true);
    var input = $('.tp-ticket-q', panel);
    var label = $('[data-tp-ticket-label]', panel);
    var results = $('[data-tp-ticket-results]', panel);
    var none = $('[data-tp-ticket-none]', panel);
    var form = $('.tp-ticket-new', panel);
    var select = $('select', form);
    var timer = null;
    var run = 0;
    boardState.ticketFor = projectId;
    button.setAttribute('aria-expanded', 'true');
    button.parentNode.appendChild(panel);

    var close = function () {
      clearTimeout(timer);
      boardState.ticketFor = null;
      panel.remove();
      button.setAttribute('aria-expanded', 'false');
      button.focus();
    };
    var search = function () {
      var query = input.value.trim();
      var current = ++run;
      var url = board().dataset.searchUrl;
      url += (url.indexOf('?') < 0 ? '?' : '&') + 'project_id=' + encodeURIComponent(projectId) + '&q=' + encodeURIComponent(query);
      request('GET', url).then(function (data) {
        if (current !== run) return;
        label.textContent = t(query ? 'ticketExisting' : 'ticketBacklog').replace('%{project}', name);
        results.innerHTML = '';
        data.issues.forEach(function (issue) {
          var row = el('li');
          var text = el('span', 'tp-pick-t', issue.subject + ' ');
          text.appendChild(el('small', null, '#' + issue.id + ' · ' + issue.note));
          var plan = el('button', 'tp-btn tp-btn-sm', t('plan'));
          plan.type = 'button';
          plan.addEventListener('click', function () { move(issue.id, board().dataset.current, null); });
          row.appendChild(text);
          row.appendChild(plan);
          results.appendChild(row);
        });
        none.hidden = data.issues.length > 0;
        none.textContent = t(query ? 'ticketNone' : 'ticketBacklogNone');
        // Neu anlegen: erst mit einem Thema, und nur wo die Person Tickets anlegen darf
        form.hidden = !query;
        $('[data-tp-ticket-new-label]', form).textContent = data.projects.length ? t('ticketNew').replace('%{subject}', query) : t('ticketNoProject');
        $('.tp-add-row', form).hidden = !data.projects.length;
        if (!select.options.length) {
          data.projects.forEach(function (entry) {
            var option = el('option', null, entry.name);
            option.value = entry.id;
            select.appendChild(option);
          });
        }
      }).catch(showError);
    };
    input.addEventListener('input', function () { clearTimeout(timer); timer = setTimeout(search, 250); });
    panel.addEventListener('keydown', function (event) { if (event.key === 'Escape') { event.stopPropagation(); close(); } });
    $('[data-tp-ticket-close]', panel).addEventListener('click', close);
    form.addEventListener('submit', function (event) {
      event.preventDefault();
      var subject = input.value.trim();
      if (!subject || !select.value) { input.focus(); return; }
      request('POST', board().dataset.createUrl, { subject: subject, project_id: select.value, to: board().dataset.current })
        .then(function (data) { afterChange(data); }).catch(showError);
    });
    search();
    input.focus();
  }

  // Suche über alle Projekte (Feld über den Projekten): ab zwei Zeichen, Nummer
  // oder Titel; "einplanen" legt das Ticket in den gezeigten Zeitraum
  var globalTimer = null;
  var globalRun = 0;
  function searchAllProjects() {
    var b = board();
    var input = b && $('.tp-global-q', b);
    if (!input) return;
    var box = $('[data-tp-global-results]', b);
    var list = $('ul', box);
    var none = $('p', box);
    var query = input.value.trim();
    var current = ++globalRun;
    boardState.globalQuery = input.value;
    if (query.length < 2) { box.hidden = true; return; }
    var url = b.dataset.searchUrl;
    url += (url.indexOf('?') < 0 ? '?' : '&') + 'q=' + encodeURIComponent(query);
    request('GET', url).then(function (data) {
      if (current !== globalRun) return;
      list.innerHTML = '';
      data.issues.forEach(function (issue) {
        var row = el('li');
        var text = el('span', 'tp-pick-t', issue.subject + ' ');
        text.appendChild(el('small', null, '#' + issue.id + ' · ' + issue.project + ' · ' + issue.note));
        var plan = el('button', 'tp-btn tp-btn-sm', t('plan'));
        plan.type = 'button';
        plan.addEventListener('click', function () { move(issue.id, board().dataset.current, null); });
        row.appendChild(text);
        row.appendChild(plan);
        list.appendChild(row);
      });
      none.hidden = data.issues.length > 0;
      box.hidden = false;
    }).catch(showError);
  }

  // "+ Projekt hinzufügen": Auswahl der Hauptprojekte, die in der Woche noch
  // nicht vorkommen. Das gewählte erscheint als leere Karte; gespeichert wird
  // erst, was darin eingetragen wird.
  function toggleProjectPick(button) {
    var pick = $('.tp-project-pick', button.parentNode);
    var open = pick.hidden;
    pick.hidden = !open;
    button.setAttribute('aria-expanded', String(open));
    if (open) $('.tp-project-filter', pick).focus();
  }

  function filterProjects(input) {
    var query = input.value.trim().toLowerCase();
    var pick = input.closest('.tp-project-pick');
    var shown = 0;
    $$('.tp-pick-list li', pick).forEach(function (row) {
      row.hidden = row.dataset.name.indexOf(query) < 0;
      if (!row.hidden) shown += 1;
    });
    $('.tp-project-none', pick).hidden = shown > 0;
  }

  function addProject(id) {
    if (boardState.extraProjects.indexOf(id) < 0) boardState.extraProjects.push(id);
    reloadBoard().then(function () {
      var field = $('[data-group-project="' + id + '"] .tp-point.is-new .tp-point-text');
      if (field) field.focus();
    });
  }

  function removeProject(id) {
    boardState.extraProjects = boardState.extraProjects.filter(function (other) { return other !== id; });
    reloadBoard();
  }

  function onBoardClick(event) {
    var b = board();
    if (!b || !b.contains(event.target)) return;
    var target;
    if ((target = event.target.closest('[data-tp-backlog]'))) {
      boardState.backlog = target.dataset.tpBacklog;
      applyBoardState();
    } else if ((target = event.target.closest('[data-tp-past-nav]'))) {
      // Durch frühere Zeiträume blättern
      boardState.pastOn = target.dataset.tpPastNav;
      boardState.pastOpen = true;
      reloadBoard();
    } else if ((target = event.target.closest('[data-tp-past]'))) {
      boardState.pastOpen = !boardState.pastOpen;
      applyBoardState();
    } else if ((target = event.target.closest('[data-tp-menu]'))) {
      menuPopover(target.closest('.tp-card'), target);
    } else if ((target = event.target.closest('[data-tp-hours]'))) {
      if (editable()) hoursPopover(target.closest('.tp-card'));
    } else if ((target = event.target.closest('[data-tp-carry]'))) {
      if (editable()) carryPopover(target.closest('.tp-card'), target);
    } else if ((target = event.target.closest('[data-tp-check]'))) {
      if (editable()) check(target, b);
    } else if ((target = event.target.closest('[data-tp-absence]'))) {
      if (editable()) absencePopover(target);
    } else if ((target = event.target.closest('[data-tp-add]'))) {
      openAddForm(target);
    } else if ((target = event.target.closest('[data-tp-ticket-add]'))) {
      openTicketAdd(target);
    } else if ((target = event.target.closest('[data-tp-project-add]'))) {
      toggleProjectPick(target);
    } else if ((target = event.target.closest('[data-tp-project-pick]'))) {
      addProject(target.dataset.tpProjectPick);
    } else if ((target = event.target.closest('[data-tp-project-remove]'))) {
      removeProject(target.dataset.tpProjectRemove);
    } else if ((target = event.target.closest('[data-tp-add-point]'))) {
      openPointForm(target);
    } else if ((target = event.target.closest('[data-tp-point-check]'))) {
      if (editable()) togglePoint(target);
    } else if ((target = event.target.closest('[data-tp-point-ticket]'))) {
      // erst speichern, falls das Feld gerade geändert wurde
      if (editable()) openTicketDrawer(target.closest('.tp-point'));
    }
  }

  function onBoardInput(event) {
    if (event.target.matches('.tp-board .tp-filter-text')) {
      boardState.filterText = event.target.value;
      filterBacklog();
    } else if (event.target.matches('.tp-board .tp-project-filter')) {
      filterProjects(event.target);
    } else if (event.target.matches('.tp-board .tp-global-q')) {
      clearTimeout(globalTimer);
      globalTimer = setTimeout(searchAllProjects, 250);
    }
  }

  function onBoardChange(event) {
    if (event.target.matches('.tp-board .tp-filter-project')) {
      boardState.filterProject = event.target.value;
      filterBacklog();
    }
  }

  function onBoardKey(event) {
    var card = event.target.closest && event.target.closest('.tp-board .tp-card');
    if (card && event.target === card && (event.key === 'Enter' || event.key === ' ')) {
      event.preventDefault();
      menuPopover(card, card);
    }
  }

  // --- Wochenwechsel ----------------------------------------------------------
  // Eine Seite, fünf Abschnitte. Die Felder hängen über form="…" am Formular.
  // Jede Eingabe wird kurz darauf als Zwischenstand gespeichert; abgeschlossen
  // wird erst mit dem Knopf.

  // Liste von Feldern mit immer einem freien am Ende ([data-tp-rows], Vorlage im <template>)
  function initRows(container, onChange) {
    var template = $('template', container);
    var rows = function () { return $$('.tp-row', container); };
    var value = function (row) { return $('input', row).value.trim(); };
    var ensureBlank = function () {
      var list = rows();
      if (!list.length || value(list[list.length - 1])) container.insertBefore(template.content.firstElementChild.cloneNode(true), template);
    };
    container.addEventListener('input', ensureBlank);
    // geleerte Felder verschwinden beim Verlassen (das letzte bleibt)
    container.addEventListener('focusout', function (event) {
      var row = event.target.closest && event.target.closest('.tp-row');
      var list = rows();
      if (row && !value(row) && row !== list[list.length - 1]) { row.remove(); if (onChange) onChange(); }
    });
    container.addEventListener('keydown', function (event) {
      if (event.key !== 'Enter' || !event.target.matches('input')) return;
      event.preventDefault();
      ensureBlank();
      var inputs = $$('.tp-row input', container);
      var next = inputs[inputs.indexOf(event.target) + 1];
      if (next) next.focus();
    });
    ensureBlank();
    return {
      values: function () { return rows().map(value).filter(Boolean); },
      add: function (text) {
        ensureBlank();
        var list = rows();
        $('input', list[list.length - 1]).value = text;
        ensureBlank();
      },
      remove: function (text) {
        rows().forEach(function (row) { if (value(row) === text) row.remove(); });
        ensureBlank();
      }
    };
  }

  function initClose() {
    var form = $('[data-tp-close]');
    if (!form) return;
    var belongs = function (node) { return node && node.form === form; };

    // Zwischenstand: kurz nach jeder Eingabe speichern, ohne abzuschließen
    var status = $('[data-tp-draft-status]');
    var draftTimer = null;
    var saveDraft = function () {
      clearTimeout(draftTimer);
      draftTimer = null;
      fetch(form.dataset.draftUrl, {
        method: 'POST', credentials: 'same-origin', body: new FormData(form),
        headers: { 'Accept': 'application/json', 'X-CSRF-Token': csrfToken(), 'X-Requested-With': 'XMLHttpRequest' }
      }).then(function (response) {
        if (!response.ok) throw new Error();
        var now = new Date();
        if (status) status.textContent = status.dataset.saved.replace('%{time}', now.getHours() + ':' + String(now.getMinutes()).padStart(2, '0'));
        // Gespeichert: Redmines Warnung "Seite mit ungesichertem Text verlassen" entfällt
        if (window.jQuery) window.jQuery('textarea').removeData('changed');
      }).catch(function () {
        if (status) status.textContent = status.dataset.failed;
      });
    };
    var saveDraftSoon = function () { clearTimeout(draftTimer); draftTimer = setTimeout(saveDraft, 800); };
    // Beim Absenden übernimmt der Server; ein wartendes Speichern entfällt
    form.addEventListener('submit', function () { clearTimeout(draftTimer); });

    // Abschnitte: erledigt oder offen, in der Leiste oben und als Zähler
    var nav = $('[data-tp-flow-nav]');
    var progress = $('[data-tp-progress]');
    var updateSections = function () {
      var count = 0;
      $$('input[type=checkbox][name="done[]"]').filter(belongs).forEach(function (box) {
        if (box.checked) count += 1;
        var link = nav && $('[data-section="' + box.value + '"]', nav);
        if (!link) return;
        link.classList.toggle('is-done', box.checked);
        var state = $('.tp-flow-state', link);
        state.textContent = box.checked ? state.dataset.done : state.dataset.open;
      });
      if (progress) progress.textContent = progress.dataset.template.replace('%{count}', count);
    };

    // Abschnitt "Plan": zeigen, was aus dem laufenden Zeitraum mitgeht
    var updateCarried = function () {
      $$('[data-tp-carried-row]').forEach(function (row) {
        var radio = $$('input[type=radio][value="next"]').filter(function (node) {
          return belongs(node) && node.name === row.dataset.tpCarriedRow;
        })[0];
        row.hidden = !(radio && radio.checked);
      });
    };

    // "Das ist diese Woche wichtig": freies Feld am Ende, Punkte der Vorwoche übernehmen
    var rowsNode = $('[data-tp-rows]');
    var important = rowsNode ? initRows(rowsNode, saveDraftSoon) : null;
    var updateTaken = function () {
      if (!important) return;
      var values = important.values();
      $$('[data-tp-take]').forEach(function (button) {
        var taken = values.indexOf(button.dataset.tpTake) >= 0;
        button.setAttribute('aria-pressed', String(taken));
        button.textContent = taken ? button.dataset.taken : button.dataset.take;
      });
    };
    $$('[data-tp-take]').forEach(function (button) {
      button.addEventListener('click', function () {
        if (button.getAttribute('aria-pressed') === 'true') important.remove(button.dataset.tpTake);
        else important.add(button.dataset.tpTake);
        updateTaken();
        saveDraftSoon();
      });
    });

    var onEdit = function (event) {
      if (!belongs(event.target)) return;
      if (event.target.name === 'done[]') updateSections();
      if (event.target.type === 'radio') updateCarried();
      if (event.target.name === 'important[]') updateTaken();
      saveDraftSoon();
    };
    document.addEventListener('input', onEdit);
    document.addEventListener('change', onEdit);
    updateSections();
    updateCarried();

    var timer = $('[data-tp-timer]');
    if (timer) {
      var started = Date.now();
      setInterval(function () {
        var seconds = Math.floor((Date.now() - started) / 1000);
        timer.textContent = Math.floor(seconds / 60) + ':' + String(seconds % 60).padStart(2, '0') + ' min';
        timer.classList.toggle('is-slow', seconds > 300);
      }, 1000);
    }
  }

  // --- Meine Woche ------------------------------------------------------------
  // Wichtig-Liste, Rückblick und Notizen: kurz nach jeder Eingabe speichern.
  // Tickets und Stichpunkte darunter speichert das Board selbst.

  // Textfelder wachsen mit dem Inhalt: die Höhe folgt dem Text, rows bleibt die Mindesthöhe.
  // In einem zugeklappten <details> hat das Feld keine Höhe – deshalb beim Aufklappen neu messen.
  var AUTOSIZE = 'textarea.tp-wide-field, .tp-flow-section textarea, .tp-retro textarea, .tp-review-fields textarea';

  function autosize(field) {
    if (!field.offsetParent) return;
    field.style.height = 'auto';
    field.style.height = (field.scrollHeight + field.offsetHeight - field.clientHeight) + 'px';
  }

  function initAutosize() {
    var fields = $$(AUTOSIZE);
    if (!fields.length) return;
    fields.forEach(function (field) { field.classList.add('tp-autosize'); autosize(field); });
    document.addEventListener('input', function (event) {
      if (event.target.classList && event.target.classList.contains('tp-autosize')) autosize(event.target);
    });
    // toggle steigt nicht auf, deshalb in der Capture-Phase
    document.addEventListener('toggle', function (event) {
      if (event.target.open) $$('textarea.tp-autosize', event.target).forEach(autosize);
    }, true);
    window.addEventListener('resize', function () { $$('textarea.tp-autosize').forEach(autosize); });
    // Schrift lädt nach: Zeilen können danach anders umbrechen
    if (document.fonts && document.fonts.ready) document.fonts.ready.then(function () { $$('textarea.tp-autosize').forEach(autosize); });
  }

  function initWeek() {
    var page = $('[data-tp-week]');
    if (!page) return;
    var status = $('[data-tp-week-status]', page);
    var rowsNode = $('[data-tp-rows]', page);
    var timer = null;
    var last = null;
    var important = null;
    var collect = function () {
      var body = { important: important ? important.values() : [], review: {} };
      $$('[data-tp-week-field]', page).forEach(function (field) {
        var path = field.dataset.tpWeekField.split('.');
        if (path.length === 2) body[path[0]][path[1]] = field.value; else body[path[0]] = field.value;
      });
      return body;
    };
    var save = function () {
      clearTimeout(timer);
      timer = null;
      var body = collect();
      var text = JSON.stringify(body);
      if (text === last) return;
      request('PATCH', page.dataset.url, body).then(function () {
        last = text;
        var now = new Date();
        if (status) status.textContent = status.dataset.saved.replace('%{time}', now.getHours() + ':' + String(now.getMinutes()).padStart(2, '0'));
        // Gespeichert: Redmines Warnung "Seite mit ungesichertem Text verlassen" entfällt
        if (window.jQuery) window.jQuery('textarea', page).removeData('changed');
      }).catch(function () { if (status) status.textContent = status.dataset.failed; });
    };
    var soon = function () { clearTimeout(timer); timer = setTimeout(save, 800); };
    important = rowsNode ? initRows(rowsNode, soon) : null;
    last = JSON.stringify(collect());
    var own = function (target) {
      return target.matches && (target.matches('[data-tp-week-field]') || (rowsNode && rowsNode.contains(target)));
    };
    page.addEventListener('input', function (event) { if (own(event.target)) soon(); });
    page.addEventListener('focusout', function (event) { if (own(event.target) && timer) save(); });
  }

  // Liste mit freiem Feld am Ende, die sich selbst speichert (Ziele des Teams)
  function initSavedRows() {
    $$('[data-tp-saved-rows]').forEach(function (container) {
      var timer = null;
      var state = $('[data-tp-saved-state]', container.closest('section') || document);
      var rows = null;
      var save = function () {
        clearTimeout(timer);
        timer = null;
        var body = {};
        body[container.dataset.field] = rows.values();
        request('PATCH', container.dataset.url, body).then(function () {
          if (state) state.textContent = container.dataset.saved;
        }).catch(showError);
      };
      var soon = function () { clearTimeout(timer); timer = setTimeout(save, 800); };
      rows = initRows(container, soon);
      container.addEventListener('input', soon);
      container.addEventListener('focusout', function () { if (timer) save(); });
    });
  }

  // --- Teamrunde --------------------------------------------------------------

  function initRound() {
    var notes = document.getElementById('tp-round-notes');
    if (!notes) return;
    var state = $('[data-tp-notes-state]');
    var timer = null;
    var saved = notes.value;
    var save = function () {
      clearTimeout(timer);
      if (notes.value === saved) return;
      var value = notes.value;
      request('PATCH', notes.dataset.url, { notes: value }).then(function () {
        saved = value;
        if (state) state.textContent = notes.dataset.saved;
      }).catch(showError);
    };
    var later = function () { clearTimeout(timer); timer = setTimeout(save, 600); };
    notes.addEventListener('input', later);
    notes.addEventListener('blur', save);
    // Redmines Werkzeugleiste ändert den Text ohne input-Ereignis
    document.addEventListener('click', function (event) {
      if (event.target.closest('.jstElements')) setTimeout(later, 0);
    });
  }

  // --- Meine Seite -------------------------------------------------------------

  function initWidget(widget) {
    widget.addEventListener('click', function (event) {
      // Abhaken, Stichpunkte und "Ticket hinzufügen" übernimmt das Board (onBoardClick)
      var hoursButton = event.target.closest('.tp-wbook [data-hours]');
      if (hoursButton) { book(hoursButton.closest('form'), hoursButton.dataset.hours); }
    });
    widget.addEventListener('submit', function (event) {
      var form = event.target.closest('[data-tp-book]');
      if (!form) return;
      event.preventDefault();
      var input = form.querySelector('input[name=hours]');
      if (!input.value.trim()) { input.focus(); return; }
      book(form, input.value);
    });
    // Redmine setzt beim Laden den Fokus aufs erste Textfeld (defaultFocus);
    // aufklappen nur, wenn die Person selbst klickt oder tippt
    var acted = false;
    ['pointerdown', 'keydown'].forEach(function (type) {
      document.addEventListener(type, function () { acted = true; }, true);
    });
    var expand = function (target) {
      if (!target.matches('.tp-wbook input[name=hours]')) return;
      var more = target.closest('form').querySelector('.tp-wmore');
      if (more) more.hidden = false;
    };
    widget.addEventListener('focusin', function (event) { if (acted) expand(event.target); });
    // Das Feld kann schon den Fokus haben (defaultFocus), dann kommt kein focusin
    widget.addEventListener('pointerdown', function (event) { expand(event.target); });
    widget.addEventListener('input', function (event) { expand(event.target); });
  }

  function book(form, hours) {
    var widget = form.closest('[data-tp-widget]');
    var issueId = form.closest('[data-issue-id]').dataset.issueId;
    var field = function (name) { var node = form.querySelector('[name="' + name + '"]'); return node ? node.value : ''; };
    request('POST', urlFor(widget.dataset.timeUrl, issueId), {
      hours: hours, comments: field('comments'), activity_id: field('activity_id'), spent_on: field('spent_on')
    }).then(function (data) { afterChange(data); }).catch(showError);
  }

  // --- Start -------------------------------------------------------------------

  // Einstellungen: Status-Auswahl nur bei "selbst wählen" bearbeitbar
  function initStatusMode() {
    var box = $('[data-tp-status-mode]');
    if (!box) return;
    box.addEventListener('change', function (event) {
      if (event.target.name !== 'settings[done_status_mode]') return;
      var custom = event.target.value === 'custom';
      $$('.tp-status-list input', box).forEach(function (input) { input.disabled = !custom; });
    });
  }

  function init() {
    loadTexts();
    showStoredToast();
    initStatusMode();
    $$('select[data-navigate]').forEach(function (select) {
      select.addEventListener('change', function () { window.location.href = select.value; });
    });
    if (document.getElementById('team-planning-board')) {
      applyBoardState();
      document.addEventListener('click', onBoardClick);
      document.addEventListener('input', onBoardInput);
      document.addEventListener('change', onBoardChange);
      document.addEventListener('keydown', onBoardKey);
      document.addEventListener('input', onPointInput);
      document.addEventListener('change', onPointChange);
      document.addEventListener('keydown', onPointKey);
      document.addEventListener('click', onClickCapture, true);
      document.addEventListener('pointerdown', onPointerDown);
      document.addEventListener('pointermove', onPointerMove);
      document.addEventListener('pointerup', onPointerUp);
      var settings = $('[data-tp-popover="settings"]');
      if (settings) settings.addEventListener('click', function () { settingsPopover(settings); });
    }
    initClose();
    initWeek();
    initAutosize();
    initSavedRows();
    initRound();
    $$('[data-tp-widget]').forEach(initWidget);
    window.addEventListener('resize', function () { closePopover(); fitBoard(); });
  }

  if (document.readyState === 'loading') document.addEventListener('DOMContentLoaded', init); else init();
})();
