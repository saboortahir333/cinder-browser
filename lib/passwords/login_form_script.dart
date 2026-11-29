import 'dart:convert';

/// The JavaScript that lets Cinder find login forms in a page, report what the
/// user does with them, and fill them.
///
/// Everything here runs in the *page's* JavaScript world, next to hostile
/// scripts, so it follows strict rules (see `docs/passwords.md`):
///
///  * The content script runs in the top-level document only, never in
///    frames, and only on http(s) pages.
///  * Its messages carry a secret per-tab token that lives in the script's
///    closure. A script or iframe in the page cannot read it, so it cannot
///    forge a "save this password" or "show suggestions" message. The browser
///    also checks the claimed origin against the tab's real address.
///  * It reacts only to *trusted* events (`isTrusted`), so a page cannot make
///    it report a login by dispatching fake clicks or keys.
///  * It never sends a stored password anywhere. Passwords travel only in the
///    other direction, inside a one-off fill script that first checks
///    `location.origin` and fills only visible fields, never hidden ones.
///  * It sends the page's own typed credentials to the browser only when the
///    user actually submits a login form.
class LoginFormScript {
  LoginFormScript._();

  /// Shared detection helpers, as plain function declarations (no globals).
  static const String _detect = r'''
function lc(s) { return (s || '').toLowerCase(); }
function acHas(el, tok) {
  return lc(el.getAttribute('autocomplete')).split(/\s+/).indexOf(tok) >= 0;
}
function hint(el) {
  return lc((el.name || '') + ' ' + (el.id || '') + ' ' +
    (el.getAttribute('placeholder') || '') + ' ' + (el.getAttribute('aria-label') || ''));
}
function visible(el) {
  if (!el || !el.isConnected || el.disabled || el.readOnly) return false;
  var r = el.getBoundingClientRect();
  if (r.width < 4 || r.height < 4) return false;
  if (r.right + window.scrollX < 0 || r.bottom + window.scrollY < 0) return false;
  var cs = getComputedStyle(el);
  if (cs.visibility !== 'visible' || cs.display === 'none') return false;
  if (parseFloat(cs.opacity) < 0.1) return false;
  if (cs.clip === 'rect(0px, 0px, 0px, 0px)' || /^inset\(\s*(100|50)%/.test(cs.clipPath || '')) return false;
  var p = el.parentElement;
  for (var i = 0; i < 6 && p; i++, p = p.parentElement) {
    if (parseFloat(getComputedStyle(p).opacity) < 0.1) return false;
  }
  return true;
}
function isPassword(el) { return el.tagName === 'INPUT' && lc(el.type) === 'password'; }
function isUserType(el) {
  if (!el || el.tagName !== 'INPUT') return false;
  var t = lc(el.getAttribute('type') || 'text');
  if (t !== 'text' && t !== 'email' && t !== 'tel') return false;
  if (/captcha|otp|one-time|search|coupon|promo|zip|postal|card|cvc|cvv|iban/.test(hint(el))) return false;
  if (acHas(el, 'one-time-code') || /(^|\s)cc-/.test(lc(el.getAttribute('autocomplete')))) return false;
  return true;
}
function strongUserHint(el) {
  return acHas(el, 'username') || acHas(el, 'email') || lc(el.type) === 'email' ||
    /(^|[^a-z])(user(name)?|login|e-?mail|identifier|account|signin)([^a-z]|$)/.test(hint(el));
}
function groupOf(el) {
  if (el.form) return el.form;
  var p = el.parentElement;
  for (var i = 0; i < 6 && p; i++, p = p.parentElement) {
    if (p.querySelector('input[type=password]') && p.querySelectorAll('input').length <= 8) return p;
  }
  return el.parentElement || document.body;
}
function passwordFields(g) {
  var l = g.querySelectorAll('input[type=password]'), out = [];
  for (var i = 0; i < l.length; i++) if (visible(l[i])) out.push(l[i]);
  return out;
}
function roleList(g) {
  var pws = passwordFields(g), n = pws.length, out = [], i;
  var newish = /(new|confirm|repeat|retype|re-?enter|again|verify)/;
  for (i = 0; i < n; i++) {
    var el = pws[i], role = '';
    if (acHas(el, 'new-password')) role = 'new';
    else if (acHas(el, 'current-password')) role = 'current';
    else if (newish.test(hint(el))) role = 'new';
    out.push({ el: el, role: role });
  }
  // Unlabelled: one field is a login, two a sign-up, three or more
  // current + new + confirm.
  for (i = 0; i < n; i++) {
    if (!out[i].role) out[i].role = n === 1 ? 'current' : (n === 2 ? 'new' : (i === 0 ? 'current' : 'new'));
  }
  return out;
}
function flowOf(rl) {
  var cur = false, nw = false;
  for (var i = 0; i < rl.length; i++) { if (rl[i].role === 'current') cur = true; else nw = true; }
  return cur && nw ? 'change' : (nw ? 'signup' : 'login');
}
function usernameFor(pw, g) {
  var inputs = g.querySelectorAll('input'), best = null;
  for (var i = 0; i < inputs.length; i++) {
    var el = inputs[i];
    if (el === pw) break;
    if (isUserType(el) && visible(el)) best = el;
  }
  return best;
}
function classify(el) {
  if (!el || el.tagName !== 'INPUT' || !visible(el)) return null;
  var g = groupOf(el), rl = roleList(g), i;
  if (isPassword(el)) {
    for (i = 0; i < rl.length; i++) {
      if (rl[i].el === el) return { kind: rl[i].role === 'new' ? 'newpass' : 'pass', group: g, flow: flowOf(rl) };
    }
    return null;
  }
  if (!isUserType(el)) return null;
  if (rl.length) {
    var flow = flowOf(rl);
    if (flow === 'signup') return null;
    return usernameFor(rl[0].el, g) === el ? { kind: 'user', group: g, flow: flow } : null;
  }
  if (strongUserHint(el) && !(el.closest && el.closest('[role=search]'))) {
    return { kind: 'user', group: g, flow: 'login', step: true };
  }
  return null;
}
function looksLikeSubmit(b) {
  var t = lc(b.getAttribute('type'));
  if (b.tagName === 'INPUT') return t === 'submit' || t === 'image';
  if (b.tagName === 'BUTTON') {
    if (t === 'submit') return true;
    if (!t && b.form) return true;
  }
  var label = lc(b.textContent || b.value || b.getAttribute('aria-label') || '').trim();
  if (/ with |google|facebook|apple|microsoft|github|twitter|linkedin|sso|passkey|biometric|forgot|reset/.test(label)) return false;
  return label.length < 40 && /(log ?in|sign ?in|submit|continue|next|sign ?up|register|create account|verify)/.test(label);
}
function near(b, el) {
  var p = b.parentElement;
  for (var i = 0; i < 6 && p; i++, p = p.parentElement) if (p.contains(el)) return true;
  return false;
}
function readCreds(g) {
  var rl = roleList(g);
  if (!rl.length) return null;
  var flow = flowOf(rl), cur = null, nw = [], i;
  for (i = 0; i < rl.length; i++) {
    if (rl[i].role === 'current') { if (!cur) cur = rl[i].el; } else nw.push(rl[i].el);
  }
  var pwEl = flow === 'login' ? cur : nw[0];
  if (!pwEl || !pwEl.value) return null;
  if (nw.length > 1 && nw[1].value && nw[1].value !== pwEl.value) return null;
  var u = usernameFor(rl[0].el, g);
  return {
    flow: flow,
    username: u ? u.value.slice(0, 2000) : '',
    password: pwEl.value.slice(0, 5000),
    oldPassword: flow === 'change' && cur ? cur.value.slice(0, 5000) : ''
  };
}
''';

