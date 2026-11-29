import 'package:flutter_test/flutter_test.dart';
import 'package:saboor_browser/passwords/login_flow.dart';
import 'package:saboor_browser/passwords/page_bridge.dart';
import 'package:saboor_browser/passwords/password_vault.dart';
import 'package:saboor_browser/passwords/suggestions.dart';

const _origin = 'https://example.com';

SubmitMessage _submit({
  String origin = _origin,
  String doc = 'd1',
  FormFlow flow = FormFlow.login,
  String username = 'ann',
  String password = 'pw-1',
  String old = '',
}) => SubmitMessage(origin, doc, flow: flow, username: username, password: password, oldPassword: old);

FormsMessage _forms({String origin = _origin, String doc = 'd1', int pw = 0, bool last = false}) =>
    FormsMessage(origin, doc, passwordFields: pw, last: last);

void main() {
  late LoginFlowTracker tracker;
  late PasswordVault vault;
  var t0 = DateTime(2026, 1, 1, 12);
  DateTime at(int seconds) => t0.add(Duration(seconds: seconds));

  setUp(() {
    tracker = LoginFlowTracker();
    // A clock that moves on every call: entries saved one after another must
    // be ordered, and the real clock ties within a millisecond.
    var tick = DateTime.now().millisecondsSinceEpoch;
    vault = PasswordVault.memory(clock: () => tick += 1000);
    t0 = DateTime(2026, 1, 1, 12);
  });

  group('when a login is offered', () {
    test('a new page without a password field means it worked', () {
      tracker.onSubmit(_submit(), at(0));
      final offer = tracker.onForms(_forms(doc: 'd2'), at(2), vault)!;
      expect((offer.origin, offer.username, offer.password), (_origin, 'ann', 'pw-1'));
      expect(offer.isUpdate, isFalse);
      expect(tracker.hasPending, isFalse);
    });

    test('a single-page app that removes the form means it worked', () {
      tracker.onSubmit(_submit(), at(0));
      expect(tracker.onForms(_forms(doc: 'd1', pw: 0), at(1), vault), isNotNull);
    });

    test('a login form that is still there means it failed', () {
      tracker.onSubmit(_submit(), at(0));
      expect(tracker.onForms(_forms(doc: 'd2', pw: 1), at(2), vault), isNull);
      expect(tracker.hasPending, isFalse);
      // ... and a later report without a form does not resurrect it.
      expect(tracker.onForms(_forms(doc: 'd2', pw: 0), at(3), vault), isNull);
    });

    test('a slow server: the old page still showing the form is not a failure yet', () {
      tracker.onSubmit(_submit(), at(0));
      expect(tracker.onForms(_forms(doc: 'd1', pw: 1), at(1), vault), isNull);
      expect(tracker.hasPending, isTrue);
      expect(tracker.onForms(_forms(doc: 'd1', pw: 1), at(3), vault), isNull);
      expect(tracker.hasPending, isTrue);
      // The new page arrives after 4 seconds.
      expect(tracker.onForms(_forms(doc: 'd2', pw: 0), at(4), vault), isNotNull);
    });

    test('the final report of the same page with the form still there is a failure', () {
      tracker.onSubmit(_submit(), at(0));
      expect(tracker.onForms(_forms(doc: 'd1', pw: 1, last: true), at(6), vault), isNull);
      expect(tracker.hasPending, isFalse);
    });

    test('nothing is offered long after the submit', () {
      tracker.onSubmit(_submit(), at(0));
      expect(tracker.onForms(_forms(doc: 'd2'), at(120), vault), isNull);
    });

    test('a redirect to another site still saves for the site that had the form', () {
      tracker.onSubmit(_submit(), at(0));
      final offer = tracker.onForms(_forms(origin: 'https://app.other.com', doc: 'd2'), at(2), vault)!;
      expect(offer.origin, _origin);
    });

    test('without a submit there is nothing to offer', () {
      expect(tracker.onForms(_forms(doc: 'd2'), at(1), vault), isNull);
    });
  });

  group('what is offered', () {
    test('an unchanged saved login offers nothing and counts as used', () {
      final e = vault.save(origin: _origin, username: 'ann', password: 'pw-1').entry!;
      tracker.onSubmit(_submit(), at(0));
      expect(tracker.onForms(_forms(doc: 'd2'), at(2), vault), isNull);
      expect(vault.byId(e.id)!.usedAt, isNotNull);
    });

    test('a different password for a saved login offers an update', () {
      final e = vault.save(origin: _origin, username: 'Ann', password: 'old').entry!;
      tracker.onSubmit(_submit(username: 'ann', password: 'new'), at(0));
      final offer = tracker.onForms(_forms(doc: 'd2'), at(2), vault)!;
      expect(offer.isUpdate, isTrue);
      expect(offer.existingId, e.id);
      expect(offer.username, 'Ann'); // keeps the saved spelling
      expect(offer.password, 'new');
    });

    test('a new user name on a known site is a new login', () {
      vault.save(origin: _origin, username: 'ann', password: 'pw');
      tracker.onSubmit(_submit(username: 'bob', password: 'bobpw'), at(0));
      final offer = tracker.onForms(_forms(doc: 'd2'), at(2), vault)!;
      expect(offer.isUpdate, isFalse);
      expect(offer.username, 'bob');
    });

    test('sites marked "never" and the global off switch offer nothing', () {
      vault.setNeverSave(_origin, true);
      tracker.onSubmit(_submit(), at(0));
      expect(tracker.onForms(_forms(doc: 'd2'), at(2), vault), isNull);
      vault.setNeverSave(_origin, false);
      vault.offerToSave = false;
      tracker.onSubmit(_submit(), at(10));
      expect(tracker.onForms(_forms(doc: 'd3'), at(12), vault), isNull);
    });

    test('a sign-up with a generated password says so', () {
      tracker.noteGenerated(_origin, 'Gen-Pass-1!', at(0));
      tracker.onSubmit(_submit(flow: FormFlow.signup, password: 'Gen-Pass-1!'), at(5));
      final offer = tracker.onForms(_forms(doc: 'd2'), at(7), vault)!;
      expect(offer.generated, isTrue);
    });

    test('a different typed password is not marked as generated', () {
      tracker.noteGenerated(_origin, 'Gen-Pass-1!', at(0));
      tracker.onSubmit(_submit(flow: FormFlow.signup, password: 'typed-instead'), at(5));
      expect(tracker.onForms(_forms(doc: 'd2'), at(7), vault)!.generated, isFalse);
    });

    test('change password without a user name field updates the matching login', () {
      final a = vault.save(origin: _origin, username: 'ann', password: 'oldpw').entry!;
      vault.save(origin: _origin, username: 'bob', password: 'other');
      tracker.onSubmit(_submit(flow: FormFlow.change, username: '', password: 'newpw', old: 'oldpw'), at(0));
      final offer = tracker.onForms(_forms(doc: 'd2'), at(2), vault)!;
      expect(offer.existingId, a.id);
      expect(offer.password, 'newpw');
    });

    test('change password with a single saved login updates it', () {
      final a = vault.save(origin: _origin, username: 'ann', password: 'oldpw').entry!;
      tracker.onSubmit(_submit(flow: FormFlow.change, username: '', password: 'newpw', old: 'forgot'), at(0));
      expect(tracker.onForms(_forms(doc: 'd2'), at(2), vault)!.existingId, a.id);
    });
  });

  group('username first, password next', () {
    test('the user name from step one is joined to the password of step two', () {
      tracker.onSubmit(_submit(flow: FormFlow.username, username: 'ann@x.org', password: ''), at(0));
      expect(tracker.hasPending, isFalse); // a step alone is never offered
      tracker.onSubmit(_submit(doc: 'd2', username: '', password: 'pw-2'), at(20));
      final offer = tracker.onForms(_forms(doc: 'd3'), at(22), vault)!;
      expect(offer.username, 'ann@x.org');
      expect(offer.password, 'pw-2');
    });

    test('a remembered user name expires and never crosses sites', () {
      tracker.onSubmit(_submit(flow: FormFlow.username, username: 'ann@x.org', password: ''), at(0));
      tracker.onSubmit(_submit(doc: 'd2', username: '', password: 'pw'), at(60 * 10));
      expect(tracker.onForms(_forms(doc: 'd3'), at(60 * 10 + 2), vault)!.username, '');
      tracker.onSubmit(_submit(flow: FormFlow.username, username: 'ann@x.org', password: ''), at(1000));
      tracker.onSubmit(_submit(origin: 'https://evil.com', doc: 'd9', username: '', password: 'pw'), at(1001));
      expect(
        tracker.onForms(_forms(origin: 'https://evil.com', doc: 'd10'), at(1003), vault)!.username,
        '',
      );
    });
  });

  test('reset forgets everything', () {
    tracker.onSubmit(_submit(), at(0));
    tracker.reset();
    expect(tracker.onForms(_forms(doc: 'd2'), at(1), vault), isNull);
  });

  test('an offer never prints its password', () {
    tracker.onSubmit(_submit(password: 'hunter2-XYZ'), at(0));
    final offer = tracker.onForms(_forms(doc: 'd2'), at(2), vault)!;
    expect(offer.toString().contains('hunter2'), isFalse);
  });

  group('suggestions', () {
    test('nothing to offer without saved logins', () {
      expect(
        SuggestionList.build(vault: vault, pageUrl: 'https://example.com/', origin: _origin, kind: FieldKind.user),
        isNull,
      );
    });

    test('lists logins of this site only, newest first', () {
      vault.save(origin: _origin, username: 'a', password: '1');
      vault.save(origin: _origin, username: 'b', password: '2');
      vault.save(origin: 'https://evil.com', username: 'x', password: '3');
      final list = SuggestionList.build(
        vault: vault, pageUrl: 'https://www.example.com/login', origin: _origin, kind: FieldKind.pass)!;
      expect(list.items.map((i) => (i as LoginSuggestion).entry.username), ['b', 'a']);
    });

    test('shows at most five and counts the rest', () {
      for (var i = 0; i < 8; i++) {
        vault.save(origin: _origin, username: 'u$i', password: 'p$i');
      }
      final list = SuggestionList.build(
        vault: vault, pageUrl: _origin, origin: _origin, kind: FieldKind.user)!;
      expect(list.items, hasLength(5));
      expect(list.hiddenLogins, 3);
    });

    test('a new-password field offers a generated password, not saved logins', () {
      vault.save(origin: _origin, username: 'a', password: '1');
      final list = SuggestionList.build(
        vault: vault, pageUrl: _origin, origin: _origin, kind: FieldKind.newPass)!;
      expect(list.items.single, isA<GeneratePasswordSuggestion>());
    });

    test('arrow keys move and wrap; nothing is highlighted at first', () {
      vault.save(origin: _origin, username: 'a', password: '1');
      vault.save(origin: _origin, username: 'b', password: '2');
      final list = SuggestionList.build(
        vault: vault, pageUrl: _origin, origin: _origin, kind: FieldKind.user)!;
      expect(list.hasHighlight, isFalse);
      expect(list.highlighted, isNull);
      list.move(SuggestionKey.down);
      expect(list.highlight, 0);
      list.move(SuggestionKey.down);
      expect(list.highlight, 1);
      list.move(SuggestionKey.down);
      expect(list.highlight, 0);
      list.move(SuggestionKey.up);
      expect(list.highlight, 1);
      expect(list.highlighted, isA<LoginSuggestion>());
    });

    test('up from nothing highlights the last line', () {
      vault.save(origin: _origin, username: 'a', password: '1');
      vault.save(origin: _origin, username: 'b', password: '2');
      final list = SuggestionList.build(
        vault: vault, pageUrl: _origin, origin: _origin, kind: FieldKind.user)!;
      list.move(SuggestionKey.up);
      expect(list.highlight, 1);
    });
  });
}
