// NextBubble App Store campaign · direction C, colour field.
// One function per piece: shot() composes the colour field, the headline,
// the cropped product screen and the lifted callout; screen() rebuilds the
// product from the app's real states (showcase/screens). Sizes are logical
// points; the export multiplies them (iPhone ×3 = 1320 × 2868).
(function () {
  const DEVICES = {
    'iphone-6.9': { W: 440, H: 956, SW: 440, SH: 956, out: [1320, 2868], pad: 'iphone' },
    'iphone-6.3': { W: 440, H: 957, SW: 440, SH: 956, out: [1206, 2622], pad: 'iphone' },
    'iphone-6.5': { W: 440, H: 952, SW: 440, SH: 956, out: [1284, 2778], pad: 'iphone' },
    // iPad: the product is shown at Display Zoom size so it stays readable in a 2064 px frame.
    'ipad-13': { W: 1032, H: 1376, SW: 800, SH: 1066, out: [2064, 2752], pad: 'ipad' }
  };
  // Colour meanings, from the app: green = your words, amber = thinking it
  // through, clay = their meaning. The rest extend the same family.
  const FIELD = {
    1: ['#0D6B58', 'dark'], 2: ['#F2C14E', 'light'], 3: ['#B4582A', 'dark'], 4: ['#1C1B20', 'dark'],
    5: ['#F3C6AC', 'light'], 6: ['#A7D3C2', 'light'], 7: ['#0B4F41', 'dark']
  };
  const PAPER = '#F7F3EC', INK = '#1C1B20';
  const K = {
    chat: '#FFFFFF', ink: INK, mut: '#6B6773', hair: '#ECECEE', fieldLine: '#E1E1E4',
    kb: '#E7E7EA', btn: '#D6D6DC', key: '#FFFFFF', keyAlt: '#C6C9D0', keyShadow: '#8E8E93',
    card: '#FFFFFF', reply: '#F1F1F3', teal: '#0D6B58', tealDeep: '#0B5A49', clay: '#B0521F',
    pill: '#E3F3EE', pillLine: '#9BD3C2', them: '#EDEDEF', me: '#DCEFE8', wash: '#E3F1EC',
    red: '#C0392B', peach: '#F6E3D6', paper: PAPER
  };
  const esc = (t) => String(t).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
  const fmt = (t, v) => t.replace('%@', v).replace('%d', v);
  const SYS = "-apple-system,'SF Pro Text','Helvetica Neue',system-ui,sans-serif";

  // ---------- small UI pieces ----------
  const icon = {
    back: (c) => `<svg width="12" height="20" viewBox="0 0 12 20"><path d="M10 2 2 10l8 8" fill="none" stroke="${c}" stroke-width="2.4" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
    reply: (c) => `<svg width="18" height="16" viewBox="0 0 18 16" style="flex:none"><path d="M2 2v5a3 3 0 0 0 3 3h10m-4-4 4 4-4 4" fill="none" stroke="${c}" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
    bulb: (c, s = 14) => `<svg width="${s}" height="${s * 1.28}" viewBox="0 0 14 18" style="flex:none"><path d="M4.5 13.5h5M5.5 16.5h3M7 1.5a5 5 0 0 0-3.3 8.8c.6.5.8 1.2.8 1.9h5c0-.7.2-1.4.8-1.9A5 5 0 0 0 7 1.5z" fill="none" stroke="${c}" stroke-width="1.7" stroke-linecap="round"/></svg>`,
    up: (c) => `<svg width="14" height="9" viewBox="0 0 14 9"><path d="m1.5 7.5 5.5-5.5 5.5 5.5" fill="none" stroke="${c}" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
    insert: (c) => `<svg width="13" height="13" viewBox="0 0 13 13" style="flex:none"><path d="M11 11 2 2m0 7V2h7" fill="none" stroke="${c}" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
    x: (c) => `<svg width="11" height="11" viewBox="0 0 11 11"><path d="m1.5 1.5 8 8m0-8-8 8" stroke="${c}" stroke-width="1.8" stroke-linecap="round"/></svg>`,
    pencil: (c) => `<svg width="14" height="14" viewBox="0 0 14 14" style="flex:none"><path d="M1.5 12.5h11M2.5 9.5l7-7 2 2-7 7h-2z" fill="none" stroke="${c}" stroke-width="1.6" stroke-linejoin="round"/></svg>`,
    eye: (c) => `<svg width="15" height="11" viewBox="0 0 15 11" style="flex:none;margin-top:3px"><path d="M1 5.5S3.5 1 7.5 1 14 5.5 14 5.5 11.5 10 7.5 10 1 5.5 1 5.5z" fill="none" stroke="${c}" stroke-width="1.5"/><circle cx="7.5" cy="5.5" r="1.8" fill="${c}"/></svg>`,
    turn: (c) => `<svg width="13" height="13" viewBox="0 0 13 13" style="flex:none;margin-top:3px"><path d="M2 1.5v5a2.5 2.5 0 0 0 2.5 2.5H11M8 6l3 3-3 3" fill="none" stroke="${c}" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
    swap: (c) => `<svg width="20" height="18" viewBox="0 0 20 18"><path d="M5 16V2M1.5 5.5 5 2l3.5 3.5M15 2v14m-3.5-3.5L15 16l3.5-3.5" fill="none" stroke="${c}" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
    trash: (c) => `<svg width="16" height="18" viewBox="0 0 16 18"><path d="M1.5 4h13M6 4V2h4v2M3 4l1 12h8l1-12" fill="none" stroke="${c}" stroke-width="1.7" stroke-linejoin="round"/></svg>`,
    chev: (c) => `<svg width="8" height="14" viewBox="0 0 8 14" style="flex:none"><path d="m1.5 1.5 5 5.5-5 5.5" fill="none" stroke="${c}" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
    undo: (c) => `<svg width="17" height="15" viewBox="0 0 17 15"><path d="M5 1.5 1.5 5 5 8.5M1.5 5H11a4.5 4.5 0 0 1 0 9H7" fill="none" stroke="${c}" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"/></svg>`,
    wand: (c) => `<svg width="13" height="13" viewBox="0 0 13 13"><path d="m1.5 11.5 7-7M8.5 1.5v2M11.5 4.5h-2M10.6 2.4 9.5 3.5" fill="none" stroke="${c}" stroke-width="1.6" stroke-linecap="round"/></svg>`,
    shot: (c) => `<svg width="14" height="14" viewBox="0 0 14 14"><path d="M1 4.5V1h3.5M9.5 1H13v3.5M13 9.5V13H9.5M4.5 13H1V9.5M4 5.5h6M4 8.5h4" fill="none" stroke="${c}" stroke-width="1.5" stroke-linecap="round"/></svg>`
  };

  function status(ink) {
    return `<div style="height:54px;flex:none;display:flex;align-items:center;justify-content:space-between;padding:0 30px 0 44px;font-size:17px;font-weight:600;color:${ink}">
      <span>9:41</span><span style="display:flex;gap:6px;align-items:center">
      <svg width="19" height="12" viewBox="0 0 19 12"><rect y="8" width="3" height="4" rx="1" fill="${ink}"/><rect x="5" y="5.5" width="3" height="6.5" rx="1" fill="${ink}"/><rect x="10" y="3" width="3" height="9" rx="1" fill="${ink}"/><rect x="15" width="3" height="12" rx="1" fill="${ink}"/></svg>
      <svg width="17" height="12" viewBox="0 0 17 12"><path d="M8.5 2.2c2.4 0 4.6.9 6.3 2.5l1.2-1.2A10.6 10.6 0 0 0 8.5.5 10.6 10.6 0 0 0 1 3.5l1.2 1.2a8.9 8.9 0 0 1 6.3-2.5zm0 3.4c1.5 0 2.8.6 3.9 1.5l1.2-1.2a7.2 7.2 0 0 0-10.2 0l1.2 1.2c1-.9 2.4-1.5 3.9-1.5zm0 3.4c.6 0 1.1.2 1.5.6L8.5 11 7 9.6c.4-.4.9-.6 1.5-.6z" fill="${ink}"/></svg>
      <svg width="27" height="13" viewBox="0 0 27 13"><rect x=".5" y=".5" width="23" height="12" rx="3.5" fill="none" stroke="${ink}" opacity=".4"/><rect x="2" y="2" width="20" height="9" rx="2" fill="${ink}"/><rect x="24.5" y="4.5" width="1.6" height="4" rx=".8" fill="${ink}" opacity=".4"/></svg></span></div>`;
  }

  function keys(SW) {
    const gap = SW > 600 ? 10 : 6, side = SW > 600 ? 8 : 4, h = SW > 600 ? 62 : 46, fs = SW > 600 ? 26 : 23;
    const kw = (SW - side * 2 - gap * 9) / 10;
    const k = (label, w, alt, size) => `<span style="width:${w}px;height:${h}px;border-radius:7px;background:${alt ? K.keyAlt : K.key};box-shadow:0 1px 0 ${K.keyShadow};display:flex;align-items:center;justify-content:center;font-size:${size || fs}px;color:${K.ink};flex:none">${label}</span>`;
    const row = (inner) => `<div style="display:flex;justify-content:center;gap:${gap}px">${inner}</div>`;
    const L = (s) => s.split('').map((c) => k(c, kw)).join('');
    const sp = SW - side * 2 - gap * 3 - kw * 1.25 * 2 - kw * 2.5;
    return `<div style="display:flex;flex-direction:column;gap:${SW > 600 ? 12 : 11}px;padding:4px 0 0">
      ${row(L('qwertyuiop'))}${row(L('asdfghjkl'))}
      ${row(k('⇧', kw * 1.3, true, fs * 0.8) + `<span style="width:${Math.max(0, (SW - side * 2 - kw * 7 - gap * 8 - kw * 2.6) / 2)}px"></span>` + L('zxcvbnm') + `<span style="width:${Math.max(0, (SW - side * 2 - kw * 7 - gap * 8 - kw * 2.6) / 2)}px"></span>` + k('⌫', kw * 1.3, true, fs * 0.8))}
      ${row(k('123', kw * 1.25, true, fs * 0.7) + k('☺︎', kw * 1.25, true, fs * 0.9) + k('', sp) + k('⏎', kw * 2.5, true, fs * 0.85))}
    </div>`;
  }

  function bubble(text, me, maxW) {
    const html = esc(text).replace(/%([^%]+)%/g, '<span style="background:rgba(176,82,31,.18);border-radius:6px;padding:1px 3px;margin:0 -1px">$1</span>');
    return `<div style="max-width:${maxW};padding:9px 14px;font-size:17px;line-height:1.3;${me
      ? `align-self:flex-end;border-radius:19px 19px 5px 19px;background:${K.me}`
      : `align-self:flex-start;border-radius:19px 19px 19px 5px;background:${K.them}`}">${html}</div>`;
  }

  function chatTop(s, SW) {
    const initial = s.group ? '' : s.who[0];
    const av = s.group
      ? `<span style="width:38px;height:38px;border-radius:19px;background:#E4DED3;display:flex;align-items:center;justify-content:center;font-size:18px">🏠</span>`
      : `<span style="width:38px;height:38px;border-radius:19px;background:${'#C2683A,#7A5BA6,#3F6FA8,#2F8F7A,#A8486A'.split(',')[s.who.length % 5]};color:#fff;display:flex;align-items:center;justify-content:center;font-size:16px;font-weight:600">${initial}</span>`;
    const name = s.group ? s.who.replace(/\s*🏠/, '') : s.who;
    const maxW = SW > 600 ? '58%' : '80%';
    const msgs = s.msgs.map((m) => s.group && !m[0]
      ? `<div style="align-self:flex-start;display:flex;flex-direction:column;gap:3px;max-width:${maxW}"><span style="font-size:12.5px;color:${K.mut};padding-left:12px">${esc(m[1])}</span>${bubble(m[2], false, '100%')}</div>`
      : bubble(m[1], !!m[0], maxW)).join('');
    return `<div style="height:64px;flex:none;display:flex;align-items:center;gap:10px;padding:0 14px;border-bottom:1px solid ${K.hair}">${icon.back(K.ink)}${av}<span style="font-size:17px;font-weight:600">${esc(name)}</span></div>
      <div style="flex:1;min-height:0;display:flex;flex-direction:column;justify-content:flex-end;gap:7px;padding:12px 14px 10px">${msgs}</div>`;
  }

  function field(text, ui, hero) {
    const filled = !!text;
    return `<div style="flex:none;padding:0 12px 10px;display:flex;gap:8px;align-items:flex-end"><div ${hero ? 'data-hero data-hero-bg="#FFFFFF" data-hero-pad="0"' : ''} style="flex:1;border-radius:22px;border:1px solid ${K.fieldLine};background:#fff;padding:10px 16px;font-size:17px;line-height:1.3;color:${filled ? K.ink : K.mut}">${esc(text || ui.message)}</div>
      <span style="width:36px;height:36px;border-radius:18px;background:${filled ? K.teal : '#D9D9DE'};flex:none;display:flex;align-items:center;justify-content:center"><svg width="14" height="16" viewBox="0 0 14 16"><path d="M7 14V2M2 7l5-5 5 5" fill="none" stroke="#fff" stroke-width="2.2" stroke-linecap="round" stroke-linejoin="round"/></svg></span></div>`;
  }

  const home = `<div style="height:34px;flex:none;display:flex;align-items:flex-end;justify-content:center;padding-bottom:8px;box-sizing:border-box"><span style="width:140px;height:5px;border-radius:3px;background:${INK}"></span></div>`;
  const kicker = (t, c) => `<span style="font-size:11.5px;font-weight:700;letter-spacing:.07em;text-transform:uppercase;color:${c}">${esc(t)}</span>`;

  function replyCard(r, ui, who, hero) {
    const [label, text, meaning] = r;
    return `<div ${hero ? 'data-hero data-hero-bg="#FFFFFF" data-hero-pad="4px 4px"' : ''} style="background:${K.reply};border-radius:13px;padding:10px 12px;display:flex;align-items:center;gap:8px">
      <div style="flex:1;display:flex;flex-direction:column;gap:3px">${kicker(label, K.teal)}
        <span style="font-size:16px;font-weight:600;line-height:1.3">${esc(text)}</span>
        ${meaning ? `<span style="font-size:13px;color:${K.mut};line-height:1.3">${esc(meaning)}</span>` : ''}
        <span style="font-size:12px;font-weight:600;color:${K.teal}">${esc(fmt(ui.insertFor, who))}</span></div>
      ${meaning ? `<span style="width:36px;height:30px;border-radius:9px;border:1px solid #D6D6DC;display:flex;align-items:center;justify-content:center;font-size:12.5px;font-weight:700;color:${K.mut};flex:none">${ui.primary}</span>` : ''}
    </div>`;
  }

  function panelHead(title) {
    return `<div style="display:flex;align-items:center;justify-content:space-between;padding:2px 4px 0"><span style="font-size:17px;font-weight:600">${esc(title)}</span><span style="width:30px;height:30px;border-radius:15px;background:${K.teal};display:flex;align-items:center;justify-content:center">${icon.x('#fff')}</span></div>`;
  }

  // ---------- keyboard areas, one per product state ----------
  const AREA = {
    // DraftAutomatic: the translation preview sits on the keys while you type.
    1: (s, ui, SW) => `<div data-hero data-hero-bg="#FFFFFF" data-hero-pad="10px 12px" style="display:flex;align-items:center;gap:10px;padding:4px 6px 2px;min-height:40px">
        <span style="flex:1;font-size:15px;font-weight:500;line-height:1.3">${esc(s.draft)}</span>
        <span style="height:32px;border-radius:16px;background:${K.teal};color:#fff;padding:0 16px;display:flex;align-items:center;font-size:15px;font-weight:600;flex:none">${ui.use}</span>
        <span style="width:30px;height:30px;border-radius:15px;background:${K.btn};display:flex;align-items:center;justify-content:center;flex:none">${icon.x(K.mut)}</span>
      </div>${keys(SW)}`,
    // Conversation panel with reply ideas, same language.
    2: (s, ui, SW) => `<div style="display:flex;flex-direction:column;gap:8px;padding:0 4px">${panelHead(ui.conversation)}
        <div style="background:${K.card};border-radius:16px;padding:12px;display:flex;flex-direction:column;gap:9px">
          <div style="display:flex;align-items:center;justify-content:space-between;padding:0 4px"><span style="font-size:16px;font-weight:600">${esc(s.who)}</span><span style="display:flex;align-items:center;gap:6px;font-size:14px;font-weight:600;color:${K.teal}">${icon.shot(K.teal)}${ui.check === 'Check who said what' ? 'Check screenshot' : 'Revisar captura'}</span></div>
          <div style="display:flex;align-items:center;justify-content:space-between;padding:0 4px;font-size:14px;color:${K.teal}"><span>${esc(fmt(ui.messagesIn, s.count))}</span>${icon.chev(K.mut)}</div>
          <div style="display:flex;align-items:center;justify-content:space-between;padding:0 4px"><span style="display:flex;align-items:center;gap:7px;font-size:15px;font-weight:600;color:${K.teal}">${icon.bulb(K.teal, 12)}${esc(ui.think)}</span><span style="font-size:14px;color:${K.mut}">${esc(ui.dismiss)}</span></div>
          <div style="display:flex;align-items:center;gap:7px;padding:0 4px;font-size:15px;font-weight:600;color:${K.teal}">${icon.pencil(K.teal)}${esc(ui.tell)}</div>
          ${s.replies.map((r, i) => replyCard(r, ui, s.who, i === 0)).join('')}
        </div></div>`,
    // MeaningStrip: copied text, its meaning, and the first reply idea.
    3: (s, ui, SW) => `<div style="display:flex;flex-direction:column;gap:8px;padding:0 4px">
        <div data-hero data-hero-bg="#FFFFFF" data-hero-pad="10px 12px" style="display:flex;align-items:center;gap:8px;min-height:40px">${icon.reply(K.teal)}
          <span style="flex:1;min-width:0;display:flex;flex-direction:column;gap:1px"><span style="font-size:15px"><b style="color:${K.teal};font-weight:600">${esc(s.who)}</b> ${esc(s.copied)}</span><span style="font-size:15px;color:${K.clay};font-weight:500">${esc(s.meaning)}</span></span>
          <span style="width:34px;height:34px;border-radius:17px;background:${K.btn};display:flex;align-items:center;justify-content:center;flex:none">${icon.bulb(K.teal)}</span>
          <span style="width:34px;height:34px;border-radius:17px;background:${K.btn};display:flex;align-items:center;justify-content:center;flex:none">${icon.up(K.mut)}</span></div>
        <div style="display:flex;align-items:center;gap:10px;border:1.5px solid ${K.pillLine};background:${K.pill};border-radius:13px;padding:9px 12px">${icon.insert(K.ink)}
          <span style="flex:1;min-width:0;display:flex;flex-direction:column;gap:2px"><span style="font-size:16.5px;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis">${esc(s.idea)}</span><span style="font-size:13.5px;color:${K.mut};white-space:nowrap;overflow:hidden;text-overflow:ellipsis">${esc(s.ideaMeaning)}</span></span>
          <span style="font-size:13px;font-weight:600;flex:none">1/3 ›</span></div>
      </div>${keys(SW)}`,
    // ShareReview: the shared screenshot, checked line by line.
    4: (s, ui, SW) => `<div style="display:flex;flex-direction:column;gap:8px;padding:0 4px">${panelHead(ui.check)}
        <div style="background:${K.card};border-radius:16px;padding:12px 14px;display:flex;flex-direction:column;gap:10px">
          <div style="display:flex;align-items:flex-start;justify-content:space-between"><span style="display:flex;flex-direction:column;gap:2px"><span style="font-size:16px;font-weight:600">${esc(ui.chatShot)}</span><span style="font-size:13px;color:${K.mut}">${esc(fmt(ui.nMessages, s.lines.length))}</span></span><span style="display:flex;gap:16px;align-items:center">${icon.swap(K.teal)}${icon.trash(K.red)}</span></div>
          <span style="font-size:13px;color:${K.mut};line-height:1.35">${esc(ui.tapHint)}</span>
          <div data-hero data-hero-bg="#FFFFFF" data-hero-pad="8px 10px" style="display:flex;flex-direction:column;gap:10px">${s.lines.map(([who, t]) => `<div style="display:flex;align-items:center;gap:10px"><span style="flex:none;min-width:44px;text-align:center;font-size:13px;font-weight:600;border-radius:12px;padding:4px 10px;${who === 'me' ? 'background:#EFE4D6;color:#7A4A22' : `background:${K.teal};color:#fff`}">${esc(who === 'me' ? ui.me : ui.them)}</span><span style="flex:1;font-size:16px">${esc(t)}</span>${icon.pencil('#A9A6AE')}</div>`).join('')}</div>
          <div style="display:flex;flex-direction:column;gap:8px;margin-top:6px"><span style="font-size:13.5px;color:${K.clay}">${esc(fmt(ui.replyTo, s.last))}</span><span style="align-self:flex-start;height:34px;border-radius:17px;background:${K.teal};color:#fff;padding:0 16px;display:flex;align-items:center;font-size:15px;font-weight:600">${esc(ui.suggest)}</span></div>
        </div></div>`,
    // Conversation panel after "Help me think it through".
    5: (s, ui, SW) => `<div style="display:flex;flex-direction:column;gap:8px;padding:0 4px">${panelHead(ui.conversation)}
        <div style="background:${K.card};border-radius:16px;padding:12px;display:flex;flex-direction:column;gap:9px">
          <div style="display:flex;align-items:center;justify-content:space-between;padding:0 4px"><span style="font-size:16px;font-weight:600">${esc(s.who)}</span></div>
          ${s.cardMeaning ? `<div style="display:flex;flex-direction:column;gap:2px;padding:0 4px;font-size:13.5px"><span style="color:${K.mut}">${esc(s.msgs[s.msgs.length - 1][1])}</span><span style="color:${K.clay}">${esc(s.cardMeaning)}</span></div>` : ''}
          <div data-hero data-hero-bg="${K.wash}" data-hero-pad="12px 14px" style="background:${K.wash};border-radius:12px;padding:10px;display:flex;flex-direction:column;gap:6px;font-size:14.5px;line-height:1.38">
            <div style="display:flex;gap:7px;color:${K.mut}">${icon.eye(K.clay)}<span>${esc(s.read)}</span></div>
            <div style="display:flex;gap:7px;color:${K.teal};font-weight:600">${icon.turn(K.teal)}<span>${esc(s.next)}</span></div></div>
          <div style="display:flex;gap:6px;overflow:hidden">${ui.goals.map((g) => `<span style="flex:none;height:32px;border-radius:16px;background:${K.wash};padding:0 11px;display:flex;align-items:center;font-size:13px;font-weight:600;color:${K.tealDeep}">${esc(g)}</span>`).join('')}</div>
          ${s.replies.map((r) => replyCard(r, ui, s.who, false)).join('')}
        </div></div>`,
    // ReplyAdded: the reply is in your message box; you still send it.
    7: (s, ui, SW) => `<div style="display:flex;align-items:center;gap:8px;padding:2px 6px;min-height:38px">
        <span style="width:32px;height:32px;border-radius:16px;background:${K.btn};display:flex;align-items:center;justify-content:center">${icon.undo(K.mut)}</span>
        <span style="height:30px;border-radius:15px;background:${K.teal};color:#fff;padding:0 12px;display:flex;align-items:center;gap:5px;font-size:14px;font-weight:600">${esc(ui.translate)} ⌄</span>
        <span style="height:30px;border-radius:15px;background:${K.pill};color:${K.tealDeep};padding:0 12px;display:flex;align-items:center;font-size:14px;font-weight:600">✎ ${esc(ui.polish)}</span>
        <span style="flex:1"></span><span style="width:32px;height:32px;border-radius:16px;background:${K.btn};display:flex;align-items:center;justify-content:center;font-size:16px;color:${K.mut};letter-spacing:1px">···</span>
      </div>${keys(SW)}`
  };

  // The Print Code, ported from BubbleprintMark (App/CompanionHome.swift): same
  // seeded generator, three ink data rings, six teal ridges, finder dot, app bubbles.
  function printMark(seed, details, size) {
    const M = (1n << 64n) - 1n;
    let st = 14695981039346656037n;
    for (const b of new TextEncoder().encode(seed)) st = ((st ^ BigInt(b)) * 1099511628211n) & M;
    if (st === 0n) st = 0x9E3779B97F4A7C15n;
    const next = () => { st = (st + 0x9E3779B97F4A7C15n) & M; let z = st;
      z = ((z ^ (z >> 30n)) * 0xBF58476D1CE4E5B9n) & M; z = ((z ^ (z >> 27n)) * 0x94D049BB133111EBn) & M; return z ^ (z >> 31n); };
    const unit = () => Number(next() >> 11n) / 2 ** 53;
    const int = (lo, hi) => lo + Number(next() % BigInt(hi - lo + 1));
    const pt = (r, a) => (100 + r * Math.sin(a)).toFixed(2) + ' ' + (100 - r * Math.cos(a)).toFixed(2);
    let rings = '';
    for (const [r, n] of [[93, 40], [82, 36], [71, 32]]) {
      const step = 2 * Math.PI / n, bits = Array.from({ length: n }, () => unit() < 0.55);
      bits[0] = false;
      for (let i = 1; i < n;) {
        if (!bits[i]) { i++; continue; }
        let j = i; while (j + 1 < n && bits[j + 1] && j - i < 3) j++;
        rings += `M${pt(r, i * step + step * 0.22)}A${r} ${r} 0 0 1 ${pt(r, (j + 1) * step - step * 0.22)}`;
        i = j + 1;
      }
    }
    const k = [5, 6, 7][int(0, 2)], ph = unit() * 6.28 + details * 0.14;
    let ridges = '';
    for (let li = 0; li < 6; li++) {
      const r0 = 57 - li * 5.3, amp = 0.9 + unit() * 0.7, kk = k + (li % 2), pts = [];
      for (let t = 0; t <= 120; t++) { const th = t / 120 * 2 * Math.PI; pts.push(pt(r0 + amp * Math.sin(kk * th + ph + li * 0.7) + 0.5 * Math.sin(3 * th + li), th)); }
      const cut = int(8, 110), seq = pts.slice(cut + 7).concat(pts.slice(1, cut));
      ridges += 'M' + seq.join('L');
    }
    return `<svg width="${size}" height="${size}" viewBox="0 0 200 200" style="display:block;margin:auto;flex:none">
      <path d="${rings}" fill="none" stroke="#1B1A1F" stroke-width="5.2" stroke-linecap="round"/>
      <path d="${ridges}" fill="none" stroke="#0D6B58" stroke-width="2.1" stroke-linecap="round" stroke-linejoin="round"/>
      <circle cx="100" cy="7" r="4.6" fill="#C96F43"/><circle cx="100" cy="100" r="21" fill="#1B1A1F"/>
      <rect x="87" y="88.5" width="17" height="12" rx="6" fill="#F6F2EA"/><rect x="96" y="99.5" width="17" height="12" rx="6" fill="#5FC3A8"/></svg>`;
  }

  // Companion › My Bubbleprint (App/CompanionStyle.swift, hosted build): title, meta line,
  // mint hero card with the Print Code and signature, Refine, then removable conclusions.
  function companion(ui) {
    const SERIF = "'Fraunces', Georgia, serif", MUT = '#55515C';
    const shareIcon = `<span style="width:44px;height:44px;border-radius:22px;background:#fff;box-shadow:0 1px 0 #ECE5D9;display:flex;align-items:center;justify-content:center"><svg width="17" height="21" viewBox="0 0 17 21"><path d="M8.5 13V1.5M4.5 5.2l4-3.7 4 3.7M4.5 9H2.8a1.3 1.3 0 0 0-1.3 1.3v7.9a1.3 1.3 0 0 0 1.3 1.3h11.4a1.3 1.3 0 0 0 1.3-1.3v-7.9A1.3 1.3 0 0 0 14.2 9h-1.7" fill="none" stroke="#0D6B58" stroke-width="1.9" stroke-linecap="round" stroke-linejoin="round"/></svg></span>`;
    const card = ([pattern, quote]) => `<div style="background:#fff;border-radius:20px;box-shadow:0 1px 0 #ECE5D9;display:flex;align-items:flex-start;gap:8px">
        <div style="flex:1;padding:14px 0 14px 16px;display:flex;flex-direction:column;gap:6px">
          <span style="font-size:16px;font-weight:600;line-height:1.25">${esc(pattern)}</span>
          <span style="font:italic 400 17px/1.25 ${SERIF};color:#9A4A22">“${esc(quote)}”</span></div>
        <span style="width:44px;height:44px;flex:none;display:flex;align-items:center;justify-content:center">${icon.x(MUT)}</span></div>`;
    return `<div style="flex:1;min-height:0;width:100%;max-width:570px;margin:0 auto;box-sizing:border-box;background:${PAPER};font-family:'Instrument Sans',sans-serif;display:flex;flex-direction:column;overflow:hidden">
      <div style="height:44px;flex:none;display:flex;align-items:center;justify-content:space-between;padding:0 20px"><span style="display:flex;align-items:center;gap:8px;color:${MUT};font-size:15px;font-weight:600"><svg width="8" height="14" viewBox="0 0 8 14"><path d="M6.5 1.5 1.5 7l5 5.5" fill="none" stroke="${MUT}" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"/></svg>${esc(ui.home)}</span>${shareIcon}</div>
      <div style="padding:8px 20px 30px;display:flex;flex-direction:column;gap:14px">
        <div style="display:flex;flex-direction:column;gap:4px"><span style="font-size:32px;font-weight:600;letter-spacing:-.64px;line-height:1.15">${esc(ui.style)}</span><span style="font-size:13.5px;color:${MUT}">${esc(ui.meta)}</span></div>
        <div style="background:#DDEFE8;border-radius:28px;padding:24px 20px;display:flex;flex-direction:column;gap:16px">
          ${printMark('joe', 3, 176)}
          <div style="font:italic 400 22px/1.2 ${SERIF};color:#0B5A49;text-align:center;padding:0 6px">${esc(ui.signature)}</div>
        </div>
        <div style="height:56px;flex:none;border-radius:28px;background:${INK};color:${PAPER};display:flex;align-items:center;justify-content:center;font-size:16px;font-weight:600">${esc(ui.refine)}</div>
        <div style="display:flex;flex-direction:column;gap:10px">
          <div style="display:flex;align-items:baseline;justify-content:space-between;padding-top:6px"><span style="font-size:16px;font-weight:600">${esc(ui.learned)}</span><span style="font-size:13.5px;color:${MUT}">${esc(ui.mostYou)}</span></div>
          ${ui.conclusions.map(card).join('')}
        </div>
      </div></div>`;
  }

  function screen(n, s, ui, dev) {
    const { SW, SH } = dev;
    if (n === 6) return `<div style="width:${SW}px;height:${SH}px;display:flex;flex-direction:column;background:${PAPER};font-family:${SYS};color:${INK}">${status(INK)}${companion(ui)}${home}</div>`;
    const fieldText = n === 1 || n === 7 ? s.field : '';
    return `<div style="width:${SW}px;height:${SH}px;display:flex;flex-direction:column;background:${K.chat};font-family:${SYS};color:${INK};-webkit-font-smoothing:antialiased">
      ${status(INK)}${chatTop(s, SW)}${field(fieldText, ui, n === 7)}
      <div style="flex:none;background:${K.kb};padding:8px 4px 0;display:flex;flex-direction:column;gap:8px">${AREA[n](s, ui, SW)}${home}</div></div>`;
  }

  // ---------- the screenshot ----------
  function shot(root, opts) {
    const dev = DEVICES[opts.device || 'iphone-6.9'];
    const lang = window.NB_COPY[opts.lang || 'en'];
    const n = Number(opts.n || 1), s = lang.slides[n], ui = lang.ui;
    const { W, H } = dev, pad = dev.pad === 'ipad';
    const [bg, tone] = FIELD[n], onDark = tone === 'dark';
    const headColor = onDark ? PAPER : INK;
    const M = pad ? { left: 84, top: 104, size: 104, sub: 32, gap: 60, frameX: 56, minTop: 420, k: 1.2, m: 110 } : { left: 30, top: 74, size: 58, sub: 18, gap: 46, frameX: 14, minTop: 330, k: 1.32, m: 20 };
    const s0 = (W - M.frameX * 2) / dev.SW;
    // Panorama: bubble outlines straddle each edge, so neighbours join up.
    const pano = [];
    for (let b = 1; b <= 6; b++) {
      const w = W * 0.5, h = W * 0.32, x = b * W - w * 0.46 - (n - 1) * W, y = H * (b % 2 ? 0.12 : 0.17);
      if (x > -w && x < W) pano.push(`<div style="position:absolute;left:${x}px;top:${y}px;width:${w}px;height:${h}px;border-radius:${h / 2}px ${h / 2}px ${b % 2 ? `${h / 2}px ${h / 8}px` : `${h / 8}px ${h / 2}px`};border:${pad ? 5 : 3}px solid ${onDark ? 'rgba(247,243,236,.2)' : 'rgba(28,27,32,.14)'}"></div>`);
    }
    root.style.cssText = `position:relative;width:${W}px;height:${H}px;overflow:hidden;background:${bg};font-family:'Instrument Sans',system-ui,sans-serif`;
    root.innerHTML = `${pano.join('')}
      <div data-head style="position:absolute;left:${M.left}px;right:${M.left - 6}px;top:${M.top}px;z-index:2;color:${headColor}">
        <div style="font-size:${M.size}px;font-weight:700;line-height:.98;letter-spacing:-.035em">${s.head.map((l) => `<div>${esc(l)}</div>`).join('')}</div>
        ${s.sub ? `<div style="margin-top:${pad ? 26 : 16}px;max-width:${pad ? 760 : 360}px;font-size:${M.sub}px;font-weight:500;line-height:1.32;opacity:.82">${esc(s.sub)}</div>` : ''}
      </div>
      <div data-frame style="position:absolute;left:${M.frameX}px;width:${W - M.frameX * 2}px;bottom:0;border-radius:${pad ? 48 : 42}px ${pad ? 48 : 42}px 0 0;overflow:hidden;box-shadow:0 -8px 60px rgba(0,0,0,.22)">
        <div style="position:absolute;left:0;${n === 6 ? 'top:0' : 'bottom:0'};transform:scale(${s0});transform-origin:${n === 6 ? '0 0' : '0 100%'}">${screen(n, s, ui, dev)}</div>
      </div>`;
    const head = root.querySelector('[data-head]'), frame = root.querySelector('[data-frame]');
    // Shrink the headline until every authored line fits on one line (longer
    // translations), but never below 80% of the design size.
    const big = head.firstElementChild;
    for (let size = M.size; size >= M.size * 0.8; size -= 1) {
      big.style.fontSize = size + 'px';
      const fits = [...big.children].every((l) => l.getClientRects().length <= 1 && l.offsetHeight <= size * 1.1);
      if (fits) break;
    }
    const headBottom = head.offsetTop + head.offsetHeight;
    const top = n === 6 ? headBottom + M.gap : Math.max(M.minTop, headBottom + M.gap);
    frame.style.top = top + 'px';

    // Lift the hero element out of the screen, larger, in its own place.
    const hero = root.querySelector('[data-hero]');
    if (hero) {
      const rr = root.getBoundingClientRect(), r = hero.getBoundingClientRect();
      const k = M.k * s0, wt = W - M.m * 2, cw = wt / k;
      const wrap = document.createElement('div');
      const clone = hero.cloneNode(true);
      clone.removeAttribute('data-hero');
      clone.style.visibility = 'visible';
      wrap.style.cssText = `position:absolute;left:${M.m}px;width:${cw}px;transform:scale(${k});transform-origin:0 0;z-index:5;box-sizing:border-box;padding:${hero.dataset.heroPad || '10px 12px'};background:${hero.dataset.heroBg || '#fff'};border-radius:18px;box-shadow:0 ${18 / k}px ${50 / k}px rgba(0,0,0,.26);font-family:${SYS};color:${INK}`;
      wrap.appendChild(clone);
      root.appendChild(wrap);
      const hgt = wrap.offsetHeight * k;
      let y = (r.top + r.bottom) / 2 - rr.top - hgt / 2;
      y = Math.min(Math.max(y, top - hgt * 0.55, headBottom + 14), H - hgt - 24);
      wrap.style.top = y + 'px';
      hero.style.visibility = 'hidden';
    }
  }

  window.NB = { DEVICES, FIELD, shot };
})();