  static const String _contentScript = r'''
(function () {
  if (window !== window.top) return;
  if (!/^https?:$/.test(location.protocol)) return;
  var wv = window.chrome && window.chrome.webview;
  if (!wv || typeof wv.postMessage !== 'function') return;
  var post = wv.postMessage.bind(wv);
  var TOKEN = __TOKEN__, HOOK = __HOOK__;
  var armed = false, navigating = false, current = null, userStep = null;
  var lastKey = '', lastAt = 0, offeredAt = 0;
  var DOC = Math.random().toString(36).slice(2, 12);
''' r'''
__DETECT__
''' r'''
  function send(type, extra) {
    var m = { cpm: 1, t: TOKEN, o: location.origin, d: DOC, m: type };
    if (extra) for (var k in extra) m[k] = extra[k];
    try { post(m); } catch (e) {}
  }
  function rectOf(el) {
    var r = el.getBoundingClientRect();
    return { x: r.left, y: r.top, w: r.width, h: r.height };
  }
  function reportForms(last) {
    var l = document.querySelectorAll('input[type=password]'), n = 0;
    for (var i = 0; i < l.length; i++) if (visible(l[i])) n++;
    send('forms', { pw: n, last: last === true });
  }
  function watch() {
    [700, 1800, 3500].forEach(function (ms) { setTimeout(reportForms, ms); });
    setTimeout(function () { reportForms(true); }, 6000);
  }
  function submitIntent(g) {
    var c = readCreds(g);
    if (!c) {
      if (userStep && userStep.isConnected && userStep.value && groupOf(userStep) === g) {
        c = { flow: 'username', username: userStep.value.slice(0, 2000), password: '', oldPassword: '' };
      } else return;
    }
    var key = c.flow + '|' + c.username + '|' + c.password, now = Date.now();
    if (key === lastKey && now - lastAt < 1500) return;
    lastKey = key; lastAt = now;
    send('submit', c);
    watch();
  }
  function offer(el) {
    var info = classify(el);
    if (!info) { current = null; return false; }
    current = { el: el, kind: info.kind };
    if (info.step) userStep = el;
    armed = false; navigating = false; offeredAt = Date.now();
    send('focus', { kind: info.kind, flow: info.flow, rect: rectOf(el) });
    return true;
  }
  document.addEventListener('focusin', function (e) {
    if (!e.isTrusted) return;
    var had = !!current;
    if (!offer(e.target) && had) send('dismiss');
  }, true);
  document.addEventListener('pointerdown', function (e) {
    if (!e.isTrusted) return;
    var t = e.target;
    if (current && t !== current.el) { current = null; armed = navigating = false; send('dismiss'); }
  }, true);
  document.addEventListener('click', function (e) {
    if (!e.isTrusted) return;
    var t = e.target;
    if (t && t.tagName === 'INPUT' && current && t === current.el) {
      if (Date.now() - offeredAt > 250) offer(t);
      return;
    }
    var b = t && t.closest ? t.closest('button, input[type=submit], input[type=image], [role=button]') : null;
    if (!b || !looksLikeSubmit(b)) return;
    var g = b.form || groupOf(b);
    if (g && g.querySelector('input[type=password]')) { submitIntent(g); return; }
    if (userStep && userStep.isConnected && near(b, userStep)) submitIntent(groupOf(userStep));
  }, true);
  document.addEventListener('submit', function (e) {
    if (e.isTrusted && e.target && e.target.querySelector) submitIntent(e.target);
  }, true);
  document.addEventListener('keydown', function (e) {
    if (!e.isTrusted) return;
    var t = e.target;
    if (!t || t.tagName !== 'INPUT') return;
    var k = e.key;
    if (k === 'Enter') {
      if (navigating && current && current.el === t) {
        e.preventDefault(); e.stopPropagation(); send('key', { k: 'enter' });
      } else if (isPassword(t) || classify(t)) {
        submitIntent(groupOf(t));
      }
    } else if (k === 'ArrowDown' || k === 'ArrowUp') {
      if (armed && current && current.el === t) {
        e.preventDefault(); navigating = true;
        send('key', { k: k === 'ArrowDown' ? 'down' : 'up' });
      }
    } else if (k === 'Escape' || k === 'Tab') {
      if (current) { current = null; armed = navigating = false; send('dismiss'); }
    }
  }, true);
  window.addEventListener('scroll', function () {
    if (current) { current = null; armed = navigating = false; send('dismiss'); }
  }, { capture: true, passive: true });
  window.addEventListener('resize', function () {
    if (current) { current = null; armed = navigating = false; send('dismiss'); }
  }, { passive: true });
  window.addEventListener('load', function () { setTimeout(function () { reportForms(false); }, 1000); });
  try {
    Object.defineProperty(window, HOOK, {
      value: function (a, n) { armed = !!a; navigating = !!n; },
      enumerable: false, configurable: false, writable: false
    });
  } catch (e) {}
})();
''';

