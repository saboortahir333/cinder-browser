import 'package:flutter/material.dart';

import 'package:saboor_browser/models/browser_palette.dart';
import 'package:saboor_browser/security/certificate_details.dart';
import 'package:saboor_browser/security/connection_security.dart';
import 'package:saboor_browser/ui/chrome/panels.dart' show panelColor;

/// The certificate viewer behind the site panel's "View certificate…".
///
/// It shows what the server presented, leaf first, read from the DER bytes the
/// engine reported. Whether the chain is trusted is the engine's decision and
/// is shown in the panel; this window only describes the certificates.
Future<void> showCertificateDialog(
  BuildContext context, {
  required BrowserPalette palette,
  required String host,
  required CertificateSecurityState security,
}) {
  return showDialog<void>(
    context: context,
    builder: (ctx) => CertificateDialog(palette: palette, host: host, security: security),
  );
}

class CertificateDialog extends StatelessWidget {
  const CertificateDialog({super.key, required this.palette, required this.host, required this.security});

  final BrowserPalette palette;
  final String host;
  final CertificateSecurityState security;

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final certs = [for (final der in security.chain) parseCertificate(der)];
    return AlertDialog(
      backgroundColor: panelColor(p),
      title: Text('Certificate for $host', style: TextStyle(color: p.ink, fontSize: 16, fontWeight: FontWeight.w600)),
      content: SizedBox(
        width: 480,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (security.hasCertificateError)
                Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Text(
                    certificateErrorText(security.networkError),
                    style: const TextStyle(color: Color(0xFFD64545), fontSize: 12.5, height: 1.4),
                  ),
                ),
              if (certs.isEmpty)
                Text(
                  'The browser engine did not pass on the certificate itself.',
                  style: TextStyle(color: p.muted, fontSize: 12.5),
                ),
              for (var i = 0; i < certs.length; i++) ...[
                if (i > 0) const Divider(height: 24),
                _CertificateBlock(
                  palette: p,
                  title: i == 0 ? 'Site certificate' : 'Issuer certificate $i',
                  details: certs[i],
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(context), child: const Text('Close'))],
    );
  }
}

class _CertificateBlock extends StatelessWidget {
  const _CertificateBlock({required this.palette, required this.title, required this.details});

  final BrowserPalette palette;
  final String title;
  final CertificateDetails? details;

  static String _name(CertName n) {
    final parts = <String>[
      if (n.commonName.isNotEmpty) 'Common name: ${n.commonName}',
      if (n.organization.isNotEmpty) 'Organization: ${n.organization}',
      if (n.organizationalUnit.isNotEmpty) 'Unit: ${n.organizationalUnit}',
      if (n.locality.isNotEmpty || n.state.isNotEmpty || n.country.isNotEmpty)
        'Place: ${[n.locality, n.state, n.country].where((s) => s.isNotEmpty).join(', ')}',
    ];
    return parts.join('\n');
  }

  static String _day(DateTime? d) {
    if (d == null) return 'unknown';
    final u = d.toUtc();
    return '${u.year}-${u.month.toString().padLeft(2, '0')}-${u.day.toString().padLeft(2, '0')} UTC';
  }

  @override
  Widget build(BuildContext context) {
    final p = palette;
    final d = details;
    Widget row(String name, String value) => value.isEmpty
        ? const SizedBox.shrink()
        : Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SizedBox(width: 110, child: Text(name, style: TextStyle(color: p.muted, fontSize: 12, height: 1.4))),
                Expanded(child: SelectableText(value, style: TextStyle(color: p.ink, fontSize: 12, height: 1.4))),
              ],
            ),
          );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(title, style: TextStyle(color: p.ink, fontSize: 13, fontWeight: FontWeight.w600)),
        if (d == null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Text('This certificate could not be read.', style: TextStyle(color: p.muted, fontSize: 12)),
          )
        else ...[
          row('Issued to', _name(d.subject)),
          row('Issued by', d.selfSigned ? '${_name(d.issuer)}\n(signed by itself)' : _name(d.issuer)),
          row('Valid from', _day(d.notBefore)),
          row('Valid until', _day(d.notAfter)),
          row('Serial number', d.serialNumber),
          row('Names', d.subjectAltNames.join('\n')),
          row('SHA-256', d.sha256Fingerprint),
        ],
      ],
    );
  }
}
