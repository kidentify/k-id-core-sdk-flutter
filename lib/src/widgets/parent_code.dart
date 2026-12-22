part of 'components.dart';

const _qrQuietZone = 4;

/// The QR code's dark modules for [url], row by row, with no quiet zone.
List<List<bool>> qrModules(String url) {
  final image = QrImage(QrCode.fromData(data: url, errorCorrectLevel: QrErrorCorrectLevel.M));
  return [
    for (var y = 0; y < image.moduleCount; y++) [for (var x = 0; x < image.moduleCount; x++) image.isDark(y, x)],
  ];
}

class _QrPainter extends CustomPainter {
  _QrPainter(this.modules);

  final List<List<bool>> modules;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = const Color(0xFFFFFFFF));
    final unit = size.width / (modules.length + _qrQuietZone * 2);
    final dark = Paint()..color = const Color(0xFF000000);
    for (final (y, row) in modules.indexed) {
      for (final (x, isDark) in row.indexed) {
        if (isDark) {
          canvas.drawRect(Rect.fromLTWH((x + _qrQuietZone) * unit, (y + _qrQuietZone) * unit, unit, unit), dark);
        }
      }
    }
  }

  @override
  bool shouldRepaint(_QrPainter old) => old.modules != modules;
}

class _ParentCodeCard extends StatefulWidget {
  const _ParentCodeCard({super.key, required this.parentCode, required this.refresh});

  final ParentCode parentCode;
  final Future<KidResult> Function() refresh;

  @override
  State<_ParentCodeCard> createState() => _ParentCodeCardState();
}

class _ParentCodeCardState extends State<_ParentCodeCard> {
  Timer? _expiry;
  bool _expired = false;
  bool _busy = false;
  bool _failed = false;
  final _buttonFocus = FocusNode(skipTraversal: true);
  final _codeFocus = FocusNode();

  @override
  void initState() {
    super.initState();
    _armExpiry();
  }

  @override
  void didUpdateWidget(_ParentCodeCard old) {
    super.didUpdateWidget(old);
    if (old.parentCode != widget.parentCode) _armExpiry();
  }

  void _armExpiry() {
    _expiry?.cancel();
    final expiresAt = DateTime.tryParse(widget.parentCode.expiresAt ?? '');
    final remaining = expiresAt?.difference(DateTime.now());
    _expired = remaining != null && remaining <= Duration.zero;
    if (remaining != null && !_expired) {
      _expiry = Timer(remaining, () {
        if (mounted) setState(() => _expired = true);
      });
    }
  }

  @override
  void dispose() {
    _expiry?.cancel();
    _buttonFocus.dispose();
    _codeFocus.dispose();
    super.dispose();
  }

  Future<void> _getNewCode() async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _failed = false;
    });
    final res = await widget.refresh();
    if (!mounted) return;
    // Focus follows to the new code only from the button; anywhere else the live region announces it.
    final focusCode = res.ok && _buttonFocus.hasFocus;
    setState(() {
      _busy = false;
      _failed = !res.ok;
    });
    if (focusCode) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _codeFocus.requestFocus();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = KidCoreProvider.of(context).strings.askAnAdult;
    final code = widget.parentCode;
    // The expired view stays up until the refresh answers, so the button keeps its focus meanwhile.
    final showExpired = _expired || _busy;
    return _Card(element: KidElementName.askAnAdult, children: [
      _Text(KidElementName.title, t.codeTitle),
      if (showExpired) ...[
        _Text(KidElementName.muted, t.codeExpiredDescription),
        Focus(
          focusNode: _buttonFocus,
          child: _Button(label: _busy ? t.refreshingCode : t.refreshCode, onPressed: _getNewCode),
        ),
        if (_failed) Semantics(liveRegion: true, child: _Text(KidElementName.danger, t.refreshCodeError)),
      ] else ...[
        _Text(KidElementName.muted, t.codeDescription),
        // Dark on light in every theme: scanners expect it.
        Center(
          child: Semantics(
            image: true,
            label: t.qrCodeScreenReaderLabel,
            child: CustomPaint(size: const Size.square(192), painter: _QrPainter(qrModules(code.url))),
          ),
        ),
        _Text(KidElementName.muted, format(t.codeWebsite, {'website': code.website})),
      ],
      // A new code appearing in this region is announced wherever focus is.
      Semantics(
        liveRegion: true,
        child: showExpired
            ? const SizedBox.shrink()
            : Focus(focusNode: _codeFocus, child: _CodeText(label: t.codeLabel, code: code.code)),
      ),
    ]);
  }
}

/// The code, large and spaced like the VPC widget's, read out as "Code, K7M4XP".
class _CodeText extends StatelessWidget {
  const _CodeText({required this.label, required this.code});

  final String label;
  final String code;

  static const _size = 32.0;

  @override
  Widget build(BuildContext context) {
    final v = KidCoreProvider.of(context).appearance.variables;
    return Semantics(
      label: '$label: $code',
      excludeSemantics: true,
      child: Text(
        code,
        textAlign: TextAlign.center,
        style: TextStyle(
          fontSize: _size,
          fontWeight: FontWeight.w500,
          letterSpacing: _size * 0.2,
          color: v.colorPrimary,
          fontFamily: v.fontFamily,
        ),
      ),
    );
  }
}

class _OrDivider extends StatelessWidget {
  const _OrDivider();

  @override
  Widget build(BuildContext context) {
    final core = KidCoreProvider.of(context);
    final line = Expanded(child: Container(height: 1, color: core.appearance.variables.colorBorder));
    return Row(children: [
      line,
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12),
        child: _Text(KidElementName.muted, core.strings.askAnAdult.or),
      ),
      line,
    ]);
  }
}