  static const String _fillScript = r'''
(function () {
  var ORIGIN = __ORIGIN__, USER = __USER__, PASS = __PASS__, MODE = __MODE__;
  if (window !== window.top || location.origin !== ORIGIN) return { ok: false, why: 'origin' };
''' r'''
__DETECT__
''' r'''
  function setv(el, v) {
    var d = Object.getOwnPropertyDescriptor(HTMLInputElement.prototype, 'value');
    if (d && d.set) d.set.call(el, v); else el.value = v;
    el.dispatchEvent(new Event('input', { bubbles: true, composed: true }));
    el.dispatchEvent(new Event('change', { bubbles: true }));
  }
  var a = document.activeElement, g = null, info = null, i;
  if (a && a.tagName === 'INPUT') { info = classify(a); if (info) g = info.group; }
  if (!g) {
    var all = document.querySelectorAll('input[type=password]');
    for (i = 0; i < all.length; i++) if (visible(all[i])) { g = groupOf(all[i]); break; }
  }
  if (!g && a && isUserType(a) && visible(a)) g = groupOf(a);
  if (!g) return { ok: false, why: 'no-form' };
  var rl = roleList(g), u = false, p = false;
  if (MODE === 'new') {
    for (i = 0; i < rl.length; i++) if (rl[i].role === 'new') { setv(rl[i].el, PASS); p = true; }
  } else {
    var cur = null;
    for (i = 0; i < rl.length; i++) if (rl[i].role === 'current') { cur = rl[i].el; break; }
    if (!cur && rl.length) cur = rl[0].el;
    var ue = rl.length ? usernameFor(cur || rl[0].el, g) : (a && isUserType(a) ? a : null);
    if (ue && USER) { setv(ue, USER); u = true; }
    if (cur && PASS) { setv(cur, PASS); p = true; }
  }
  return { ok: true, u: u, p: p };
})()
''';

  static final RegExp _placeholder = RegExp(
    r'__(TOKEN|HOOK|DETECT|ORIGIN|USER|PASS|MODE)__',
  );

  static String _fill(String template, Map<String, String> values) {
    // One pass over the template: a value that happens to contain a
    // placeholder-looking text (a password!) is never expanded again.
    return template.replaceAllMapped(
      _placeholder,
      (m) => values[m.group(1)!] ?? '',
    );
  }

  /// The script registered with `addScriptToExecuteOnDocumentCreated`.
  /// [token] and [hook] must be unguessable and fresh for every tab.
  static String content({required String token, required String hook}) {
    return _fill(_contentScript, {
      'TOKEN': jsonEncode(token),
      'HOOK': jsonEncode(hook),
      'DETECT': _detect,
    });
  }

  /// A one-off script that fills the form the user is working in.
  ///
  /// [origin] is the origin of the page the user is looking at; the script
  /// does nothing if the document has meanwhile navigated elsewhere. With
  /// [newPassword] it fills every "new password" field (sign-up / change),
  /// otherwise it fills the user name and the current password.
  static String fill({
    required String origin,
    required String username,
    required String password,
    bool newPassword = false,
  }) {
    return _fill(_fillScript, {
      'ORIGIN': jsonEncode(origin),
      'USER': jsonEncode(username),
      'PASS': jsonEncode(password),
      'MODE': jsonEncode(newPassword ? 'new' : 'login'),
      'DETECT': _detect,
    });
  }

  /// Tells the content script whether suggestions are available (arrow keys
  /// are then used to move through them) and whether one is highlighted
  /// (Enter then chooses it instead of submitting the form).
  static String state({
    required String hook,
    required bool armed,
    required bool navigating,
  }) {
    return '(function(){var f=window[${jsonEncode(hook)}];'
        'if(typeof f==="function")f($armed,$navigating);})()';
  }
}
